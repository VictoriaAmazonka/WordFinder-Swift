import Foundation
import Observation
import os

/// App-side ads (Phase 8), `app.ads`. Views ask it what to offer and present ads through it; it never imports the SDK.
///
/// - **Premium players get zero ad requests**: the SDK is never started and nothing loads while `isPro`
///   (checked on every call; `prepare()` also waits until StoreKit has checked the entitlements once).
/// - Ads also stay off for the no-ads holdout, when Remote Config turns `ads_enabled` off, and without an `AdService`
///   (SDK not linked or no `GADApplicationIdentifier`).
/// - Consent comes first (UMP form when required); without it no ad is requested. Ads are non-personalized
///   unless App Tracking Transparency is authorized (asked after the 2nd game, behind `TrackingExplainerSheet`).
/// - One rewarded and one interstitial ad are preloaded and reloaded after use.
/// - Rewards are granted only from the SDK's reward callback.
@Observable
final class AdsController {
    /// A rewarded ad is loaded (the refill-hints button and the "+30 s" offer show only then).
    private(set) var isRewardedReady = false
    private(set) var isInterstitialReady = false
    /// A full-screen ad is on screen.
    private(set) var isPresenting = false

    @ObservationIgnored let policy: AdPolicy
    @ObservationIgnored private let service: (any AdService)?
    @ObservationIgnored private let consent: (any AdConsentProvider)?
    @ObservationIgnored private let tracking: (any TrackingAuthorizer)?
    @ObservationIgnored private let configSource: (any AdConfigSource)?
    @ObservationIgnored private let analytics: any AnalyticsService
    @ObservationIgnored private let isPro: () -> Bool
    @ObservationIgnored private let entitlementsChecked: () -> Bool
    @ObservationIgnored private let sessionCount: () -> Int
    @ObservationIgnored private var isStarted = false
    @ObservationIgnored private var isPreparing = false
    @ObservationIgnored private var hasFetchedConfig = false
    @ObservationIgnored private var loading: Set<AdFormat> = []
    /// A purchase prompt (paywall, Out-of-hints sheet) was dismissed since the last game: skip the next interstitial.
    @ObservationIgnored private var skipNextInterstitial = false
    @ObservationIgnored private let log = Logger(subsystem: "com.seniuk.wordfinder", category: "ads")

    init(service: (any AdService)?,
         consent: (any AdConsentProvider)? = nil,
         tracking: (any TrackingAuthorizer)? = nil,
         configSource: (any AdConfigSource)? = nil,
         policy: AdPolicy = AdPolicy(),
         analytics: any AnalyticsService,
         isPro: @escaping () -> Bool,
         entitlementsChecked: @escaping () -> Bool = { true },
         sessionCount: @escaping () -> Int) {
        self.service = service
        self.consent = consent
        self.tracking = tracking
        self.configSource = configSource
        self.policy = policy
        self.analytics = analytics
        self.isPro = isPro
        self.entitlementsChecked = entitlementsChecked
        self.sessionCount = sessionCount
        if service != nil, !isPro() {
            analytics.track(.adsGroup(holdout: policy.isHoldout))
        }
    }

    /// Ads may run for this player at all (free, not in the holdout, switched on, SDK available).
    var isEligible: Bool {
        service != nil && !isPro() && policy.config.adsEnabled && !policy.isHoldout
    }

    // MARK: - Start and preload

    /// Launch and every return to the foreground: Remote Config, consent, SDK start (once), preload.
    /// Does nothing for Premium players, so they never send an ad request.
    func prepare() async {
        guard isEligible, entitlementsChecked(), !isPreparing else { return }
        isPreparing = true
        defer { isPreparing = false }
        if !hasFetchedConfig, let configSource {
            hasFetchedConfig = true
            if let config = await configSource.fetch() { policy.config = config.clamped() }
        }
        guard isEligible else { return }
        if !isStarted {
            let canRequest = await consent?.gatherConsent() ?? true
            // Re-check: the player may have bought Premium while the consent form was up.
            guard canRequest, isEligible, let service else { return }
            await service.start(personalized: tracking?.status == .authorized)
            isStarted = true
            log.info("Ads started")
        }
        preload()
    }

    /// Loads whatever is missing (one rewarded, one interstitial).
    func preload() {
        guard isStarted, isEligible, let service else { return }
        updateReadiness()
        for format in [AdFormat.rewarded, .interstitial] where !service.isLoaded(format) && !loading.contains(format) {
            loading.insert(format)
            Task {
                do {
                    try await service.load(format)
                } catch {
                    let reason = (error as? AdError)?.reason ?? String(describing: error)
                    log.notice("Ad load failed: \(reason, privacy: .public)")
                    analytics.track(.adFailed(format: format, reason: reason))
                }
                loading.remove(format)
                updateReadiness()
            }
        }
    }

    /// Premium bought (or refunded): drops the offers at once. Nothing more is loaded while Premium.
    func premiumDidChange() {
        updateReadiness()
        if !isPro() { Task { await prepare() } }
    }

    private func updateReadiness() {
        let eligible = isStarted && isEligible
        isRewardedReady = eligible && (service?.isLoaded(.rewarded) ?? false)
        isInterstitialReady = eligible && (service?.isLoaded(.interstitial) ?? false)
    }

    // MARK: - Rewarded

    /// The Out-of-hints sheet may show "Watch a short video to refill hints".
    var canOfferRewardedHint: Bool {
        isRewardedReady && isEligible && policy.rewardedHintsLeftToday > 0
    }

    /// "+30 s" may be offered for a timed game that ended with `score` against an earlier best.
    func canOfferExtraTime(mode: GameMode, score: Int, previousBest: Int?) -> Bool {
        isRewardedReady && isEligible
            && AdPolicy.isExtraTimeEligible(mode: mode, score: score, previousBest: previousBest)
    }

    /// Logs `ad_offer_shown` (call when an offer becomes visible).
    func offerShown(_ format: AdFormat, _ placement: AdPlacement) {
        analytics.track(.adOfferShown(format: format, placement: placement))
    }

    /// Presents the rewarded ad. `onReward` runs only from the SDK's reward callback; `completion` gets
    /// whether the reward was earned, once the ad is gone (also when nothing could be shown).
    func showRewarded(_ placement: AdPlacement, onReward: @escaping () -> Void,
                      completion: @escaping (_ rewarded: Bool) -> Void) {
        let allowed = placement == .outOfHints ? canOfferRewardedHint : (isRewardedReady && isEligible)
        guard allowed, let service else {
            completion(false)
            return
        }
        isPresenting = true
        var earned = false
        service.presentRewarded(onReward: { [weak self] in
            guard let self, !earned else { return }
            earned = true
            if placement == .outOfHints { policy.recordRewardedHint() }
            analytics.track(.adRewardGranted(placement: placement))
            onReward()
        }, onDismiss: { [weak self] error in
            guard let self else { return }
            isPresenting = false
            if let error {
                analytics.track(.adFailed(format: .rewarded, reason: error.reason))
            } else {
                analytics.track(.adWatched(format: .rewarded))
            }
            updateReadiness()
            preload()
            completion(earned)
        })
    }

    // MARK: - Interstitial

    /// Call when any game ends (Daily games are ignored by the pacing).
    func gameFinished(_ mode: GameMode) {
        guard service != nil, !isPro() else { return }
        policy.recordGameFinished(mode)
    }

    /// A purchase prompt (paywall or Out-of-hints sheet) closed without a purchase: no interstitial right after it.
    func purchasePromptDismissed() {
        skipNextInterstitial = true
    }

    /// Between games (leaving Game over): shows an interstitial when the pacing allows, then runs `completion`.
    /// Runs `completion` at once when no ad is due.
    func showInterstitialIfDue(after mode: GameMode, completion: @escaping () -> Void) {
        let skip = skipNextInterstitial
        skipNextInterstitial = false
        guard !skip, isInterstitialReady, isEligible, let service,
              policy.isInterstitialDue(after: mode, sessionCount: sessionCount()) else {
            completion()
            return
        }
        offerShown(.interstitial, .betweenGames)
        isPresenting = true
        service.presentInterstitial { [weak self] error in
            guard let self else { return }
            isPresenting = false
            if let error {
                analytics.track(.adFailed(format: .interstitial, reason: error.reason))
            } else {
                policy.recordInterstitialShown()
                analytics.track(.adWatched(format: .interstitial))
            }
            updateReadiness()
            preload()
            completion()
        }
    }

    // MARK: - Tracking (ATT)

    /// The explainer (and then the system prompt) is due: after the 2nd game, once, free players only.
    var isTrackingExplainerDue: Bool {
        isEligible && tracking?.status == .notDetermined && policy.isTrackingPromptDue
    }

    /// After the explainer: the system prompt. Personalized ads only when authorized.
    func requestTracking() async {
        guard let tracking else { return }
        policy.recordTrackingAsked()
        let status = await tracking.request()
        service?.setPersonalized(status == .authorized && isEligible)
    }
}
