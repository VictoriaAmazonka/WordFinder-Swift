# Firebase setup

The app builds and runs without Firebase. Firebase code is wrapped in `#if canImport(...)` and only
turns on when the SDK is linked **and** `GoogleService-Info.plist` is in the app bundle
(`FirebaseBootstrap.configureIfAvailable()`, called from `WordFinderApp.init`). Without either, the
app logs once (`firebase` category) and uses no-op services.

Code: `WordFinder/Services/Firebase/` (`FirebaseBootstrap`, `FirebaseAnalyticsService`, `AuthService`),
`CompositeAnalytics` and `AnalyticsEvent.firebaseParameters` in `WordFinder/Services/Analytics.swift`.

## 1. Register the iOS app

1. Open the **existing** Firebase project in the console (do not create a new project).
2. Project settings → General → Add app → iOS. Bundle ID `com.seniuk.wordfinder`, nickname "WordFinder iOS".
   Enter the App Store ID if asked (needed for App Attest / Dynamic Links matching).
3. Download `GoogleService-Info.plist` to `WordFinder/Resources/`. It is gitignored; never commit it.
   The `WordFinder` folder is a synchronized group, so Xcode bundles it automatically.

### CI
1. `base64 -i WordFinder/Resources/GoogleService-Info.plist | pbcopy` and save it as the secret
   `GOOGLE_SERVICE_INFO_PLIST_BASE64`.
2. Before `xcodebuild`, add a step:
   ```bash
   echo "$GOOGLE_SERVICE_INFO_PLIST_BASE64" | base64 --decode > WordFinder/Resources/GoogleService-Info.plist
   ```
   (Xcode Cloud: put the same lines in `ci_scripts/ci_post_clone.sh` and the secret in the workflow's
   environment variables, marked secret.)
3. Unit-test jobs may skip this step; tests pass without Firebase.

## 2. Enable services in the console

- **Authentication** → Sign-in method → enable **Anonymous**.
- **App Check** → Apps → WordFinder iOS → register with **App Attest**. Leave enforcement off
  (monitor only) for Firestore, Storage and Functions until the metrics show the release build sends
  valid tokens, then enforce.
  - Debug/simulator builds use `AppCheckDebugProviderFactory`. Run once, search the Xcode console
    for `App Check debug token` and copy the token. App Check → Apps → ⋮ → **Manage debug tokens** →
    add it. Do the same for each developer machine and CI (CI: store it as a secret and pass it with
    the `FIRAAppCheckDebugToken` environment variable in the scheme's test action).
  - Release builds on device use App Attest. Add the **App Attest** capability in Signing & Capabilities
    (entitlement `com.apple.developer.devicecheck.appattest-environment` = `production`).
- **Crashlytics** → enable. The first crash appears after the dSYM script (section 4) runs and the app
  is relaunched after a crash (Crashlytics is off while the debugger is attached).
- **Analytics** → DebugView. Edit Scheme → Run → Arguments → add launch argument `-FIRDebugEnabled`
  (remove with `-FIRDebugDisabled`). Events then show within seconds.
  Register custom definitions: user property `is_pro`; event parameters `mode`, `score`,
  `is_record`, `source`, `reason` (`mode`, `score` as numbers; `mode` is minutes, `-1` = freeplay;
  bools are sent as `0`/`1`).

## 3. Add the Swift package (Xcode)

1. File → Add Package Dependencies → `https://github.com/firebase/firebase-ios-sdk`.
2. Dependency rule: **Up to Next Major Version** from `12.0.0` (use the latest 12.x offered).
3. Add these products to the **WordFinder** app target only (not the test target):
   `FirebaseCore`, `FirebaseAnalytics`, `FirebaseCrashlytics`, `FirebaseAuth`, `FirebaseFirestore`,
   `FirebaseAppCheck`, `FirebaseStorage`, and (Phase 8) `FirebaseRemoteConfig`. Phase 8 also adds Google Mobile Ads
   and UMP (`Docs/AdMob.md`).
4. Build Settings → Other Linker Flags: add `-ObjC` (required by Firebase Analytics).
5. Commit `project.pbxproj` and `WordFinderApp.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved`.

## 4. Crashlytics dSYM upload

1. Build Settings (Release) → Debug Information Format = **DWARF with dSYM File** (already set).
2. Build Phases → + → New Run Script Phase, last phase, name "Upload Crashlytics dSYMs":
   ```bash
   "${BUILD_DIR%/Build/*}/SourcePackages/checkouts/firebase-ios-sdk/Crashlytics/run"
   ```
   Input Files:
   ```
   ${DWARF_DSYM_FOLDER_PATH}/${DWARF_DSYM_FILE_NAME}
   ${DWARF_DSYM_FOLDER_PATH}/${DWARF_DSYM_FILE_NAME}/Contents/Resources/DWARF/${PRODUCT_NAME}
   ${DWARF_DSYM_FOLDER_PATH}/${DWARF_DSYM_FILE_NAME}/Contents/Info.plist
   $(TARGET_BUILD_DIR)/$(UNLOCALIZED_RESOURCES_FOLDER_PATH)/GoogleService-Info.plist
   $(TARGET_BUILD_DIR)/$(EXECUTABLE_PATH)
   ```
3. The app target already has `ENABLE_USER_SCRIPT_SANDBOXING = NO` (needed by "Generate Framework dSYMs", below);
   keep the input files above anyway so Xcode orders the phase after the dSYM is written.
4. Builds without `GoogleService-Info.plist` (unit-test CI) can skip the upload: wrap the line in
   `if [ -f "${TARGET_BUILD_DIR}/${UNLOCALIZED_RESOURCES_FOLDER_PATH}/GoogleService-Info.plist" ]; then ... fi`.
5. The "Generate Framework dSYMs" phase (`Tools/xcode/framework-dsyms.sh`, archives only) writes dSYMs for the
   prebuilt Firebase/Google Ads frameworks, which ship without them, so App Store Connect stops reporting
   "Upload Symbols Failed". They hold only matching UUIDs: Google's own frames stay unsymbolicated.

## 5. App Store Connect → App Privacy

Matches `WordFinder/Resources/PrivacyInfo.xcprivacy` (Firebase ships its own manifests).
Tracking: **No**. For every type below: **Not linked to the user's identity**, **Not used for tracking**.

| Category | Data type | Purposes |
|---|---|---|
| Diagnostics | Crash Data | App Functionality |
| Diagnostics | Performance Data | App Functionality |
| Diagnostics | Other Diagnostic Data | App Functionality |
| Usage Data | Product Interaction | Analytics |
| Purchases | Purchase History | Analytics |
| Identifiers | User ID (anonymous Firebase uid) | App Functionality |
| Identifiers | Device ID (Firebase installation ID; no IDFA) | Analytics, App Functionality |

Phase 6 adds the rating nickname and results: add **User Content → Other User Content** (nickname) and
**Usage Data → Product Interaction / Gameplay Content** (scores on public boards), both *linked* to the anonymous
user id (they are stored under it), *not used for tracking*, purpose **App Functionality**. Players can delete them in
Me → Rating → Delete my rating data. Phase 8 (ads) adds Advertising Data, the IDFA for third-party advertising and
tracking = Yes: see `Docs/AdMob.md` → "App Store Connect → App Privacy".

Privacy policy: mention Google Firebase (Analytics, Crashlytics, Authentication) as a processor.

## Publishing words (Phase 4)

New words reach players without an app update. `wordgen publish` uploads one pack per language to
Cloud Storage and then writes a small manifest to Firestore. The app reads the manifest, downloads newer
packs, checks their SHA-256 and upserts the words by `Id`. Progress (`IsPlayed`, `IsAnswered`) is never touched.

Files: `Tools/wordgen/wordgen.py` (`publish`), `firebase.json`, `firebase/firestore.rules`,
`firebase/storage.rules`, `firebase/tests/` (rules tests), `.firebaserc.example`.

### What gets published

- Storage `content/{lang}/v{N}.json`: a **full** pack. Every row of that language (retired rows included),
  all categories, and that language's rows of `Content/corrections.csv`. Compact UTF-8 JSON, words sorted by id.
- Firestore `content/manifest`: `{format, version, minAppBuild, publishedAt, packs: [{lang, path, sha256, count, bytes}]}`.
  `count` is the number of live words. `minAppBuild` (default 20000) is the oldest `CFBundleVersion` that may apply the packs.
- `N` is the `version` in `Content/manifest.json`. `wordgen build` bumps it when the CSVs change and writes the
  same number to `WordFinder/Resources/ContentVersion.json`, so the app knows which version its bundled `Words.db` has.

Why full packs and not deltas:
- Applying a pack twice gives the same result (idempotent).
- A device that missed several versions catches up with one download.
- Same upsert rules as the bundled content sync, so there is one code path to trust.
- No chain of deltas to get wrong.
- Size is small: about 0.65 MB (en) and 0.8 MB (uk) today, and only downloaded when the version changes.

### 1. Create Firestore and Storage (once)

In the **existing** Firebase project:
1. Build → **Firestore Database** → Create database. Native mode, start in **production mode** (rules deny all
   until you deploy ours), region close to the players, e.g. `eur3` (Europe multi-region). The region cannot be changed later.
2. Build → **Storage** → Get started. The default bucket is `<project-id>.firebasestorage.app`.
   New default buckets may require the **Blaze** (pay-as-you-go) plan since October 2024. Pick the same region family.

### 2. Deploy the security rules (once, and after each rules change)

```bash
npm install -g firebase-tools      # if `firebase` is not installed yet
firebase login
cp .firebaserc.example .firebaserc # then put the real project id in it
firebase deploy --only firestore:rules,storage
```

`.firebaserc` holds only the project id, but it is gitignored so each machine points at its own project.
The rules allow public read of `content/**` and no client writes anywhere; everything else is denied.
The Admin SDK used by `wordgen publish` is not subject to the rules.

### 3. Service-account key (once per machine)

1. Project settings → **Service accounts** → **Generate new private key**.
2. Save it **outside the repo**, e.g. `~/.config/wordfinder/firebase-admin.json`, then
   `chmod 600 ~/.config/wordfinder/firebase-admin.json`.
3. Never commit it. Anyone with this key can write to the project. If it leaks, delete it in
   Google Cloud console → IAM → Service accounts → Keys, and generate a new one.

### 4. Python venv (once)

`check`, `build`, `verify` and `publish --dry-run` need no packages. A real publish needs `firebase-admin`:

```bash
python3 -m venv Tools/wordgen/.venv && Tools/wordgen/.venv/bin/pip install -r Tools/wordgen/requirements.txt
```

### 5. Workflow

```bash
# edit Content/en.csv, Content/uk.csv (new words get new ids, 1001 and up)
python3 Tools/wordgen/wordgen.py check
python3 Tools/wordgen/wordgen.py build      # bumps the content version
python3 Tools/wordgen/wordgen.py verify
git add Content WordFinder/Resources/Words.db WordFinder/Resources/ContentVersion.json && git commit
python3 Tools/wordgen/wordgen.py publish --dry-run
# inspect build/publish/content/{en,uk}/v{N}.json and build/publish/manifest.json
Tools/wordgen/.venv/bin/python Tools/wordgen/wordgen.py publish --credentials ~/.config/wordfinder/firebase-admin.json
```

The bucket defaults to `<project_id>.firebasestorage.app` from the key; override with `--bucket` or
`WORDFINDER_STORAGE_BUCKET`. `GOOGLE_APPLICATION_CREDENTIALS` works instead of `--credentials`.

`publish` stops when:
- `check` has errors, or `Content/manifest.json` is stale (run `build` and commit first);
- Firestore already has a **newer** version (versions never go down);
- the same version is already published with different packs, or a pack path already holds different bytes
  (paths are versioned and immutable; `--force` overrides, use it only to repair a broken upload).
Publishing the same version again with the same packs prints "already published" and changes nothing.
Packs are uploaded first; the Firestore manifest is written last, so the app never sees a manifest whose packs are missing.

### 6. How the app picks it up

- On launch and when it comes to the foreground, at most once every 7 days, the app reads `content/manifest`.
  DEBUG builds check every time.
- If the version is newer than what the device has and `minAppBuild` <= its build number, it downloads the packs,
  checks SHA-256, upserts by `Id`, and shows a "N new words added" banner on Home. Offline: nothing happens.
- Verified packs are cached on the device and re-applied after a bundled content sync, so an app update
  with older bundled content does not undo them.

Test on TestFlight: release builds check at most once every 7 days, counted from the last check that reached
the server. After you publish, a TestFlight build that checked in the last 7 days picks the words up on its first
foreground once those 7 days are over; a fresh install checks at once, so delete and reinstall the TestFlight build
to see a publish right away (this resets that device's progress). The banner counts new live words in the player's word
language (Me → Word language). Analytics logs `content_updated` with `version` and `words`.

**Done when:** add 150 words with new ids to the CSVs, `build`, commit, `publish`, open the TestFlight build
→ the Home banner says "150 new words added".

### Rolling back

You cannot lower the version and you never delete or reuse words. To take words out of play, set `retired`
on those rows in the CSV, `build`, commit and publish the next version. Devices that already have the words
keep the progress rows, but the app stops dealing them.

### Rules tests (Firebase emulators)

Needs Node and the Firebase CLI (the emulators need Java 11+). From the repo root (`$(command -v node)` matters:
the standalone `firebase` binary puts its own Node first on `PATH`, and `npm` inside it fails):

```bash
cd firebase/tests && npm install && cd ../..
firebase emulators:exec --only firestore,storage --project demo-wordfinder "cd firebase/tests && $(command -v node) --test rules.test.mjs"
```

They check that unauthenticated and anonymous clients can read `content/manifest` and `content/en/v3.json`,
cannot write, update or delete them, and cannot read or write anything else. The `demo-` project id keeps
the emulators fully offline.

## Global rating (Phase 6)

Boards per mode × word language × period, plus one `daily-{n}-{lang}` board per Daily Challenge day and word language (Phase 7, see
"Daily Challenge" below): `timed2|timed5|timed10|survival` × `en|uk` × `all|week-YYYY-WW` (ISO week, UTC), e.g.
`timed5-uk-week-2026-50`. Survival boards exist in the scheme only; `submitScore` refuses survival results until
that mode ships.

| Path | Written by | Read by |
|---|---|---|
| `players/{uid}` `{nickname, createdAt}` | the player (own doc, nickname only; rules check format) | the player |
| `playerMeta/{uid}` `{boards[], lastSubmitAt, windowStart, windowCount}` | functions | nobody else |
| `leaderboards/{boardId}` `{mode, lang, period, realCount, seedCount, seedsHidden, lastSeedAt}` | functions | signed-in players |
| `leaderboards/{boardId}/entries/{uid}` `{nickname, score, timeMs, updatedAt, isSeed}` | functions only | signed-in players |

Functions (`functions/`, TypeScript, Node 22, region `europe-west1`, firebase-functions 6.x):
- `submitScore` (callable, auth + App Check enforced): checks the payload, that the result is possible
  (≤ mode seconds / 6 words, time within the mode, ≥ 6 s per word), a jump over the player's own best
  (> 2× + 8 words), the rate limit (games can't overlap: the next result needs 90 % of its played time since the
  last, where played time is `playedMs`: the clock without hint penalties; ≤ 30 an hour); keeps only the best per board (higher score, then shorter time); copies the filtered
  nickname; returns rank and size for the all-time and the week board. Anti-cheat only looks at the player's own entries.
- `deletePlayerData` (callable, auth + App Check): deletes `players/{uid}`, `playerMeta/{uid}` and every entry
  (App Store guideline 5.1.1(v)). The app calls it from Me → Rating → Delete my rating data.
- `onPlayerWritten` (Firestore trigger on `players/{uid}`): copies the filtered nickname into the player's entries.
  A nickname that fails the format or the EN/UK profanity lists (`functions/data/profanity.json`) shows as the
  player's generated handle ("QuietOtter42") instead.
- `refreshSeeds` (scheduled, every day 00:10 UTC): tops up seeded results, see below.

The app calls the callables over HTTPS with the Firebase ID token and an App Check token (the callable protocol),
so it needs no extra Firebase package (`FirebaseLeaderboardSource.swift`).

### Seeded starting results

So the first players are not alone: seed entries (`isSeed: true`, ids `seed_NNN`) with generated handles (word + word
+ number, or a common first name + number; never real people), log-normal scores (median 4 / 8 / 15 words for
2 / 5 / 10 min, sigma 0.45) resampled above the 90th percentile (caps 7 / 14 / 26, so a good real player can reach
#1) and `updatedAt` spread over the past 6 weeks (all time) or the current week so far (weekly boards).
About 150 per all-time board; weekly boards grow to 40 over the week. Once a board has 100 real entries, its
seeds are hidden (`seedsHidden`, the app then queries `isSeed == false`) and no more are added.
Settings: `functions/seed-config.json` (recalibrate from real `game_finished` data after 2–4 weeks; seed results
never reach Analytics). Daily boards get 25 seeds each (see "Daily Challenge").

`Tools/seed-leaderboard/seed_leaderboard.py` follows the same rules (same RNG, identical plans): use it for the first
fill before launch or to re-seed by hand.

```bash
python3 Tools/seed-leaderboard/seed_leaderboard.py --dry-run          # plans in build/seed-leaderboard/, no Firestore
python3 -m venv Tools/seed-leaderboard/.venv && Tools/seed-leaderboard/.venv/bin/pip install -r Tools/seed-leaderboard/requirements.txt
Tools/seed-leaderboard/.venv/bin/python Tools/seed-leaderboard/seed_leaderboard.py --credentials ~/.config/wordfinder/firebase-admin.json
```

### Deploy (needs the Blaze plan)

Cloud Functions, their scheduler and outbound calls need the **Blaze** (pay-as-you-go) plan on the existing project.
At this scale it stays inside the free tier (2M invocations a month); set a **budget alert** (Google Cloud console →
Billing → Budgets, e.g. 5 USD) when you upgrade.

1. Firebase console → Usage and billing → **Modify plan → Blaze**; add the budget alert.
2. Google Cloud console for the project: the first deploy enables Cloud Functions, Cloud Build, Artifact Registry,
   Cloud Run, Eventarc, Cloud Scheduler and Pub/Sub; accept when the CLI asks.
3. App Check → APIs → **Cloud Functions**: monitor first; enforce once the release build sends valid tokens.
   The callables already set `enforceAppCheck: true`, so debug builds need their debug token registered
   (section 2) before they can submit.
4. Deploy from the repo root (rules, the composite indexes in `firebase/firestore.indexes.json` and the functions):
   ```bash
   cd functions && npm ci && npm test && cd ..
   firebase deploy --only firestore,functions
   ```
5. Seed the boards once (`seed_leaderboard.py` above, or wait for the first `refreshSeeds` run at 00:10 UTC), then
   check a fresh install: Home → trophy shows a full board with the player among the seeds after a timed game.
6. App Store Connect → App Privacy: add the Phase 6 rows (section 5).

The functions' region must match `FirebaseLeaderboardSource.functionsRegion` (`europe-west1`).

### Tests

```bash
cd functions && npm install && npm test && cd ..                                    # unit: validation, boards, nicknames, seeds
firebase emulators:exec --only functions,auth,firestore --project demo-wordfinder \
  "cd functions && $(command -v node) --test lib/test/emulator/"                   # Firestore logic + callables refuse no auth / no App Check
firebase emulators:exec --only firestore,storage --project demo-wordfinder \
  "cd firebase/tests && $(command -v node) --test rules.test.mjs"                   # rules: no client writes to boards
python3 -m unittest discover -s Tools/seed-leaderboard -p 'test_*.py'
```

Run `npm test` first (it builds `lib/`). The functions emulator of firebase-tools 14.x cannot load firebase-functions 7
(`functions.config()` was removed), so the functions stay on 6.x until the CLI is updated.
`functions/data/profanity.json` and `handles.json` are bundled in the app as `WordFinder/Resources/Profanity.json` and
`Handles.json`; a unit test fails if the copies differ.

## Daily Challenge (Phase 7)

Five words a day per word language, the same for everyone who plays in that language, and one board per day and
language (`daily-{n}-en`, `daily-{n}-uk`): players are ranked only against the same five words. Day `n` = 1 on 2026-12-01; the app counts
days by the player's **local** date, the server and the tools by **UTC**.

| Path | Written by | Read by |
|---|---|---|
| `daily/{n}` `{number, date, seed, grid: 5, words: {en: [5 ids], uk: [5 ids]}, contentVersion, publishedAt}` | `wordgen daily` (Admin SDK) | signed-in players |
| `leaderboards/daily-{n}-{lang}` `{kind: "daily", number, lang, realCount, seedCount, seedsHidden, lastSeedAt}` | functions | signed-in players |
| `leaderboards/daily-{n}-{lang}/entries/{uid}` `{nickname, score, timeMs, updatedAt, isSeed}` | functions only | signed-in players |

- **Words** come from the daily pool: live rows with `is_daily = 1` in `Content/*.csv` (Premium, easy or medium,
  4–8 letters; `wordgen check` enforces the rule and a pool of at least 300 per language). The words stay in normal play.
  The pick for day `n` is deterministic (SplitMix64 shuffle of the pool, 5 consecutive ids per day, grid seed from `n`),
  so `wordgen daily` and the app's offline fallback agree as long as they have the same content.
- **Results**: `submitScore` with `{mode: "daily", number, lang, score: 1–5, timeMs, playedMs}` goes to `daily-{n}-{lang}`. One
  result per player per board: the first accepted result stays, a later submit (retry, a replay) gets the stored
  standing back with `improved: false`. Checks: `lang` is `en` or `uk`; if `daily/{n}` is published it must have words
  for `lang` (else `wrong-language`; an unpublished day is accepted, the app then plays the bundled pick); `n` within
  [UTC day − 2, UTC day + 1] (time zones), ≥ 3 s per word, ≤ 1 hour, the shared rate limit. Order: more words first, then the faster time; rank = 1 + count(score > s) + count(score = s and
  timeMs < t). `deletePlayerData` removes daily entries like any other.
- **Seeds**: `refreshSeeds` (00:10 UTC) puts 25 seeds once on each of today's and tomorrow's UTC daily boards (both
  languages, nicknames of the board's language): mostly 5 words
  (some 4 and 3), times log-normal around 150 s, never under 70 s, so a quick player beats every seed
  (`functions/seed-config.json` → `daily`). Hidden at 100 real entries like every board.

### Deploy

Once, after Phase 6 is deployed (same Blaze project):

```bash
cd functions && npm ci && npm test && cd ..
firebase deploy --only firestore,functions   # rules (daily/{n} read), the score+timeMs indexes, submitScore daily branch
```

Indexes (`firebase/firestore.indexes.json`, collection `entries`): `score desc + timeMs asc` (top 50 and the tie count
`score == s && timeMs < t`) and `isSeed + score desc + timeMs asc` (the same once seeds are hidden). Index builds take
a few minutes; queries fail with `FAILED_PRECONDITION` until they are ready.

Seed the first daily boards by hand if you don't want to wait for 00:10 UTC:

```bash
python3 Tools/seed-leaderboard/seed_leaderboard.py --dry-run --periods daily              # today + tomorrow (UTC)
Tools/seed-leaderboard/.venv/bin/python Tools/seed-leaderboard/seed_leaderboard.py --periods daily \
  --credentials ~/.config/wordfinder/firebase-admin.json                                  # or --daily 13,14
```

### Publishing days ahead

Publish only committed, built content (the doc records `contentVersion`; `daily` refuses a stale manifest).
Same venv and service-account key as `publish` (sections 3 and 4 above):

```bash
python3 Tools/wordgen/wordgen.py daily --dry-run                       # 14 days from today (UTC) → build/daily/daily/{n}.json
python3 Tools/wordgen/wordgen.py daily --dry-run --from 2026-12-20 --days 7
Tools/wordgen/.venv/bin/python Tools/wordgen/wordgen.py daily --credentials ~/.config/wordfinder/firebase-admin.json
```

- Days before today (UTC) are never published.
- A day already published with the same words and seed is skipped ("already published"). A day published with
  **other** words is an error and nothing is written; `--force` overwrites it — only for a day nobody has played yet,
  because players who already played keep their result on the same board.
- If the pool changes (new content), future days' picks change too; days already published keep their words.

Suggested schedule: once a week, publish the next 14 days (so there are always 7+ days ahead), and again right after
publishing new content. Automating it is optional; the key must stay on the machine that runs it, never in git or in
a CI secret you don't control. A launchd job on the Mac that holds the key, e.g.
`~/Library/LaunchAgents/com.seniuk.wordfinder.daily.plist`:

```xml
<plist version="1.0"><dict>
  <key>Label</key><string>com.seniuk.wordfinder.daily</string>
  <key>ProgramArguments</key><array>
    <string>/path/to/WordFinder/Tools/wordgen/.venv/bin/python</string>
    <string>/path/to/WordFinder/Tools/wordgen/wordgen.py</string>
    <string>daily</string><string>--days</string><string>14</string>
    <string>--credentials</string><string>/Users/you/.config/wordfinder/firebase-admin.json</string>
  </array>
  <key>StartCalendarInterval</key><dict><key>Weekday</key><integer>1</integer><key>Hour</key><integer>9</integer></dict>
  <key>StandardOutPath</key><string>/tmp/wordfinder-daily.log</string>
  <key>StandardErrorPath</key><string>/tmp/wordfinder-daily.log</string>
</dict></plist>
```

(`launchctl load ~/Library/LaunchAgents/com.seniuk.wordfinder.daily.plist`; the repo checkout it points at must be on
the committed content.) A GitHub Action would need the key as a repository secret; prefer the local job.

### How the app falls back

- The app reads `daily/{n}` for the player's local day. It uses the doc if all 5 ids of its word language exist and
  are live in its local database; otherwise (day not published, offline, content too old) it makes the same
  deterministic pick from its own bundled/updated pool. So a missing day still plays; players on the same content
  get the same words, and everyone lands on the `daily-{n}-{lang}` board of the language they played in.
- Publishing ahead is what keeps devices with different content versions on the same words.

### Tests

```bash
python3 -m unittest discover -s Tools/wordgen -p 'test_*.py'          # pool rule, picks, daily dry-run/publish (fake writer)
python3 -m unittest discover -s Tools/seed-leaderboard -p 'test_*.py' # daily seed plans match the functions
cd functions && npm test && cd ..                                     # daily ids, validation, seeds
# emulator and rules tests: as in "Global rating" → Tests (they include the daily boards and daily/{n} rules)
```
