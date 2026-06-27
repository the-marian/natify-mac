# Installing Natify

macOS 13+, Apple Silicon or Intel.

1. Open `Natify.dmg` and drag `Natify.app` onto the **Applications** folder.
2. Run this once to allow it (it's not signed by Apple):
   ```bash
   xattr -cr /Applications/Natify.app
   ```
3. Open it (menu bar icon, no Dock), then grant Accessibility:
   System Settings → Privacy & Security → Accessibility → enable Natify.

Default hotkey: **⌥f** — change it via the menu bar icon.

## Updates

After this first install, Natify keeps itself up to date — it checks daily and
prompts when a new version is available (or use **Check for Updates…** in the
menu bar icon). Updates install in place; you don't repeat the steps above, and
the Accessibility grant carries over.
