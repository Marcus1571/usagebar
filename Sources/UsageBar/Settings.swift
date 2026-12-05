import SwiftUI

/// The Settings window, opened from the popover's gear button. Everything here is live: the
/// preview is the real label component drawn with the current data, so style choices are honest.
struct SettingsView: View {
    @ObservedObject var store: Store
    @State private var gonkaKey = ""
    @State private var gonkaSaved = GonkaRouter.readKey() != nil
    var onCheckForUpdates: (() -> Void)? = nil   // present only in packaged builds (Sparkle)

    private var visibleCount: Int {
        shownProviders(store.states, hidden: store.hiddenProviders).count
    }

    var body: some View {
        Form {
            Section("Menu bar") {
                Picker("Numbers", selection: $store.showLeft) {
                    Text("Left").tag(true)
                    Text("Used").tag(false)
                }
                .pickerStyle(.segmented).labelsHidden()

                Picker("Style", selection: $store.labelStyle) {
                    Text("Plain").tag(0)
                    Text("Outline").tag(1)
                    Text("Outline with dividers").tag(2)
                    Text("Pill").tag(3)
                    Text("Pill with outline").tag(4)
                }
                LabelView(states: store.states, showLeft: store.showLeft, hidden: store.hiddenProviders, dark: false, style: store.labelStyle)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color(nsColor: .windowBackgroundColor)))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.primary.opacity(0.15)))
            }
            Section("Providers") {
                ForEach(Provider.allCases, id: \.self) { p in
                    Toggle(isOn: providerBinding(p)) {
                        HStack(spacing: 6) {
                            Image(systemName: p.symbol).font(.system(size: 12))
                            Text(p.title)
                            if store.states[p]?.notSignedIn == true {
                                Text("Not signed in").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .disabled(store.hiddenProviders.contains(p) == false && visibleCount == 1)   // never blank the menu bar
                }
            }
            Section("GonkaRouter") {
                HStack {
                    SecureField("API key", text: $gonkaKey,
                                prompt: Text(gonkaSaved ? "Key saved: paste a new one to replace it" : "API key (sk-…)"))
                        .labelsHidden().textFieldStyle(.roundedBorder)
                    Button("Save") { saveGonkaKey(gonkaKey) }.disabled(gonkaKey.isEmpty)
                    if gonkaSaved { Button("Remove") { saveGonkaKey("") } }
                }
                Text("Stored only in this Mac's Keychain and sent only to api.gonkarouter.io.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Refresh") {
                Picker("Fetch new data every", selection: minutes) {
                    Text("1 minute").tag(1)
                    Text("2 minutes").tag(2)
                    Text("5 minutes").tag(5)
                    Text("10 minutes").tag(10)
                    Text("15 minutes").tag(15)
                }
            }
            if let onCheckForUpdates {
                Section("Updates") {
                    Button("Check for Updates…") { onCheckForUpdates() }
                    Text("New versions are also checked automatically at startup and once a week, and install without asking.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 360)
    }

    private func saveGonkaKey(_ key: String) {
        GonkaRouter.keychain.save(key)
        gonkaKey = ""
        gonkaSaved = GonkaRouter.readKey() != nil
        Task { await store.refresh(force: true) }
    }

    /// `true` = the provider is shown; turning it off inserts it into the hidden set.
    private func providerBinding(_ p: Provider) -> Binding<Bool> {
        Binding(
            get: { !store.hiddenProviders.contains(p) },
            set: { shown in
                if shown {
                    store.hiddenProviders.remove(p)
                } else {
                    guard visibleCount > 1 else { return }
                    store.hiddenProviders.insert(p)
                }
            }
        )
    }

    private var minutes: Binding<Int> {
        Binding(
            get: { Int(store.refreshInterval / 60) },
            set: { store.refreshInterval = TimeInterval($0 * 60) }
        )
    }
}

/// The About window, opened from the popover's ⓘ button — the same mini page as
/// NeverSleep's (post-0.7.x standard, as also shipped in diskled-plus 0.9+): the
/// app icon at 96 pt, name, "Version x (build y)", the PayPal donation QR
/// (paypal-qr.png in Resources, generated by scripts/make-qr.swift; bundle copy
/// done in build-app.sh), © line with the operator's public identity (Marcus1571,
/// not the real name), the license, the GitHub repo, the bug-report card and a
/// one-line tagline. Redesigned in 0.11.0 to the heat-warning card style
/// (NeverSleep 0.15.0's design language): icon header + Support/Bug/License cards.
struct AboutView: View {
    private var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
    }
    private var build: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
    }

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 52, height: 52)
                    .accessibilityLabel("UsageBar app icon")
                VStack(alignment: .leading, spacing: 3) {
                    Text("UsageBar").font(.title2).fontWeight(.bold)
                    Text("Version \(version) (build \(build))")
                        .font(.subheadline).foregroundColor(.secondary)
                }
            }
            supportCard
            bugCard
            licenseCard
            Divider()
            Text("The remaining quota of your AI coding subscriptions — Claude, ChatGPT (Codex), Grok, OpenCode Go, GitHub Copilot and GonkaRouter credit — right in the menu bar. Read-only.")
                .font(.footnote).foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(20)
        .frame(width: 300)
    }

    /// Card builder — the heat-warning panel's card pattern (NeverSleep
    /// 0.14.0/0.15.0): badge + bold title on top, content below, soft rounded
    /// background.
    private func card(badge: String, tint: Color, title: String,
                      @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: badge).foregroundColor(tint)
                Text(title).font(.headline)
            }
            content()
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 10))
    }

    /// Donation card (0.11.0): PayPal.me QR + tier buttons + tappable link
    /// (phones can't scan their own screen, so the link matters). QR is
    /// bundled as paypal-qr.png; when absent (bare `swift run`, no bundle)
    /// the block degrades to text.
    private var supportCard: some View {
        card(badge: "heart.fill", tint: .blue, title: "Support UsageBar") {
            VStack(spacing: 10) {
                if let url = Bundle.main.url(forResource: "paypal-qr", withExtension: "png"),
                   let qr = NSImage(contentsOf: url) {
                    Image(nsImage: qr)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: 88, height: 88)
                        .accessibilityLabel("PayPal donation QR code")
                }
                tierButtons
                Link("paypal.me/marcodalmoro",
                     destination: URL(string: "https://paypal.me/marcodalmoro")!)
                    .font(.caption)
                Text("Scan the code, tap the link, or pick a coffee — a coffee (€1), a burger (€5), a sushi night (€10). Thank you!")
                    .font(.caption2).foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)   // must wrap, not truncate
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
        }
    }

    private var bugCard: some View {
        card(badge: "ladybug.fill", tint: .orange, title: "Report a Bug") {
            Link("github.com/Marcus1571/usagebar/issues",
                 destination: URL(string: "https://github.com/Marcus1571/usagebar/issues")!)
                .font(.caption)
        }
    }

    private var licenseCard: some View {
        card(badge: "doc.text", tint: .gray, title: "License & code") {
            VStack(alignment: .leading, spacing: 5) {
                Text("© 2026 Marcus1571").font(.caption)
                Text("MIT").font(.caption2).foregroundColor(.secondary)
                Link("github.com/Marcus1571/usagebar",
                     destination: URL(string: "https://github.com/Marcus1571/usagebar")!)
                    .font(.caption)
            }
        }
    }

    /// The three donation tiers: coffee (€1), burger (€5), sushi night (€10).
    /// Each opens PayPal.me with the amount prefilled in the default browser.
    private var tierButtons: some View {
        HStack(spacing: 8) {
            tierLink("☕️", "€1", "1eur")
            tierLink("🍔", "€5", "5eur")
            tierLink("🍣", "€10", "10eur")
        }
    }

    private func tierLink(_ emoji: String, _ amount: String, _ path: String) -> some View {
        Link(destination: URL(string: "https://paypal.me/marcodalmoro/\(path)")!) {
            VStack(spacing: 2) {
                Text(emoji).font(.system(size: 17))
                Text(amount).font(.caption).fontWeight(.semibold)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .background(Color(red: 0.0, green: 0.41, blue: 0.77),
                        in: RoundedRectangle(cornerRadius: 9))
            .foregroundColor(.white)
        }
        .accessibilityLabel("Donate \(amount) via PayPal")
    }
}
