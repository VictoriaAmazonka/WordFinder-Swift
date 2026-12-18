# WordFinder app icon ("Ink & Ember")

Source for the app icon candidates. Nothing here is shipped; the chosen PNGs are copied into
`WordFinder/Resources/Assets.xcassets/AppIcon.appiconset/`.

## Regenerate

```bash
swift Design/AppIcon/make_icon.swift            # writes Design/AppIcon/candidates/
swift Design/AppIcon/make_icon.swift /some/dir  # or another folder
swift Design/AppIcon/make_icon.swift Design/AppIcon/candidates all   # also rewrite the first set (A, B, C)
```

Pure CoreGraphics/CoreText/ImageIO, no extra tools. The Unbounded (tiles, weight 800) and Manrope
(preview labels) variable fonts are loaded from `WordFinder/Resources/Fonts`. Colors are the
`Ink.*` tokens from `CLAUDE.md`; tile radius is 16/60 of the tile size, like the game grid.

## Files (`candidates/`)

| File | What |
|---|---|
| `A-*.{png,svg}` | 3×3 grid crop: ember path A→M→O (O is the current, lighter tile), teal dashed hint tile X. Letters exist in Latin and Cyrillic. |
| `B-*.{png,svg}` | 2×2 big tiles: ember path W→F→O, teal dashed "?" hint tile. |
| `C-*.{png,svg}` | One hero ember "W" tile on a faint grid, ember path line with nodes arriving at it, teal dashed hint ring. |
| `D-*.{png,svg}` | Plain set: one big "W" on full-bleed ember (ember letter in dark mode). |
| `E-*.{png,svg}` | Plain set: "W" as one connected path, light dot on the current letter. |
| `F-*.{png,svg}` | Plain set: letterless 3×3 grid, the found word as one solid shape. |
| `comparison.png` | The previous icon (B) next to D, E, F: default, dark, tinted and small sizes. |
| `<X>-light.png` | Default icon: 1024×1024, opaque, square (iOS applies the mask). |
| `<X>-dark.png` | iOS 18+ dark appearance: same art on a transparent background (the system draws the dark backdrop). |
| `<X>-tinted.png` | iOS 18+ tinted appearance: grayscale (luminance only) on black, opaque. |
| `<X>-*.svg` | Vector source of the same art; letters are converted to outlines, so no font is needed. |
| `preview.png` | A, B, C: each candidate squircle-masked at 1024, 180 and 60 px, dark and tinted (orange tint simulated), and on a wallpaper. |

## Installing the chosen candidate

Copy e.g. `A-light.png`, `A-dark.png`, `A-tinted.png` into `AppIcon.appiconset/` as
`AppIcon.png`, `AppIcon-dark.png`, `AppIcon-tinted.png`, with this `Contents.json`:

```json
{
  "images" : [
    {
      "filename" : "AppIcon.png",
      "idiom" : "universal",
      "platform" : "ios",
      "size" : "1024x1024"
    },
    {
      "appearances" : [ { "appearance" : "luminosity", "value" : "dark" } ],
      "filename" : "AppIcon-dark.png",
      "idiom" : "universal",
      "platform" : "ios",
      "size" : "1024x1024"
    },
    {
      "appearances" : [ { "appearance" : "luminosity", "value" : "tinted" } ],
      "filename" : "AppIcon-tinted.png",
      "idiom" : "universal",
      "platform" : "ios",
      "size" : "1024x1024"
    }
  ],
  "info" : { "author" : "xcode", "version" : 1 }
}
```

## Icon Composer

The installed Xcode (27.2) supports Icon Composer `.icon` files (Xcode 26+), which add the
Liquid Glass layers on iOS 26+. The SVGs here can be imported into Icon Composer as layers
(ground, tiles, letters, path) if we move to a `.icon` later; the `.appiconset` above keeps working.

## Chosen
Candidate **F** (letterless 3×3 grid, the found word as one ember shape), from the plain set. It replaced **D** (big "W"),
which had replaced **B** (2×2 tiles, picked in Phase 2).
Installed as `AppIcon.png` / `AppIcon-dark.png` / `AppIcon-tinted.png` from `candidates/F-{light,dark,tinted}.png`.
