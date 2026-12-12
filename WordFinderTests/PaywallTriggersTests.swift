import Foundation
import Testing
@testable import WordFinder

@MainActor
struct PaywallTriggersTests {
    /// Test fixture: isolated defaults, a movable clock, Premium flag and free-word progress.
    final class Env {
        let defaults = UserDefaults(suiteName: "PaywallTriggersTests.\(UUID().uuidString)")!
        var now = Date(timeIntervalSince1970: 1_800_000_000)
        var isPro = false
        var answered = 0
        var total = 100

        func makeTriggers() -> PaywallTriggers {
            PaywallTriggers(defaults: defaults, now: { [unowned self] in now },
                            isPro: { [unowned self] in isPro },
                            freeWordProgress: { [unowned self] in (answered, total) })
        }

        /// Background long enough for a new session, then come back.
        func newSession(_ triggers: PaywallTriggers) {
            triggers.sceneDidEnterBackground()
            now += PaywallTriggers.sessionGap
            triggers.sceneDidBecomeActive()
        }
    }

    private func result(score: Int, previousBest: Int?) -> GameResult {
        GameResult(score: score, mode: .timed(minutes: 2), previousBest: previousBest)
    }

    private let ordinary = GameResult(score: 1, mode: .timed(minutes: 2), previousBest: 10)

    // MARK: Sessions

    @Test func launchAndLongBackgroundCountSessionsShortOnesDoNot() {
        let env = Env()
        let triggers = env.makeTriggers()
        triggers.sceneDidBecomeActive()
        #expect(triggers.sessionCount == 1)

        triggers.sceneDidEnterBackground()
        env.now += 29 * 60
        triggers.sceneDidBecomeActive()
        #expect(triggers.sessionCount == 1)

        env.newSession(triggers)
        #expect(triggers.sessionCount == 2)

        // A cold launch always counts, and the count is persisted.
        let relaunched = env.makeTriggers()
        relaunched.sceneDidBecomeActive()
        #expect(relaunched.sessionCount == 3)
    }

    @Test func softPaywallOnThirdSessionOnce() {
        let env = Env()
        let triggers = env.makeTriggers()
        triggers.sceneDidBecomeActive()
        #expect(triggers.softSessionSourceIfDue() == nil)
        env.newSession(triggers)
        #expect(triggers.softSessionSourceIfDue() == nil)
        env.newSession(triggers)
        #expect(triggers.softSessionSourceIfDue() == .softSession)
        #expect(triggers.softSessionSourceIfDue() == nil)
        env.newSession(triggers)
        #expect(triggers.softSessionSourceIfDue() == nil)
    }

    // MARK: Free-word milestones

    @Test func eachMilestoneFiresOnce() {
        let env = Env()
        let triggers = env.makeTriggers()
        triggers.sceneDidBecomeActive()

        env.answered = 49
        #expect(triggers.afterGame(ordinary) == nil)
        env.answered = 50
        #expect(triggers.afterGame(ordinary) == .freeWords50)

        env.newSession(triggers)
        #expect(triggers.afterGame(ordinary) == nil)
        env.answered = 80
        #expect(triggers.afterGame(ordinary) == .freeWords80)

        env.newSession(triggers)
        env.answered = 99
        #expect(triggers.afterGame(ordinary) == nil)
        env.answered = 100
        #expect(triggers.afterGame(ordinary) == .freeWords100)

        env.newSession(triggers)
        #expect(triggers.afterGame(ordinary) == nil)
    }

    @Test func jumpingPastSeveralMilestonesShowsOnlyTheHighest() {
        let env = Env()
        let triggers = env.makeTriggers()
        triggers.sceneDidBecomeActive()
        env.answered = 85
        #expect(triggers.afterGame(ordinary) == .freeWords80)
        env.newSession(triggers)
        #expect(triggers.afterGame(ordinary) == nil) // 50 % is not shown afterwards
    }

    @Test func milestoneBlockedBySessionLimitFiresLater() {
        let env = Env()
        let triggers = env.makeTriggers()
        triggers.sceneDidBecomeActive()
        triggers.didShow(.home) // player opened the paywall themselves
        env.answered = 50
        #expect(triggers.afterGame(ordinary) == nil)
        env.newSession(triggers)
        #expect(triggers.afterGame(ordinary) == .freeWords50)
    }

    @Test func noMilestoneWithoutFreeWords() {
        let env = Env()
        env.total = 0
        let triggers = env.makeTriggers()
        triggers.sceneDidBecomeActive()
        #expect(triggers.afterGame(ordinary) == nil)
    }

    // MARK: New best

    @Test func newBestNotInFirstSessionNorForAFirstScore() {
        let env = Env()
        let triggers = env.makeTriggers()
        triggers.sceneDidBecomeActive()
        #expect(triggers.afterGame(result(score: 5, previousBest: 4)) == nil) // first session
        env.newSession(triggers)
        #expect(triggers.afterGame(result(score: 5, previousBest: nil)) == nil) // first-ever score
        #expect(triggers.afterGame(result(score: 5, previousBest: 0)) == nil)
        #expect(triggers.afterGame(result(score: 4, previousBest: 4)) == nil) // not a record
        #expect(triggers.afterGame(result(score: 5, previousBest: 4)) == .newBest)
    }

    @Test func newBestRespectsCooldown() {
        let env = Env()
        let triggers = env.makeTriggers()
        triggers.sceneDidBecomeActive()
        env.newSession(triggers)
        #expect(triggers.afterGame(result(score: 5, previousBest: 4)) == .newBest)
        env.newSession(triggers)
        #expect(triggers.afterGame(result(score: 6, previousBest: 5)) == nil)
        env.now += PaywallTriggers.newBestCooldown
        env.newSession(triggers)
        #expect(triggers.afterGame(result(score: 7, previousBest: 6)) == .newBest)
    }

    @Test func milestoneWinsOverNewBest() {
        let env = Env()
        let triggers = env.makeTriggers()
        triggers.sceneDidBecomeActive()
        env.newSession(triggers)
        env.answered = 50
        #expect(triggers.afterGame(result(score: 5, previousBest: 4)) == .freeWords50)
    }

    // MARK: Limits

    @Test func atMostOneAutomaticPaywallPerSession() {
        let env = Env()
        let triggers = env.makeTriggers()
        triggers.sceneDidBecomeActive()
        env.newSession(triggers)
        env.newSession(triggers)
        #expect(triggers.softSessionSourceIfDue() == .softSession)
        env.answered = 50
        #expect(triggers.afterGame(result(score: 5, previousBest: 4)) == nil)
    }

    @Test func neverForPremium() {
        let env = Env()
        env.isPro = true
        env.answered = 100
        let triggers = env.makeTriggers()
        for _ in 0..<4 { env.newSession(triggers) }
        #expect(triggers.softSessionSourceIfDue() == nil)
        #expect(triggers.afterGame(result(score: 9, previousBest: 4)) == nil)
        #expect(triggers.lockedContent(.lockedCategory) == nil)
        // Nothing was used up while Premium: if Premium is refunded, milestones still fire.
        env.isPro = false
        #expect(triggers.softSessionSourceIfDue() == .softSession)
    }

    @Test func lockedContentReturnsItsSourceForFreePlayers() {
        let env = Env()
        let triggers = env.makeTriggers()
        #expect(triggers.lockedContent(.lockedCategory) == .lockedCategory)
        #expect(triggers.lockedContent(.lockedDifficulty) == .lockedDifficulty)
    }
}
