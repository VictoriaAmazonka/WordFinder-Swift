# Marketing

- [AppStore.md](AppStore.md): App Store listing in English and Ukrainian (copy and paste into App Store Connect).
- `Tools/`: Swift package that makes the screenshots. Captions, order and words are in
  [Shots.swift](Tools/Sources/screenshots/Shots.swift), the layout is in [Poster.swift](Tools/Sources/screenshots/Poster.swift).
- `en/`, `uk/` (gitignored): finished screenshots, plus the plain app screens in `raw/`.

| Folder | Simulator | Size | App Store Connect slot |
|---|---|---|---|
| `iPhone-6.3` | iPhone 17 Pro | 1206 × 2622 | iPhone 6.1" or 6.3" |
| `iPad-13` | iPad Pro 13-inch (M5) | 2064 × 2752 | iPad 12.9" or 13" |

## Make the screenshots

Run from the repository root. Build the Debug app (screens open through its `-wfScreen` launch arguments):

```bash
xcodebuild -project WordFinderApp.xcodeproj -scheme WordFinder -configuration Debug -destination 'generic/platform=iOS Simulator' -derivedDataPath build/marketing build
```

Capture every screen and add the captions (about 6 minutes):

```bash
swift run --package-path Marketing/Tools screenshots
```

After changing only captions or layout, render again from the saved screens:

```bash
swift run --package-path Marketing/Tools screenshots render
```

Add `--device iPhone-6.3` or `--device iPad-13` to work on one device only.

Capturing uses its own two simulators ("WordFinder Marketing …"), with sample progress data.
