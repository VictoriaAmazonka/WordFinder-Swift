# WordFinder: notes for Claude

A word puzzle for iPhone/iPad: read a clue, find the hidden word as a connected path in a letter grid (4×4, 5×5, 6×6).
English and Ukrainian. Version 2.x is a native SwiftUI rewrite of the .NET MAUI app (MAUI source is in git history
before commit `dc61767`).

- iOS 17+, SwiftUI, Observation, StoreKit 2, Swift 6. Packages (SPM): `firebase-ios-sdk` 13.x, Google Mobile Ads 13.x, UMP 3.x.
- Firebase stays off unless `GoogleService-Info.plist` is in `WordFinder/Resources/` (gitignored). Setup: `Docs/Firebase.md`.
- AdMob: `Docs/AdMob.md`. Real ad IDs only in the Release build settings.
- Bundle ID `com.seniuk.wordfinder`, one non-consumable `com.seniuk.wordfinder.premium`.
- `main` is the main branch.

## Commands

```bash
xcodebuild -project WordFinderApp.xcodeproj -scheme WordFinder -destination 'platform=iOS Simulator,name=iPhone 17 Pro' test
python3 Tools/wordgen/wordgen.py check|build|verify|stats   # publish, daily: need the venv (Tools/wordgen/README.md)
python3 -m unittest discover -s Tools/wordgen -p 'test_*.py'
cd functions && npm test                                    # emulator and rules tests: Docs/Firebase.md
```

The scheme uses `WordFinder.storekit` for local purchases.

DEBUG launch arguments (`xcrun simctl launch`; details in `Features/Shell/DebugLaunch.swift`):
- `-wfScreen home|daily|dailyGame|words|me|categories|game|outOfHints|extraTime|trackingExplainer|gameOver|paywall|howToPlay|leaderboard`
  (add `-IsFirstGame '<false/>'` to skip How to play). `-wfScreen` runs never touch the developer's iCloud.
- State: `-wfGameState midWord|hint|solved`, `-wfWord <word>` (deals that word), `-wfGrid 4|5|6`, `-wfDaily fresh|done|streak`, `-wfWords demo` (writes to the
  simulator database), `-wfNewWords N`, `-wfLeaderboardMode timed2|timed5|timed10`, `-wfFakeLeaderboard YES`,
  `-wfFakeAds YES` (with `-Ads.Holdout '<false/>'`), `-wfPaywallSource <raw>`.
- Player: `-IsPro '<true/>' -IsFounder '<true/>'`, `-Language 0|1`, `-AppleLanguages '(uk)' -AppleLocale uk_UA`.

## Layout

| Folder | Contents |
|---|---|
| `WordFinder/Core` | UI-free logic: `Grid`, `Game` (`GameEngine`, `HintPolicy`, `GameTimer`), `Daily`, `Models`, `Onboarding` (`PracticeRound`), `Sync` (merge rules) |
| `WordFinder/Data` | SQLite wrapper, `GameRepository`, `Migrations` (schema v5), content sync, legacy import, `ContentPack` |
| `WordFinder/Store` | `StoreService`, `FounderStatus`, `PaywallTriggers` |
| `WordFinder/Services` | settings, feedback, analytics, remote content; `Sync`, `Daily`, `Ads`, `Leaderboard`, `Firebase` |
| `WordFinder/Features` | SwiftUI screens; `Common` is the design system |
| `WordFinder/App` | app entry, `AppModel`, strings per area (`L10n+<Area>.swift`) |
| `Config` | entitlements (iCloud key-value), extra Info.plist keys (ads) |
| `Content` | source of truth for words (CSVs, `manifest.json`) |
| `Marketing` | `AppStore.md` (store listing, en and uk), `Tools` (Swift package that captures and captions the screenshots; PNGs are gitignored) |
| `Tools` | `wordgen` (content build and publish), `seed-leaderboard` |
| `functions`, `firebase` | Cloud Functions (TypeScript, `europe-west1`), security rules, indexes |

## Rules that must not break

- **Existing players keep everything**: the Premium purchase, scores and word progress in `Library/Words.db`, and settings.
- **Stored names are never renamed**: MAUI `UserDefaults` keys (`IsPro`, `Language`, `Theme`, `Vibrate`, `Click`,
  `IsFirstGame`, `HintsLeftPerDay`, `LastUsedDay`), and every key in `AppSettings.SetupKey`, `AdPolicy.Key`,
  `DailyService.Keys`, `RemoteContentService.Keys`, `SyncService.Keys`, `SyncCodec.Key` (iCloud; a format change gets new
  `Sync.v2.*` keys and keeps reading v1), `Leaderboard.Nickname`, `Leaderboard.NicknamePrompted`.
- **Analytics and console contracts are never renamed**: `PaywallSource` and `AdPlacement` raw values, Remote Config
  `ads_enabled`, `interstitial_every_n_games`, `rewarded_daily_cap`.
- **Word IDs are stable**: progress is keyed by `Id`. Never renumber or reuse one; new words start at 1001.
- **Words are never deleted or swapped**: set `retired` in the CSV. An ID's word may only get a spelling fix, listed in
  `Content/corrections.csv`.
- **`Content/*.csv` is the source of truth**: never edit `Resources/Words.db` by hand, run `wordgen build` then `verify`.
  Use `sqlite3 -readonly`, and never commit `Words.db-shm`/`-wal`.
- **SQL uses bound parameters**; table names come only from `Language.tableSuffix`.
- **Single payment only**: one Premium purchase unlocks everything, including future words and features.
- **Premium players never start the ad SDK or send an ad request.** Debug builds only request Google's test units.
- **Sync merges only add progress**: never a rule that removes found words, scores or daily results.
- Every user-facing string is in `Localizable.xcstrings` with `en` and `uk`.
- Schema changes are a new step in `Migrations` (bump `latestVersion`) plus a test in `DatabaseTests`.
- Never commit `GoogleService-Info.plist`, service-account keys, `.firebaserc` or `.env` files.

## Code that must change in two places

- Daily pick (`DailyPicker`): `Core/Daily/DailyPuzzle.swift` and `wordgen.py` (vectors test in `DailyTests`).
- Leaderboard board ids: `functions/src/boards.ts` and `LeaderboardModels.swift`.
- `functions/data/profanity.json` and `handles.json` are the source; copy to `WordFinder/Resources/`.
- Functions region: `functions/src/index.ts` and `FirebaseLeaderboardSource.functionsRegion`.

## Behavior conventions

- `GameEngine` is synchronous and UI-free: state changes at once, `onEvent` fires synchronously, views animate from state.
  The game never imports the ad SDK (views call `app.ads`).
- The answer is one connected path: each letter is beside the last one (up, down, left, right), never diagonal, no gaps.
  Back removes the last letter, holding it clears all. Each Hint press selects the next right letter.
- Free: 5 hints a day, 2 per word, 200 words per language, 5 categories, the 5×5 grid, Easy and Medium.
  Premium: 5 hints per word with no daily limit, Hard, 4×4, 6×6, all categories, daily archive, streak freeze, no ads.
- Hint cost (timed and Daily, free and Premium): 3 s, 5 s, then 8 s per further hint on the same word
  (`HintPolicy.penaltySteps`); free in Freeplay and Review. `timeMs` includes it, `playedMs` (rate limit) doesn't.
- How to play is a practice round (two fixed words on a 3×3 board) before the first game, also opened from Me. The first
  game and its clock start after it; it never stores, scores or spends daily hints.
- Automatic paywalls go through `PaywallTriggers` (never for Premium, at most one per session).
- Founder = Premium bought before 2.x (`StoreService.founderCutoff`).
- Daily: day 1 = 2026-12-01 (local day in the app, UTC on the server). `daily/{n}` is published ahead and never rewritten
  without `--force`; publish before changing the `is_daily` pool. Only on-time results count for streak and rating.
- Word packs: one content version (`Content/manifest.json`), never lowered or reused. Publish only committed, built content.
  Packs are full and upsert by `Id`; a pack format change bumps `format` and `minAppBuild`.
- Rating: only functions write `leaderboards/**`; clients write only their own nickname. Seeds are `isSeed: true`, ids
  `seed_NNN`, and are ignored by analytics and anti-cheat. Server limits are in `functions/src/validation.ts`.
- Games extended with "+30 s" and Freeplay are not rated; review games (`mode = -3`) are never stored or rated.

## Design: "Ink & Ember"

Mockups (private canvas): https://claude.ai/artifact/QFEcwtZW7P8XhJscBn2bcL
Play tab (newer, replaces Home there): https://claude.ai/artifact/RpVkZtY31fxgKhJ5iDbFJ9
Onboarding: https://claude.ai/artifact/QJzpVejSFVAxqTXqU4AVia

- Screens use only `Ink.*` colors (`Theme.swift`), `Font.unbounded/manrope` / `.textStyle(_:)` and the shared components:
  no hex in screens. Dark-first. Fonts: Unbounded (headings, tiles, numbers), Manrope (UI).
- Ember = action, teal = hints only, gold = Premium only, success green = solved.
- Radii: tiles 16, cards 20–28, buttons 16–18. Min touch target 44 pt. Icons: SF Symbols.
- iPad and resizable windows: page content gets `.pageWidth()`, top headers `.avoidsWindowControls()`; Game and How to play take sizes from `GameLayout` and
  place clue, answer, board and controls with `GameStage` (board beside the clue when wider than tall).
  Dialogs go on the row that opens them (popovers on iPad).
- Features not built yet keep their mockup place with a "Soon" chip, or stay hidden.

### Motion (the game should always feel alive)
- All timings live in `Features/Common/Motion.swift` and `Motion+<Area>.swift`, never inline in views.
- Haptic and sound (the system keyboard click) only when a letter is touched (`FeedbackService.letterTap`):
  buttons, events and other screens are silent. Every animation has a calm Reduce Motion fallback.
- Tab pages enter section by section on every visit: give each top-level section `.pageEntrance(index)`
  (`Motion+Pages.swift`). Pushed screens keep the system slide.
- Animations never block input; none in the game loop is longer than 0.6 s. Target 60 fps on an iPhone 12.

## Status

Phases 1–9 (design system, core game and paywall, ≈2,500 words per language, remote word packs, categories and grids,
global rating, Daily Challenge, ads, My words and iCloud sync) are done in code.

Still open:
- Console and release steps: Firebase deploy (Blaze), seeding, publishing daily puzzles and word pack v3
  (`Docs/Firebase.md`); UMP message, Firebase link, Remote Config, App Privacy label (`Docs/AdMob.md`);
  enable iCloud on the App ID; Family Sharing on the Premium product.
- Placeholder: `StoreService.founderCutoff` (set to the release date). Set the App Store Connect Privacy Policy URL to
  match `PaywallLinks.privacyPolicy`.
- Checks: TestFlight runs, two-device tests (daily, sync), Instruments 60 fps.
- Content: ≈150–200 unreviewed UK clues may echo the word's root; a few legacy words to reconsider.

Next, **Phase 10** (polish and growth): light theme, themes and tile skins (Premium), widgets, App Intents, iPad layout,
accessibility pass, on-device easier clues (iOS 26+), more languages, custom word lists, friend duels.

## Release checklist

- Upgrade test: App Store build → play → install the new build over it; Premium, scores, progress intact.
- StoreKit sandbox: purchase, restore, refund, Ask to Buy.
- `en` and `uk` strings complete.
- `wordgen verify`, wordgen tests, functions, emulator and rules tests pass.
- Replace the placeholder listed under Status.
