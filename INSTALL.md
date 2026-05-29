# Installing Natify

Requires macOS 13+, Apple Silicon only.

1. Move `Natify.app` to `/Applications`. **Do this before opening it** — if you
   double-click it from `~/Downloads` first, macOS App Translocation caches a
   block that the command below can't clear.
2. Because the app doesn't have an official Apple developer signature, your Mac
   will block it. Run these two commands to allow it:
   ```bash
   xattr -cr /Applications/Natify.app
   codesign --force --deep --sign - /Applications/Natify.app
   ```
   The first clears the quarantine/provenance flags; the second re-signs the app
   locally with a fresh code identity, which is what lets it launch on macOS 15
   (Sequoia) and later. Both tools ship with macOS — no Xcode needed.
3. Open it — it lives in the menu bar, no Dock icon
4. Grant Accessibility access: System Settings → Privacy & Security → Accessibility → enable Natify

### Still says "can't be opened"?

You probably opened it once before moving it to `/Applications`, so macOS cached
a block. Delete `/Applications/Natify.app`, copy a fresh `Natify.app` over, and
re-run the two commands in step 2 (the `codesign` re-sign is what defeats the
cached block).

Default hotkey: **⌥f**. Change it or the prompt via the menu bar icon.
