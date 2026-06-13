# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

Natify is a macOS menu bar app (no dock icon, `LSUIElement=true`) that rewrites selected text in any application to read more naturally. When triggered via a global hotkey, it reads the selected text from the frontmost app using the Accessibility API, sends it to a configurable OpenAI-compatible LLM endpoint, and replaces the selection in-place.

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

# Create a build shareable with other Macs (ad-hoc signature, no hardened
# runtime), packaged as a drag-to-Applications .build/Natify.dmg. ADHOC implies
# UNIVERSAL, so the DMG runs on both Apple Silicon and Intel. Requires the
# create-dmg tool (brew install create-dmg).
ADHOC=1 ./build.sh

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

`ADHOC=1 ./build.sh` produces a bundle for *other* Macs and packages it as a
drag-to-Applications `.build/Natify.dmg` via `create-dmg` (`brew install
create-dmg`; the script aborts with that hint if it's missing). The
`Natify Self-Signed` identity only exists in this keychain, and with the hardened
runtime (`--options runtime`) macOS rejects the launch on any other machine with
`RBSRequestErrorDomain Code=5 "Launch failed"` (POSIX 111 / "Launchd job spawn
failed"). The ad-hoc mode signs with `--sign -` and drops the hardened runtime,
so the signature validates everywhere. A DMG is an HFS+ image, so it preserves
the **executable bit** on `Contents/MacOS/Natify` — the other classic source of
the error-111 spawn failure (a plain zip / chat app / cloud download stripping
that bit) can't happen, so there's no `chmod +x` step for recipients. What still
bites them is the **quarantine** attribute, cleared with `xattr -cr
/Applications/Natify.app`, because the app is ad-hoc signed, not notarized. After
that they grant Accessibility manually. (Warning-free distribution requires a
Developer ID cert + notarization, which this repo does not set up.) The DMG
window layout (icon + Applications drop link) is drawn by
`Resources/dmg-background.png`, regenerated with `swift make-dmg-background.swift`
if the `create-dmg` icon coordinates in `build.sh` change. See `INSTALL.md` for
the recipient-facing steps.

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

**API** (`APIService.swift`): OpenAI-compatible chat completions. The `endpoint`, `model`, and `apiKey` are hardcoded constants in the `Constants` enum (Groq, `openai/gpt-oss-20b`) and are not user-configurable. The system prompt comes from the selected rewrite style (see below).

**Rewrite styles** (`RewriteStyle.swift`): The user picks one of three rewrite approaches — **Polish** (fix clear errors only, least intrusive), **Natify** (rephrase as a native speaker would say it), **Professional** (most correct grammar and a polished formal register). The selection is stored in the `rewriteStyle` UserDefaults key (unset/unknown falls back to `RewriteStyle.fallback`, which is `natify` — the recommended default the onboarding picker pre-selects) and is chosen during onboarding (the welcome window's style picker) or later from the menu bar's "Rewrite Style" submenu (`MenuBarController` is an `NSObject`/`NSMenuDelegate` so `menuNeedsUpdate` refreshes the checkmarks, tracking changes made elsewhere). Each style carries a shared `exampleBefore` sample and its own `exampleAfter` — the onboarding picker shows them as a before → after pair so the user can see how intrusive each option is. Each style's default prompt is its style-specific rules plus a shared block (`sharedRules`: exact formatting preservation, the no-refusal contract, the prompt-injection defense), so a fix to the shared rules reaches all three. Each style's prompt is customizable independently under its own `promptKey`; **polish keeps the legacy `prompt` key** so customizations made before styles existed keep working. `current(from:)`/`activePrompt(from:)` take an injectable `UserDefaults` so `RewriteStyleTests` never touches `.standard` (which the serialized `APIService` suite reads while other suites run in parallel).

**Settings** (`SettingsView.swift`): where configuration happens, except for **style selection**, which lives in the welcome window's onboarding picker (and the menu bar submenu). A SwiftUI card/row layout (`SettingsCard` / `SettingsRow` / `SettingsDivider` — colored icon tile, title + caption, trailing control) hosted in a plain `NSWindow` via `SettingsWindowController`. `ShortcutHostingView` subclasses `NSHostingView` to forward `⌘X/C/V/A/Z` into SwiftUI text fields (SwiftUI on macOS doesn't handle these by default in an `NSHostingView`). `ShortcutRecorder` uses a local `NSEvent` monitor to capture one key combination and saves it to `@AppStorage`. Rows: **Accessibility access** with a live trust indicator driven by `PermissionState` (an `ObservableObject` that polls `AccessibilityManager.checkPermissions()` on a 1s timer while the window is open and re-arms the hotkey on a false→true transition) plus **Grant…** (`openAccessibilitySettings()` pane deep link only — see Startup flow) and **Reset** (`resetPermission()` → `tccutil reset` + re-prompt) buttons; the **shortcut recorder**; a **Start at login** toggle (`LoginItemState` → `SMAppService.mainApp`, registration errors surface in the row subtitle); and the per-style **instructions** prompt editor for the currently active style (the style *picker* itself moved to the welcome window / menu bar submenu). The editor holds the prompt in `@State` (not `@AppStorage` — the backing key changes with the style): `onChange(of: styleRaw)` reloads the text when the active style switches (from the welcome picker or the menu bar submenu), and `onChange(of: prompt)` persists edits under the selected style's `promptKey`, removing the key when the text matches the default so unmodified styles pick up prompt improvements shipped in updates.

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
| `prompt` | UserDefaults | unset → Polish style's built-in prompt (legacy key, now the Polish override) |
| `prompt.natify` | UserDefaults | unset → Natify style's built-in prompt |
| `prompt.professional` | UserDefaults | unset → Professional style's built-in prompt |
| `shortcutKeyCode` | UserDefaults | `3` (F key) |
| `shortcutModifierRaw` | UserDefaults | `524288` (⌥) |
| `hasLaunchedBefore` | UserDefaults | unset (first launch shows the welcome window) |
| `wasAccessibilityTrusted` | UserDefaults | unset (set once trusted; enables the stale-grant auto-reset at launch) |
| `endpoint` | Hardcoded (`Constants`) | Groq chat completions URL |
| `model` | Hardcoded (`Constants`) | `openai/gpt-oss-20b` |
| `apiKey` | Hardcoded (`Constants`) | Groq API key |

## Requirements

- macOS 13+ (Apple Silicon or Intel via a universal build; see `UNIVERSAL=1`/`ADHOC=1` above), Swift Package Manager, no Xcode project file
- Accessibility permission is required at runtime; the app prompts and polls until granted. Build with the stable `Natify Self-Signed` identity (`./create-signing-cert.sh`) so the grant survives rebuilds; otherwise the ad-hoc fallback forces a re-grant each build.
- No sandboxing — the `CGEvent` tap and Accessibility API require an un-sandboxed process
