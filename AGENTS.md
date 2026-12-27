# AGENTS.md

This file provides guidance to Codex (Codex.ai/code) when working with code in this repository.

## What this is

Natify is a macOS menu bar app (no dock icon, `LSUIElement=true`) that rewrites selected text in any application to read more naturally. When triggered via a global hotkey, it reads the selected text from the frontmost app using the Accessibility API, sends it (with the chosen rewrite style) to the **Natify backend proxy**, and replaces the selection in-place with the rewrite the backend returns. The backend (a Go service, see `../natify-backend`) owns the system prompts, the LLM provider key, and the refusal-retry logic — none of which live in the app anymore.

## Build commands

```bash
# Debug build
swift build

# Release build
swift build -c release

# One-time: create the stable code-signing certificate (see below)
./create-signing-cert.sh

# Create .app bundle (release by default; signs with "Natify Self-Signed")
./build.sh

# Create debug .app bundle
./build.sh debug

# Create a universal binary (arm64 + x86_64) that also runs on Intel Macs
UNIVERSAL=1 ./build.sh

# Create a single-arch build (smaller, but you match it to the CPU yourself)
ARCH=x86_64 ./build.sh   # Intel only
ARCH=arm64 ./build.sh    # Apple Silicon only

# Create the distributable, auto-updatable build for other Macs: stable
# self-signed (no hardened runtime), Sparkle embedded, packaged as a
# .build/dist/Natify-<version>.zip (the Sparkle appcast asset) AND a
# drag-to-Applications .build/dist/Natify.dmg (first-time install). DIST implies
# UNIVERSAL. Requires create-dmg (brew install create-dmg). ADHOC=1 is a
# backward-compatible alias for DIST=1.
DIST=1 ./build.sh

# Cut + publish a release (build, sign the appcast, push a GitHub Release)
./release.sh           # release the version in ./VERSION
./release.sh 1.1       # bump ./VERSION to 1.1, then release

# Run the app bundle
open .build/Natify.app

# Run the test suite
./run-tests.sh
```

`./build.sh` runs the test suite before bundling and aborts if it fails; set
`SKIP_TESTS=1` to bypass.

`./build.sh` signs the bundle with the **`Natify Self-Signed`** code-signing
identity created by `./create-signing-cert.sh` (run once). A stable signature
gives the binary a constant identity, so the macOS Accessibility (TCC) grant
persists across rebuilds. If the identity is missing, `build.sh` warns and falls
back to an ad-hoc signature — which changes every build and makes macOS
re-prompt for Accessibility access after each rebuild. When a grant does go
stale, the app detects it at the next launch and resets it automatically (see
Startup flow); Settings also has a **Reset Permission** button (runs `tccutil
reset` and re-requests) as the manual escape hatch.

`DIST=1 ./build.sh` produces the bundle for *other* Macs. It signs with the
stable **`Natify Self-Signed`** identity but **without** the hardened runtime
(`--options runtime`). The hardened runtime was the old reason the self-signed
identity couldn't run elsewhere — macOS rejected the launch with
`RBSRequestErrorDomain Code=5 "Launch failed"` (POSIX 111 / "Launchd job spawn
failed") — so the previous distribution path fell back to an *ad-hoc* signature.
Ad-hoc changes every build, which is fatal for auto-update: the Accessibility
(TCC) grant is keyed to the code-signing identity, so each update would break it
and force a re-grant. Dropping just the hardened runtime keeps the launch working
on other Macs (an untrusted self-signed signature is still a *valid* signature
once quarantine is cleared) **and** gives every release the same stable identity,
so the grant survives Sparkle updates.

The dist build emits two artifacts under `.build/dist/`: a
`Natify-<version>.zip` (the archive the Sparkle appcast points at; `ditto`
preserves symlinks + the executable bit and enables binary deltas) and a
drag-to-Applications `Natify.dmg` for the first manual install (a DMG is HFS+, so
it can't strip the executable bit). First-time recipients still clear the
**quarantine** attribute with `xattr -cr /Applications/Natify.app` (the app is
self-signed, not notarized) and grant Accessibility manually — but **every update
after that is clean**: Sparkle strips quarantine from updates it installs, and
the stable identity means no re-grant. (Warning-free *first* install would still
require a Developer ID cert + notarization, which this repo does not set up.) The
DMG window layout is drawn by `Resources/dmg-background.png`, regenerated with
`swift make-dmg-background.swift` if the `create-dmg` icon coordinates in
`build.sh` change. See `INSTALL.md` for the recipient-facing steps and the
**Auto-update (Sparkle)** section below for the release flow.

## Tests

Tests use **Swift Testing** (`import Testing`) and live in
`Tests/NatifyCoreTests/`, covering the pure logic extracted into `NatifyCore`
(`TextSplice`, `TextPreview`, `AXErrorName`) and `APIService` (request/response
via a `MockURLProtocol`-backed `URLSession` injected through `APIService(session:)`).

Always run them with **`./run-tests.sh`**, not bare `swift test`: this machine
has only the Command Line Tools (no full Xcode), and `swift test` can't locate
the bundled Swift Testing framework / its `lib_TestingInterop.dylib` on its own.
The wrapper derives those dirs from `xcode-select -p` and adds the needed `-F` /
`-rpath` flags (a no-op where `swift test` already works).

## Auto-update (Sparkle)

The app updates itself in place via **Sparkle** (added through SPM, pinned in
`Package.swift`; the framework is fetched as a prebuilt universal XCFramework).
Sparkle is a dependency of the **`Natify` executable target only**, never
`NatifyCore` — that keeps it out of `NatifyCoreTests`, so `./run-tests.sh` /
`swift test` don't have to locate the framework.

**Wiring.** `UpdaterController` (`Sources/Natify/Updater.swift`) owns an
`SPUStandardUpdaterController` (created with `startingUpdater: true`, so
background checks run on the `SUScheduledCheckInterval`). `AppDelegate` retains
it for the process lifetime and calls `MenuBarController.attachUpdater(_:action:)`
to point the menu bar's **"Check for Updates…"** item at the controller's
`checkForUpdates:` action. The item is created with no target/action (so menu
autoenable disables it) until that call wires it up; targeting the controller
directly lets Sparkle enable/disable it via `validateMenuItem` while a check is
in flight. `MenuBarController` lives in `NatifyCore` and can't see Sparkle, hence
the `attachUpdater` seam. Because Natify is `LSUIElement` (no Dock, usually
inactive), `UpdaterController` is the `SPUStandardUserDriverDelegate` and calls
`NSApp.activate(ignoringOtherApps:)` before any update UI so it isn't buried.

**Info.plist keys** (`Resources/Info.plist`): `SUFeedURL` (the appcast on the
latest GitHub Release), `SUPublicEDKey` (EdDSA public key — the private half is
in the build machine's login keychain), `SUEnableAutomaticChecks`, and
`SUScheduledCheckInterval` (86400). `CFBundleShortVersionString` /
`CFBundleVersion` in the template are placeholders; **`build.sh` stamps the real
values** with `plutil` from the `VERSION` file and `git rev-list --count HEAD`
(a monotonic build number Sparkle compares).

**Embedding & signing** (`build.sh`): every bundle (not just dist) copies
`Sparkle.framework` into `Contents/Frameworks/`, because the executable links it
with an `@executable_path/../Frameworks` rpath (set in `Package.swift`) and won't
launch otherwise. Signing is **inside-out** — `Installer.xpc`, `Downloader.xpc`,
`Autoupdate`, `Updater.app`, then the framework, then the app (no `--deep`, which
Apple discourages and which doesn't reliably reach the XPC services);
`--preserve-metadata=entitlements` keeps Sparkle's helper entitlements when
re-signing with our identity. The hardened-runtime flag is applied on the dev
path but dropped on `DIST=1` (see Build commands).

**Release flow** (`release.sh`): runs `DIST=1 ./build.sh`, stages the new zip
into the gitignored `.appcast/` archive dir, runs Sparkle's `generate_appcast`
(EdDSA-signs each archive from the keychain key and writes/updates `appcast.xml`
with binary deltas against prior versions), then `gh release create v<version>`
uploads the zip, deltas, `appcast.xml`, and dmg. Enclosure URLs and `SUFeedURL`
both use the `releases/latest/download/` path, so every asset resolves to the
newest release. **The repo's releases must be publicly readable** — Sparkle
fetches the appcast and archives unauthenticated. One-time setup: run
`generate_keys` once (writes the EdDSA private key to the keychain; paste its
public key into `SUPublicEDKey`).

## Architecture

The package has three targets (`Package.swift`): a **`NatifyCore`** library
(`Sources/NatifyCore/`) holding all app logic, a thin **`Natify`** executable
(`Sources/Natify/App.swift`, the `@main` entry + `AppDelegate`) that imports it,
and the **`NatifyCoreTests`** test target. The existing targets are pinned to
Swift 5 language mode. Every major object is a singleton (`shared`); the three
the executable needs (`AccessibilityManager`, `MenuBarController`,
`HotkeyManager`) are `public`, the rest stay `internal`.

**Startup flow** (`App.swift`): `AppDelegate` initialises `MenuBarController` and checks Accessibility permission. If not granted, it deliberately does **not** prompt at launch (a system dialog stacked on the welcome window bombarded new users) — it only polls every 1 second until TCC grants it, no relaunch required, the event tap picks it up live. Granting is user-initiated from the welcome window's red "Accessibility access needed" callout or from Settings — both only deep-link the pane via `openAccessibilitySettings()`. They deliberately skip `requestPermissions()`: its system dialog ("Open System Settings" / "Deny") is redundant next to the deep link and stacked a third window on the user. The trade-off is that without ever prompting, a fresh machine may not show a Natify row in the pane, so the callout text tells the user to add it with "+" if missing. The prompt still fires from `resetPermission()` (it recreates the TCC row after a reset) and when the hotkey is pressed without trust. The one launch-time exception is the **stale-grant auto-reset**: `checkPermissions()` records ever-seen trust in the `wasAccessibilityTrusted` UserDefaults key, and if a launch finds that flag set while trust is now false (`hasStaleGrant()`), a rebuild must have changed the signature under the TCC entry — System Settings shows the toggle ON but it no longer matches the binary, and flipping it does nothing. Launch then calls `resetPermission()` automatically (the old manual fix was remove-and-re-add in System Settings); `resetPermission()` clears the flag so an ungranted relaunch doesn't reset/prompt again.

**Global hotkey** (`GlobalHotkeyMonitor.swift`): Uses a `CGEvent.tapCreate` session-level event tap (not `NSEvent` monitors, which don't fire system-wide). The tap auto-re-enables itself if macOS disables it due to timeout or user input. `HotkeyManager.swift` owns the monitor lifecycle and reads the shortcut from `UserDefaults` (`shortcutKeyCode` / `shortcutModifierRaw`).

**Text capture & replacement** (`AccessibilityManager.swift`): The selection is captured via synthetic ⌘C (`captureSelectionViaClipboard`) rather than `kAXSelectedTextAttribute`, because the clipboard carries the app's *rich* flavours (RTF/HTML) that the Accessibility API can't expose — this is what lets lists, bold, underline, and links be preserved. It reads both the plain string (sent to the LLM) and an `NSAttributedString` (via `readObjects(forClasses: [NSAttributedString.self])`, HTML-backed so it runs on the main thread). The captured attributed string is then passed through `RichText.normalizedForEditing` (an RTF round-trip): an HTML clipboard bakes list markers into the *text* (`"\t1\tFirst\n\t2\t…"`), and sending those to the LLM lets them be renumbered/dropped and then collide with the list's own auto-marker on paste (the "3. • 3." corruption). RTF is macOS's native rich form and keeps the marker in the `NSTextList` attribute, not the text, so the marker is regenerated at render time and can never double. If ⌘C yields nothing it falls back to the `kAXSelectedTextAttribute` string.

`SelectionInput.resolve` then makes two *independent* decisions from the capture: (1) **what the LLM sees** — whenever an attributed flavour exists, its (already-normalized) `.string` is the input, never the raw pasteboard plain string, because only the normalized text has the literal Notes markers stripped; (2) **whether to preserve formatting** on write-back, gated separately on `RichFormatting.hasMeaningful`. Keeping these separate is essential: a single Notes list item has its marker as literal text with *no* real `NSTextList`, so `hasMeaningful` is false — yet its text must still be the marker-stripped version, or the "3. • 3." corruption returns for exactly the lists this pipeline protects.

**Formatting preservation**: The LLM only ever sees plain text — it never edits markup. When the selection carried meaningful formatting (`RichFormatting.hasMeaningful`: a list, bold/italic, underline, strikethrough, or link), `AttributeTransfer.reapply` diffs the original vs. polished plain text in UTF-16 units (matching `NSAttributedString` indexing, so emoji map correctly) and copies each retained code unit's attributes onto the rewrite; inserted units inherit their nearest retained neighbour. List numbering lives in the `NSTextList` paragraph attribute, not in the text, so it re-renders on paste. `shouldReapplyFormatting` skips the transfer if the rewrite diverged by more than 3× in length (a refusal or full rephrase). The styled result is written by `replaceViaRichPaste`, which puts RTF + HTML + plain on the pasteboard and synthesises ⌘V so each app takes the richest flavour it understands.

**Plain write paths**: When there's no meaningful formatting, `writeNatified` keeps the proven plain paths — `kAXSelectedTextAttribute` for a direct in-place replacement (native AX), falling back to `replaceViaFullValue` (reads `kAXValueAttribute`, splices by the `kAXSelectedTextRangeAttribute` CFRange via `TextSplice`, repositions the cursor) — or synthetic ⌘V paste for Chromium/Electron and when no usable AX element was read (`WriteStrategy`).

**API** (`APIService.swift`): A thin client for the Natify backend proxy. It POSTs `{text, style}` to `Constants.endpoint` (the proxy's `/api/v1/rewrite`) with a `Bearer` `Constants.authToken` header, and reads `{text}` back. On a non-2xx status it shows the `{error}` message from the body, or just the status if there is none. The `endpoint` and `authToken` are hardcoded constants in the `Constants` enum and are not user-configurable. The app no longer talks to the LLM provider, builds prompts, or detects refusals — the backend owns all of that (it picks the system prompt from `style`, retries on a refusal, and falls back to the original text). `natify(_:completion:)` keeps its callback shape so `AccessibilityManager` is unchanged, and `APIService(session:)` still injects a `URLSession` for `MockURLProtocol`-backed tests.

**Rewrite styles** (`RewriteStyle.swift`): The user picks one of three rewrite approaches — **Polish** (fix clear errors only, least intrusive), **Natify** (rephrase as a native speaker would say it), **Professional** (most correct grammar and a polished formal register). The enum now only carries the *selection* surface: the `rawValue` (sent to the backend), `displayName`/`summary`, and the `exampleBefore`/`exampleAfter` samples for the onboarding picker. The system prompts themselves live in the backend (`../natify-backend/internal/rewrite/prompts.go`), keyed by these same raw values (`polish`/`natify`/`professional`). The selection is stored in the `rewriteStyle` UserDefaults key (unset/unknown falls back to `RewriteStyle.fallback`, which is `natify` — the recommended default the onboarding picker pre-selects) and is chosen during onboarding (the welcome window's style picker) or later from the menu bar's "Rewrite Style" submenu (`MenuBarController` is an `NSObject`/`NSMenuDelegate` so `menuNeedsUpdate` refreshes the checkmarks, tracking changes made elsewhere). `current(from:)` takes an injectable `UserDefaults` so `RewriteStyleTests` never touches `.standard` (which the serialized `APIService` suite reads while other suites run in parallel).

**Settings** (`SettingsView.swift`): where configuration happens, except for **style selection**, which lives in the welcome window's onboarding picker (and the menu bar submenu). A SwiftUI card/row layout (`SettingsCard` / `SettingsRow` / `SettingsDivider` — colored icon tile, title + caption, trailing control) hosted in a plain `NSWindow` via `SettingsWindowController`. `ShortcutHostingView` subclasses `NSHostingView` to forward `⌘X/C/V/A/Z` into SwiftUI text fields (SwiftUI on macOS doesn't handle these by default in an `NSHostingView`). `ShortcutRecorder` uses a local `NSEvent` monitor to capture one key combination and saves it to `@AppStorage`. Rows: **Accessibility access** with a live trust indicator driven by `PermissionState` (an `ObservableObject` that polls `AccessibilityManager.checkPermissions()` on a 1s timer while the window is open and re-arms the hotkey on a false→true transition) plus **Grant…** (`openAccessibilitySettings()` pane deep link only — see Startup flow) and **Reset** (`resetPermission()` → `tccutil reset` + re-prompt) buttons; the **shortcut recorder**; and a **Start at login** toggle (`LoginItemState` → `SMAppService.mainApp`, registration errors surface in the row subtitle). The per-style prompt editor was removed when prompting moved server-side — there are no longer any user-editable prompts.

**Welcome / onboarding** (`WelcomeView.swift`): Shottr-style discoverability for
a menu-bar-only app. `WelcomeWindowController` shows an elegant window (hidden
titlebar, `NSHostingController`-sized) that explains that Natify lives in the
menu bar and shows the current shortcut, with a "Settings…" button linking to
the one place things are configured (no inline shortcut/login controls —
duplicating them confused users). It also hosts the **style picker** (`StyleOption`
cards, the `stylePicker` section): the one place onboarding makes the user choose
a rewrite style, pre-selecting Natify (`RewriteStyle.fallback`). Each card shows
that style's `exampleAfter` so the shared `exampleBefore` sample reads as a
before → after pair, making the intrusiveness of each style visible at a glance;
tapping a card writes `rewriteStyle` immediately. The other exception is the red **"Accessibility
access needed"** callout with a "Grant Access…" button (pane deep link only —
see Startup flow for why there's no `requestPermissions()` dialog): since
launch never prompts, this is where a new user grants access. It is driven by its own `PermissionState` (1s poll while
the window is open) and disappears live the moment trust is granted —
`WelcomeWindowController.resizeToFit()` then shrinks the window in place,
anchored to its top edge. The controller sets `hostingController.sizingOptions
= []` because AppKit's automatic hosting-view window resizing re-anchors the
window unpredictably (it jumped on screen when the callout vanished); with it
off, `show()`/`resizeToFit()` size the window explicitly via
`sizeThatFits(in:)` (`fittingSize` reads the intrinsic size, which
`sizingOptions = []` stops reporting).
`MenuBarController.showMenuBarHint()` additionally anchors a transient
`NSPopover` (`MenuBarHintView`) to the status item — the "👋 Natify lives here"
callout, auto-closing after 15s. Both appear on first launch
(`hasLaunchedBefore` flag) or when Accessibility is missing, and every time the
user re-opens the running app from Finder/Launchpad/Spotlight
(`applicationShouldHandleReopen` — without this, clicking the app appears to do
nothing since there's no Dock icon). Quiet launches (login item, fully set up)
show neither. The menu also gets a "Welcome to Natify..." item to re-open it.
`ShortcutDisplay` (in `SettingsView.swift`) renders the stored shortcut as
"⌥F"-style text for all three surfaces.

## Settings storage

| Key | Storage | Default |
|-----|---------|---------|
| `rewriteStyle` | UserDefaults | unset → `natify` (`RewriteStyle.fallback`; `polish` / `professional` are the other values) |
| `shortcutKeyCode` | UserDefaults | `3` (F key) |
| `shortcutModifierRaw` | UserDefaults | `524288` (⌥) |
| `hasLaunchedBefore` | UserDefaults | unset (first launch shows the welcome window) |
| `wasAccessibilityTrusted` | UserDefaults | unset (set once trusted; enables the stale-grant auto-reset at launch) |
| `endpoint` | Hardcoded (`Constants`) | Natify backend proxy `/api/v1/rewrite` URL |
| `authToken` | Hardcoded (`Constants`) | Bearer token the proxy requires |
| `SUFeedURL` / `SUPublicEDKey` / `SUEnableAutomaticChecks` / `SUScheduledCheckInterval` | `Resources/Info.plist` | Sparkle update feed, EdDSA key, daily auto-check (see Auto-update) |
| version | `VERSION` file + `git rev-list --count HEAD` | `build.sh` stamps `CFBundleShortVersionString` / `CFBundleVersion` into the bundled Info.plist |

## Requirements

- macOS 13+ (Apple Silicon or Intel via a universal build; see `UNIVERSAL=1`/`DIST=1` above), Swift Package Manager, no Xcode project file
- Accessibility permission is required at runtime; the app prompts and polls until granted. Build with the stable `Natify Self-Signed` identity (`./create-signing-cert.sh`) so the grant survives rebuilds; otherwise the ad-hoc fallback forces a re-grant each build.
- No sandboxing — the `CGEvent` tap and Accessibility API require an un-sandboxed process
