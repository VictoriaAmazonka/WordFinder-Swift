# AdMob setup (Phase 8: rewarded and interstitial ads)

The app links Google Mobile Ads (`swift-package-manager-google-mobile-ads`, 13.x), Google UMP
(`swift-package-manager-google-user-messaging-platform`, 3.x) and `FirebaseRemoteConfig`. The Release configuration
carries the real AdMob **App ID** (`ca-app-pub-4999851819408381~4065129591`, public in every binary); Debug uses
Google's test App ID. **Ad unit IDs** in git are only Google's test units; the real ones are injected at build time. Premium players never start the SDK and send no
ad requests (`AdsController`, `GADDelayAppMeasurementInit` in `Config/WordFinder-Info.plist`).

## What is in the repo

| Where | What |
|---|---|
| `Config/WordFinder-Info.plist` | `GADApplicationIdentifier`, `WFAdUnitRewarded`, `WFAdUnitInterstitial` (from build settings), `GADDelayAppMeasurementInit`, Google's 50 `SKAdNetworkItems` (quick-start list, read 2026-12-13) |
| Build settings (target WordFinder) | `ADMOB_APP_ID` (Debug: Google's test App ID; Release: the real one), `ADMOB_REWARDED_UNIT`, `ADMOB_INTERSTITIAL_UNIT` = Google's test units |
| `INFOPLIST_KEY_NSUserTrackingUsageDescription` + `Resources/InfoPlist.xcstrings` | ATT prompt text, en + uk |
| `Services/Ads/` | `AdService` protocol, `AdPolicy` (pacing), `AdsController` (`app.ads`), `AdMobAdService` / `UMPConsentProvider` / `SystemTrackingAuthorizer` |
| `Services/Firebase/FirebaseAdConfigSource.swift` | Remote Config switches |

DEBUG builds always use the test ad units, whatever the build settings say. Simulators are test devices automatically.
`-wfFakeAds YES` replaces the SDK with a fake ad that is always loaded (for screenshots, no network).

## 1. Create the AdMob app (once)

1. [admob.google.com](https://admob.google.com) with the **same Google account as Firebase** → Apps → Add app → iOS,
   "Is the app listed on a supported app store?" → Yes once 2.4 is live (search *Word Finder*), else No and link it later.
2. The **App ID** is `ca-app-pub-4999851819408381~4065129591` (done: already in the Release build settings).
3. Ad units → Add ad unit:
   - **Rewarded**: name `rewarded_ios`; reward 1 × `reward` (the app ignores the amount: it grants +1 hint or +30 s by placement).
     Leave server-side verification off.
   - **Interstitial**: name `interstitial_ios`; allow video and image.
4. Copy both unit IDs (`ca-app-pub-…/…`). Never commit them.

## 2. Inject the real ad unit IDs in release builds

Pass them as build settings (not secret, but they stay out of git so test builds can't spend real impressions):

```bash
xcodebuild archive -project WordFinderApp.xcodeproj -scheme WordFinder ADMOB_REWARDED_UNIT='ca-app-pub-4999851819408381/RRRR' ADMOB_INTERSTITIAL_UNIT='ca-app-pub-4999851819408381/IIII'
```

Without them a release build falls back to Google's test units (no revenue). Xcode Cloud / CI: store the two values as
environment variables and add them to the archive step the same way. Locally in Xcode, don't edit the target's build settings in a commit: use the command line, or a temporary change
you don't commit. Check the archive: `plutil -p <App>.app/Info.plist | grep -E 'GAD|WFAd'`.

## 3. Privacy & messaging (UMP)

AdMob → Privacy & messaging:
1. **European regulations (GDPR)** → Create message → the iOS app, languages **English** and **Ukrainian**, consent
   options "Consent" + "Manage options" (+ "Do not consent" recommended). Add the privacy policy URL. Publish.
2. **US states regulations** (optional) → the same.
3. **IDFA explainer: do not create one.** The app shows its own explainer (`TrackingExplainerSheet`) after the 2nd game,
   then the system ATT prompt. With a Google IDFA message too, players would see two explainers (Google's test app ID
   shows such a demo message in the simulator: that is expected and not part of the app).

The app calls `requestConsentInfoUpdate` on every launch/foreground before starting the SDK and shows the form when
required. Without consent (`canRequestAds == false`) no ad is requested. Ads are non-personalized
(`publisherPrivacyPersonalizationState = .disabled`) unless ATT is authorized.

Test the EEA form: temporarily set `DebugSettings().geography = .EEA` with your device's hashed ID in
`UMPConsentProvider` (the ID is printed in the console), then remove it.

## 4. Link AdMob to Firebase

AdMob → Apps → Word Finder → App settings → **Link to Firebase** → choose project `wordfinder-ios` and the iOS app
`com.seniuk.wordfinder`. Then Firebase → Project settings → Integrations → AdMob shows "Linked". Ad revenue and
`ad_impression` then appear next to Analytics, and Remote Config / A-B tests can target ad users.

## 5. Remote Config switches

Firebase → Remote Config → add parameters (in-app defaults in `AdConfig.standard`):

| Parameter | Type | Default | Effect |
|---|---|---|---|
| `ads_enabled` | Boolean | `true` | `false` turns every ad off (no SDK start on the next launch) |
| `interstitial_every_n_games` | Number | `3` | an interstitial at most once every N finished games (min 1) |
| `rewarded_daily_cap` | Number | `5` | rewarded "+1 hint" videos per day (0–20) |

Publish changes. The app fetches on the first foreground of a launch (5 s timeout, cached 12 h; every launch in DEBUG).
The 10 % no-ads holdout is drawn on the device (`Ads.Holdout`) and reported as the user property `ads_holdout`
(register it under Analytics → Custom definitions → User-scoped, `ads_holdout`) to compare Premium conversion.

## 6. App Store Connect → App Privacy (update for 2.4)

Add to the label in `Docs/Firebase.md` → "5. App Store Connect → App Privacy":

| Category | Data type | Linked to user | Tracking | Purposes |
|---|---|---|---|---|
| Identifiers | Device ID (IDFA, only if ATT allowed) | No | **Yes** | Third-Party Advertising |
| Usage Data | Advertising Data | No | **Yes** | Third-Party Advertising, Analytics |
| Location | Coarse Location (IP-derived, by Google) | No | **Yes** | Third-Party Advertising |
| Diagnostics | Performance Data (ad SDK) | No | No | Third-Party Advertising |

Answer **"Yes, we use data for tracking"** (the IDFA when ATT is allowed). Google's SDK ships its own privacy manifest
(tracking domains); keep `PrivacyInfo.xcprivacy` for the app's own code. Mention Google AdMob as an advertising
partner in the privacy policy, and keep `app-ads.txt` on the developer website (AdMob → Apps → app-ads.txt) so
buyers accept the inventory.

## 7. Before release (TestFlight)

1. Archive with the real IDs (step 2). In TestFlight, register the tester device as a **test device** in AdMob
   (Settings → Test devices) before tapping any real ad, or AdMob may suspend the account for invalid traffic.
2. Free account: run out of hints → "Watch a short video for +1 hint" → watch → the hint shows, the word gets ★★ at most.
3. Finish a timed game within 10 words of your best → "+30 s" offer → watch → the clock runs 30 s more.
4. Play 3+ games in a 2nd session ≥ 3 min apart → one interstitial when leaving Game over.
5. Premium (sandbox purchase): no ad requests at all. Check AdMob → Reports a day later (requests from the Premium
   test device stay at 0) and the Xcode console (no `GoogleMobileAds` network lines).
