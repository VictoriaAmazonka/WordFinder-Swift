import Foundation

// Phase 8: rewarded and interstitial ads. The game never imports the ad SDK: it talks to `AdsController`
// (`app.ads`), which uses these protocols. `AdMobAdService` (Google Mobile Ads), `UMPConsentProvider` and
// `SystemTrackingAuthorizer` implement them when the SDKs are linked; tests and DEBUG screenshots use fakes.

/// The two ad formats.
enum AdFormat: String, Sendable {
    case rewarded
    case interstitial
}

/// Where an ad is offered. Raw values are the `source` parameter of `ad_offer_shown` / `ad_reward_granted`:
/// never rename them.
enum AdPlacement: String, Sendable {
    /// "Watch a short video to refill hints" in the Out-of-hints sheet.
    case outOfHints = "out_of_hints"
    /// "+30 s" when a timed game ends close to the player's best.
    case extraTime = "extra_time"
    /// Interstitial between two Quick play games.
    case betweenGames = "between_games"
}

/// A failed load or presentation. `reason` is short and stable enough for analytics (`ad_failed`).
struct AdError: Error, Equatable, Sendable {
    let reason: String
}

/// The ad SDK boundary (Google Mobile Ads in the app). Every call happens on the main actor.
protocol AdService: AnyObject {
    /// Starts the SDK. Called once, only for players who may see ads (never for Premium), after consent.
    /// `personalized` false asks for non-personalized ads.
    func start(personalized: Bool) async
    /// Changes personalization for later requests (after the tracking prompt was answered).
    func setPersonalized(_ personalized: Bool)
    /// Loads one ad of `format` (sends one ad request). Throws when no ad could be loaded.
    func load(_ format: AdFormat) async throws
    /// True while a loaded, unused ad of `format` is ready to present.
    func isLoaded(_ format: AdFormat) -> Bool
    /// Presents the loaded rewarded ad. `onReward` is called only from the SDK's reward callback (never
    /// for a skipped or failed ad); `onDismiss` exactly once, when the ad closed (error `nil`) or could not be presented.
    func presentRewarded(onReward: @escaping () -> Void, onDismiss: @escaping (AdError?) -> Void)
    /// Presents the loaded interstitial; `onDismiss` exactly once, as for `presentRewarded`.
    func presentInterstitial(onDismiss: @escaping (AdError?) -> Void)
}

/// GDPR / UK consent (Google UMP).
protocol AdConsentProvider: AnyObject {
    /// Updates the consent information and shows the consent form when it is required.
    /// Returns whether ads may be requested.
    func gatherConsent() async -> Bool
}

/// App Tracking Transparency.
enum TrackingStatus: Sendable {
    case notDetermined
    case authorized
    /// Denied or restricted.
    case denied
}

protocol TrackingAuthorizer: AnyObject {
    var status: TrackingStatus { get }
    /// Shows the system prompt (only while `.notDetermined`) and returns the answer.
    func request() async -> TrackingStatus
}

/// Ad switches, from Remote Config (`ads_enabled`, `interstitial_every_n_games`, `rewarded_daily_cap`)
/// with these local defaults.
struct AdConfig: Equatable, Sendable {
    var adsEnabled = true
    /// An interstitial at most once every N finished games.
    var interstitialEveryNGames = 3
    /// Hint-refill videos per day.
    var rewardedDailyCap = 5

    static let standard = AdConfig()

    /// Remote Config parameter names (set them in the Firebase console, `Docs/AdMob.md`).
    enum Key {
        static let adsEnabled = "ads_enabled"
        static let interstitialEveryNGames = "interstitial_every_n_games"
        static let rewardedDailyCap = "rewarded_daily_cap"
    }

    /// Keeps remote values sane: at least one game between interstitials, a cap of 0…20 hints.
    func clamped() -> AdConfig {
        AdConfig(adsEnabled: adsEnabled,
                 interstitialEveryNGames: max(1, interstitialEveryNGames),
                 rewardedDailyCap: min(20, max(0, rewardedDailyCap)))
    }
}

/// Reads `AdConfig` from Remote Config (`FirebaseAdConfigSource`).
protocol AdConfigSource: AnyObject {
    /// The last fetched and activated config, or `nil` when nothing could be read.
    func fetch() async -> AdConfig?
}
