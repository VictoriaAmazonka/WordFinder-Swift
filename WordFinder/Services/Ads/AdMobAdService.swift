import Foundation
import os
#if canImport(GoogleMobileAds)
import GoogleMobileAds
#endif
#if canImport(UserMessagingPlatform)
import UserMessagingPlatform
#endif
#if canImport(AppTrackingTransparency)
import AppTrackingTransparency
#endif

/// Ad unit IDs and the AdMob app ID come from the Info.plist (`Config/WordFinder-Info.plist`), filled from the
/// `ADMOB_*` build settings. Git holds only Google's test IDs; release builds override them (`Docs/AdMob.md`).
/// DEBUG builds always use the test units.
enum AdMobConfig {
    static let testRewardedUnit = "ca-app-pub-3940256099942544/1712485313"
    static let testInterstitialUnit = "ca-app-pub-3940256099942544/4411468910"

    static var appID: String? { value("GADApplicationIdentifier") }

    static func unitID(_ format: AdFormat) -> String {
        #if DEBUG
        return format == .rewarded ? testRewardedUnit : testInterstitialUnit
        #else
        let key = format == .rewarded ? "WFAdUnitRewarded" : "WFAdUnitInterstitial"
        return value(key) ?? (format == .rewarded ? testRewardedUnit : testInterstitialUnit)
        #endif
    }

    private static func value(_ key: String) -> String? {
        guard let text = Bundle.main.object(forInfoDictionaryKey: key) as? String,
              !text.isEmpty, !text.hasPrefix("$(") else { return nil }
        return text
    }
}

#if canImport(GoogleMobileAds)
/// Google Mobile Ads behind `AdService`. One rewarded and one interstitial ad at a time.
final class AdMobAdService: NSObject, AdService {
    private var rewarded: RewardedAd?
    private var interstitial: InterstitialAd?
    private var onDismiss: ((AdError?) -> Void)?
    private let log = Logger(subsystem: "com.seniuk.wordfinder", category: "ads")

    /// `nil` when the app has no AdMob app ID (the SDK would stop the app without one).
    static func makeIfAvailable() -> AdMobAdService? {
        AdMobConfig.appID == nil ? nil : AdMobAdService()
    }

    func start(personalized: Bool) async {
        setPersonalized(personalized)
        await MobileAds.shared.start()
    }

    func setPersonalized(_ personalized: Bool) {
        MobileAds.shared.requestConfiguration.publisherPrivacyPersonalizationState = personalized ? .default : .disabled
    }

    func load(_ format: AdFormat) async throws {
        do {
            switch format {
            case .rewarded:
                let ad = try await RewardedAd.load(with: AdMobConfig.unitID(.rewarded), request: Request())
                ad.fullScreenContentDelegate = self
                rewarded = ad
            case .interstitial:
                let ad = try await InterstitialAd.load(with: AdMobConfig.unitID(.interstitial), request: Request())
                ad.fullScreenContentDelegate = self
                interstitial = ad
            }
        } catch {
            throw AdError(reason: Self.reason(error))
        }
    }

    func isLoaded(_ format: AdFormat) -> Bool {
        switch format {
        case .rewarded: rewarded != nil
        case .interstitial: interstitial != nil
        }
    }

    func presentRewarded(onReward: @escaping () -> Void, onDismiss: @escaping (AdError?) -> Void) {
        guard let ad = rewarded else {
            onDismiss(AdError(reason: "not_loaded"))
            return
        }
        rewarded = nil // one use
        self.onDismiss = onDismiss
        ad.present(from: nil) {
            onReward()
        }
    }

    func presentInterstitial(onDismiss: @escaping (AdError?) -> Void) {
        guard let ad = interstitial else {
            onDismiss(AdError(reason: "not_loaded"))
            return
        }
        interstitial = nil
        self.onDismiss = onDismiss
        ad.present(from: nil)
    }

    private func finish(_ error: AdError?) {
        let callback = onDismiss
        onDismiss = nil
        callback?(error)
    }

    private static func reason(_ error: any Error) -> String {
        let nsError = error as NSError
        return "\(nsError.domain)#\(nsError.code)"
    }
}

extension AdMobAdService: FullScreenContentDelegate {
    func adDidDismissFullScreenContent(_ ad: any FullScreenPresentingAd) {
        finish(nil)
    }

    func ad(_ ad: any FullScreenPresentingAd, didFailToPresentFullScreenContentWithError error: any Error) {
        log.error("Ad failed to present: \(error.localizedDescription, privacy: .public)")
        finish(AdError(reason: Self.reason(error)))
    }
}
#endif

#if canImport(UserMessagingPlatform)
/// Google UMP: consent information on every start, the consent form when required (EEA, UK).
final class UMPConsentProvider: AdConsentProvider {
    func gatherConsent() async -> Bool {
        let parameters = RequestParameters()
        let info = ConsentInformation.shared
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            info.requestConsentInfoUpdate(with: parameters) { error in
                if let error {
                    Logger(subsystem: "com.seniuk.wordfinder", category: "ads")
                        .notice("Consent update failed: \(error.localizedDescription, privacy: .public)")
                }
                continuation.resume()
            }
        }
        do {
            try await ConsentForm.loadAndPresentIfRequired(from: nil)
        } catch {
            Logger(subsystem: "com.seniuk.wordfinder", category: "ads")
                .notice("Consent form failed: \(error.localizedDescription, privacy: .public)")
        }
        return info.canRequestAds
    }
}
#endif

#if canImport(AppTrackingTransparency)
/// App Tracking Transparency (`NSUserTrackingUsageDescription` is in the Info.plist, en + uk).
final class SystemTrackingAuthorizer: TrackingAuthorizer {
    var status: TrackingStatus { Self.map(ATTrackingManager.trackingAuthorizationStatus) }

    func request() async -> TrackingStatus {
        guard status == .notDetermined else { return status }
        return Self.map(await ATTrackingManager.requestTrackingAuthorization())
    }

    private static func map(_ status: ATTrackingManager.AuthorizationStatus) -> TrackingStatus {
        switch status {
        case .notDetermined: .notDetermined
        case .authorized: .authorized
        default: .denied
        }
    }
}
#endif

/// Builds the app's ad stack: AdMob, UMP and ATT when linked; `nil` service (ads off) otherwise.
enum AdStack {
    static func makeService() -> (any AdService)? {
        #if DEBUG
        if DebugAdService.isRequested { return DebugAdService() }
        #endif
        #if canImport(GoogleMobileAds)
        return AdMobAdService.makeIfAvailable()
        #else
        return nil
        #endif
    }

    static func makeConsent() -> (any AdConsentProvider)? {
        #if DEBUG
        if DebugAdService.isRequested { return nil }
        #endif
        #if canImport(UserMessagingPlatform)
        return UMPConsentProvider()
        #else
        return nil
        #endif
    }

    static func makeTracking() -> (any TrackingAuthorizer)? {
        #if canImport(AppTrackingTransparency)
        return SystemTrackingAuthorizer()
        #else
        return nil
        #endif
    }
}

#if DEBUG
/// `-wfFakeAds YES`: a fake ad that is always loaded and "plays" for 0.6 s, then grants its reward
/// (no SDK, no network). For screenshots of the ad offers.
final class DebugAdService: AdService {
    static var isRequested: Bool { UserDefaults.standard.bool(forKey: "wfFakeAds") }

    func start(personalized: Bool) async {}
    func setPersonalized(_ personalized: Bool) {}
    func load(_ format: AdFormat) async throws {}
    func isLoaded(_ format: AdFormat) -> Bool { true }

    func presentRewarded(onReward: @escaping () -> Void, onDismiss: @escaping (AdError?) -> Void) {
        Task {
            try? await Task.sleep(for: .milliseconds(600))
            onReward()
            onDismiss(nil)
        }
    }

    func presentInterstitial(onDismiss: @escaping (AdError?) -> Void) {
        Task {
            try? await Task.sleep(for: .milliseconds(600))
            onDismiss(nil)
        }
    }
}
#endif
