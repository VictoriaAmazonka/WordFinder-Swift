import Foundation

/// Pacing rules for ads (Phase 8), persisted in `UserDefaults` under `Ads.*` keys (stored: never rename them).
/// UI-free and SDK-free, so every rule is unit tested. `AdsController` asks it before offering an ad.
///
/// - **Holdout**: 10 % of players are assigned once (randomly, on first use) to a no-ads group, to compare
///   Premium conversion with and without ads.
/// - **Interstitial**: at most once every `config.interstitialEveryNGames` finished Quick play games and at
///   least `minInterstitialGap` (3 min) apart, never in the first session. Daily games never count or show
///   one; "never right after a dismissed purchase prompt" is handled by `AdsController`.
/// - **Hint refills** (Out-of-hints video, refills today's free hints): at most `config.rewardedDailyCap` (5) per calendar day.
/// - **+30 s**: offered once per timed game when it ends within `extraTimeWindow` (10) words of an earlier best.
/// - **Tracking prompt** (ATT): after the 2nd finished game, once.
final class AdPolicy {
    enum Key {
        /// Bool: this install is in the no-ads holdout (absent = not assigned yet).
        static let holdout = "Ads.Holdout"
        /// Int: Quick play games finished (for the tracking prompt).
        static let gamesFinished = "Ads.GamesFinished"
        /// Int: Quick play games finished since the last interstitial.
        static let gamesSinceInterstitial = "Ads.GamesSinceInterstitial"
        /// Date of the last interstitial.
        static let lastInterstitialAt = "Ads.LastInterstitialAt"
        /// Int: hint refills earned with a video on `rewardedHintsDate` (the name predates refills).
        static let rewardedHints = "Ads.RewardedHints"
        static let rewardedHintsDate = "Ads.RewardedHintsDate"
        /// Bool: the tracking explainer and system prompt were shown.
        static let trackingAsked = "Ads.TrackingAsked"
    }

    /// Share of players (percent) in the no-ads holdout.
    static let holdoutPercent = 10
    /// Minimum time between two interstitials.
    static let minInterstitialGap: TimeInterval = 3 * 60
    /// Seconds a "+30 s" video adds.
    static let extraTimeSeconds = 30
    /// "+30 s" is offered when the score is at most this many words below the best.
    static let extraTimeWindow = 10
    /// The tracking prompt shows after this many finished games.
    static let trackingAfterGames = 2

    var config: AdConfig

    private let defaults: UserDefaults
    private let calendar: Calendar
    private let now: () -> Date
    /// 0..<100, for the holdout draw.
    private let percentile: () -> Int

    init(defaults: UserDefaults = .standard,
         config: AdConfig = .standard,
         calendar: Calendar = .current,
         now: @escaping () -> Date = Date.init,
         percentile: @escaping () -> Int = { Int.random(in: 0..<100) }) {
        self.defaults = defaults
        self.config = config
        self.calendar = calendar
        self.now = now
        self.percentile = percentile
    }

    // MARK: - Holdout

    /// True for the no-ads holdout. Drawn once and stored.
    var isHoldout: Bool {
        if let stored = defaults.object(forKey: Key.holdout) as? Bool { return stored }
        let value = percentile() < Self.holdoutPercent
        defaults.set(value, forKey: Key.holdout)
        return value
    }

    // MARK: - Games

    var gamesFinished: Int { defaults.integer(forKey: Key.gamesFinished) }
    var gamesSinceInterstitial: Int { defaults.integer(forKey: Key.gamesSinceInterstitial) }

    /// Call when a game ends. Daily games are ignored (they never lead to an interstitial).
    func recordGameFinished(_ mode: GameMode) {
        if case .daily = mode { return }
        defaults.set(gamesFinished + 1, forKey: Key.gamesFinished)
        defaults.set(gamesSinceInterstitial + 1, forKey: Key.gamesSinceInterstitial)
    }

    // MARK: - Interstitial

    /// True when an interstitial may show after a game of `mode` in session number `sessionCount` (1 = first).
    func isInterstitialDue(after mode: GameMode, sessionCount: Int) -> Bool {
        if case .daily = mode { return false }
        guard config.adsEnabled, sessionCount >= 2,
              gamesSinceInterstitial >= max(1, config.interstitialEveryNGames) else { return false }
        if let last = defaults.object(forKey: Key.lastInterstitialAt) as? Date,
           now().timeIntervalSince(last) < Self.minInterstitialGap {
            return false
        }
        return true
    }

    func recordInterstitialShown() {
        defaults.set(0, forKey: Key.gamesSinceInterstitial)
        defaults.set(now(), forKey: Key.lastInterstitialAt)
    }

    // MARK: - Hint refills (Out-of-hints video)

    /// Videos that refilled today's hints.
    var rewardedHintsToday: Int {
        guard let date = defaults.object(forKey: Key.rewardedHintsDate) as? Date,
              calendar.isDate(date, inSameDayAs: now()) else { return 0 }
        return defaults.integer(forKey: Key.rewardedHints)
    }

    var rewardedHintsLeftToday: Int { max(0, config.rewardedDailyCap - rewardedHintsToday) }

    /// Call from the reward callback of the Out-of-hints video.
    func recordRewardedHint() {
        defaults.set(rewardedHintsToday + 1, forKey: Key.rewardedHints)
        defaults.set(now(), forKey: Key.rewardedHintsDate)
    }

    // MARK: - +30 s

    /// A timed game that scored `score` against an earlier best of `previousBest` qualifies for "+30 s":
    /// a non-zero best, not beaten yet, at most `extraTimeWindow` words away.
    static func isExtraTimeEligible(mode: GameMode, score: Int, previousBest: Int?) -> Bool {
        guard case .timed = mode, let best = previousBest, best > 0, score <= best else { return false }
        return best - score <= extraTimeWindow
    }

    // MARK: - Tracking prompt

    var isTrackingPromptDue: Bool {
        gamesFinished >= Self.trackingAfterGames && !defaults.bool(forKey: Key.trackingAsked)
    }

    func recordTrackingAsked() {
        defaults.set(true, forKey: Key.trackingAsked)
    }
}
