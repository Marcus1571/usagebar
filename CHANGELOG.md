# Changelog

## 0.14.0 - 2026-12-07

- New: **Claude Pro**, a second Claude account next to the default one. The default Claude Code login is now the Hedgebase Team seat (shown as "Claude (Team)"); the personal Pro plan can be kept signed in as a second login made with `CLAUDE_CONFIG_DIR="$HOME/.claude-pro" claude`, and UsageBar shows its quota as its own provider (symbol `asterisk.circle`). Read-only like the first: Claude Code keeps that login in Keychain service `Claude Code-credentials-<first 8 hex of sha256(config dir)>` (verified in Claude Code 2.1.332's source; fallback file `~/.claude-pro/.credentials.json`). With no such login it stays hidden, as any signed-out provider. Code: `Fetch.swift` turns `Claude` into a per-account fetch (`Claude.Account`: Keychain service, fallback file, sign-in hint, own credential cache; `Claude.main` unchanged, `Claude.pro` new) and adds `sha256Hex` (CryptoKit, a system framework); `Model.swift` adds the `.claudePro` case.
- SelfTest: the second login's Keychain service suffix, a SHA-256 known vector, the default login's service and file unchanged; label-membership checks include the new provider.

## 0.13.1 - 2026-12-06

- Fix: the GonkaRouter glyph is now an eye (`eye` SF Symbol, after GonkaRouter's own eye branding) instead of `dollarsign.circle`: a dollar glyph right before a "$19.99" amount said the same thing twice. Code: `Model.swift` `Provider.symbol`. No behavior change.

## 0.13.0 - 2026-12-06

- New: **GonkaRouter** provider: shows the prepaid credit (`$19.99`) in the menu bar and a "Credit … left" row in the popover; a daily token limit, if the account has one, becomes a normal percent window. Endpoint `api.gonkarouter.io/api/me` (undocumented; verified with an `sk-` key). Code: `Fetch.swift` adds `enum GonkaRouter` (fetch + parse; `balance.USDT` is a string) and `OwnKeychain`; `Model.swift` adds the `.gonkaRouter` case (symbol `dollarsign.circle`), `Snapshot.balance` and `moneyText`; `Views.swift` draws the balance in the label (only when a provider has no windows) and the card, and includes it in the label key; `main.swift --dump` prints it.
- New: **Settings → GonkaRouter** key field (SecureField, Save / Remove). The key is stored in UsageBar's own Keychain item (service `UsageBar`, account `gonkarouter-api-key`) and sent only to `api.gonkarouter.io`; saving triggers a refresh. Code: `Settings.swift`.
- Rule change: the read-only rule now reads "never write a **provider's** token, Keychain item or config"; UsageBar may keep its own Keychain item for providers with no CLI login (`AGENTS.md`, README).
- SelfTest: GonkaRouter parse from the real 2026-12-06 shape (identity removed): string balance, daily limit 0 = no window, a set limit → 25 % window, empty response is an error; label-membership checks updated for six providers.
- About tagline mentions GonkaRouter credit.

## 0.12.0 - 2026-11-17

- New: **About page redesigned to the card style** (the heat-warning panel design language, NeverSleep 0.15.0 pattern): icon header (icon 52 pt + name + version, leading-aligned), ♥ **Support UsageBar** card (QR + tier buttons + link + caption), 🐞 **Report a Bug** card, 📄 **License & code** card; tagline as the footer. Code: `Settings.swift` AboutView rewritten with the shared `card()` builder; the old flat `supportSection`/`bugSection` blocks are gone. Content unchanged.

## 0.11.0 - 2026-11-17
- New: **About page redesigned to the card style** (the heat-warning panel design language: icon header + soft-background cards with badge + bold title, NeverSleep 0.15.0 pattern): ♥ **Support UsageBar** card (QR + tier buttons + link + caption), 🐞 **Report a Bug** card, 📄 **License & code** card; tagline as the footer. Code: `Settings.swift` AboutView rewritten with the shared `card()` builder; the old flat `supportSection`/`bugSection` blocks are gone. Content unchanged.

## 0.10.0 - 2026-11-16

- New: **tiered donation buttons on the About page** — ☕ €1 (coffee) · 🍔 €5 (burger) · 🍣 €10 (sushi night), each opening PayPal.me **with the amount prefilled**: `https://paypal.me/marcodalmoro/1eur`, `/5eur`, `/10eur` (documented PayPal.Me format `paypal.me/<user>/<amount><currency>`; verified against PayPal's FAQ). QR and the generic link stay. Code: `Settings.swift` gains `tierButtons` + `tierLink` (blue pill `Link`s with emoji + amount — same design as NeverSleep 0.11.0, where the feature was approved via light/dark mockup); caption reworded.

## 0.9.0 - 2026-11-14

- New: **Report a Bug** — a ladybug button in the popover's footer (between the ⓘ button and Quit) and a matching "Report a Bug" section on the About page (under the repo link). Both open `https://github.com/Marcus1571/usagebar/issues` in the default browser. Code: `Views.swift` gains the `onBugReport` closure + footer button (ladybug SF Symbol, `.help("Report a Bug")`); `main.swift` wires the closure; `Settings.swift` adds the `bugSection` to `AboutView`.
- New: **PayPal donation on the About page** — the same support block as NeverSleep's 0.7.0: QR (88 pt, bundled `Resources/paypal-qr.png`), "Support UsageBar", tappable `paypal.me/marcodalmoro` link, camera hint; degrades to text without the bundled asset. Code: `Settings.swift`; asset generated by the self-verifying `scripts/make-qr.swift` (new, payload round-trip verified); `scripts/build-app.sh` copies the asset into Resources.
- Verified live: popover footer shows the ladybug button and it opens Chrome; About window captured with both new blocks (`screenshots/about-0.9.0-verify.png`).

## 0.8.2 - 2026-11-12

- New: right-clicking the menu bar icon now opens the popover, same as left-click — one unified mouse behavior for the status item. Code: `main.swift` sets the status item button's action to fire on both `.leftMouseUp` and `.rightMouseUp` (`sendAction(on:)`); `toggle()` is unchanged and no event type is differentiated. No new observers or timers (energy rule intact).

## 0.8.1 - 2026-11-11

- About window restyled to match NeverSleep's (same layout, same conventions): 96 pt app icon, "Version x (build y)" from the bundle's two version keys, divider, **© 2026 Marcus1571** (public GitHub identity instead of the real name), the license line (UsageBar is MIT-only, so a single "MIT"), one link `github.com/Marcus1571/usagebar`, and a one-line tagline at the bottom. No behavior change.

## 0.8.0 - 2026-11-11

- New: an **About** line in the popover's footer (an ⓘ button between Refresh and Quit) opens a small About window in the standard macOS mini-page style: the app logo, name and version, a one-line description, the author (Marco Dal Moro), the MIT license note, and links to the GitHub repository and the LICENSE file.
- Code: new `AboutView` in `Settings.swift`; `main.swift` owns the `aboutWindow` (created on first open and kept for reuse, fixed size — same pattern as the Settings window); `PopoverView` gained an `onAbout` callback. `--render` now also writes the About window's PNGs (`about-light/dark.png`) for the docs set. The version line reads `CFBundleShortVersionString` from the bundle; a bare dev run shows "Development build" and an SF-symbol stand-in for the icon.

## 0.7.0 - 2026-11-11

- **Fix: settings survive bundle-id changes and app moves.** The four settings (Left/Used, hidden providers, label style, refresh interval) now live in `~/Library/Application Support/UsageBar/settings.json` instead of UserDefaults, which is keyed to the bundle identifier: 0.6.0's id change (`local.usagebar` → `com.usagebar.app`) made the app read a fresh domain on first launch and silently reset every setting to defaults (observed 2026-11-11 as Left/Used reverting to Left after a reboot). A file in a fixed folder cannot have that happen again.
- New `AppSettings.swift`: a small JSON-file settings store. On a first launch with no settings file it imports once from the old store — the standard UserDefaults domain (whatever the current bundle id is), with any key it lacks filled from the pre-0.6.0 `local.usagebar` domain — and the written file is the done-flag: the legacy plists are left untouched and never read again. An existing but unreadable file imports nothing, so stale legacy values can never overwrite newer choices.
- Code: `Store.swift`'s four settings read and write `AppSettings` instead of `UserDefaults.standard`; defaults and behavior unchanged. Sparkle's own keys (update checks) stay in UserDefaults.
- SelfTest: settings round-trip, one-time import (current domain wins, legacy fills gaps), no-re-import-after-the-file-exists checks against throwaway suites and a temp file.

## 0.6.0 - 2026-11-10

- Public-app distribution, same stack as diskled-plus and NeverSleep: Developer ID–signed app (hardened runtime, timestamped), notarized + stapled DMG, and Sparkle 2.10.1 self-updating (startup + weekly checks, automatic installs, "Check for Updates…" in Settings). The EdDSA appcast (`appcast.xml` on repo `main`) uses the operator's key pair shared with the sibling projects.
- New `Updater.swift`: Sparkle wrapper compiled only when the framework is present (`#if canImport(Sparkle)`), so the dev build stays dependency-free; it also refuses to start on a bare (non-bundle) run. Settings gained an Updates section with the manual check button.
- New scripts: `fetch-sparkle.sh` (pinned 2.10.1, SHA-256-verified, into gitignored `.build/sparkle`), `make-dmg.sh` (Developer ID + notarize + staple via the shared `diskledplus-notary` keychain profile), `make-appcast.sh` (signs the DMG with `sign_update`, writes `appcast.xml`). `build-app.sh` reworked: the version now follows the latest CHANGELOG heading (no more hand-bumped plist), `CFBundleVersion` is the numeric Sparkle stamp (0.6.0 → 600), `SPARKLE=1` builds to `build/UsageBar-dist` + bundle so the dev `build/UsageBar --selftest` binary is never clobbered, Developer ID signing uses hardened runtime + timestamp and signs the framework deepest-first, `NSHighResolutionCapable` added.
- **Bundle identifier changed** from `local.usagebar` to `com.usagebar.app` for the public release; existing local settings (hidden providers, label style, refresh interval) reset once on first launch of the new identifier.

## 0.5.0 - 2026-11-10

- New: a proper Settings window, opened from the popover's gear button (the 0.4.0 dropdown menu is gone; the gear opens Settings instead).
  - **Providers:** a toggle per provider to show/hide it (same never-blank-the-menu-bar guard; signed-out providers say so).
  - **Menu bar:** Left/Used, and the label style — Plain, Outline, Outline with dividers, Pill, Pill with outline — with a live preview drawn by the real label component using current data.
  - **Refresh:** fetch interval, 1/2/5/10/15 minutes (default 5). The repeating timer is rescheduled on change; tolerance scales down with short intervals.
- Code: new `Settings.swift` (`SettingsView`); `Store.swift` gained persisted `labelStyle` (default 4) and `refreshInterval` (default 300 s); `labelStyle` is threaded through `LabelView`, `labelKey()`, `renderLabel()`/`adaptiveLabel()` and included in the label key, so the image re-renders when the style changes. `main.swift` owns the settings `NSWindow` (created on first open, kept for reuse, fixed size) and reschedules the timer on `store.$refreshInterval`. `--render` also writes settings-window PNGs (the snapshot helper was generalised to `snapshotWindow`).
- `toggleHidden()` removed from `Store` — the Settings toggle binds directly to the hidden set.

## 0.4.0 - 2026-11-10

- New: a gear menu in the popover header shows or hides any provider — click it, then click a provider to toggle it; a checkmark means shown. Hidden providers are left out of the menu bar and the popover, and the choice persists across launches (UserDefaults `hiddenProviders`).
- Providers signed out are marked "Not signed in" inside the menu; hiding the last visible provider is disabled so the menu bar never goes blank.
- Code: `Model.swift` `shownProviders()` gained a `hidden` set parameter threaded through `LabelView`, `labelKey()` and the label renderers (`Views.swift`), so the label re-renders when only membership changes (key includes the filter; no new observers or timers). `Store.swift` holds the persisted `hiddenProviders` set with a `toggleHidden()` action. Docs screenshots' gear icon is a static look-alike, as with the other native controls.
## 0.3.0 - 2026-11-09

- New provider: GitHub Copilot (Premium requests, Chat and Completions for the month, from `api.github.com/copilot_internal/user`, using the GitHub CLI login via `gh auth token`, read-only). A GitHub account without Copilot is treated as not signed in.
- Providers without a login are now hidden in the popover as well as the menu bar, so unused providers never show up.
- The popover scrolls when its cards are taller than the screen.

## 0.2.1 - 2026-11-09

- A provider with no credentials on this Mac (for example OpenCode not logged in) is now left out of the menu bar instead of showing an orange "!". Its popover card shows a grey "Not signed in: run …" hint and does not turn the footer dot orange. Broken or expired logins and HTTP errors still show "!".

## 0.2.0 - 2026-11-07

- New provider: OpenCode Go (5-hour, weekly and monthly usage from the official `/zen/go/v1/usage` endpoint, key read from the OpenCode CLI's `auth.json`, read-only).

## 0.1.1 (released as part of 0.2.0)

- Fixed a CPU/energy bug: the menu-bar label was observing the status button's `effectiveAppearance` and re-setting its image, which macOS answers by changing the appearance again, so the app redrew in an endless loop (about 90% of a core). The label is now one image that draws itself in the menu bar's own appearance, with no observer, and is only re-rendered when a displayed number or colour changes.
- The popover's SwiftUI content is created when it opens and released when it closes, so nothing ticks while it is hidden.
- The 5-minute refresh timer has a 60 s tolerance so macOS can batch wake-ups.
- The Claude login is cached in memory until it expires, so the `security` process is no longer spawned on every refresh.

## 0.1.0

- First release: Claude, Codex and Grok limits in the menu bar and a popover.
- Left / Used toggle, colour by what is left, stale-data dimming.
- Menu-bar label follows the menu bar's own appearance, with a thin framed pill.
- Read-only credential handling, self-tests, ad-hoc signed `.app` build with icon.
