import Foundation

enum Provider: String, CaseIterable, Sendable {
    case claude, claudePro, codex, grok, opencodeGo, copilot, gonkaRouter

    var title: String {
        switch self {
        case .claude: "Claude"
        case .claudePro: "Claude Pro"
        case .codex: "Codex"
        case .grok: "Grok"
        case .opencodeGo: "OpenCode Go"
        case .copilot: "Copilot"
        case .gonkaRouter: "GonkaRouter"
        }
    }

    // SF Symbols stand in for brand logos (no trademarked artwork in the repo).
    var symbol: String {
        switch self {
        case .claude: "asterisk"
        case .claudePro: "asterisk.circle"
        case .codex: "terminal"
        case .grok: "slash.circle"
        case .opencodeGo: "chevron.left.forwardslash.chevron.right"
        case .copilot: "airplane"
        case .gonkaRouter: "eye"
        }
    }
}

struct UsageWindow: Identifiable, Equatable, Sendable {
    let label: String
    let usedPercent: Double
    let resetsAt: Date?
    var id: String { label }
    var leftPercent: Double { max(0, min(100, 100 - usedPercent)) }
}

struct Snapshot: Equatable, Sendable {
    var plan: String?
    var windows: [UsageWindow]
    /// Prepaid credit left, in US dollars (pay-as-you-go providers with no quota windows).
    var balance: Double? = nil
}

/// "$19.99" (cents only under $100, where they still matter).
func moneyText(_ v: Double) -> String { String(format: v < 100 ? "$%.2f" : "$%.0f", v) }

struct Failure: Error, Sendable {
    let message: String
    /// No credentials on this Mac at all (as opposed to a broken or expired login).
    let notSignedIn: Bool
    init(_ message: String, notSignedIn: Bool = false) { self.message = message; self.notSignedIn = notSignedIn }
}

/// What the UI shows for one provider. A failure keeps the last good snapshot ("stale").
struct ProviderState: Sendable {
    var snapshot: Snapshot?
    var error: String?
    var updatedAt: Date?
    var notSignedIn = false
}

/// Providers the menu bar shows: one with no credentials on this Mac is left out instead of showing "!",
/// and any the user hid in the popover's provider menu.
func shownProviders(_ states: [Provider: ProviderState], hidden: Set<Provider> = []) -> [Provider] {
    Provider.allCases.filter { states[$0]?.notSignedIn != true && !hidden.contains($0) }
}
