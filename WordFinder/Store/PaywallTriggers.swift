import Foundation
import Observation

/// Decides when the paywall opens by itself (automatic triggers). Manual entry points (Home, Me,
/// Out-of-hints, Game over card) open it directly and only report it through `didShow(_:)`.
///
/// Rules (all persisted in `UserDefaults` under `Paywall.*` keys; existing keys are never touched):
/// - **Never for Premium players** (`isPro`).
/// - **At most one automatic paywall per session.** A paywall the player opened themselves in this
///   session also counts, so an automatic one never follows a manual one.
/// - **Session** = a cold launch, or a return to the foreground after at least
///   `sessionGap` (30 min) in the background.
/// - `afterGame(_:)` (Game over, once per game), in priority order:
///   1. **Free-word milestones** `.freeWords50/80/100`: the first time the share of answered free words
///      (`countAnswered(includePro: false)` / `countWords(includePro: false)`) reaches 50 / 80 / 100 %.
///      Each fires once ever. If several are reached at once, only the highest is shown and the lower
///      ones are marked as done (they would be stale). A milestone blocked by the session limit fires
///      after a later game instead.
///   2. **New best** `.newBest`: the game beat an earlier non-zero best (a first-ever score is not a
///      "new best"), not in the first session, and at most once every `newBestCooldown` (3 days).
/// - `softSessionSourceIfDue()` (AppShell, on Home when not in a game): `.softSession` once ever,
///   from the 3rd session on.
/// - `lockedContent(_:)`: a locked category, difficulty or grid size on Categories & difficulty
///   (player-initiated, so it is not rate-limited, but still never for Premium).
@Observable
final class PaywallTriggers {
    enum Key {
        static let sessionCount = "Paywall.SessionCount"
        static let lastBackgroundAt = "Paywall.LastBackgroundAt"
        static let softSessionShown = "Paywall.SoftSessionShown"
        static let milestonesShown = "Paywall.FreeWordMilestonesShown"
        static let lastNewBestAt = "Paywall.LastNewBestAt"
    }

    /// Free-word progress milestones in percent, with their sources (ascending).
    static let milestones: [(percent: Int, source: PaywallSource)] = [
        (50, .freeWords50), (80, .freeWords80), (100, .freeWords100),
    ]
    /// Background time after which returning to the app starts a new session.
    static let sessionGap: TimeInterval = 30 * 60
    /// Session from which the soft paywall shows.
    static let softSessionNumber = 3
    /// Minimum time between two automatic "new best" paywalls.
    static let newBestCooldown: TimeInterval = 3 * 24 * 60 * 60

    /// Number of sessions so far (1 during the first session).
    private(set) var sessionCount: Int
    /// True once a paywall (automatic or manual) was shown in this session.
    private(set) var hasShownThisSession = false

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let isPro: () -> Bool
    @ObservationIgnored private let freeWordProgress: () -> (answered: Int, total: Int)?
    @ObservationIgnored private var hasStartedSession = false

    /// - Parameters:
    ///   - isPro: current Premium state (Premium players never get an automatic paywall).
    ///   - freeWordProgress: answered / total free words in the current language (`nil` without a database).
    init(defaults: UserDefaults = .standard,
         now: @escaping () -> Date = Date.init,
         isPro: @escaping () -> Bool = { false },
         freeWordProgress: @escaping () -> (answered: Int, total: Int)? = { nil }) {
        self.defaults = defaults
        self.now = now
        self.isPro = isPro
        self.freeWordProgress = freeWordProgress
        sessionCount = defaults.integer(forKey: Key.sessionCount)
    }

    // MARK: - Sessions

    /// Call when the app becomes active. Counts a new session on the first call after launch and
    /// after `sessionGap` in the background.
    func sceneDidBecomeActive() {
        let isNewSession: Bool
        if !hasStartedSession {
            isNewSession = true
        } else if let last = defaults.object(forKey: Key.lastBackgroundAt) as? Date {
            isNewSession = now().timeIntervalSince(last) >= Self.sessionGap
        } else {
            isNewSession = false
        }
        hasStartedSession = true
        guard isNewSession else { return }
        sessionCount += 1
        defaults.set(sessionCount, forKey: Key.sessionCount)
        hasShownThisSession = false
    }

    /// Call when the app goes to the background.
    func sceneDidEnterBackground() {
        defaults.set(now(), forKey: Key.lastBackgroundAt)
    }

    /// Record any paywall showing (called by `PaywallView` on appear), so no automatic one follows it
    /// in the same session.
    func didShow(_ source: PaywallSource) {
        hasShownThisSession = true
    }

    // MARK: - Triggers

    /// Call once when Game over appears. Returns a source when a paywall should open (free-word
    /// milestone or new best); the caller opens it after its celebration with `router.showPaywall`.
    func afterGame(_ result: GameResult) -> PaywallSource? {
        guard canShowAutomatic else { return nil }
        if let source = dueMilestone() {
            return markShown(source)
        }
        if isNewBestDue(result) {
            defaults.set(now(), forKey: Key.lastNewBestAt)
            return markShown(.newBest)
        }
        return nil
    }

    /// The soft paywall source when it is due (3rd session or later, once ever); marks it shown.
    /// AppShell calls it on Home when no game is running.
    func softSessionSourceIfDue() -> PaywallSource? {
        guard canShowAutomatic,
              sessionCount >= Self.softSessionNumber,
              !defaults.bool(forKey: Key.softSessionShown) else { return nil }
        defaults.set(true, forKey: Key.softSessionShown)
        return markShown(.softSession)
    }

    /// Locked-content sources (Categories & difficulty, the Daily archive).
    static let lockedSources: Set<PaywallSource> = [.lockedCategory, .lockedDifficulty, .lockedGrid, .dailyArchive]

    /// The source to open when the player taps a locked category, difficulty, grid size or archive day,
    /// or `nil` for Premium players (nothing is locked for them).
    func lockedContent(_ source: PaywallSource) -> PaywallSource? {
        guard !isPro() else { return nil }
        assert(Self.lockedSources.contains(source), "Use a locked-content source")
        return source
    }

    // MARK: - Private

    private var canShowAutomatic: Bool { !isPro() && !hasShownThisSession }

    private func markShown(_ source: PaywallSource) -> PaywallSource {
        hasShownThisSession = true
        return source
    }

    /// The highest newly reached milestone; lower unshown ones are marked done with it.
    private func dueMilestone() -> PaywallSource? {
        guard let progress = freeWordProgress(), progress.total > 0 else { return nil }
        var shown = Set(defaults.array(forKey: Key.milestonesShown) as? [Int] ?? [])
        // Integer math: answered * 100 >= total * percent (no rounding up to 100 %).
        let reached = Self.milestones.filter { progress.answered * 100 >= progress.total * $0.percent }
        guard let highest = reached.last, !shown.contains(highest.percent) else { return nil }
        shown.formUnion(reached.map(\.percent))
        defaults.set(shown.sorted(), forKey: Key.milestonesShown)
        return highest.source
    }

    private func isNewBestDue(_ result: GameResult) -> Bool {
        guard result.isRecord, (result.previousBest ?? 0) > 0, sessionCount >= 2 else { return false }
        if let last = defaults.object(forKey: Key.lastNewBestAt) as? Date,
           now().timeIntervalSince(last) < Self.newBestCooldown {
            return false
        }
        return true
    }
}
