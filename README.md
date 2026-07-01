# Natify

Natify is a macOS menu bar app that rewrites selected text in any application to
read more naturally. Select some text, press the global hotkey, and Natify
replaces the selection in place with a cleaner rewrite — preserving lists, bold,
links, and other formatting.

It lives only in the menu bar (no Dock icon) and works system-wide via the
macOS Accessibility API.

## Requirements

- macOS 13+ (Apple Silicon or Intel)
- Accessibility permission (granted at first run)

## Installation

Download the latest `Natify.dmg` from the GitHub Releases page. Natify is
self-signed (not notarized by Apple), so the first install needs one extra
command to clear the download quarantine.

1. Open the downloaded `Natify.dmg` and drag **Natify.app** onto the
   **Applications** folder.
2. Clear the quarantine attribute so macOS will let it run:
   ```bash
   xattr -cr /Applications/Natify.app
   ```
   Without this, macOS blocks the app with a "can't be opened because it is from
   an unidentified developer" / "damaged" warning. `xattr -cr` recursively
   strips the `com.apple.quarantine` attribute that Safari/Chrome attach to
   downloads.
3. Launch Natify (look for its menu bar icon — there's no Dock icon).
4. Grant Accessibility access when prompted.

Default hotkey: **⌥F** — change it from the menu bar icon → Settings.

## Building from source

```bash
./build.sh
```

Creates a signed release `.app` bundle at `.build/Natify.app`.

## Build options

```bash
./build.sh debug          # debug .app bundle
SKIP_TESTS=1 ./build.sh   # build without running tests first
UNIVERSAL=1 ./build.sh    # universal .app bundle (arm64 + x86_64)
ARCH=arm64 ./build.sh     # Apple Silicon-only .app bundle
ARCH=x86_64 ./build.sh    # Intel-only .app bundle
DIST=1 ./build.sh         # distributable universal build (.zip + .dmg)
./run-tests.sh            # run the test suite
```
