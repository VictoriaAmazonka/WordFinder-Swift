import Foundation
import Testing
@testable import WordFinder

// MARK: - Fakes

/// Ad SDK stand-in. Records every call; the test decides whether loads succeed and fires the SDK callbacks itself
/// (`fireReward()`, `dismiss(error:)`), so a reward can only come from the "SDK reward callback".
final class FakeAdService: AdService {
    var startCalls: [Bool] = []
    var personalizedCalls: [Bool] = []
    var loadCalls: [AdFormat] = []
    var loadSucceeds: [AdFormat: Bool] = [.rewarded: true, .interstitial: true]
    var loaded: Set<AdFormat> = []
    var rewardedPresentations = 0
    var interstitialPresentations = 0

    private var pendingReward: (() -> Void)?
    private var pendingDismiss: ((AdError?) -> Void)?

    var startCount: Int { startCalls.count }
    func loads(_ format: AdFormat) -> Int { loadCalls.filter { $0 == format }.count }
    var presentCount: Int { rewardedPresentations + interstitialPresentations }

    func start(personalized: Bool) async { startCalls.append(personalized) }
    func setPersonalized(_ personalized: Bool) { personalizedCalls.append(personalized) }

    func load(_ format: AdFormat) async throws {
        loadCalls.append(format)
        guard loadSucceeds[format] ?? false else { throw AdError(reason: "no_fill") }
        loaded.insert(format)
    }

    func isLoaded(_ format: AdFormat) -> Bool { loaded.contains(format) }

    func presentRewarded(onReward: @escaping () -> Void, onDismiss: @escaping (AdError?) -> Void) {
        rewardedPresentations += 1
        loaded.remove(.rewarded)
        pendingReward = onReward
        pendingDismiss = onDismiss
    }

    func presentInterstitial(onDismiss: @escaping (AdError?) -> Void) {
        interstitialPresentations += 1
        loaded.remove(.interstitial)
        pendingDismiss = onDismiss
    }

    /// The SDK's reward callback (keeps the closure: a second call tests double delivery).
    func fireReward() { pendingReward?() }

    /// The ad closed (`nil`) or could not be presented (an error).
    func dismiss(error: AdError? = nil) {
        let dismiss = pendingDismiss
        pendingDismiss = nil
        dismiss?(error)
    }
}

final class FakeConsent: AdConsentProvider {
    var answer = true
    var calls = 0
    func gatherConsent() async -> Bool {
        calls += 1
        return answer
    }
}

final class FakeTracking: TrackingAuthorizer {
    var status: TrackingStatus = .notDetermined
    var answer: TrackingStatus = .authorized
    var requests = 0
    func request() async -> TrackingStatus {
        requests += 1
        status = answer
        return answer
    }
}

final class FakeAdConfigSource: AdConfigSource {
    var config: AdConfig?
    var fetches = 0
    init(_ config: AdConfig?) { self.config = config }
    func fetch() async -> AdConfig? {
        fetches += 1
        return config
    }
}

/// Lets the main actor run the load tasks `AdsController.preload()` starts.
private func settle() async {
    for _ in 0..<50 { await Task.yield() }
}

// MARK: - AdsController

/// Phase 8: `AdsController` (Premium, consent, holdout, remote config, rewards, cap, interstitial pacing, tracking).
@MainActor
struct AdsControllerTests {
    /// Isolated defaults, a movable clock, a Premium flag and a session count.
    final class Env {
        let defaults = UserDefaults(suiteName: "AdsTests.\(UUID().uuidString)")!
        var now = ISO8601DateFormatter().date(from: "2026-12-13T10:00:00Z")!
        var isPro = false
        var entitlementsChecked = true
        var sessionCount = 2
        /// Not in the holdout by default.
        var percentile = 50
        var percentileDraws = 0
        let service = FakeAdService()
        let consent = FakeConsent()
        let tracking = FakeTracking()
        let analytics = SpyAnalytics()
        var configSource: FakeAdConfigSource?

        var calendar: Calendar {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(identifier: "UTC")!
            return calendar
        }

        func makePolicy() -> AdPolicy {
            AdPolicy(defaults: defaults, calendar: calendar, now: { [self] in now },
                     percentile: { [self] in
                         percentileDraws += 1
                         return percentile
                     })
        }

        func makeController(withService: Bool = true) -> AdsController {
            AdsController(service: withService ? service : nil, consent: consent, tracking: tracking,
                          configSource: configSource, policy: makePolicy(), analytics: analytics,
                          isPro: { [self] in isPro },
                          entitlementsChecked: { [self] in entitlementsChecked },
                          sessionCount: { [self] in sessionCount })
        }

        /// A started controller with both ads loaded.
        func readyController() async -> AdsController {
            let ads = makeController()
            await ads.prepare()
            await settle()
            return ads
        }
    }

    // MARK: Premium never asks for ads

    @Test func premiumNeverStartsOrLoadsOrPresents() async {
        let env = Env()
        env.isPro = true
        let ads = env.makeController()
        await ads.prepare()
        await settle()
        #expect(env.consent.calls == 0)
        #expect(env.service.startCount == 0)
        #expect(env.service.loadCalls.isEmpty)
        #expect(!ads.isEligible)
        #expect(!ads.canOfferRewardedHint)
        #expect(!ads.canOfferExtraTime(mode: .timed(minutes: 2), score: 5, previousBest: 8))

        var rewarded: Bool?
        var rewardCalls = 0
        ads.showRewarded(.outOfHints, onReward: { rewardCalls += 1 }, completion: { rewarded = $0 })
        #expect(rewarded == false)
        ads.showRewarded(.extraTime, onReward: { rewardCalls += 1 }, completion: { rewarded = $0 })
        #expect(rewarded == false)
        #expect(rewardCalls == 0)

        var continued = false
        ads.gameFinished(.timed(minutes: 2))
        ads.gameFinished(.timed(minutes: 2))
        ads.gameFinished(.timed(minutes: 2))
        ads.showInterstitialIfDue(after: .timed(minutes: 2)) { continued = true }
        #expect(continued)
        #expect(env.service.presentCount == 0)
        #expect(ads.policy.gamesFinished == 0, "Premium games are not counted")
        #expect(!ads.isTrackingExplainerDue)
        #expect(!env.analytics.events.contains { $0.name == "ads_group" }, "no ads group for Premium")
        #expect(env.analytics.events.isEmpty)
    }

    @Test func becomingPremiumDropsOffersAndStopsLoading() async {
        let env = Env()
        env.service.loadSucceeds[.interstitial] = false
        let ads = await env.readyController()
        #expect(ads.canOfferRewardedHint)
        #expect(ads.canOfferExtraTime(mode: .timed(minutes: 2), score: 5, previousBest: 8))
        let loadsBefore = env.service.loadCalls.count

        env.isPro = true
        ads.premiumDidChange()
        await settle()
        #expect(!ads.isRewardedReady && !ads.isInterstitialReady)
        #expect(!ads.canOfferRewardedHint)
        #expect(!ads.canOfferExtraTime(mode: .timed(minutes: 2), score: 5, previousBest: 8))
        // The interstitial is still missing, but nothing more is requested while Premium.
        env.service.loadSucceeds[.interstitial] = true
        ads.preload()
        await ads.prepare()
        await settle()
        #expect(env.service.loadCalls.count == loadsBefore)
        var rewarded: Bool?
        ads.showRewarded(.outOfHints, onReward: {}, completion: { rewarded = $0 })
        #expect(rewarded == false)
        #expect(env.service.presentCount == 0)
    }

    @Test func refundLoadsAgain() async {
        let env = Env()
        env.service.loadSucceeds[.interstitial] = false
        let ads = await env.readyController()
        env.isPro = true
        ads.premiumDidChange()
        env.isPro = false
        env.service.loadSucceeds[.interstitial] = true
        ads.premiumDidChange()
        await settle()
        #expect(ads.isInterstitialReady)
        #expect(env.service.startCount == 1, "the SDK starts once")
    }

    @Test func nothingStartsBeforeEntitlementsWereChecked() async {
        let env = Env()
        env.entitlementsChecked = false
        let ads = env.makeController()
        await ads.prepare()
        await settle()
        #expect(env.consent.calls == 0)
        #expect(env.service.startCount == 0)
        #expect(env.service.loadCalls.isEmpty)

        env.entitlementsChecked = true
        await ads.prepare()
        await settle()
        #expect(env.service.startCount == 1)
        #expect(env.service.loads(.rewarded) == 1 && env.service.loads(.interstitial) == 1)
    }

    @Test func withoutAnAdServiceNothingHappens() async {
        let env = Env()
        let ads = env.makeController(withService: false)
        await ads.prepare()
        #expect(!ads.isEligible)
        #expect(env.consent.calls == 0)
        #expect(env.analytics.events.isEmpty)
        var continued = false
        ads.showInterstitialIfDue(after: .timed(minutes: 2)) { continued = true }
        #expect(continued)
    }

    // MARK: Consent, holdout, remote config

    @Test func freePlayerWithConsentStartsOnceAndPreloadsBoth() async {
        let env = Env()
        let ads = await env.readyController()
        #expect(env.consent.calls == 1)
        #expect(env.service.startCalls == [false], "non-personalized until tracking is authorized")
        #expect(env.service.loads(.rewarded) == 1 && env.service.loads(.interstitial) == 1)
        #expect(ads.isRewardedReady && ads.isInterstitialReady)
        #expect(env.analytics.events == [.adsGroup(holdout: false)])

        // Foreground again: no second start, no second consent form, nothing loaded twice.
        await ads.prepare()
        await settle()
        #expect(env.consent.calls == 1)
        #expect(env.service.startCount == 1)
        #expect(env.service.loadCalls.count == 2)
    }

    @Test func alreadyLoadedAdsAreReadyWithoutANewRequest() async {
        let env = Env()
        // The SDK already holds both ads (e.g. a fake that is always loaded): preload marks them ready, loads nothing.
        env.service.loaded = [.rewarded, .interstitial]
        let ads = env.makeController()
        await ads.prepare()
        #expect(ads.isRewardedReady && ads.isInterstitialReady)
        #expect(ads.canOfferRewardedHint)
        await settle()
        #expect(env.service.loadCalls.isEmpty)
    }

    @Test func authorizedTrackingStartsPersonalized() async {
        let env = Env()
        env.tracking.status = .authorized
        _ = await env.readyController()
        #expect(env.service.startCalls == [true])
    }

    @Test func withoutConsentNothingIsRequested() async {
        let env = Env()
        env.consent.answer = false
        let ads = env.makeController()
        await ads.prepare()
        await settle()
        #expect(env.consent.calls == 1)
        #expect(env.service.startCount == 0)
        #expect(env.service.loadCalls.isEmpty)
        ads.preload()
        await settle()
        #expect(env.service.loadCalls.isEmpty)
        #expect(!ads.canOfferRewardedHint)
    }

    @Test func failedLoadIsLoggedAndRetriedOnTheNextPreload() async {
        let env = Env()
        env.service.loadSucceeds[.rewarded] = false
        let ads = await env.readyController()
        #expect(!ads.isRewardedReady && ads.isInterstitialReady)
        #expect(env.analytics.events.contains(.adFailed(format: .rewarded, reason: "no_fill")))
        env.service.loadSucceeds[.rewarded] = true
        ads.preload()
        await settle()
        #expect(ads.isRewardedReady)
        #expect(env.service.loads(.rewarded) == 2 && env.service.loads(.interstitial) == 1)
    }

    @Test func holdoutGetsNoAdsAtAll() async {
        let env = Env()
        env.percentile = 9
        let ads = await env.readyController()
        #expect(ads.policy.isHoldout)
        #expect(!ads.isEligible)
        #expect(env.consent.calls == 0)
        #expect(env.service.startCount == 0)
        #expect(env.service.loadCalls.isEmpty)
        #expect(env.analytics.events == [.adsGroup(holdout: true)])
        var continued = false
        ads.showInterstitialIfDue(after: .timed(minutes: 2)) { continued = true }
        #expect(continued && env.service.presentCount == 0)
    }

    @Test func holdoutBoundaryIsTenPercent() {
        let env = Env()
        env.percentile = 10
        #expect(!env.makePolicy().isHoldout)
        let other = Env()
        other.percentile = 0
        #expect(other.makePolicy().isHoldout)
    }

    @Test func holdoutIsDrawnOnceAndStored() {
        let env = Env()
        env.percentile = 3
        let policy = env.makePolicy()
        #expect(policy.isHoldout)
        #expect(policy.isHoldout)
        #expect(env.percentileDraws == 1)
        #expect(env.defaults.object(forKey: AdPolicy.Key.holdout) as? Bool == true)
        #expect(AdPolicy.Key.holdout == "Ads.Holdout")

        // A relaunch reuses the stored draw, whatever the next random number.
        env.percentile = 99
        #expect(env.makePolicy().isHoldout)
        #expect(env.percentileDraws == 1)
    }

    @Test func remoteSwitchTurnsAdsOff() async {
        let env = Env()
        env.configSource = FakeAdConfigSource(AdConfig(adsEnabled: false, interstitialEveryNGames: 3, rewardedDailyCap: 5))
        let ads = env.makeController()
        await ads.prepare()
        await settle()
        #expect(env.configSource?.fetches == 1)
        #expect(!ads.isEligible)
        #expect(env.consent.calls == 0)
        #expect(env.service.startCount == 0)
        #expect(env.service.loadCalls.isEmpty)
    }

    @Test func remoteConfigIsClampedAndFetchedOnce() async {
        let env = Env()
        env.configSource = FakeAdConfigSource(AdConfig(adsEnabled: true, interstitialEveryNGames: 0, rewardedDailyCap: 99))
        let ads = await env.readyController()
        #expect(ads.policy.config == AdConfig(adsEnabled: true, interstitialEveryNGames: 1, rewardedDailyCap: 20))
        await ads.prepare()
        #expect(env.configSource?.fetches == 1)

        #expect(AdConfig(adsEnabled: true, interstitialEveryNGames: -4, rewardedDailyCap: -1).clamped()
            == AdConfig(adsEnabled: true, interstitialEveryNGames: 1, rewardedDailyCap: 0))
        #expect(AdConfig.standard == AdConfig(adsEnabled: true, interstitialEveryNGames: 3, rewardedDailyCap: 5))
        #expect(AdConfig.Key.adsEnabled == "ads_enabled")
        #expect(AdConfig.Key.interstitialEveryNGames == "interstitial_every_n_games")
        #expect(AdConfig.Key.rewardedDailyCap == "rewarded_daily_cap")
    }

    @Test func missingRemoteConfigKeepsDefaults() async {
        let env = Env()
        env.configSource = FakeAdConfigSource(nil)
        let ads = await env.readyController()
        #expect(ads.policy.config == .standard)
        #expect(env.service.startCount == 1)
    }

    // MARK: Rewards only from the SDK callback

    @Test func rewardIsGrantedOnlyFromTheRewardCallback() async {
        let env = Env()
        let ads = await env.readyController()
        var rewards = 0
        var completion: Bool?
        ads.showRewarded(.outOfHints, onReward: { rewards += 1 }, completion: { completion = $0 })
        #expect(env.service.rewardedPresentations == 1)
        #expect(ads.isPresenting)
        // Presenting alone grants nothing.
        #expect(rewards == 0)
        #expect(completion == nil)
        #expect(ads.policy.rewardedHintsToday == 0)

        env.service.fireReward()
        #expect(rewards == 1)
        #expect(ads.policy.rewardedHintsToday == 1)
        #expect(completion == nil, "completion waits for the ad to close")
        // A second reward callback for the same ad grants nothing more.
        env.service.fireReward()
        #expect(rewards == 1)
        #expect(ads.policy.rewardedHintsToday == 1)

        env.service.dismiss()
        #expect(completion == true)
        #expect(!ads.isPresenting)
        #expect(env.analytics.events.filter { $0 == .adRewardGranted(placement: .outOfHints) }.count == 1)
        #expect(env.analytics.events.contains(.adWatched(format: .rewarded)))
        // The used ad is replaced.
        await settle()
        #expect(env.service.loads(.rewarded) == 2)
        #expect(ads.isRewardedReady)
    }

    @Test func closingWithoutTheRewardGrantsNothing() async {
        let env = Env()
        let ads = await env.readyController()
        var rewards = 0
        var completion: Bool?
        ads.showRewarded(.outOfHints, onReward: { rewards += 1 }, completion: { completion = $0 })
        env.service.dismiss()
        #expect(completion == false)
        #expect(rewards == 0)
        #expect(ads.policy.rewardedHintsToday == 0)
        #expect(!env.analytics.events.contains { $0.name == "ad_reward_granted" })
        #expect(env.analytics.events.contains(.adWatched(format: .rewarded)))
    }

    @Test func presentationFailureIsLogged() async {
        let env = Env()
        let ads = await env.readyController()
        var completion: Bool?
        ads.showRewarded(.outOfHints, onReward: {}, completion: { completion = $0 })
        env.service.dismiss(error: AdError(reason: "expired"))
        #expect(completion == false)
        #expect(!ads.isPresenting)
        #expect(env.analytics.events.contains(.adFailed(format: .rewarded, reason: "expired")))
        #expect(!env.analytics.events.contains(.adWatched(format: .rewarded)))
        #expect(ads.policy.rewardedHintsToday == 0)
    }

    @Test func extraTimeRewardDoesNotUseTheHintCap() async {
        let env = Env()
        let ads = await env.readyController()
        var rewards = 0
        var completion: Bool?
        ads.showRewarded(.extraTime, onReward: { rewards += 1 }, completion: { completion = $0 })
        env.service.fireReward()
        env.service.dismiss()
        #expect(rewards == 1 && completion == true)
        #expect(ads.policy.rewardedHintsToday == 0)
        #expect(env.analytics.events.contains(.adRewardGranted(placement: .extraTime)))
    }

    @Test func noRewardedAdLoadedMeansNoOffer() async {
        let env = Env()
        env.service.loadSucceeds[.rewarded] = false
        let ads = await env.readyController()
        #expect(!ads.canOfferRewardedHint)
        #expect(!ads.canOfferExtraTime(mode: .timed(minutes: 2), score: 5, previousBest: 8))
        var completion: Bool?
        ads.showRewarded(.outOfHints, onReward: {}, completion: { completion = $0 })
        #expect(completion == false)
        #expect(env.service.presentCount == 0)
    }

    @Test func offerShownIsLogged() async {
        let env = Env()
        let ads = env.makeController()
        ads.offerShown(.rewarded, .outOfHints)
        #expect(env.analytics.events.last == .adOfferShown(format: .rewarded, placement: .outOfHints))
    }

    // MARK: Rewarded cap

    private func watchRewardedHint(_ ads: AdsController, _ env: Env) async -> Bool {
        var completion: Bool?
        ads.showRewarded(.outOfHints, onReward: {}, completion: { completion = $0 })
        env.service.fireReward()
        env.service.dismiss()
        await settle()
        return completion ?? false
    }

    @Test func fiveRewardedHintsPerDayThenTheNextDay() async {
        let env = Env()
        let ads = await env.readyController()
        for _ in 0..<5 {
            #expect(ads.canOfferRewardedHint)
            #expect(await watchRewardedHint(ads, env))
        }
        #expect(ads.policy.rewardedHintsToday == 5)
        #expect(ads.policy.rewardedHintsLeftToday == 0)
        #expect(ads.isRewardedReady, "an ad is loaded, but the cap is reached")
        #expect(!ads.canOfferRewardedHint)
        #expect(!(await watchRewardedHint(ads, env)))
        #expect(env.service.rewardedPresentations == 5)
        // The "+30 s" offer is not limited by the hint cap.
        #expect(ads.canOfferExtraTime(mode: .timed(minutes: 2), score: 5, previousBest: 8))

        // Later the same day: still capped. Next calendar day: reset.
        env.now += 13 * 3600 - 1 // 22:59:59 UTC
        #expect(!ads.canOfferRewardedHint)
        env.now += 2 * 3600
        #expect(ads.policy.rewardedHintsToday == 0)
        #expect(ads.canOfferRewardedHint)
    }

    @Test func remoteRewardedCapIsRespected() async {
        let env = Env()
        env.configSource = FakeAdConfigSource(AdConfig(adsEnabled: true, interstitialEveryNGames: 3, rewardedDailyCap: 2))
        let ads = await env.readyController()
        #expect(await watchRewardedHint(ads, env))
        #expect(await watchRewardedHint(ads, env))
        #expect(!ads.canOfferRewardedHint)
    }

    @Test func zeroRemoteCapOffersNoHintVideo() async {
        let env = Env()
        env.configSource = FakeAdConfigSource(AdConfig(adsEnabled: true, interstitialEveryNGames: 3, rewardedDailyCap: 0))
        let ads = await env.readyController()
        #expect(ads.isRewardedReady)
        #expect(!ads.canOfferRewardedHint)
    }

    // MARK: Interstitial pacing

    private func finish(_ ads: AdsController, games: Int, mode: GameMode = .timed(minutes: 2)) {
        for _ in 0..<games { ads.gameFinished(mode) }
    }

    /// Calls `showInterstitialIfDue`; returns whether an ad was presented (dismissing it) and checks completion ran.
    private func leaveGameOver(_ ads: AdsController, _ env: Env, after mode: GameMode = .timed(minutes: 2)) async -> Bool {
        let before = env.service.interstitialPresentations
        var continued = false
        ads.showInterstitialIfDue(after: mode) { continued = true }
        let shown = env.service.interstitialPresentations > before
        if shown {
            #expect(!continued, "completion waits for the ad")
            env.service.dismiss()
        }
        #expect(continued)
        await settle()
        return shown
    }

    @Test func interstitialEveryThirdGame() async {
        let env = Env()
        let ads = await env.readyController()
        finish(ads, games: 1)
        #expect(!(await leaveGameOver(ads, env)))
        finish(ads, games: 1)
        #expect(!(await leaveGameOver(ads, env)))
        finish(ads, games: 1)
        #expect(ads.policy.gamesSinceInterstitial == 3)
        #expect(await leaveGameOver(ads, env))
        #expect(env.analytics.events.contains(.adOfferShown(format: .interstitial, placement: .betweenGames)))
        #expect(env.analytics.events.contains(.adWatched(format: .interstitial)))
        #expect(ads.policy.gamesSinceInterstitial == 0)
        #expect(env.defaults.object(forKey: AdPolicy.Key.lastInterstitialAt) as? Date == env.now)
        // Reloaded after use.
        #expect(env.service.loads(.interstitial) == 2)
        #expect(ads.isInterstitialReady)
    }

    @Test func neverInTheFirstSession() async {
        let env = Env()
        env.sessionCount = 1
        let ads = await env.readyController()
        finish(ads, games: 5)
        #expect(!(await leaveGameOver(ads, env)))
        env.sessionCount = 2
        #expect(await leaveGameOver(ads, env))
    }

    @Test func atLeastThreeMinutesApart() async {
        let env = Env()
        let ads = await env.readyController()
        finish(ads, games: 3)
        #expect(await leaveGameOver(ads, env))
        finish(ads, games: 3)
        env.now += AdPolicy.minInterstitialGap - 1
        #expect(!(await leaveGameOver(ads, env)))
        env.now += 1
        #expect(await leaveGameOver(ads, env))
    }

    @Test func dailyGamesNeitherCountNorShow() async {
        let env = Env()
        let ads = await env.readyController()
        finish(ads, games: 5, mode: .daily(number: 13))
        #expect(ads.policy.gamesSinceInterstitial == 0)
        #expect(ads.policy.gamesFinished == 0)
        finish(ads, games: 3)
        #expect(!(await leaveGameOver(ads, env, after: .daily(number: 13))))
        #expect(await leaveGameOver(ads, env, after: .freeplay))
    }

    @Test func skippedOnceAfterADismissedPurchasePrompt() async {
        let env = Env()
        let ads = await env.readyController()
        finish(ads, games: 3)
        ads.purchasePromptDismissed()
        #expect(!(await leaveGameOver(ads, env)))
        // Only that once: the next exit shows it (the game count was kept).
        #expect(await leaveGameOver(ads, env))
    }

    @Test func remoteInterstitialFrequencyIsRespected() async {
        let env = Env()
        env.configSource = FakeAdConfigSource(AdConfig(adsEnabled: true, interstitialEveryNGames: 5, rewardedDailyCap: 5))
        let ads = await env.readyController()
        finish(ads, games: 4)
        #expect(!(await leaveGameOver(ads, env)))
        finish(ads, games: 1)
        #expect(await leaveGameOver(ads, env))
    }

    @Test func failedInterstitialIsLoggedAndNotCounted() async {
        let env = Env()
        let ads = await env.readyController()
        finish(ads, games: 3)
        var continued = false
        ads.showInterstitialIfDue(after: .timed(minutes: 2)) { continued = true }
        env.service.dismiss(error: AdError(reason: "expired"))
        #expect(continued)
        #expect(env.analytics.events.contains(.adFailed(format: .interstitial, reason: "expired")))
        #expect(ads.policy.gamesSinceInterstitial == 3)
        #expect(env.defaults.object(forKey: AdPolicy.Key.lastInterstitialAt) == nil)
    }

    @Test func noInterstitialLoadedMeansNoWait() async {
        let env = Env()
        env.service.loadSucceeds[.interstitial] = false
        let ads = await env.readyController()
        finish(ads, games: 3)
        #expect(!(await leaveGameOver(ads, env)))
    }

    // MARK: Tracking prompt

    @Test func trackingExplainerAfterTheSecondGameOnce() async {
        let env = Env()
        let ads = await env.readyController()
        #expect(!ads.isTrackingExplainerDue)
        finish(ads, games: 1)
        #expect(!ads.isTrackingExplainerDue)
        finish(ads, games: 1, mode: .daily(number: 13))
        #expect(!ads.isTrackingExplainerDue, "Daily games don't count")
        finish(ads, games: 1)
        #expect(ads.isTrackingExplainerDue)

        await ads.requestTracking()
        #expect(env.tracking.requests == 1)
        #expect(env.service.personalizedCalls == [true])
        #expect(env.defaults.bool(forKey: AdPolicy.Key.trackingAsked))
        #expect(!ads.isTrackingExplainerDue)
        // Asked once, even if the status were somehow still undetermined.
        env.tracking.status = .notDetermined
        finish(ads, games: 3)
        #expect(!ads.isTrackingExplainerDue)
    }

    @Test func deniedTrackingKeepsAdsNonPersonalized() async {
        let env = Env()
        env.tracking.answer = .denied
        let ads = await env.readyController()
        finish(ads, games: 2)
        await ads.requestTracking()
        #expect(env.service.personalizedCalls == [false])
    }

    @Test func trackingExplainerNeedsAnUndeterminedStatus() async {
        let env = Env()
        env.tracking.status = .denied
        let ads = await env.readyController()
        finish(ads, games: 2)
        #expect(!ads.isTrackingExplainerDue)
        env.tracking.status = .authorized
        #expect(!ads.isTrackingExplainerDue)
    }

    @Test func trackingExplainerNeverForHoldout() async {
        let env = Env()
        env.percentile = 0
        let ads = await env.readyController()
        finish(ads, games: 2)
        #expect(!ads.isTrackingExplainerDue)
    }
}

// MARK: - AdPolicy

@MainActor
struct AdPolicyTests {
    @Test func extraTimeEligibility() {
        let two = GameMode.timed(minutes: 2)
        #expect(AdPolicy.isExtraTimeEligible(mode: two, score: 8, previousBest: 10))
        #expect(AdPolicy.isExtraTimeEligible(mode: .timed(minutes: 10), score: 10, previousBest: 10), "a tie is not beaten yet")
        #expect(AdPolicy.isExtraTimeEligible(mode: two, score: 0, previousBest: 10), "10 words away is still in the window")
        #expect(!AdPolicy.isExtraTimeEligible(mode: two, score: 0, previousBest: 11), "11 words away is not")
        #expect(AdPolicy.isExtraTimeEligible(mode: two, score: 5, previousBest: 15))
        #expect(!AdPolicy.isExtraTimeEligible(mode: two, score: 4, previousBest: 15))
        #expect(!AdPolicy.isExtraTimeEligible(mode: two, score: 11, previousBest: 10), "the best is already beaten")
        #expect(!AdPolicy.isExtraTimeEligible(mode: two, score: 0, previousBest: 0))
        #expect(!AdPolicy.isExtraTimeEligible(mode: two, score: 3, previousBest: nil))
        #expect(!AdPolicy.isExtraTimeEligible(mode: .freeplay, score: 8, previousBest: 10))
        #expect(!AdPolicy.isExtraTimeEligible(mode: .daily(number: 13), score: 4, previousBest: 5))
        #expect(AdPolicy.extraTimeSeconds == 30)
        #expect(AdPolicy.extraTimeWindow == 10)
    }

    @Test func storedKeysAreStable() {
        // Stored `UserDefaults` keys: never rename them.
        #expect(AdPolicy.Key.holdout == "Ads.Holdout")
        #expect(AdPolicy.Key.gamesFinished == "Ads.GamesFinished")
        #expect(AdPolicy.Key.gamesSinceInterstitial == "Ads.GamesSinceInterstitial")
        #expect(AdPolicy.Key.lastInterstitialAt == "Ads.LastInterstitialAt")
        #expect(AdPolicy.Key.rewardedHints == "Ads.RewardedHints")
        #expect(AdPolicy.Key.rewardedHintsDate == "Ads.RewardedHintsDate")
        #expect(AdPolicy.Key.trackingAsked == "Ads.TrackingAsked")
        #expect(AdPlacement.outOfHints.rawValue == "out_of_hints")
        #expect(AdPlacement.extraTime.rawValue == "extra_time")
        #expect(AdPlacement.betweenGames.rawValue == "between_games")
        #expect(AdFormat.rewarded.rawValue == "rewarded")
        #expect(AdFormat.interstitial.rawValue == "interstitial")
    }

    @Test func pacingSurvivesARelaunch() {
        let defaults = UserDefaults(suiteName: "AdPolicyTests.\(UUID().uuidString)")!
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let first = AdPolicy(defaults: defaults, now: { now })
        first.recordGameFinished(.timed(minutes: 5))
        first.recordGameFinished(.freeplay)
        first.recordRewardedHint()
        let second = AdPolicy(defaults: defaults, now: { now })
        #expect(second.gamesFinished == 2)
        #expect(second.gamesSinceInterstitial == 2)
        #expect(second.rewardedHintsToday == 1)
        #expect(second.rewardedHintsLeftToday == 4)
    }
}

// MARK: - Hints, stars, extra time in the engine

@MainActor
struct AdsGameTests {
    let defaults = UserDefaults(suiteName: "AdsGameTests-\(UUID().uuidString)")!
    let data = FakeData(["level", "beat", "song"])

    private func makeEngine(timer: GameTimer = GameTimer(tickInterval: .seconds(3600))) -> (GameEngine, GameEngineTests.Recorder) {
        var seed: UInt64 = 0
        let engine = GameEngine(
            data: data,
            hints: HintPolicy(defaults: defaults, isPro: { false }),
            timer: timer,
            isPro: { false },
            makeBoard: { target, noise, language, size in
                seed += 1
                return WordFitter.makeBoard(target: target, noise: noise, language: language, gridSize: size,
                                            rng: SplitMix64(seed: seed))
            })
        let recorder = GameEngineTests.Recorder()
        engine.onEvent = { recorder.events.append($0) }
        return (engine, recorder)
    }

    private func setDailyHints(_ count: Int) {
        defaults.set(count, forKey: "HintsLeftPerDay")
        defaults.set(Date(), forKey: "LastHintDate")
    }

    // MARK: HintPolicy

    @Test func rewardedHintIsSpentWhenTheDailyCountIsZero() {
        setDailyHints(0)
        let policy = HintPolicy(defaults: defaults, isPro: { false })
        policy.prepare(forWordLength: 5)
        #expect(policy.hintsLeft == 0)
        #expect(policy.useHint() == .dailyLimit, "without a grant the daily limit stays")
        #expect(policy.useHint() == .dailyLimit)

        policy.grantRewardedHint()
        #expect(policy.hintsLeft == 1)
        #expect(policy.useHint() == .rewarded)
        #expect(policy.hintsLeftToday == 0)
        #expect(defaults.integer(forKey: "HintsLeftPerDay") == 0, "the daily count is untouched")
        #expect(policy.useHint() == .dailyLimit, "one grant, one hint")
    }

    @Test func dailyHintsAreSpentBeforeARewardedOne() {
        setDailyHints(1)
        let policy = HintPolicy(defaults: defaults, isPro: { false })
        policy.prepare(forWordLength: 5)
        policy.grantRewardedHint()
        #expect(policy.useHint() == .granted)
        #expect(policy.hintsLeftToday == 0)
        #expect(policy.useHint() == .rewarded)
    }

    // MARK: Engine and stars

    @Test func rewardedHintHighlightsATileAndCapsTheWordAtTwoStars() {
        setDailyHints(0)
        let (engine, recorder) = makeEngine()
        engine.start(mode: .freeplay)
        let path = engine.answerPath
        engine.hint()
        #expect(recorder.events.last == .hintsExhausted(daily: true))
        #expect(engine.hintedTile == nil)

        engine.useRewardedHint()
        #expect(engine.hintedTile == path[0])
        #expect(recorder.events.last == .hintShown(tile: path[0], spent: true))
        #expect(engine.rewardedHintsThisWord == 1)
        #expect(engine.hintsUsedThisWord == 1)
        #expect(defaults.integer(forKey: "HintsLeftPerDay") == 0)

        engine.selectPath(path)
        let outcome = recorder.events.compactMap { event -> WordOutcome? in
            if case .correctWord(let outcome) = event { outcome } else { nil }
        }.first
        #expect(outcome?.rewardedHints == 1)
        #expect(outcome?.stars == 2)
        #expect(engine.roundWords.first == RoundWord(word: "level", hintsUsed: 1, isSolved: true, rewardedHints: 1))
        #expect(engine.roundWords.first?.stars == 2)
        #expect(engine.rewardedHintsThisWord == 0, "reset for the next word")
    }

    /// Known issue (app bug): a free player who used both hints of a word and then the last daily hint is sent
    /// `.hintsExhausted(daily: true)` (Out-of-hints sheet with the "+1 hint" video), but after the reward
    /// `useRewardedHint()` gives no hint: `HintPolicy.useHint()` returns `.wordLimit` because the per-word
    /// allowance (2) is used up. The video counted toward the daily cap and the pending hint silently moves to a
    /// later word. See HintPolicy.swift `useHint()` (dailyLimit is reported before wordLimit) and
    /// GameEngine.swift `hint()` / `useRewardedHint()`.
    /// The word's own allowance is checked first: no video is offered for a word that can't take another hint.
    @Test func perWordLimitComesBeforeTheVideoOffer() {
        setDailyHints(2)
        let (engine, recorder) = makeEngine()
        engine.start(mode: .freeplay)
        let path = engine.answerPath
        engine.hint()
        engine.tapTile(at: path[0])
        engine.hint()
        engine.tapTile(at: path[1])
        #expect(engine.hintsUsedThisWord == 2)
        engine.hint()
        #expect(recorder.events.last == .hintsExhausted(daily: false), "word limit toast, not the Out-of-hints sheet")
    }

    @Test func starsWithRewardedHints() {
        #expect(RoundWord(word: "level", hintsUsed: 1, isSolved: true, rewardedHints: 1).stars == 2)
        #expect(RoundWord(word: "level", hintsUsed: 2, isSolved: true, rewardedHints: 1).stars == 2)
        #expect(RoundWord(word: "level", hintsUsed: 3, isSolved: true, rewardedHints: 1).stars == 1)
        #expect(RoundWord(word: "level", hintsUsed: 1, isSolved: false, rewardedHints: 1).stars == 0)
        #expect(RoundWord(word: "level", hintsUsed: 0, isSolved: true).stars == 3)
        #expect(RoundWord(word: "level", hintsUsed: 1, isSolved: true).stars == 2)
        #expect(RoundWord(word: "level", hintsUsed: 2, isSolved: true).stars == 1)
    }

    @Test func useRewardedHintDoesNothingWhenTheGameIsOver() {
        setDailyHints(0)
        let (engine, _) = makeEngine()
        engine.start(mode: .freeplay)
        engine.endGame()
        engine.useRewardedHint()
        #expect(engine.hintedTile == nil)
    }

    // MARK: +30 s

    @Test func timeUpOffersExtraTimeOnceAndExtendsTheGame() {
        data.scores = [(5, 2)]
        let timer = GameTimer(tickInterval: .seconds(3600))
        let (engine, recorder) = makeEngine(timer: timer)
        var asked: [(GameMode, Int, Int?)] = []
        engine.offersExtraTime = { mode, score, best in
            asked.append((mode, score, best))
            return true
        }
        engine.start(mode: .timed(minutes: 2))
        engine.selectPath(engine.answerPath)
        #expect(engine.score == 1)
        for _ in 0..<120 { timer.tick() }

        #expect(recorder.events.last == .timeUp(previousBest: 5))
        #expect(asked.count == 1)
        #expect(asked.first?.0 == .timed(minutes: 2) && asked.first?.1 == 1 && asked.first?.2 == 5)
        #expect(engine.isAwaitingExtraTime)
        #expect(!engine.isPlayable)
        #expect(engine.result == nil)
        #expect(!engine.isOver)
        #expect(data.scores.count == 1, "nothing saved yet")

        // Input is ignored while the offer is up.
        let word = engine.guessWord.word
        engine.tapTile(at: engine.answerPath[0])
        #expect(engine.slots.isEmpty)
        engine.hint()
        #expect(engine.hintedTile == nil)
        engine.skipWord()
        #expect(engine.guessWord.word == word)

        engine.extendTime(seconds: 30)
        #expect(!engine.isAwaitingExtraTime)
        #expect(engine.isPlayable)
        #expect(engine.secondsLeft == 30)
        #expect(engine.extraSeconds == 30)
        // Only while the offer is pending.
        engine.extendTime(seconds: 30)
        #expect(engine.secondsLeft == 30)
        #expect(engine.extraSeconds == 30)

        engine.tapTile(at: engine.answerPath[0])
        #expect(!engine.slots.isEmpty)
        for _ in 0..<10 { timer.tick() }
        #expect(engine.secondsLeft == 20)

        // Second time-out: no second offer, the game ends.
        for _ in 0..<20 { timer.tick() }
        #expect(asked.count == 1)
        #expect(engine.isOver)
        let result = engine.result
        #expect(result?.extraSeconds == 30)
        #expect(result?.elapsedSeconds == 150)
        #expect(result?.previousBest == 5)
    }

    @Test func endingEarlyAfterExtraTimeCountsPlayedSeconds() {
        let timer = GameTimer(tickInterval: .seconds(3600))
        let (engine, _) = makeEngine(timer: timer)
        engine.offersExtraTime = { _, _, _ in true }
        engine.start(mode: .timed(minutes: 2))
        for _ in 0..<120 { timer.tick() }
        engine.extendTime(seconds: 30)
        for _ in 0..<10 { timer.tick() }
        engine.endGame()
        #expect(engine.result?.elapsedSeconds == 120 + 30 - 20)
        #expect(engine.result?.extraSeconds == 30)
    }

    @Test func declinedOfferEndsTheGame() {
        let timer = GameTimer(tickInterval: .seconds(3600))
        let (engine, _) = makeEngine(timer: timer)
        engine.offersExtraTime = { _, _, _ in true }
        engine.start(mode: .timed(minutes: 2))
        for _ in 0..<120 { timer.tick() }
        #expect(engine.isAwaitingExtraTime)
        engine.endGame()
        #expect(engine.isOver)
        #expect(!engine.isAwaitingExtraTime)
        #expect(engine.result?.extraSeconds == 0)
        #expect(engine.result?.elapsedSeconds == 120)
        engine.extendTime(seconds: 30)
        #expect(engine.extraSeconds == 0)
    }

    @Test func noOfferEndsTheGameAtOnce() {
        for answer in [nil, false] as [Bool?] {
            let timer = GameTimer(tickInterval: .seconds(3600))
            let (engine, recorder) = makeEngine(timer: timer)
            var asked = 0
            if let answer {
                engine.offersExtraTime = { _, _, _ in
                    asked += 1
                    return answer
                }
            }
            engine.start(mode: .timed(minutes: 2))
            for _ in 0..<120 { timer.tick() }
            #expect(engine.isOver)
            #expect(!engine.isAwaitingExtraTime)
            #expect(engine.result?.extraSeconds == 0)
            #expect(!recorder.events.contains { if case .timeUp = $0 { true } else { false } })
            #expect(asked == (answer == nil ? 0 : 1))
        }
    }

    @Test func restartingClearsExtraTime() {
        let timer = GameTimer(tickInterval: .seconds(3600))
        let (engine, _) = makeEngine(timer: timer)
        engine.offersExtraTime = { _, _, _ in true }
        engine.start(mode: .timed(minutes: 2))
        for _ in 0..<120 { timer.tick() }
        engine.extendTime(seconds: 30)
        engine.endGame()
        engine.start(mode: .timed(minutes: 2))
        #expect(engine.extraSeconds == 0)
        #expect(!engine.isAwaitingExtraTime)
        for _ in 0..<120 { timer.tick() }
        #expect(engine.isAwaitingExtraTime, "offered again in a new game")
        engine.endGame()
    }

    @Test func dailyNeverOffersExtraTime() {
        let words = ["level", "beat", "song", "river", "stone"].enumerated().map {
            GameWord(id: $0.offset + 1, word: $0.element, description: "clue")
        }
        let puzzle = DailyPuzzle(number: 3, language: .english, seed: 42, words: words, source: .bundled)
        let timer = GameTimer(tickInterval: .seconds(3600))
        let engine = GameEngine(data: FakeData(["noise"]), hints: HintPolicy(defaults: defaults, isPro: { false }),
                                timer: timer, isPro: { false }, daily: puzzle)
        var asked = 0
        engine.offersExtraTime = { _, _, _ in
            asked += 1
            return true
        }
        engine.start(mode: .daily(number: 3))
        for _ in 0..<700 { timer.tick() }
        #expect(asked == 0)
        #expect(!engine.isAwaitingExtraTime)
        #expect(engine.isPlayable)
        engine.endGame()
        #expect(engine.result?.extraSeconds == 0)
    }

    @Test func timerExtendRunsAgainAfterRunningOut() {
        let timer = GameTimer(tickInterval: .seconds(3600))
        var overs = 0
        timer.onTimeOver = { overs += 1 }
        timer.start(seconds: 3)
        for _ in 0..<3 { timer.tick() }
        #expect(overs == 1)
        timer.tick()
        #expect(timer.secondsLeft == 0, "stopped")
        timer.extend(by: 30)
        #expect(timer.secondsLeft == 30)
        timer.tick()
        #expect(timer.secondsLeft == 29)
        timer.stop()

        let freeplay = GameTimer(tickInterval: .seconds(3600))
        freeplay.start(seconds: nil)
        freeplay.extend(by: 30)
        #expect(freeplay.secondsLeft == 0, "freeplay has no countdown to extend")
        freeplay.stop()
    }
}

// MARK: - Rating and analytics

@MainActor
struct AdsRatingAndAnalyticsTests {
    @Test func extendedGamesAreNotRated() async {
        let source = FakeLeaderboardSource()
        let service = LeaderboardService(source: source,
                                         defaults: UserDefaults(suiteName: "AdsRatingTests-\(UUID().uuidString)")!,
                                         isOnline: { true })
        let extended = GameResult(score: 4, mode: .timed(minutes: 2), previousBest: 5, words: [],
                                  elapsedSeconds: 150, extraSeconds: 30)
        #expect(service.submitIfEligible(extended, language: .english) == nil)
        #expect(source.submissions.isEmpty)

        let normal = GameResult(score: 4, mode: .timed(minutes: 2), previousBest: 5, words: [], elapsedSeconds: 120)
        let task = service.submitIfEligible(normal, language: .english)
        #expect(task != nil)
        await task?.value
        #expect(source.submissions.count == 1)
    }

    @Test func adEventNamesAndParameters() {
        let offer = AnalyticsEvent.adOfferShown(format: .rewarded, placement: .outOfHints)
        #expect(offer.name == "ad_offer_shown")
        #expect(offer.parameters == ["type": "rewarded", "source": "out_of_hints"])
        #expect(offer.firebaseParameters == ["type": .string("rewarded"), "source": .string("out_of_hints")])

        let between = AnalyticsEvent.adOfferShown(format: .interstitial, placement: .betweenGames)
        #expect(between.parameters == ["type": "interstitial", "source": "between_games"])

        let watched = AnalyticsEvent.adWatched(format: .interstitial)
        #expect(watched.name == "ad_watched")
        #expect(watched.parameters == ["type": "interstitial"])
        #expect(watched.firebaseParameters == ["type": .string("interstitial")])

        let granted = AnalyticsEvent.adRewardGranted(placement: .extraTime)
        #expect(granted.name == "ad_reward_granted")
        #expect(granted.parameters == ["source": "extra_time"])
        #expect(granted.firebaseParameters == ["source": .string("extra_time")])

        let failed = AnalyticsEvent.adFailed(format: .rewarded, reason: "no_fill")
        #expect(failed.name == "ad_failed")
        #expect(failed.parameters == ["type": "rewarded", "reason": "no_fill"])
        #expect(failed.firebaseParameters == ["type": .string("rewarded"), "reason": .string("no_fill")])

        let group = AnalyticsEvent.adsGroup(holdout: true)
        #expect(group.name == "ads_group")
        #expect(group.parameters == ["holdout": "true"])
        #expect(group.firebaseParameters == ["holdout": .bool(true)])
    }

    @Test func adFailedReasonIsTruncatedTo100Chars() {
        let event = AnalyticsEvent.adFailed(format: .interstitial, reason: String(repeating: "x", count: 250))
        guard case .string(let reason)? = event.firebaseParameters["reason"] else {
            Issue.record("reason missing"); return
        }
        #expect(reason.count == 100)
    }
}
