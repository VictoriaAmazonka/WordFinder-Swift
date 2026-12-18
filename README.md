# WordFinder - Guess the Word

A word puzzle for iPhone and iPad: read a clue and find the hidden word as a connected path in a grid of letters.
In English and Ukrainian.

[Download on the App Store](https://apps.apple.com/ua/app/word-finder-guess-the-word/id6502400462)

## Features

- About 2,500 words per language in 33 categories, with new words delivered without an app update
- Timed, freeplay and review modes on 4×4, 5×5 and 6×6 grids, three difficulty levels, hints
- Daily Challenge with the same five words for everyone, streaks and a share card
- Global rating by game length and language
- My words: history in every language, missed words and dictionary lookup
- iCloud sync of progress and scores
- One-time Premium purchase, no subscriptions; free players see optional rewarded and occasional between-game ads

## Tech

Native SwiftUI (iOS 17+, Swift 6, Observation, StoreKit 2), SQLite, Firebase (Analytics, Crashlytics, Auth,
Firestore, Storage, Cloud Functions, Remote Config, App Check) and Google AdMob with consent through UMP.

## Getting started

Open `WordFinderApp.xcodeproj` and run the **WordFinder** scheme. Run the tests with `⌘U`, or:

```bash
xcodebuild -project WordFinderApp.xcodeproj -scheme WordFinder -destination 'platform=iOS Simulator,name=iPhone 17 Pro' test
```

- The scheme uses `WordFinder.storekit` for local purchases. If prices don't show, select that file under
  Edit Scheme → Run → Options → StoreKit Configuration.
- Firebase is optional for local runs: without `WordFinder/Resources/GoogleService-Info.plist` the app uses
  no-op services. See [Docs/Firebase.md](Docs/Firebase.md).
- Debug builds only use Google's test ads. See [Docs/AdMob.md](Docs/AdMob.md).

## Words

The CSV files in `Content/` are the source of truth; `Words.db` is generated from them:

```bash
python3 Tools/wordgen/wordgen.py build
```

```bash
python3 Tools/wordgen/wordgen.py verify
```

Publishing word packs and daily puzzles is described in [Tools/wordgen/README.md](Tools/wordgen/README.md).

## Repository

| Folder | Contents |
|---|---|
| `WordFinder/` | the app: core logic, data, store, services, SwiftUI screens, resources |
| `WordFinderTests/` | unit tests |
| `Content/` | words, clues and categories ([attribution](Content/ATTRIBUTION.md)) |
| `Tools/` | content build and publishing, leaderboard seeding |
| `functions/`, `firebase/` | Cloud Functions, security rules and their tests |
| `Docs/` | Firebase and AdMob setup |
| `Design/` | app icon sources |

Working notes, invariants and open release tasks are in [CLAUDE.md](CLAUDE.md).

## Upgrading from 1.x

Version 2.0 replaces the .NET MAUI app (which also built the Android app; its source is in the git history).
It keeps the same bundle ID and product ID, so existing players keep their Premium purchase, settings,
scores and word progress. Before a release, install the App Store build, play a few games, then install the
new build over it.
