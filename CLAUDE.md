# WordFinder: notes for Claude

A word puzzle for iPhone/iPad: read a clue, find the hidden word as a connected path in a 5×5
letter grid. English and Ukrainian. Version 2.0 is a native SwiftUI rewrite of the .NET MAUI app
(MAUI source is in git history before commit `dc61767`).

- iOS 17+, SwiftUI, Observation, StoreKit 2, Swift 6. Third-party packages: Firebase (SPM, `firebase-ios-sdk` 13.x) and, since
  Phase 8, Google Mobile Ads 13.x + Google UMP 3.x (AdMob; setup in `Docs/AdMob.md`; real IDs only in the Release build settings).
  Firebase stays off unless `GoogleService-Info.plist` is in `WordFinder/Resources/` (gitignored); setup in `Docs/Firebase.md`.
- Bundle ID `com.seniuk.wordfinder`, product ID `com.seniuk.wordfinder.premium` (one non-consumable).
- Work happens on branch `swift-rewrite`; `main` is the PR target.

## Commands

```bash
xcodebuild -project WordFinderApp.xcodeproj -scheme WordFinder -destination 'platform=iOS Simulator,name=iPhone 17 Pro' test
```

The scheme uses `WordFinder.storekit` for local purchases. If `name=iPhone 17 Pro` is not found, use `-destination 'id=<udid>'`
from `xcrun simctl list devices`.

DEBUG launch argument `-wfScreen <home|daily|words|me|classic|categories|game|outOfHints|gameOver|paywall|howToPlay|leaderboard>` opens a screen directly
(add `-IsFirstGame '<false/>'` to skip How to play) — use it with `xcrun simctl launch` for screenshots.
More DEBUG arguments: `-wfNewWords N` (Home banner, Me row), `-wfGameState midWord|hint|solved` (with `-wfScreen game`),
`-wfGrid 4|5|6` (with `-wfScreen game`; 4×4/6×6 need `-IsPro '<true/>'`), `-Language 0|1` (word language), `-wfPaywallSource <raw value>`,
`-IsPro '<true/>' -IsFounder '<true/>'` (Me with the Founder card). `-wfScreen gameOver` opens the automatic paywall after ~1.5 s.
Rating (fake boards, no Firebase needed): `-wfScreen leaderboard` (`-wfLeaderboardMode timed2|timed5|timed10`; the nickname
picker opens unless `-Leaderboard.Nickname <name>`; `-Leaderboard.NicknamePrompted NO` shows it again), `-wfFakeLeaderboard YES`
for the fake boards on other screens (Game over rank row with `-wfScreen gameOver -IsPro '<true/>'`, Me → Rating).
Daily: `-wfScreen daily` (fake daily board) or `-wfScreen dailyGame` (plays today's puzzle); `-wfDaily fresh|done|streak` fakes
a history (fresh: 4-day streak, today open; done: today 4/5 in 1:42 with the ring burst; streak: done + a freeze, add
`-IsPro '<true/>'`), also on `-wfScreen home`. Screenshots in Ukrainian: `-AppleLanguages '(uk)' -AppleLocale uk_UA -Language 1`.
Ads: `-wfFakeAds YES` (fake ad, always loaded, no SDK/consent; add `-Ads.Holdout '<false/>'`) shows the Out-of-hints video
button with `-wfScreen outOfHints`; `-wfScreen extraTime` (the "+30 s" offer), `-wfScreen trackingExplainer` (Game over + the
tracking explainer). Without `-wfFakeAds` the simulator runs the real SDK with Google's test ads and UMP's demo messages.
My words: `-wfWords demo` fills the word history in both languages (142 found, 11 missed; writes to the simulator's database) for
`-wfScreen words` / `-wfScreen me`. Any `-wfScreen` run syncs with an in-memory store, never the developer's iCloud.

## Layout

| Folder | Contents |
|---|---|
| `WordFinder/Core/Grid` | `WordFitter`, `LetterGrid`, seedable RNG (`WordFitter.swift`) |
| `WordFinder/Core/Game` | `GameEngine`, `HintPolicy`, `GameTimer` |
| `WordFinder/Core/Daily` | `DailyPuzzle.swift`: `DailyCalendar` (day numbers), `DailyPicker` (shared pick + seed), `DailyDocument`, `DailyPuzzle` (seeded boards), `DailyResult`, `DailyStreak` |
| `WordFinder/Core/Models` | `Language`, `Complexity`, `GameWord`, `GameMode`, `GameResult`, `CategorySummary`; `GameSetup.swift` (`GridSize`, `GameSetup`, `SetupLocks`, `WordFilter`); `WordProgress.swift` (`MyWord`, `MyWordCounts`) |
| `WordFinder/Core/Sync` | `SyncSnapshot.swift`: `WordProgressSnapshot`, `SyncSnapshot` (merge rules), `SyncCodec` (key-value encoding, bitsets) |
| `WordFinder/Data` | SQLite wrapper, `GameRepository`, `Migrations` (`PRAGMA user_version`, now 5), `DatabaseBootstrap`, content sync, legacy import, `ContentPack` (remote packs: decode, apply, cache) |
| `WordFinder/Store` | `StoreService` (StoreKit 2, `isFounder`, `founderCutoff`), `FounderStatus`, `PaywallTriggers` |
| `WordFinder/Services` | `AppSettings`, `FeedbackService`, `Analytics`, `RemoteContentService` (new words from Firebase) |
| `WordFinder/Services/Sync` | `SyncService` (iCloud key-value sync, `app.sync`), `CloudKeyValueStore` protocol, `AppSyncLocalData`, `InMemoryKeyValueStore` |
| `WordFinder/Services/Daily` | `DailyService` (today's puzzle, results, streak and freeze, reminders), `DailyReminders` (plan + `UNUserNotificationCenter`) |
| `WordFinder/Services/Ads` | `AdService` (SDK boundary) + consent/tracking/config protocols, `AdPolicy` (pacing, caps, holdout), `AdsController` (`app.ads`), `AdMobAdService` (+ `UMPConsentProvider`, `SystemTrackingAuthorizer`, DEBUG `DebugAdService`) |
| `Config/WordFinder.entitlements` | iCloud key-value store (`com.apple.developer.ubiquity-kvstore-identifier`) |
| `Config/WordFinder-Info.plist` | Info.plist keys merged into the generated one: `GADApplicationIdentifier`, ad unit IDs (from `ADMOB_*` build settings), `SKAdNetworkItems` |
| `WordFinder/Services/Leaderboard` | `LeaderboardService` (submit, boards, nickname, delete), `LeaderboardSource` protocol and models, `NicknamePolicy` (format + EN/UK profanity), `DebugLeaderboardSource` (DEBUG fake boards) |
| `WordFinder/Features` | SwiftUI screens: `Shell` (custom tab bar, `-wfScreen`), Home, Categories, Game, GameOver, Paywall, Me, Daily (screen, share card, archive and daily board sheets), Ads ("+30 s" offer, tracking explainer), Words, HowToPlay, Leaderboard (board sheet, nickname picker, Game over rank row) |
| `WordFinder/Features/Common` | Design system: `Theme.swift` (`Ink.*` tokens), `Typography.swift`, `Motion.swift` (+ `Motion+GameOver.swift`, `Motion+Paywall.swift`, `Motion+Categories.swift`, `Motion+Leaderboard.swift`, `Motion+Daily.swift`), `Components/`, `DesignSystemGallery.swift` |
| `WordFinder/Services/Firebase` | `FirebaseBootstrap`, `FirebaseAnalyticsService`, `AuthService` (anonymous), `FirebaseContentSource` (word packs), `FirebaseLeaderboardSource` (boards, nickname, callables over HTTPS), `FirebaseDailySource` (`daily/{n}`), `FirebaseAdConfigSource` (Remote Config ad switches) |
| `WordFinder/Resources` | `Words.db`, sounds, assets, `Localizable.xcstrings` (en, uk), `Profanity.json` + `Handles.json` (copies of `functions/data/`) |
| `WordFinderTests` | WordFitter, GameEngine, GameSetup (locks, filters, grid sizes), HintPolicy/Timer, Database, Analytics, PaywallTriggers, FounderStatus, GameOverSummary, AppSettings, RemoteContent, Leaderboard, Daily, Ads, WordProgress (history, review, sync) tests |
| `Content` | Word content source of truth: `en.csv`, `uk.csv`, `categories.csv` (33 shared categories), `corrections.csv`, `manifest.json`, `ATTRIBUTION.md` |
| `Tools/wordgen` | `wordgen.py` (Python stdlib, not shipped): `check`, `build`, `verify`, `stats`, `publish`, `daily` (Admin SDK in a venv, `requirements.txt`); tests `test_wordgen.py` |
| `firebase/`, `firebase.json` | Firestore and Storage security rules, Firestore indexes, emulator rules tests (`firebase/tests`) |
| `functions/` | Cloud Functions (TypeScript, firebase-functions 6.x, `europe-west1`): `submitScore` (timed and daily), `deletePlayerData`, `onPlayerWritten`, `refreshSeeds`; `seed-config.json`, `data/` (profanity, handles); unit + emulator tests (`npm test`) |
| `Tools/seed-leaderboard` | `seed_leaderboard.py` (seeded results, `--dry-run`; Admin SDK in a venv for a real run), `test_seed_leaderboard.py` |
| `Design/AppIcon` | App icon generator (`swift Design/AppIcon/make_icon.swift`), SVG sources, candidates; chosen icon B (light/dark/tinted) |

## Rules that must not break

- **Existing players keep everything**: the Premium purchase (StoreKit 2 entitlements), scores and
  word progress in `Library/Words.db`, and the MAUI `UserDefaults` keys (`IsPro`, `Language`,
  `Theme`, `Vibrate`, `Click`, `IsFirstGame`, `HintsLeftPerDay`, `LastUsedDay`). Never rename these.
- **Word IDs are stable.** Progress (`IsPlayed`, `IsAnswered`) is keyed by `Id`. Never renumber or reuse an
  ID; new words get new IDs (1001 and up). Content updates upsert by `Id` and never reset progress.
- **Words are never deleted or swapped.** To take a word out of play, set `retired` in the CSV (the row
  stays for progress, `IsRetired = 1`, never dealt or counted). An existing ID may only get a spelling fix of
  the same word (typo, Russianism), listed in `Content/corrections.csv`; a different word needs a new ID.
- **`Content/*.csv` is the source of truth for words.** Never edit `Resources/Words.db` by hand: run
  `python3 Tools/wordgen/wordgen.py build` (then `verify`). Reading the db with `sqlite3` leaves
  `Words.db-shm`/`-wal` files: use `sqlite3 -readonly` and never commit those files.
- **SQL uses bound parameters.** Table names come only from `Language.tableSuffix`.
- **Single payment only.** One Premium purchase unlocks everything, including all future words,
  languages and features. No subscriptions, consumables or paid word packs.
- Every user-facing string goes in `Localizable.xcstrings` with both `en` and `uk`.
- Schema changes are a new step in `Migrations` (bump `latestVersion`) plus a test in `DatabaseTests`.
- Never commit `GoogleService-Info.plist`, Firebase service-account keys, `.firebaserc` or `.env` files.
- **Remote word packs** (Phase 4) carry one content version: `Content/manifest.json` "version", also written to the
  bundled `Resources/ContentVersion.json` by `wordgen build`. Publish only committed, built content
  (`wordgen publish --dry-run`, then `publish`); never lower or reuse a version. Packs are full (every row of a
  language) and applied by `ContentPackApplier`: upsert by `Id`, progress untouched, nothing deleted, an id may
  change its word only through `corrections.csv`. A pack format change bumps `format` and `minAppBuild`.
  `RemoteContentService.Keys` (`RemoteContentVersion`, `RemoteContentLastCheck`, `RemoteContentHistory`,
  `RemoteContentBanner`) are stored `UserDefaults` keys: never rename them.
- **Global rating** (Phase 6): clients never write `leaderboards/**` (rules deny; only functions write entries) and write only
  their own `players/{uid}` nickname. Board ids `{mode}-{lang}-all` / `{mode}-{lang}-week-YYYY-WW` (ISO week, UTC) and
  `daily-{n}-{lang}` are shared by `functions/src/boards.ts` and `LeaderboardModels.swift`: change both. Seeds are `isSeed: true`
  with ids `seed_NNN` and never reach Analytics or anti-cheat. `UserDefaults` keys `Leaderboard.Nickname` and
  `Leaderboard.NicknamePrompted` are stored: never rename them. `functions/data/profanity.json` and `handles.json` are the
  source; copy them to `WordFinder/Resources/` (a functions test checks). Deploy needs the Blaze plan (`Docs/Firebase.md`).
- **Daily Challenge** (Phase 7): day `n` = 1 on 2026-12-01 (local day in the app, UTC on the server). The pick (`DailyPicker`:
  SplitMix64 shuffle of the `is_daily` pool, five per day, seed from `n`) is implemented in both `DailyPuzzle.swift` and
  `wordgen.py` (`daily`): change both (the vectors test in `DailyTests` checks them). `daily/{n}` docs are published ahead,
  never rewritten without `--force`; publish before changing the pool (a pool change reshuffles unpublished days).
  `UserDefaults` keys `Daily.Results`, `Daily.Frozen`, `Daily.Published`, `Daily.Reminder`, `Daily.PermissionAsked`
  (`DailyService.Keys`) are stored: never rename them. Boards are `daily-{n}-{lang}`: one per day and word language (each language has its own five words).
- **Ads** (Phase 8): Premium players never start the ad SDK or send an ad request (`AdsController` checks `isPro` on every
  call and waits for StoreKit's first entitlement check). Real AdMob IDs (App ID, rewarded and interstitial units) live only in the
  Release build settings; Debug uses Google's test App ID and DEBUG code always requests the test units (never real ads in development). `UserDefaults` keys `Ads.Holdout`, `Ads.GamesFinished`, `Ads.GamesSinceInterstitial`,
  `Ads.LastInterstitialAt`, `Ads.RewardedHints`, `Ads.RewardedHintsDate`, `Ads.TrackingAsked` (`AdPolicy.Key`) are stored:
  never rename them. `AdPlacement` raw values (`out_of_hints`, `extra_time`, `between_games`) and the Remote Config names
  `ads_enabled`, `interstitial_every_n_games`, `rewarded_daily_cap` are analytics/console contracts: never rename them.
- **iCloud sync** (Phase 9): merges only ever add progress (unions, maxima, minima; see `SyncSnapshot.swift`); never write a
  rule that removes found words, scores or daily results. The `UserDefaults` key `Sync.Enabled` (`SyncService.Keys`) and the
  iCloud key-value keys `Sync.v1.Words.0`, `Sync.v1.Words.1`, `Sync.v1.Scores`, `Sync.v1.Daily` (`SyncCodec.Key`) are stored:
  never rename them; a format change gets new `Sync.v2.*` keys and keeps reading v1. Word history lives in `WordProgress{suffix}`
  and `ProgressCycle` (schema v5), never in the content tables. `GameMode.review` (`storedDuration` -3) is never stored or rated.
- **Game setup** (Phase 5) is stored under `GameSetup.Category` (absent = all words), `GameSetup.Difficulty`,
  `GameSetup.Grid` and `GameSetup.LastMode` (`AppSettings.SetupKey`): never rename them.

## Design: "Ink & Ember"

Mockups (9 screens, private canvas): https://claude.ai/artifact/QFEcwtZW7P8XhJscBn2bcL
Home, Game, Out-of-hints sheet, Game over/new best, Paywall, Categories & difficulty, Daily
Challenge, My words, Me (Premium owner).

| Token | Value | Use |
|---|---|---|
| background | `#0E1621` | screens (dark-first; light theme derived later) |
| surface / surface2 | `#172231` / `#1F2D3F` | cards / tiles |
| border, track | `#2A3A4F`, `#2F4058` | outlines, progress tracks |
| text / muted | `#F2F5F8` / `#9AABBF` | |
| ember (action) | `#FF8F5E`, text on it `#1A0E08` | primary buttons, selected tiles, active tab |
| teal (help) | `#5CC6D6`, bg `#14303A` | hints only |
| gold (Premium) | `#FFC857`, text on it `#1F1604`, card `#221D14` / border `#5C4A22` | Premium only, never elsewhere |
| success | `#5BD69B`, bg `#133227` | solved words, stars |

Fonts: **Unbounded** (headings, tiles, numbers) and **Manrope** (UI). Both OFL, both Cyrillic; variable fonts in
`Resources/Fonts` with their licenses, registered at launch (`Typography.registerFonts()`).
Screens use only `Ink.*` colors, `Font.unbounded/manrope` / `.textStyle(_:)` and the shared components — no hex in screens.
Features from later phases keep their mockup place with a "Soon" chip (entry points) or are hidden (data we don't have).
Radii: tiles 16, cards 20–28, buttons 16–18. Min touch target 44 pt. Icons: SF Symbols.

### Motion (the game should always feel alive)
Keep motion in one place: `Features/Common/Motion.swift` (shared springs, durations,
`PhaseAnimator`/`keyframeAnimator` helpers). Every animation pairs with a haptic and/or sound from
`FeedbackService`, and has a calm fallback when **Reduce Motion** is on (fade or no motion instead
of movement/scale; confetti off).

| Moment | Animation | Feel |
|---|---|---|
| New word | tiles drop in row by row with a stagger (~25 ms each), clue fades up | spring 0.35 s, light tick |
| Tap/swipe a tile | tile pops (scale 1.0→1.08→1.0), turns ember; letter flies into its answer slot | `.snappy`, selection haptic + tap sound |
| Path line | line between selected tiles draws itself (`trim` animation) and follows the finger while swiping | 0.15 s |
| Undo / clear | last tile shrinks back, slot letter falls out | 0.2 s |
| Correct word | tiles flip to green in path order (wave), word bounces, "+1" floats to the score, score counter rolls (`contentTransition(.numericText())`) | success haptic + sound |
| Wrong word | answer row shakes (existing `ShakeEffect`), tiles flash briefly | error haptic |
| Hint | target tile pulses with a teal glow 2×; "−5 s" chip slides up from the timer and fades | soft haptic |
| Timer | bar shrinks smoothly; last 10 s turns ember and pulses each second | tick haptic in last 5 s |
| Skip | grid slides out left, new grid slides in from the right | 0.3 s |
| Game over / new best | score counts up from 0, "New best" badge stamps in, confetti burst | heavy haptic |
| Streak / Daily | flame flickers on Home; finished day dot fills with a ring burst; share card blocks pop in | success haptic on the burst |
| Paywall | gold tiles "BUY ONCE" assemble on appear; buy button has a slow shimmer | no motion loop when Reduce Motion is on |
| Screen changes | `matchedGeometryEffect` from a Home mode card into the Game header; sheets use system springs | |

Motion code lives in `Motion.swift`; a screen with many effects of its own gets `Motion+<Area>.swift`
(`extension Motion` constants + modifiers), never inline timings in views.

Rules: 60/120 fps on an iPhone 12 (profile with Instruments before release); animations never
block input (the next tap is accepted during an animation); no animation longer than 0.6 s in
the game loop; `GameEngine` stays UI-free (views react to its state changes, the engine never waits on animations).

## Implementation plan

Each phase ends with green tests, a TestFlight build and the listed "done when". Phases 1–2
are sequential; Phase 3 (content) runs alongside Phase 2; Phases 6–9 can run in parallel once 4 is done.

| # | Phase | Release |
|---|---|---|
| 1 | Foundations (design system, tab bar, Firebase, analytics) | internal |
| 2 | Core game and conversion (new Game, paywall, triggers) | 2.1 |
| 3 | Fill the words database (≈2,500 words per language) | ships with 2.1/2.2 |
| 4 | Remote word updates via Firebase | 2.2 |
| 5 | Categories, difficulty, grid sizes | 2.2 |
| 6 | Global rating with seeded starting results | 2.3 |
| 7 | Daily Challenge and streaks (done in code) | 2.3 |
| 8 | Rewarded and interstitial ads | 2.4 |
| 9 | Learning mode, Me screen, iCloud sync | 2.5 |
| 10 | Polish and growth | 2.6+ |

### Phase 1: Foundations (≈1 week) — done (needs `GoogleService-Info.plist` and a real privacy URL)
- `Theme.swift` → design tokens above; bundle Unbounded + Manrope; reusable `PrimaryButton`,
  `PremiumButton`, `Card`, `Tile`, `Chip`, `SegmentedPicker`, `BottomSheet`.
- Root `TabView`: Play, Daily, Words, Me (Daily/Words can show "coming soon" until their phases).
- Add Firebase via SPM using the **existing Firebase account** (new iOS app entry for
  `com.seniuk.wordfinder`): `FirebaseCore`, `FirebaseAnalytics`, `FirebaseCrashlytics`,
  `FirebaseAuth`, `FirebaseFirestore`, `FirebaseAppCheck` (App Attest), `FirebaseStorage`.
  Keep `GoogleService-Info.plist` out of git (add it to `.gitignore`; CI injects it).
- Implement `AnalyticsService` on Firebase Analytics (events already defined in `Analytics.swift`).
- Anonymous Firebase Auth on first launch (needed by Phases 4 and 6).
- Update the App Privacy label (analytics, crash data, gameplay identifiers).
- **Done when:** every existing screen uses the new tokens, events show in Firebase DebugView, no
  regressions in upgrade-from-1.x test.

### Phase 2: Core game and conversion (≈2 weeks) → release 2.1 — done (Instruments 60 fps check and the real `founderCutoff` date still open)
Conventions from Phase 2:
- `GameEngine` is synchronous: actions change state at once, `onEvent` fires synchronously, no busy flag or sleeps;
  views animate from state (`wordSerial`, `selectedPath`, `hintedTile`) and event snapshots (`WordOutcome`).
- Hints: free 5/day and 2/word, Premium 5/word with no daily limit; at least 1 per word while daily hints remain;
  the daily count can reach 0, which opens the Out-of-hints sheet (stored `HintsLeftPerDay` > 5 reads as 5).
  A hint highlights the next tile (teal dashed); stars per word: 0 hints 3★, 1 hint 2★, 2+ 1★ (`RoundWord.stars`).
- Automatic paywalls go through `PaywallTriggers` (never for Premium, at most one per session; rules in its doc comment).
  `PaywallSource` raw values are analytics parameters: never rename them.
- Founder = Premium bought before 2.x: legacy `IsPro` already set on the first 2.x launch, or a purchase whose
  `originalPurchaseDate` is before `StoreService.founderCutoff` (placeholder 2027-01-01: set it to the 2.x release date).
- New players' word language follows the app's UI language until they choose one (`AppSettings.initialLanguage`).
- Each area keeps its strings in `App/L10n+<Area>.swift` with `String(localized:defaultValue:)` and keys prefixed by area.
- Game screen per mockup: answer slots, path line between selected tiles, **swipe-to-select**
  along adjacent tiles (tap still works), timer bar, "−5 s" penalty chip, Clear/Hint/Skip.
- New hint type "highlight next tile" (teal dashed outline). Stars per word (0 hints = 3★).
- All game animations from the **Motion** table (new word, tap, path line, correct/wrong, hint,
  timer, skip, game over) with matching haptics/sounds and Reduce Motion fallbacks.
  Remaining rows (streak, paywall, screen transitions) land with their screens.
- Out-of-hints bottom sheet with Premium offer (show `product.displayPrice`). The "watch a
  video" button stays hidden until Phase 8.
- Game over: new-best state with confetti + haptic, stats, words of the round, share button.
- Paywall per mockup (Free vs Premium table, price, Restore, Terms, Privacy, Family Sharing).
  Triggers: out of hints, new best, 50/80/100 % of free words, locked category/difficulty, soft
  paywall on 3rd session. Log `paywall_shown(source)` for each.
- Free tier: 5 hints/day (was 20), 2 per word (was 3); always at least 1. Clamp the stored
  `HintsLeftPerDay` for existing players. Existing buyers get a "Founder" badge.
- **Done when:** paywall-view → purchase is measurable per source in Analytics, and a 5-minute
  game holds 60 fps with no dropped taps during animations (Instruments, iPhone 12 or older).

### Phase 3: Fill the words database (≈2–3 weeks, content work runs in parallel with Phase 2) — done (`81ed7ba`)
Result: 2,570 EN / 2,556 UK live words, 200 free each, 33 shared categories (70–94 words each),
≈29/40/31 % easy/medium/hard; schema v3 also adds `IsRetired`. All content written in-house (no external
word lists). Open: ≈150–200 unreviewed UK clues may echo the word's root (checker can't catch it), and
a few legacy words to reconsider (кальмар, суховій, фікція, камізелька, тимпан).

Commands:
```bash
python3 Tools/wordgen/wordgen.py check    # validate Content/*.csv (exit 1 on errors)
python3 Tools/wordgen/wordgen.py build    # check, then write Resources/Words.db + Content/manifest.json
python3 Tools/wordgen/wordgen.py verify   # CI: Words.db and manifest match the CSVs
python3 Tools/wordgen/wordgen.py stats    # counts per language, category and difficulty
```
Original plan:
Goal: from 683 to **about 2,500 words per language** (EN and UA), at least 50–80 words per
category, about 30 categories, mix 30 % Easy / 40 % Medium / 30 % Hard, **200 free words** per language.
- Schema v3 (`Migrations`): add `EasierClue TEXT`, `Translation TEXT` (word in the other language,
  for learning mode), `AddedInVersion INTEGER`, `IsDaily INTEGER` (reserved for the Daily pool).
- Content repo folder `Content/` (source of truth, reviewed in PRs): `en.csv`, `uk.csv`,
  `categories.csv` with `id, word, clue, easier_clue, translation, category, complexity, is_pro`.
  Keep existing IDs 1–683; new IDs start at 1001 per language.
- Generation tool `Tools/wordgen/` (script, not shipped): word candidates per category from open
  word lists (English WordNet; Wiktionary for UA, CC BY-SA, so rewrite clues and keep attribution),
  then an LLM writes `clue` and `easier_clue` (max 12 words; never the word, its root or a translation;
  no letter counts; family-friendly).
- Automatic checks before a row is accepted: word length 4–10 for 5×5 (longer words are tagged for
  6×6), only letters of the language's alphabet, no duplicates across the table, clue does not
  contain the word or its first 4–5 letters, clue length limit, every category ≥ 50 words.
- Human review: all Ukrainian rows in categories that had 1–3 words ("Містика", "Бізнес",
  "Історія"), plus a random 10 % of the rest. Fix or merge thin UA categories.
- Build step `Tools/wordgen build` → regenerates `Resources/Words.db` from the CSVs and a
  `Content/manifest.json` (version, counts per language/category, SHA-256).
- Choose which 200 words per language are free (mostly Easy/Medium, spread across 5 free categories).
- **Done when:** bundled `Words.db` has ≈2,500 words per language, all checks pass in CI,
  `DatabaseTests` cover the v3 migration and that upgrading keeps progress for IDs 1–683.

### Phase 4: Remote word updates via Firebase (≈1 week) — done in code (needs the console steps in `Docs/Firebase.md` → "Publishing words")
Result: full packs per language `content/{lang}/v{N}.json` (~0.65 MB en, ~0.8 MB uk, compact JSON, rows with the CSV
columns plus categories and corrections) and the Firestore doc `content/manifest`; `RemoteContentService` behind the
`RemoteContentSource` protocol (fakes in `RemoteContentTests`), checks on launch/foreground at most once every 7 days (every
time in DEBUG), caches verified packs in `Library/RemoteContent` and re-applies them after a bundled sync with older
words. The bundled sync now also runs when `ContentVersion.json` changes, not only the build number. Home banner,
Me "N new words added this month, included", `content_updated` event. DEBUG: `-wfNewWords N` fakes a pack.
Rules tests run on the emulators (`Docs/Firebase.md`). Open: the user's console steps and the TestFlight check.
Original plan:
- Firebase Storage holds versioned packs `content/{lang}/v{N}.json` (or `.sqlite`); Firestore doc
  `content/manifest` holds `{version, minAppBuild, packs: [{lang, path, sha256, count}]}`.
- `RemoteContentService`: on launch/foreground (at most once every 7 days), read the manifest, download
  newer packs, verify SHA-256, upsert by `Id` through the existing content sync (never touch
  `IsPlayed`/`IsAnswered`), store the applied version in `UserDefaults`. Offline: no-op.
- "New words added" banner on Home; Me screen shows "N new words this month, included".
- `Tools/wordgen publish` uploads a pack + manifest with the Firebase Admin SDK (service-account key
  stays local, never in git). Firestore/Storage rules: public read of `content/**`, no client writes.
- **Done when:** publishing 150 words from the tool reaches a TestFlight build without an app update.

### Phase 5: Categories, difficulty, grid sizes (≈1 week) → release 2.2 — done
Result: Categories & difficulty screen (`Features/Categories`, `Route.categories`, Home "Categories & difficulty" link and a
setup row in the Classic sheet); 4×4 / 5×5 / 6×6 boards; schema v4 adds `IsFree` to the category tables. Open: the
mockup's "Survival"/"Multi-word" cards stay "Soon".
Conventions from Phase 5:
- `GameSetup` (category or all words, difficulty, grid) is the player's choice for every Quick play game; default
  `.standard` = all words, Medium, 5×5. `SetupLocks.effective(_:)` puts options that are locked again (refund) back to
  standard before a game; the stored choice is not rewritten.
- Premium: Hard, 4×4, 6×6 and every category except the 5 with `is_free = 1` in `Content/categories.csv` (`wordgen check`
  requires exactly 5). Free players are dealt free words only (`IsPro = 0`), also in "All words"; ≈60 % of the 200 free
  words are in the free categories, the rest (1.x free words) stay reachable through "All words".
- Locked taps go through `PaywallTriggers.lockedContent(_:)` with `.lockedCategory`, `.lockedDifficulty` or `.lockedGrid`
  (`locked_grid`, new) and log `locked_option_tapped(kind, value)`; every game logs `game_setup(category, difficulty, grid)`.
- Dealing: `WordFilter` (Premium access, category, difficulty, max length = tiles on the board, but 10 letters on 4×4). When the exact choice
  runs out the engine widens it (`WordFilter.fallbacks`): any difficulty in the category, then the difficulty in all
  categories, then all words; Premium access and board size never widen. Only then are skipped words reset.
- `GameEngine(setup:)` owns `gridSize`; `makeBoard` gets the side; `areAdjacent(_:_:size:)` takes it. Board tiles:
  4×4 72 pt, 5×5 60 pt (mockup), 6×6 52 pt with a 6 pt gap (`GameBoard.layout(for:)`).
- Category names follow the word language (they come from the word tables), like the Game chip.
Original plan:
- Categories & difficulty screen per mockup; filters in `GameRepository` (category, complexity).
- `WordFitter` for 4×4 and 6×6 (`GameEngine.gridSize` becomes a parameter). Hard, 4×4, 6×6 and
  25 of 30 categories are Premium; tapping a locked one opens the paywall.
- **Done when:** every combination produces a solvable grid in `WordFitterTests` (seeded, 1,000 runs).

### Phase 6: Global rating (leaderboards) (≈2 weeks) — done in code (needs Blaze, deploy and seeding: `Docs/Firebase.md` → "Global rating")
Result: `functions/` (TypeScript): callables `submitScore` and `deletePlayerData` (auth + App Check enforced), a
`players/{uid}` trigger that copies the filtered nickname to entries, and a daily `refreshSeeds`; `Tools/seed-leaderboard`
plans identical seeds. Firestore rules: boards readable by signed-in players, no client writes; players may write only
their own nickname. App: `LeaderboardService` behind `LeaderboardSource`, rating sheet (game length, week/all time, EN/UA,
top 50, pinned "You · #128 of 3,402" from `count()` queries), nickname picker on the first visit, Game over rank row,
Home trophy button, Me → Rating (open, nickname, Delete my rating data). Open: Game Center mirroring (optional), country
codes (not stored), daily boards and their 25 seeds (Phase 7), survival boards (when Survival ships).
Conventions from Phase 6:
- The app submits after every timed game with ≥ 1 word when Firebase is on and the device is online (`NetworkStatus`);
  offline results are dropped, never queued. Freeplay is not rated. `timeMs` = played seconds × 1000.
- The callables are called over HTTPS with the ID token and App Check token (callable protocol), not the FirebaseFunctions
  package; region `europe-west1` in both `functions/src/index.ts` and `FirebaseLeaderboardSource.functionsRegion`.
- Server checks (`functions/src/validation.ts`): ≤ mode seconds / 6 words, time ≤ mode + 5 s and ≥ 6 s per word, jump
  ≤ 2× own best + 8, next result ≥ 90 % of its played time after the last, ≤ 30 an hour; best only (score, then time).
- Ranks: 1 + count(score > mine), ties share a rank; seeds count until a board has 100 real entries, then the board doc's
  `seedsHidden` makes everyone query `isSeed == false` (composite index in `firebase/firestore.indexes.json`).
- Nickname: 3–16 Latin/Cyrillic letters, digits, space, `_ - . '` ’, ≥ 2 letters, not profane (EN/UK lists, look-alike
  letters folded, repeats collapsed; roots match anywhere, short words only as whole words). Before a player picks one,
  boards show a generated handle from their uid. The sheet opens by itself once (`Leaderboard.NicknamePrompted`).
- The rating sheet is presented from `Router.leaderboard` (`LeaderboardRequest`: mode, period, source) over the whole app,
  like the paywall. Analytics: `leaderboard_viewed(mode, period, source)`, `score_submitted(mode, accepted)`,
  `nickname_set`, `rating_data_deleted`.
- Strings in `App/L10n+Leaderboard.swift` (`Leaderboard.*`).
Original plan:
- Boards per **mode × language × period**: `timed2|timed5|timed10|survival` × `en|uk` ×
  `all|week-YYYY-WW`, plus `daily-{n}-{lang}` (fastest time for the Daily Challenge, Phase 7).
- Firestore: `players/{uid}` `{nickname, createdAt, countryCode?}`;
  `leaderboards/{boardId}/entries/{uid}` `{nickname, score, timeMs, updatedAt, isSeed}`.
  Clients **cannot write** entries (rules deny); only the HTTPS Cloud Function `submitScore` does.
  (Cloud Functions need the Blaze plan on the existing account.)
- `submitScore` checks App Check + auth, rejects impossible results (e.g. more words than
  mode seconds / 6, score jumps), keeps the best per player, rate-limits.
- Rank: top 50 by `score desc`; the player's own rank with a Firestore `count()` query
  (`score > mine`). Show "You · #128 of 3,402" pinned at the bottom of the list.
- Nickname picker (unique-ish, profanity filter, EN + UA lists) on first leaderboard visit.
  "Delete my rating data" in Me (Apple account-deletion rule 5.1.1(v)) deletes `players/{uid}` and entries.
- **Seeded starting results** so the first players are not alone:
  - `Tools/seed-leaderboard` (Admin SDK) and a scheduled function create seed entries with
    `isSeed: true`: about 150 per all-time board, 40 per weekly board (regenerated each week),
    25 per daily board.
  - Realistic nicknames from EN and UA name/handle lists; scores from a log-normal distribution
    per mode (start: 2 min median 4, 5 min median 8, 10 min median 15) with
    `updatedAt` spread over the past weeks. Seeds stay **beatable**: cap at about the 90th percentile,
    so a good real player can reach #1.
  - Seeds retire as real players arrive: once a board has ≥ 100 real entries, hide seeds
    (`isSeed == false` filter) and stop generating them. Analytics and anti-cheat ignore seeds.
  - Recalibrate the distributions from real `game_finished` data after 2–4 weeks.
- Optional: mirror scores to Game Center for achievements only (rating stays in Firebase).
- **Done when:** a fresh install sees a full board with itself ranked among seeds; rules tests
  (Firebase emulator) prove clients can't write entries.

### Phase 7: Daily Challenge and streaks (≈1.5 weeks) → release 2.3 — done in code (needs deploy and publishing: `Docs/Firebase.md` → "Daily Challenge")
Result: `is_daily` pool (live Premium easy/medium words of 4–8 letters: 1,324 EN / 1,338 UK; content version 3);
`wordgen daily` publishes `daily/{n}` (`{number, date, seed, grid, words: {en, uk}, contentVersion}`) days ahead; the app
reads it (signed in, 4 s timeout, cached) or falls back to the same pick from the bundled pool. Daily game: five fixed words
on seeded 5×5 boards (`GameEngine(daily:)`, `GameMode.daily(number:)`), clock counts up, a hint adds 5 s, never written to
the score tables, words not marked played. Daily tab per mockup (share card via `ImageRenderer` + `ShareLink`, no
spoilers; "This week" dots with the ring burst; archive: yesterday free, earlier days Premium via
`PaywallTriggers.lockedContent(.dailyArchive)`), today's rating row and the `daily-{n}-{lang}` board sheet; Home hero plays today
and shows the streak chip (flame flicker). Streak = consecutive on-time days; Premium freezes one missed day a week
(applied automatically on the next open). Local reminders ("Daily is ready" 9:00, "Keep your N-day streak" 20:00), asked
after the 2nd daily, Me → Daily reminder switch. Server: `submitScore` accepts `mode: "daily"`; seeds for today's and
tomorrow's boards; rules allow signed-in reads of `daily/**`. Open: deploy rules, indexes and functions, publish days
(and `wordgen publish` v3 so installed packs get `IsDaily`), TestFlight check on two devices.
Conventions from Phase 7:
- Only on-time results (the puzzle of the day, or yesterday's finished ≤ 10 min after midnight) count for the streak
  and go to `daily-{n}-{lang}` (the language of the words played); the first on-time result stays. Archive plays are stored but never rated.
- Daily board order: words solved desc, then `timeMs` asc; rank = 1 + more words + same words in less time; plausible
  1–5 words, ≥ 3 s per word, ≤ 1 h, `n` within UTC today −2…+1, and a published `daily/{n}` must have words for the
  result's `lang`. One result per player per board; 25 seeds per board (both languages).
- Plural counts in strings use `L10n.pluralForm` with `.One/.Few/.Many` keys (no stringsdict). Strings in `App/L10n+Daily.swift`.
- Analytics: `daily_started(number, source, archive)`, `daily_finished(number, solved, seconds, on_time)`, `daily_shared`,
  `streak_freeze_used`, `reminder_permission(granted)`, `score_submitted(mode = daily)`; paywall source `daily_archive`.
Original plan:
- 5 words a day, same for everyone: `daily/{n}` in Firestore (word IDs + RNG seed), published
  ahead by `Tools/wordgen daily` from a separate pool (`IsDaily`); grids built with the seeded RNG
  so everyone gets the same grid. Fallback: deterministic pick from the bundled pool by date.
- Daily screen per mockup: share card (image via `ImageRenderer` + `ShareLink`), week streak,
  archive (Premium), daily leaderboard (Phase 6). Streak freeze once a week for Premium.
- Local notifications: "Daily is ready", "Keep your 7-day streak". Ask permission after the 2nd daily.
- **Done when:** two devices on the same day get identical grids and compare on one board.

### Phase 8: Rewarded and interstitial ads (≈1.5 weeks) → release 2.4 — done in code (needs the AdMob console steps in `Docs/AdMob.md`)
Result: Google Mobile Ads 13.13 + UMP 3.1 via SPM (and `FirebaseRemoteConfig`), behind `AdService`; `app.ads` (`AdsController`)
does consent (UMP on every foreground, before the SDK starts), the SDK start (once, never for Premium, never before
StoreKit's first entitlement check), one preloaded rewarded and one interstitial ad, and all offers. Out-of-hints sheet:
"Watch a short video to refill hints" (mockup: `surfaceRaised` 52 pt button, play icon) only while an ad is loaded and the daily
cap allows; the reward refills today's free hints to 5 and gives the hint the player tapped for at once (normal stars). "+30 s": a timed game that runs out within 10 words of
an earlier best (not beaten) pauses on `.timeUp` and shows `ExtraTimeSheet` (once per game); closing it ends the game.
Interstitials when leaving Game over (close, swipe back, Play again). ATT: `TrackingExplainerSheet` (one Continue button, then
the system prompt) when leaving Game over after the 2nd game. Info.plist: `Config/WordFinder-Info.plist` (merged with the
generated one), `NSUserTrackingUsageDescription` en + uk (`InfoPlist.xcstrings`). Open: UMP
GDPR message, Firebase link, Remote Config parameters, App Privacy label, the TestFlight checks (`Docs/AdMob.md`).
Conventions from Phase 8:
- The game never imports the SDK: views call `app.ads` (`canOfferRewardedHint`, `canOfferExtraTime`, `showRewarded`,
  `showInterstitialIfDue`, `offerShown`); `GameEngine` stays ad-free (`offersExtraTime` closure, `refillHintsFromVideo()`,
  `extendTime(seconds:)`, `isAwaitingExtraTime`/`isPlayable`).
- Rewards are granted only in the SDK's reward callback (`onReward`); a dismissed or failed video grants nothing.
  `HintPolicy.refillDaily()` sets the stored `HintsLeftPerDay` back to 5 (the per-word limit still applies); hints after a
  refill are ordinary hints (stars as usual).
- Pacing (`AdPolicy`): interstitial at most once every `interstitial_every_n_games` (3) finished Quick play games, ≥ 3 min
  apart, from the 2nd session (`PaywallTriggers.sessionCount`), never after Daily, skipped once after a purchase prompt
  (paywall sheet or Out-of-hints sheet) closed without a purchase/reward; hint refills ≤ `rewarded_daily_cap` (5) a day (`Ads.RewardedHints` counts refills);
  10 % no-ads holdout drawn once on the device. `ads_enabled = false` turns everything off.
- The timer stays paused under `.dialog` for the whole offer + video (the sheets hold it; no new pause reason).
- Games extended with "+30 s" (`GameResult.extraSeconds > 0`) keep their local best but are not sent to the global rating
  (the server's time limits would refuse them); the offer says so.
- Ads are non-personalized (`publisherPrivacyPersonalizationState = .disabled`) unless ATT is authorized.
- Analytics: `ad_offer_shown(type, source)`, `ad_watched(type)`, `ad_reward_granted(source)`, `ad_failed(type, reason)`,
  `ads_group(holdout)` + user property `ads_holdout`.
- Strings in `App/L10n+Ads.swift` (`Ads.*`).
Original plan:
Ads earn from players who never buy, and "No ads" is one more Premium benefit (the paywall
table already lists it). Premium players never see an ad, and nothing loads an ad SDK request for them.
- **Google AdMob** via SPM (same Google/Firebase account; link AdMob to the Firebase project so
  ad revenue shows next to Analytics). Wrap it in `AdService` protocol so the game never imports the SDK.
- **Consent first:** Google UMP consent form (GDPR/EEA, UK), then App Tracking Transparency
  prompt (only after the 2nd game, with a short explainer screen). Without consent, serve
  non-personalized ads. Add `NSUserTrackingUsageDescription` (en + uk) and Google's
  `SKAdNetworkItems` to Info.plist; update the App Privacy label (advertising data).
- **Rewarded video (opt-in only, never forced):**
  - "+1 hint" in the out-of-hints sheet (the mockup's "Watch a short video" button; hide that
    button until this phase ships or when no ad is loaded).
  - "+30 s" offer when a timed game ends within 10 words of the player's best.
  - Cap: 5 rewarded hints/day. The reward is granted only in the SDK's reward callback.
  - Rewarded hints don't count for stars (a word solved with one is ★★ at most).
- **Interstitial (free players only):** between games, at most once every 3 games and
  ≥ 3 minutes apart, never in the first session, never during the Daily Challenge, never right
  after a purchase prompt was dismissed.
- Preload one ad of each type and pause the game timer while an ad is on screen
  (reuse `GameTimer.pause(.dialog)`).
- Remote Config switches: `ads_enabled`, `interstitial_every_n_games`, `rewarded_daily_cap`,
  so frequency can be tuned or ads turned off without an update.
- Analytics: `ad_offer_shown(type, source)`, `ad_watched(type)`, `ad_reward_granted`,
  `ad_failed(reason)`; compare Premium conversion for players who see ads vs. a no-ads holdout (10 %).
- Tests: `AdService` mock in `GameEngineTests` (reward only on callback; Premium never asks for ads).
- **Done when:** rewarded hint works end to end in TestFlight with AdMob test ad units, and
  Premium users get zero ad requests (verified in AdMob request logs).

### Phase 9: Learning mode, Me screen, sync (≈1.5 weeks) → release 2.5 — done in code (needs the iCloud step below and a two-device check)
Result: My words per mockup (`Features/Words`): EN/UA list switch, found / no hints / to review counts, "Review N missed words"
card (starts `GameMode.review`), search (word, clue, translation), word rows with stars or "Missed", the translation from the
`Translation` column ("UA · лінгвіст") and "Look it up" (`UIReferenceLibraryViewController` sheet). Schema v5: `WordProgress{suffix}`
(`WordId`, `BestHints`, `IsMissed`, `LastSeen`) and `ProgressCycle` (`Language`, `Cycle`). Me: the iCloud sync switch replaces its
"Soon" row (with a note when no iCloud account is signed in); everything else was already per mockup (the reminder stays a switch,
"Theme & tiles" stays "Soon" until Phase 10). iCloud sync (`SyncService`, `NSUbiquitousKeyValueStore`, entitlement in
`Config/WordFinder.entitlements`): word progress and history of both languages, best scores, daily results and streak freezes,
four keys of ≈ 5 KB per language plus ≈ 70 bytes per daily result. Open: the developer-portal step, a real two-device test (the
simulator has no iCloud account), and the App Privacy label needs no change (the data stays in the player's iCloud).
Console / Xcode steps: in Certificates, Identifiers & Profiles enable **iCloud** (key-value storage is enough, no container) on the
App ID `com.seniuk.wordfinder`, or let Xcode's automatic signing add it from the entitlements file on the next device/archive build.
Then on two devices with the same Apple ID: play on one, open the other (sync runs on launch, foreground, after each game and on
iCloud's change notification; delivery can take a minute).
Conventions from Phase 9:
- Word history: `GameEngine` calls `recordOutcome(wordId:solved:hintsUsed:)` (a `GameDataSource` requirement with a no-op default) on
  every solve, skip and touched word at game end (Daily too). "Found" = `IsAnswered` or a recorded solve (`BestHints` not null, so the
  list survives `resetAnswered`); words found before 2.5 show "Found" with no stars. "Missed" = `IsMissed = 1 AND IsAnswered = 0`.
- Review dealing: missed words stay `IsPlayed = 1`; Quick play deals a missed word from an earlier game every `GameEngine.reviewEvery`
  (5) words within the chosen category (any difficulty); `GameMode.review` deals only missed words (Premium access and board size
  respected) and ends when they run out; no clock, no score row, no record, no rating. Game over after a review closes to My words.
- Sync merge (`SyncSnapshot.merged`): found-this-cycle set = union, unless one side has a higher `ProgressCycle` (it found every
  word and started over: its set wins); best hints = min (capped at 2); missed = union minus found; best scores = max per language and
  length (applied by adding a score row); daily result per day = on time first, then the earlier finish; freezes = union.
  Each sync reads the four keys, merges, applies what is new locally and writes only changed keys.
- Strings in `App/L10n+Words.swift` (`Words.*`) and `App/L10n+Me.swift` (`Me.*`, newer Me strings).
- Analytics: `word_looked_up(lang)`, `review_started(count)`, `sync_enabled(enabled)`, `sync_applied`; review games log
  `game_started`/`game_finished` with `mode = -3`.
Original plan:
- My words screen: found/no-hint/missed counts, review missed words (come back sooner),
  EN↔UA translation, "Look it up" via `UIReferenceLibraryViewController`.
- Me screen: Premium/Founder card, best scores per mode, settings (language, theme & tiles, reminder,
  sounds, haptics, iCloud sync). iCloud sync of scores/streaks via `NSUbiquitousKeyValueStore`.
- **Done when:** progress survives reinstall on a second device with the same Apple ID.

### Phase 10: Polish and growth (ongoing) → 2.6+
Light theme, themes/tile skins (Premium), widgets (word of the day, streak), App Intents,
iPad layout, accessibility pass (VoiceOver grid, Dynamic Type, Reduce Motion), on-device
"easier clue" with Foundation Models (iOS 26+, fallback to stored `EasierClue`), more languages,
custom word lists, friend duels (seeded grids). Raise the price as content grows (§5.2 of the plan).

### Release checklist (every phase)
- Upgrade test: App Store build → play → install new build over it; Premium, scores, progress intact.
- StoreKit sandbox purchase, restore, refund (revocation) and Ask to Buy.
- `en` and `uk` strings complete; screenshots updated when UI changed.
- `python3 Tools/wordgen/wordgen.py verify` passes (and `python3 -m unittest discover -s Tools/wordgen -p 'test_*.py'`).
- `cd functions && npm test`, the emulator tests and the rules tests pass (`Docs/Firebase.md` → "Global rating" → Tests).
- Before release: replace the placeholder `PaywallLinks.privacyPolicy` URL in `Features/Paywall/PaywallView.swift`.
