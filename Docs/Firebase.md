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
   `FirebaseAppCheck`, `FirebaseStorage`.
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
3. With user script sandboxing on (`ENABLE_USER_SCRIPT_SANDBOXING = YES`), the input files above are
   required; if the script still fails, set it to `NO` for the app target.
4. Builds without `GoogleService-Info.plist` (unit-test CI) can skip the upload: wrap the line in
   `if [ -f "${TARGET_BUILD_DIR}/${UNLOCALIZED_RESOURCES_FOLDER_PATH}/GoogleService-Info.plist" ]; then ... fi`.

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

Revisit when Phase 6 adds nicknames (User Content / Other) and Phase 8 adds ads (Advertising Data,
Device ID for third-party advertising, tracking = Yes if ATT is granted).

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
