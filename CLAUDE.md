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

# Create a build shareable with other Macs (ad-hoc signature, no hardened runtime)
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
stale, Settings has a **Reset Permission** button (runs `tccutil reset` and
re-requests) as the manual escape hatch.

`ADHOC=1 ./build.sh` produces a bundle for *other* Macs and packages it as
`.build/Natify.zip` via `ditto`. The `Natify Self-Signed` identity only exists in
this keychain, and with the hardened runtime (`--options runtime`) macOS rejects
the launch on any other machine with `RBSRequestErrorDomain Code=5 "Launch
failed"` (POSIX 111 / "Launchd job spawn failed"). The ad-hoc mode signs with
`--sign -` and drops the hardened runtime, so the signature validates everywhere.
Two things still bite recipients: (1) the **executable bit** on
`Contents/MacOS/Natify` gets stripped by plain zips / chat apps / cloud
downloads, which *also* produces the error-111 spawn failure — `ditto` packaging
avoids it, and `chmod +x` restores it; (2) the **quarantine** attribute, cleared
with `xattr -cr /Applications/Natify.app`. After that they grant Accessibility
manually. (Warning-free distribution requires a Developer ID cert + notarization,
which this repo does not set up.) See `INSTALL.md` for the recipient-facing
steps.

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

**Startup flow** (`App.swift`): `AppDelegate` initialises `MenuBarController` and checks Accessibility permission. If not granted, it prompts the user and polls every 1 second until TCC grants it — no relaunch required, the event tap picks it up live.

**Global hotkey** (`GlobalHotkeyMonitor.swift`): Uses a `CGEvent.tapCreate` session-level event tap (not `NSEvent` monitors, which don't fire system-wide). The tap auto-re-enables itself if macOS disables it due to timeout or user input. `HotkeyManager.swift` owns the monitor lifecycle and reads the shortcut from `UserDefaults` (`shortcutKeyCode` / `shortcutModifierRaw`).

**Text replacement** (`AccessibilityManager.swift`): Tries `kAXSelectedTextAttribute` for a direct in-place replacement first. Falls back to `replaceViaFullValue` for apps that don't support that attribute — reads the full `kAXValueAttribute`, splices in the replacement by the `kAXSelectedTextRangeAttribute` CFRange, then repositions the cursor.

**API** (`APIService.swift`): OpenAI-compatible chat completions. The `endpoint`, `model`, and `apiKey` are hardcoded constants in the `Constants` enum (Groq, `openai/gpt-oss-20b`) and are not user-configurable. Only `prompt` comes from `UserDefaults`.

**Settings** (`SettingsView.swift`): SwiftUI form hosted in a plain `NSWindow` via `SettingsWindowController`. `ShortcutHostingView` subclasses `NSHostingView` to forward `⌘X/C/V/A/Z` into SwiftUI text fields (SwiftUI on macOS doesn't handle these by default in an `NSHostingView`). `ShortcutRecorder` uses a local `NSEvent` monitor to capture one key combination and saves it to `@AppStorage`. An **Accessibility** section shows a live green/red trust indicator driven by `PermissionState` (an `ObservableObject` that polls `AccessibilityManager.checkPermissions()` on a 1s timer while the window is open and re-arms the hotkey on a false→true transition), plus **Open Accessibility Settings…** (`openAccessibilitySettings()`) and **Reset Permission** (`resetPermission()` → `tccutil reset` + re-prompt) buttons.

## Settings storage

| Key | Storage | Default |
|-----|---------|---------|
| `prompt` | UserDefaults | Grammar/clarity rewrite instruction |
| `shortcutKeyCode` | UserDefaults | `3` (F key) |
| `shortcutModifierRaw` | UserDefaults | `524288` (⌥) |
| `endpoint` | Hardcoded (`Constants`) | Groq chat completions URL |
| `model` | Hardcoded (`Constants`) | `openai/gpt-oss-20b` |
| `apiKey` | Hardcoded (`Constants`) | Groq API key |

## Requirements

- macOS 13+, arm64 (Swift Package Manager, no Xcode project file)
- Accessibility permission is required at runtime; the app prompts and polls until granted. Build with the stable `Natify Self-Signed` identity (`./create-signing-cert.sh`) so the grant survives rebuilds; otherwise the ad-hoc fallback forces a re-grant each build.
- No sandboxing — the `CGEvent` tap and Accessibility API require an un-sandboxed process
