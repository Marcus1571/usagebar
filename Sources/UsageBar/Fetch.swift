import Foundation
import CryptoKit
import Security

// READ-ONLY by design: this file never writes a provider's token, Keychain item or config.
// The one exception is UsageBar's OWN Keychain item (OwnKeychain) for an API key the user pastes
// in Settings, for providers with no CLI login to read (GonkaRouter). Rotating refresh tokens are shared with the official CLIs, so a second program
// refreshing them can sign the CLI out. When a login is stale we either wait for the CLI
// to renew it (Claude) or ask the CLI itself to renew it (Grok), never do it ourselves.

// MARK: - helpers

func num(_ any: Any?) -> Double? { (any as? NSNumber)?.doubleValue }

/// ISO-8601 with any number of fractional digits ("…:00.417577+00:00", "…55.093Z").
func parseDate(_ text: String?) -> Date? {
    guard var s = text else { return nil }
    if let r = s.range(of: #"\.\d+"#, options: .regularExpression) {
        let digits = s[r].dropFirst().prefix(3)
        s.replaceSubrange(r, with: "." + digits.padding(toLength: 3, withPad: "0", startingAt: 0))
    }
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if let d = f.date(from: s) { return d }
    f.formatOptions = [.withInternetDateTime]
    return f.date(from: s)
}

func jsonObject(_ data: Data) -> [String: Any]? {
    (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
}

enum Http {
    static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 15
        c.httpCookieStorage = nil
        c.urlCache = nil
        return URLSession(configuration: c)
    }()

    static func get(_ url: String, _ headers: [String: String]) async throws -> (Int, Data) {
        var r = URLRequest(url: URL(string: url)!)
        r.setValue("usagebar/0.1", forHTTPHeaderField: "User-Agent")
        r.setValue("application/json", forHTTPHeaderField: "Accept")
        for (k, v) in headers { r.setValue(v, forHTTPHeaderField: k) }
        do {
            let (d, resp) = try await session.data(for: r)
            return ((resp as? HTTPURLResponse)?.statusCode ?? 0, d)
        } catch {
            throw Failure("Can't reach the network")
        }
    }
}

enum Shell {
    /// Runs a program, returns stdout on exit 0, nil otherwise. Killed after `timeout`.
    static func run(_ exe: String, _ args: [String], timeout: TimeInterval = 20) async -> String? {
        await withCheckedContinuation { cont in
            DispatchQueue.global().async {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: exe)
                p.arguments = args
                let out = Pipe()
                p.standardOutput = out
                p.standardError = FileHandle.nullDevice
                p.standardInput = FileHandle.nullDevice
                do { try p.run() } catch { cont.resume(returning: nil); return }
                let killer = DispatchWorkItem { if p.isRunning { p.terminate() } }
                DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: killer)
                let data = out.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                killer.cancel()
                cont.resume(returning: p.terminationStatus == 0 ? String(decoding: data, as: UTF8.self) : nil)
            }
        }
    }

    static func findCLI(_ name: String) -> String? {
        let home = NSHomeDirectory()
        let dirs = ["\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "\(home)/.npm-global/bin", "\(home)/.bun/bin"]
        return dirs.map { "\($0)/\(name)" }.first { FileManager.default.isExecutableFile(atPath: $0) }
    }
}

actor CredCache {
    private var creds: Claude.Creds?
    func get() -> Claude.Creds? { creds }
    func set(_ c: Claude.Creds) { creds = c }
    func clear() { creds = nil }
}

actor Throttle {
    private var last = Date.distantPast
    func allow(every seconds: TimeInterval) -> Bool {
        guard Date().timeIntervalSince(last) >= seconds else { return false }
        last = Date()
        return true
    }
}

// MARK: - Claude

enum Claude {
    static let url = "https://api.anthropic.com/api/oauth/usage"
    static let staleMessage = "Claude login is stale: use Claude Code once and it renews itself"

    struct Creds { var token: String; var expiresAt: Date?; var plan: String? }

    /// One Claude Code login. `configDir` nil is the default one; otherwise the login made with
    /// `CLAUDE_CONFIG_DIR=<configDir> claude`, which Claude Code keeps under a Keychain service suffixed
    /// with the first 8 hex of sha256(configDir) (checked in Claude Code 2.1.332).
    struct Account: Sendable {
        let service: String, file: String, signIn: String
        /// The login is cached in memory until it expires, so the `security` subprocess is not spawned every refresh.
        let cache = CredCache()
        init(configDir: String?) {
            let dir = configDir ?? NSHomeDirectory() + "/.claude"
            service = "Claude Code-credentials" + (configDir.map { "-" + sha256Hex($0).prefix(8) } ?? "")
            file = dir + "/.credentials.json"
            signIn = configDir.map { "Not signed in: run `CLAUDE_CONFIG_DIR=\"\($0)\" claude` once" } ?? "Not signed in: run `claude` once"
        }
    }
    static let main = Account(configDir: nil)
    /// Second login: the personal Pro plan next to the default (Team) one.
    static let pro = Account(configDir: NSHomeDirectory() + "/.claude-pro")

    static func fetch(_ a: Account) async throws -> Snapshot {
        let cache = a.cache
        var cached = true
        var creds = await cache.get()
        if creds == nil { creds = await readCreds(a); cached = false }
        guard var c = creds else { throw Failure(a.signIn, notSignedIn: true) }
        if let exp = c.expiresAt, exp < Date() {
            // the cached one ran out: the CLI may have renewed the login since
            guard cached, let fresh = await readCreds(a), (fresh.expiresAt ?? .distantFuture) > Date() else { await cache.clear(); throw Failure(staleMessage) }
            c = fresh; cached = false
        }
        var (status, data) = try await Http.get(url, headers(c))
        if cached, status == 401 || status == 403, let fresh = await readCreds(a) {   // rotated login: retry once
            c = fresh
            (status, data) = try await Http.get(url, headers(c))
        }
        switch status {
        case 200..<300: await cache.set(c); return try parse(data, plan: c.plan)
        case 401, 403: await cache.clear(); throw Failure(staleMessage)
        case 429: throw Failure("Rate limited: will retry")
        default: throw Failure("Claude usage returned HTTP \(status)")
        }
    }

    private static func headers(_ c: Creds) -> [String: String] {
        ["Authorization": "Bearer \(c.token)", "anthropic-beta": "oauth-2025-04-20"]
    }

    /// Keychain first (that is Claude Code's live login); the file is only a fallback.
    static func readCreds(_ a: Account) async -> Creds? {
        if let raw = await Shell.run("/usr/bin/security", ["find-generic-password", "-s", a.service, "-w"]),
           let c = parseCreds(raw) { return c }
        if let d = FileManager.default.contents(atPath: a.file),
           let c = parseCreds(String(decoding: d, as: UTF8.self)) { return c }
        return nil
    }

    static func parseCreds(_ text: String) -> Creds? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var obj = jsonObject(Data(t.utf8))
        if obj == nil, t.count % 2 == 0, t.allSatisfy(\.isHexDigit) {   // `security -w` prints hex for some items
            var bytes = Data(); var i = t.startIndex
            while i < t.endIndex {
                let n = t.index(i, offsetBy: 2)
                guard let b = UInt8(t[i..<n], radix: 16) else { return nil }
                bytes.append(b); i = n
            }
            obj = jsonObject(bytes)
        }
        guard let oauth = obj?["claudeAiOauth"] as? [String: Any], let token = oauth["accessToken"] as? String, !token.isEmpty
        else { return nil }
        return Creds(token: token,
                     expiresAt: num(oauth["expiresAt"]).map { Date(timeIntervalSince1970: $0 / 1000) },
                     plan: (oauth["subscriptionType"] as? String).map(prettyPlan))
    }

    static func parse(_ data: Data, plan: String?) throws -> Snapshot {
        guard let root = jsonObject(data) else { throw Failure("Unexpected Claude response") }
        var windows: [UsageWindow] = []
        if let limits = root["limits"] as? [[String: Any]] {
            for l in limits {
                guard let pct = num(l["percent"]) else { continue }
                let label: String
                switch l["kind"] as? String {
                case "session": label = "5-hour session"
                case "weekly_all": label = "Weekly"
                case "weekly_scoped": label = "Weekly · " + (modelName(l["scope"]) ?? "model")
                default: continue
                }
                windows.append(UsageWindow(label: label, usedPercent: pct, resetsAt: parseDate(l["resets_at"] as? String)))
            }
        }
        if windows.isEmpty {   // older response shape
            for (key, label) in [("five_hour", "5-hour session"), ("seven_day", "Weekly"),
                                 ("seven_day_opus", "Weekly · Opus"), ("seven_day_sonnet", "Weekly · Sonnet")] {
                if let w = root[key] as? [String: Any], let pct = num(w["utilization"]) {
                    windows.append(UsageWindow(label: label, usedPercent: pct, resetsAt: parseDate(w["resets_at"] as? String)))
                }
            }
        }
        guard !windows.isEmpty else { throw Failure("This account has no subscription limits") }
        return Snapshot(plan: plan, windows: windows)
    }

    private static func modelName(_ scope: Any?) -> String? {
        guard let s = scope as? [String: Any] else { return nil }
        let m = (s["model"] as? [String: Any]) ?? s
        for k in ["display_name", "name", "id"] { if let v = m[k] as? String, !v.isEmpty { return v } }
        return nil
    }
}

// MARK: - Codex (ChatGPT plans)

enum Codex {
    static let url = "https://chatgpt.com/backend-api/wham/usage"

    static func fetch() async throws -> Snapshot {
        let path = NSHomeDirectory() + "/.codex/auth.json"
        guard let d = FileManager.default.contents(atPath: path),
              let tokens = jsonObject(d)?["tokens"] as? [String: Any],
              let token = tokens["access_token"] as? String else { throw Failure("Not signed in: run `codex` once", notSignedIn: true) }
        var headers = ["Authorization": "Bearer \(token)"]
        if let id = tokens["account_id"] as? String { headers["ChatGPT-Account-Id"] = id }
        let (status, data) = try await Http.get(url, headers)
        switch status {
        case 200..<300: return try parse(data)
        case 401, 403: throw Failure("Codex login is stale: run `codex` once")
        case 429: throw Failure("Rate limited: will retry")
        default: throw Failure("Codex usage returned HTTP \(status)")
        }
    }

    static func parse(_ data: Data) throws -> Snapshot {
        guard let root = jsonObject(data) else { throw Failure("Unexpected Codex response") }
        var windows: [UsageWindow] = []
        let rl = root["rate_limit"] as? [String: Any]
        for key in ["primary_window", "secondary_window"] {
            guard let w = rl?[key] as? [String: Any], let used = num(w["used_percent"]) else { continue }
            var reset: Date? = num(w["reset_at"]).map { Date(timeIntervalSince1970: $0) }
            if reset == nil, let after = num(w["reset_after_seconds"]) { reset = Date().addingTimeInterval(after) }
            windows.append(UsageWindow(label: windowLabel(Int(num(w["limit_window_seconds"]) ?? 0)), usedPercent: used, resetsAt: reset))
        }
        guard !windows.isEmpty else { throw Failure("This plan has no usage limits") }
        return Snapshot(plan: (root["plan_type"] as? String).map(prettyPlan), windows: windows)
    }

    static func windowLabel(_ seconds: Int) -> String {
        switch seconds {
        case 17_000...19_000: return "5-hour session"
        case 600_000...610_000: return "Weekly"
        case 2_500_000...2_700_000: return "Monthly"
        case 1...: return seconds % 86_400 == 0 ? "\(seconds / 86_400)-day" : "\(max(1, seconds / 3600))-hour"
        default: return "Limit"
        }
    }
}

// MARK: - Grok

enum Grok {
    static let url = "https://cli-chat-proxy.grok.com/v1/billing?format=credits"
    static let throttle = Throttle()

    struct Creds { var token: String; var expiresAt: Date? }

    static func readCreds() -> Creds? {
        guard let d = FileManager.default.contents(atPath: NSHomeDirectory() + "/.grok/auth.json"),
              let root = jsonObject(d) else { return nil }
        for case let entry as [String: Any] in root.values {
            if let key = entry["key"] as? String, !key.isEmpty {
                return Creds(token: key, expiresAt: parseDate(entry["expires_at"] as? String))
            }
        }
        return nil
    }

    static func fetch() async throws -> Snapshot {
        guard var c = readCreds() else { throw Failure("Not signed in: run `grok` once", notSignedIn: true) }
        if (c.expiresAt ?? .distantFuture) < Date().addingTimeInterval(60), await renewViaCLI(), let fresh = readCreds() { c = fresh }
        var (status, data) = try await Http.get(url, ["Authorization": "Bearer \(c.token)"])
        if status == 401, await renewViaCLI(), let fresh = readCreds() {
            (status, data) = try await Http.get(url, ["Authorization": "Bearer \(fresh.token)"])
        }
        switch status {
        case 200..<300: return try parse(data)
        case 401, 403: throw Failure("Grok login is stale: run `grok` once")
        case 429: throw Failure("Rate limited: will retry")
        default: throw Failure("Grok billing returned HTTP \(status)")
        }
    }

    /// Lets the official CLI renew its own login: `grok models` is a harmless call that does it.
    static func renewViaCLI() async -> Bool {
        guard let exe = Shell.findCLI("grok"), await throttle.allow(every: 20 * 60) else { return false }
        return await Shell.run(exe, ["models"], timeout: 45) != nil
    }

    static func parse(_ data: Data) throws -> Snapshot {
        guard let config = jsonObject(data)?["config"] as? [String: Any] else { throw Failure("Unexpected Grok response") }
        let period = config["currentPeriod"] as? [String: Any]
        let end = parseDate(period?["end"] as? String) ?? parseDate(config["billingPeriodEnd"] as? String)
        guard period != nil || end != nil else { throw Failure("This plan has no usage limits") }
        // The API omits zero-valued fields, so a missing percentage means 0% used.
        let used = num(config["creditUsagePercent"]) ?? 0
        let type = (period?["type"] as? String) ?? ""
        let label = type.contains("WEEKLY") ? "Weekly" : type.contains("MONTHLY") ? "Monthly" : type.contains("DAILY") ? "Daily" : "Credits"
        return Snapshot(plan: nil, windows: [UsageWindow(label: label, usedPercent: used, resetsAt: end)])
    }
}

// MARK: - OpenCode Go

enum OpenCodeGo {
    static let url = "https://opencode.ai/zen/go/v1/usage"

    /// `opencode auth login` stores the key under the "opencode" provider (a Go service-account key works too).
    static func readKey() -> String? {
        guard let d = FileManager.default.contents(atPath: NSHomeDirectory() + "/.local/share/opencode/auth.json"),
              let entry = jsonObject(d)?["opencode"] as? [String: Any],
              let key = entry["key"] as? String, !key.isEmpty else { return nil }
        return key
    }

    static func fetch() async throws -> Snapshot {
        guard let key = readKey() else { throw Failure("Not signed in: run `opencode auth login`", notSignedIn: true) }
        let (status, data) = try await Http.get(url, ["Authorization": "Bearer \(key)"])
        switch status {
        case 200..<300: return try parse(data)
        case 401: throw Failure("OpenCode key is invalid: run `opencode auth login`")
        case 403: throw Failure("No OpenCode Go subscription on this key")
        case 429: throw Failure("Rate limited: will retry")
        default: throw Failure("OpenCode Go usage returned HTTP \(status)")
        }
    }

    static func parse(_ data: Data) throws -> Snapshot {
        guard let usage = jsonObject(data)?["usage"] as? [String: Any] else { throw Failure("Unexpected OpenCode Go response") }
        var windows: [UsageWindow] = []
        for (key, label) in [("rolling", "5-hour session"), ("weekly", "Weekly"), ("monthly", "Monthly")] {
            guard let w = usage[key] as? [String: Any], let pct = num(w["percent"]) else { continue }
            windows.append(UsageWindow(label: label, usedPercent: pct, resetsAt: parseDate(w["resetsAt"] as? String)))
        }
        guard !windows.isEmpty else { throw Failure("This key has no Go usage limits") }
        return Snapshot(plan: nil, windows: windows)
    }
}

// MARK: - GitHub Copilot

enum Copilot {
    static let url = "https://api.github.com/copilot_internal/user"

    /// The GitHub CLI's own login (`gh auth login`); `gh auth token` only prints it.
    static func readToken() async -> String? {
        guard let gh = Shell.findCLI("gh"), let out = await Shell.run(gh, ["auth", "token"], timeout: 10) else { return nil }
        let token = out.trimmingCharacters(in: .whitespacesAndNewlines)
        return token.isEmpty ? nil : token
    }

    static func fetch() async throws -> Snapshot {
        guard let token = await readToken() else { throw Failure("Not signed in: run `gh auth login`", notSignedIn: true) }
        let (status, data) = try await Http.get(url, ["Authorization": "token \(token)"])
        switch status {
        case 200..<300: return try parse(data)
        case 401: throw Failure("GitHub login is invalid: run `gh auth login`")
        case 404: throw Failure("No Copilot on this GitHub account", notSignedIn: true)   // gh without Copilot: nothing to show
        case 429: throw Failure("Rate limited: will retry")
        default: throw Failure("Copilot usage returned HTTP \(status)")
        }
    }

    static func parse(_ data: Data) throws -> Snapshot {
        guard let root = jsonObject(data), let snaps = root["quota_snapshots"] as? [String: Any] else { throw Failure("Unexpected Copilot response") }
        let reset = parseDate(root["quota_reset_date_utc"] as? String)
        var windows: [UsageWindow] = []
        // Unlimited and zero-entitlement quotas (premium requests on Free) are not limits worth showing.
        for (key, label) in [("premium_interactions", "Premium requests"), ("chat", "Chat"), ("completions", "Completions")] {
            guard let q = snaps[key] as? [String: Any], (q["unlimited"] as? Bool) != true,
                  (num(q["entitlement"]) ?? 0) > 0, let left = num(q["percent_remaining"]) else { continue }
            windows.append(UsageWindow(label: label, usedPercent: 100 - left, resetsAt: reset))
        }
        guard !windows.isEmpty else { throw Failure("This Copilot plan has no usage limits") }
        let sku = root["access_type_sku"] as? String ?? ""
        let plan = sku.contains("free") ? "Free" : (root["copilot_plan"] as? String).map(prettyPlan)
        return Snapshot(plan: plan, windows: windows)
    }
}

// MARK: - UsageBar's own Keychain item

/// A generic-password item owned by UsageBar, for a key the user pasted in Settings. Never shared with a CLI.
struct OwnKeychain: Sendable {
    let account: String
    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "UsageBar", kSecAttrAccount as String: account]
    }

    func read() -> String? {
        var q = query
        q[kSecReturnData as String] = true
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        let v = String(decoding: d, as: UTF8.self)
        return v.isEmpty ? nil : v
    }

    /// An empty value removes the item.
    @discardableResult
    func save(_ value: String) -> Bool {
        SecItemDelete(query as CFDictionary)
        let v = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if v.isEmpty { return true }
        var q = query
        q[kSecValueData as String] = Data(v.utf8)
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }
}

// MARK: - GonkaRouter

enum GonkaRouter {
    /// Undocumented (the dashboard's own call), but it accepts the `sk-` API key.
    static let url = "https://api.gonkarouter.io/api/me"

    static let keychain = OwnKeychain(account: "gonkarouter-api-key")
    static func readKey() -> String? { keychain.read() }

    static func fetch() async throws -> Snapshot {
        guard let key = readKey() else { throw Failure("No API key: paste one in Settings", notSignedIn: true) }
        let (status, data) = try await Http.get(url, ["Authorization": "Bearer \(key)"])
        switch status {
        case 200..<300: return try parse(data)
        case 401, 403: throw Failure("GonkaRouter key is invalid")
        case 429: throw Failure("Rate limited: will retry")
        default: throw Failure("GonkaRouter returned HTTP \(status)")
        }
    }

    /// A prepaid USDT balance; a daily token limit (0 = none) becomes a window when set.
    static func parse(_ data: Data) throws -> Snapshot {
        guard let root = jsonObject(data), let usdt = (root["balance"] as? [String: Any])?["USDT"],
              let balance = Double("\(usdt)") else { throw Failure("Unexpected GonkaRouter response") }
        var windows: [UsageWindow] = []
        let chat = (root["usage"] as? [String: Any])?["chat"] as? [String: Any]
        if let limit = num(chat?["daily_token_limit"]), limit > 0 {
            let used = num(chat?["daily_token_used"]) ?? 0
            windows.append(UsageWindow(label: "Daily tokens", usedPercent: used / limit * 100, resetsAt: nil))
        }
        return Snapshot(plan: nil, windows: windows, balance: balance)
    }
}

func sha256Hex(_ s: String) -> String { SHA256.hash(data: Data(s.utf8)).map { String(format: "%02x", $0) }.joined() }

/// "max_5x" -> "Max 5x" (only the first letter of each word, so "5x" is not turned into "5X").
func prettyPlan(_ raw: String) -> String {
    raw.split(whereSeparator: { $0 == "_" || $0 == " " })
        .map { $0.prefix(1).uppercased() + $0.dropFirst() }
        .joined(separator: " ")
}

func fetch(_ p: Provider) async throws -> Snapshot {
    switch p {
    case .claude: try await Claude.fetch(Claude.main)
    case .claudePro: try await Claude.fetch(Claude.pro)
    case .codex: try await Codex.fetch()
    case .grok: try await Grok.fetch()
    case .opencodeGo: try await OpenCodeGo.fetch()
    case .copilot: try await Copilot.fetch()
    case .gonkaRouter: try await GonkaRouter.fetch()
    }
}
