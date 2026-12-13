import Foundation
import os
#if canImport(FirebaseRemoteConfig)
import FirebaseRemoteConfig
#endif

/// Ad switches from Firebase Remote Config (Phase 8): `ads_enabled`, `interstitial_every_n_games`,
/// `rewarded_daily_cap`. Local defaults are `AdConfig.standard`; a missing or failed fetch keeps them
/// (or the values activated on an earlier launch).
final class FirebaseAdConfigSource: AdConfigSource {
    private let log = Logger(subsystem: "com.seniuk.wordfinder", category: "ads")

    /// `nil` when Firebase is off (no `GoogleService-Info.plist`) or Remote Config is not linked.
    static func makeIfAvailable() -> FirebaseAdConfigSource? {
        #if canImport(FirebaseRemoteConfig)
        FirebaseBootstrap.isConfigured ? FirebaseAdConfigSource() : nil
        #else
        nil
        #endif
    }

    func fetch() async -> AdConfig? {
        #if canImport(FirebaseRemoteConfig)
        let remoteConfig = RemoteConfig.remoteConfig()
        let standard = AdConfig.standard
        remoteConfig.setDefaults([
            AdConfig.Key.adsEnabled: NSNumber(value: standard.adsEnabled),
            AdConfig.Key.interstitialEveryNGames: NSNumber(value: standard.interstitialEveryNGames),
            AdConfig.Key.rewardedDailyCap: NSNumber(value: standard.rewardedDailyCap),
        ])
        let settings = RemoteConfigSettings()
        settings.fetchTimeout = 5
        #if DEBUG
        settings.minimumFetchInterval = 0
        #endif
        remoteConfig.configSettings = settings
        do {
            _ = try await remoteConfig.fetchAndActivate()
        } catch {
            log.notice("Remote Config fetch failed: \(error.localizedDescription, privacy: .public)")
        }
        return AdConfig(
            adsEnabled: remoteConfig.configValue(forKey: AdConfig.Key.adsEnabled).boolValue,
            interstitialEveryNGames: remoteConfig.configValue(forKey: AdConfig.Key.interstitialEveryNGames).numberValue.intValue,
            rewardedDailyCap: remoteConfig.configValue(forKey: AdConfig.Key.rewardedDailyCap).numberValue.intValue)
        #else
        return nil
        #endif
    }
}
