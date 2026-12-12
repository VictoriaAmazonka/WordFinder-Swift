# WordFinder - Guess the Word

A word puzzle for iPhone and iPad: read a short description and find the hidden word in a 5×5
grid of letters. English and Ukrainian dictionaries, timed and freeplay modes, hints.

[Download on the App Store](https://apps.apple.com/ua/app/word-finder-guess-the-word/id6502400462)

![Screenshot](Docs/Screenshot.png)

Version 2.0 is a native SwiftUI rewrite of the earlier .NET MAUI app (1.x). The MAUI source,
which also built the Android app, is in this repository's git history before this rewrite.

- iOS 17+, SwiftUI, Observation, StoreKit 2, Swift 6, no third-party packages
- Same bundle ID (`com.seniuk.wordfinder`) and product ID (`com.seniuk.wordfinder.premium`)
- Version 2.0, build 20000 (the MAUI build was 10042)

## Run

Open `WordFinderApp.xcodeproj` and run the **WordFinder** scheme. Tests: `⌘U`, or

```bash
xcodebuild -project WordFinderApp.xcodeproj -scheme WordFinder -destination 'platform=iOS Simulator,name=iPhone 17 Pro' test
```

The scheme uses `WordFinder.storekit` for local purchase testing. If prices don't show in a local
run, select that file under Edit Scheme → Run → Options → StoreKit Configuration.

## Layout

| Folder | Contents | Ported from |
|---|---|---|
| `Core/Grid` | `WordFitter`, `LetterGrid` (seedable RNG) | `WordFitter`, `TableService` |
| `Core/Game` | `GameEngine`, `HintPolicy`, `GameTimer` | `GameModel`, `GameHintsModel`, `GameTimer` |
| `Data` | SQLite wrapper, `GameRepository`, migrations, content sync, legacy import | `GameDatabase`, `DbUpdater*`, `ResourceManager` |
| `Store` | `StoreService` (StoreKit 2) | `LicenseService` |
| `Services` | settings, sound/haptics, analytics | `GameSettings`, `TouchFeedbackService`, `Sound` |
| `Features` | SwiftUI screens, paywall | `Views/*`, `ViewModels/*` |
| `Resources` | `Words.db`, sounds, asset catalog, `Localizable.xcstrings` (en, uk) | `Resources/*` |

## What existing players keep

- **Premium**: StoreKit 2 sees purchases made through the MAUI plugin (same App Store transactions).
- **Scores and word progress**: the app uses the MAUI database file (`Library/Words.db`) in place.
  `LegacyImporter` checks it on first launch and replaces it only if it can't be read (the old
  file is kept as `Words-unreadable-*.db`).
- **Settings and daily hint count**: same `UserDefaults` keys (`IsPro`, `Language`, `Theme`,
  `Vibrate`, `Click`, `IsFirstGame`, `HintsLeftPerDay`, `LastUsedDay`).
- **New words in later updates**: replace `Resources/Words.db` and bump the build number.
  `ContentSync` adds new words and refreshes clues by `Id` without touching progress.

Before release, test the upgrade on a real device: install the current App Store build, play
a few games, then install this build over it.

## MAUI bugs fixed in the port

1. Random direction never picked the last allowed direction.
2. A blocked step never retried other directions (`allowedDirections &= ~allowedDirections`).
3. Words never started in the last row or column.
4. "New record" never showed (the score was saved before the best score was read).
5. `DeployDB` ignored its file-name argument.
6. Word counts loaded every row (now `COUNT(*)`).
7. Purchase errors were swallowed and refunds kept Premium forever.
8. SQL was built by string interpolation (now bound parameters; table names only come from an enum).
9. The daily hint reset used `Month*100+Day` (now a calendar-day check).

Also fixed: the Ukrainian filler alphabet had the Macedonian "Ѓ" instead of "Ґ"; the Ukrainian
"Best score" label had a Latin "e"; hints and "Next" could place the wrong copy of a repeated
letter (e.g. "LEVEL") and get stuck.

## Still to do in App Store Connect

- Turn on **Family Sharing** for the Premium product. The paywall already promises it, so do this
  or remove that line in `Localizable.xcstrings`.
- Optionally make Premium a **promoted in-app purchase**.
- Connect a real analytics backend: implement `AnalyticsService` for TelemetryDeck, Firebase or
  PostHog. Until then events are only written to the system log.
