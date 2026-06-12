# Natify Icon Kit — handoff notes

Final approved design (exploration variant **24 · Wordmark tile**):

- **App icon** — paper squircle (`#F5F4F1`, hairline `rgba(0,0,0,0.06)`), lowercase
  wordmark **natify** in Comfortaa Bold, ink `#1D211E`, with the **i** in brand
  green `#2F7D54`. Tile follows the macOS icon grid: 824×824 squircle centered
  on a 1024 canvas, corner radius 22.5%, soft baked-in shadow.
- **Small sizes** (`icon_16x16`, `icon_16x16@2x`, `icon_32x32`, `icon_32x32@2x`):
  the wordmark is illegible below ~64 px, so these use the matching short mark —
  a plain monoline lowercase **n** in ink. This per-size substitution is
  standard practice and intentional; keep it.
- **Menu bar icon** — the same monoline **n** as a pure-black template glyph,
  18×18 pt (`MenuBarIcon.png` + `@2x`).

## Files

```
AppIcon.iconset/            10 PNGs, all standard icns sizes (16 → 1024)
AppIcon-1024.png            marketing/master raster
AppIcon-master.svg          vector master (needs Comfortaa Bold installed)
MenuBarIcon.png / -2x.png   18/36 px template glyph (black + alpha)
MenuBarIcon.svg             vector source of the glyph (no fonts needed)
```

## ⚠ Step 0 — restore `@2x` names

This filesystem can't store `@` in filenames, so retina files are suffixed
`-2x`. Rename before building the icns:

```bash
cd "Natify Icon Kit"
for f in AppIcon.iconset/*-2x.png MenuBarIcon-2x.png; do
  mv "$f" "${f/-2x/@2x}"
done
```

## 1 — Build Natify.icns and wire it up

```bash
iconutil -c icns AppIcon.iconset -o Natify.icns
cp Natify.icns <repo>/Resources/Natify.icns
```

- `Resources/Info.plist`: add
  ```xml
  <key>CFBundleIconFile</key>
  <string>Natify</string>
  ```
- `build.sh`: in the bundle-assembly step, copy `Resources/Natify.icns` into
  `"$APP/Contents/Resources/"` (alongside the existing Info.plist copy).
- The app is `LSUIElement` so there's no Dock icon — the icns shows up in
  Finder, Spotlight, the DMG window, and System Settings, which is the point.
  If Finder shows a stale generic icon after rebuilding, `touch .build/Natify.app`.

## 2 — Menu bar icon (replaces the `textformat.abc` SF Symbol)

Copy `MenuBarIcon.png` and `MenuBarIcon@2x.png` into the bundle's
`Contents/Resources/` (add to `build.sh` next to the icns copy).

In `Sources/NatifyCore/MenuBarController.swift`, replace the symbol setup:

```swift
// before
let image = NSImage(systemSymbolName: "textformat.abc", accessibilityDescription: "Natify")
image?.isTemplate = true
button.image = image

// after
let image = NSImage(named: "MenuBarIcon")   // resolves @2x automatically
image?.accessibilityDescription = "Natify"
image?.isTemplate = true                    // macOS recolors for light/dark/active
button.image = image
```

`NSImage(named:)` finds loose `name.png` / `name@2x.png` pairs in
`Contents/Resources` of the main bundle. If lookup ever fails (e.g. running the
bare swiftpm binary outside a bundle), fall back to
`NSImage(contentsOf: Bundle.main.url(forResource:withExtension:))` — but inside
the `.app` produced by `build.sh` the named lookup is sufficient.
Keep `isTemplate = true`; the PNGs are pure black + alpha on purpose.

## Design tokens

| Token | Value |
|---|---|
| Paper (tile) | `#F5F4F1` |
| Ink (wordmark) | `#1D211E` |
| Brand green (i) | `#2F7D54` |
| Wordmark font | Comfortaa Bold (Google Fonts, OFL) |
| Tile radius | 22.5% of tile (824 px tile on 1024 canvas) |
| Menu bar glyph | monoline, 13/100 stroke, round caps |

Regenerating any raster: render `AppIcon-master.svg` (with Comfortaa installed)
or `MenuBarIcon.svg` at the target size. The small-size art is
`MenuBarIcon.svg`'s glyph drawn on the tile from `AppIcon-master.svg`.
