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
