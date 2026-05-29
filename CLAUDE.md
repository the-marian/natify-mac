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

# Create .app bundle (release by default, runs codesign --sign -)
./build.sh

# Create debug .app bundle
./build.sh debug

# Run the app bundle
open .build/Natify.app
```

There are no tests.

## Architecture

All source is in `Sources/Natify/`. Every major object is a singleton (`shared`).

**Startup flow** (`App.swift`): `AppDelegate` initialises `MenuBarController` and checks Accessibility permission. If not granted, it prompts the user and polls every 1 second until TCC grants it — no relaunch required, the event tap picks it up live.

**Global hotkey** (`GlobalHotkeyMonitor.swift`): Uses a `CGEvent.tapCreate` session-level event tap (not `NSEvent` monitors, which don't fire system-wide). The tap auto-re-enables itself if macOS disables it due to timeout or user input. `HotkeyManager.swift` owns the monitor lifecycle and reads the shortcut from `UserDefaults` (`shortcutKeyCode` / `shortcutModifierRaw`).

**Text replacement** (`AccessibilityManager.swift`): Tries `kAXSelectedTextAttribute` for a direct in-place replacement first. Falls back to `replaceViaFullValue` for apps that don't support that attribute — reads the full `kAXValueAttribute`, splices in the replacement by the `kAXSelectedTextRangeAttribute` CFRange, then repositions the cursor.

**API** (`APIService.swift`): OpenAI-compatible chat completions. The `endpoint`, `model`, and `apiKey` are hardcoded constants in the `Constants` enum (Groq, `openai/gpt-oss-20b`) and are not user-configurable. Only `prompt` comes from `UserDefaults`.

**Settings** (`SettingsView.swift`): SwiftUI form hosted in a plain `NSWindow` via `SettingsWindowController`. `ShortcutHostingView` subclasses `NSHostingView` to forward `⌘X/C/V/A/Z` into SwiftUI text fields (SwiftUI on macOS doesn't handle these by default in an `NSHostingView`). `ShortcutRecorder` uses a local `NSEvent` monitor to capture one key combination and saves it to `@AppStorage`.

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
- Accessibility permission is required at runtime; the app prompts and polls until granted
- No sandboxing — the `CGEvent` tap and Accessibility API require an un-sandboxed process
