# Natify

Natify is a macOS menu bar app that rewrites selected text in any application to
read more naturally. Select some text, press the global hotkey, and Natify
replaces the selection in place with a cleaner rewrite — preserving lists, bold,
links, and other formatting.

It lives only in the menu bar (no Dock icon) and works system-wide via the
macOS Accessibility API.

## Rewrite styles

Pick one from the menu bar (or during onboarding):

- **Polish** — fix clear errors only, least intrusive.
- **Natify** — rephrase the way a native speaker would say it (default).
- **Professional** — most correct grammar and a polished, formal register.

## Requirements

- macOS 13+ (Apple Silicon or Intel)
- Accessibility permission (granted at first run)

## Installation

Natify is self-signed (not notarized by Apple), so the first install needs one
extra command to clear the download quarantine.

1. Open `Natify.dmg` and drag **Natify.app** onto the **Applications** folder.
2. Clear the quarantine attribute so macOS will let it run:
   ```bash
   xattr -cr /Applications/Natify.app
   ```
   Without this, macOS blocks the app with a "can't be opened because it is from
   an unidentified developer" / "damaged" warning. `xattr -cr` recursively
   strips the `com.apple.quarantine` attribute that Safari/Chrome attach to
   downloads.
3. Launch Natify (look for its menu bar icon — there's no Dock icon).
4. Grant Accessibility access when prompted, or manually:
   **System Settings → Privacy & Security → Accessibility → enable Natify**.
   If no Natify row appears, add it with the **+** button.

Default hotkey: **⌥F** — change it from the menu bar icon → Settings.

## Updates

After the first install, Natify keeps itself up to date via Sparkle: it checks
daily and prompts when a new version is available (or use **Check for Updates…**
in the menu bar). Updates install in place — you don't repeat the steps above,
and the Accessibility grant carries over (Sparkle strips quarantine from updates
automatically).

See [INSTALL.md](INSTALL.md) for the condensed recipient-facing steps.

## Building from source

```bash
swift build              # debug build
swift build -c release   # release build
./build.sh               # create a signed .app bundle
DIST=1 ./build.sh        # universal, distributable build (.zip + .dmg)
./run-tests.sh           # run the test suite
```

See [CLAUDE.md](CLAUDE.md) for the full architecture, build, signing, and
release documentation.
