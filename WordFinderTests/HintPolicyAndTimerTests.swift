import Foundation
import Testing
@testable import WordFinder

struct HintPolicyTests {
    private let defaults: UserDefaults
    private var now = Date(timeIntervalSince1970: 1_780_000_000)

    init() {
        defaults = UserDefaults(suiteName: "HintPolicyTests-\(UUID().uuidString)")!
    }

    private func policy(isPro: Bool = false, at date: Date? = nil) -> HintPolicy {
        let moment = date ?? now
        return HintPolicy(defaults: defaults, calendar: Calendar(identifier: .gregorian), now: { moment }, isPro: { isPro })
    }

    @Test func freePlayersGetTwoHintsPerWordAndFivePerDay() {
        let hints = policy()
        hints.prepare(forWordLength: 8)
        #expect(hints.hintsLeft == 2)
        #expect(hints.useHint() == .granted && hints.useHint() == .granted)
        #expect(hints.useHint() == .wordLimit)
        #expect(hints.hintsLeftToday == 3)
    }

    @Test func shortWordsStillGetAtLeastOneHint() {
        let hints = policy()
        hints.prepare(forWordLength: 3)
        #expect(hints.hintsLeft == 1)
        hints.prepare(forWordLength: 2)
        #expect(hints.hintsLeft == 1)
        hints.prepare(forWordLength: 4)
        #expect(hints.hintsLeft == 2)
    }

    @Test func dailyCountReachesZeroAndAsksForPremium() {
        let hints = policy()
        for _ in 0..<2 {
            hints.prepare(forWordLength: 8)
            #expect(hints.useHint() == .granted)
            #expect(hints.useHint() == .granted)
        }
        hints.prepare(forWordLength: 8)
        #expect(hints.hintsLeft == 1) // only one left today
        #expect(hints.useHint() == .granted)
        #expect(hints.hintsLeftToday == 0)
        #expect(hints.isDailyExhausted)
        hints.prepare(forWordLength: 8)
        #expect(hints.hintsLeft == 0)
        #expect(hints.useHint() == .dailyLimit)
        #expect(defaults.integer(forKey: "HintsLeftPerDay") == 0)
    }

    @Test func storedMauiCountAboveTheLimitIsClamped() {
        defaults.set(20, forKey: "HintsLeftPerDay")
        defaults.set(now, forKey: "LastHintDate")
        let hints = policy()
        #expect(hints.hintsLeftToday == 5)
        hints.prepare(forWordLength: 8)
        #expect(hints.useHint() == .granted)
        #expect(defaults.integer(forKey: "HintsLeftPerDay") == 4)
    }

    @Test func newDayResetsTheDailyLimit() {
        defaults.set(0, forKey: "HintsLeftPerDay")
        defaults.set(now, forKey: "LastHintDate")
        let tomorrow = policy(at: now.addingTimeInterval(86_400))
        #expect(tomorrow.hintsLeftToday == HintPolicy.freeDailyLimit)
        #expect(!tomorrow.isDailyExhausted)
    }

    @Test func premiumGetsFivePerWordAndNoDailyLimit() {
        defaults.set(0, forKey: "HintsLeftPerDay")
        defaults.set(now, forKey: "LastHintDate")
        let hints = policy(isPro: true)
        hints.prepare(forWordLength: 12)
        #expect(hints.hintsLeft == 5)
        for _ in 0..<5 { #expect(hints.useHint() == .granted) }
        #expect(hints.useHint() == .wordLimit)
        #expect(hints.hintsLeftToday == Int.max)
        #expect(!hints.isDailyExhausted)
        hints.prepare(forWordLength: 3)
        #expect(hints.hintsLeft == 1)
    }

    @Test func buyingPremiumMidWordRefreshesTheAllowance() {
        var isPro = false
        let hints = HintPolicy(defaults: defaults, calendar: Calendar(identifier: .gregorian),
                               now: { [now] in now }, isPro: { isPro })
        hints.prepare(forWordLength: 10)
        _ = hints.useHint()
        _ = hints.useHint()
        #expect(hints.hintsLeft == 0)
        isPro = true
        hints.refresh()
        #expect(hints.hintsLeft == 3)
    }

    @Test func mauiCounterFromTodayIsKept() {
        let parts = Calendar(identifier: .gregorian).dateComponents([.month, .day], from: now)
        defaults.set(parts.month! * 100 + parts.day!, forKey: "LastUsedDay")
        defaults.set(3, forKey: "HintsLeftPerDay")
        #expect(policy().hintsLeftToday == 3)
    }

    @Test func mauiCounterFromTodayAboveTheLimitIsClamped() {
        let parts = Calendar(identifier: .gregorian).dateComponents([.month, .day], from: now)
        defaults.set(parts.month! * 100 + parts.day!, forKey: "LastUsedDay")
        defaults.set(17, forKey: "HintsLeftPerDay")
        #expect(policy().hintsLeftToday == 5)
    }

    @Test func mauiCounterFromAnotherDayIsReset() {
        defaults.set(101, forKey: "LastUsedDay")
        defaults.set(0, forKey: "HintsLeftPerDay")
        let midsummer = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 6, day: 15))!
        #expect(policy(at: midsummer).hintsLeftToday == HintPolicy.freeDailyLimit)
    }
}

struct GameTimerTests {
    @Test func countsDownAndAppliesPenaltyOnNextTick() {
        let timer = GameTimer(tickInterval: .seconds(3600))
        timer.start(seconds: 60)
        timer.tick()
        #expect(timer.secondsLeft == 59)
        timer.addPenalty(seconds: 5)
        timer.tick()
        #expect(timer.secondsLeft == 53)
        timer.stop()
    }

    @Test func firesTimeOverOnce() {
        let timer = GameTimer(tickInterval: .seconds(3600))
        var fired = 0
        timer.onTimeOver = { fired += 1 }
        timer.start(seconds: 2)
        timer.addPenalty(seconds: 5)
        timer.tick()
        timer.tick()
        #expect(timer.secondsLeft == 0)
        #expect(fired == 1)
    }

    @Test func countsElapsedSecondsInEveryMode() {
        let timer = GameTimer(tickInterval: .seconds(3600))
        timer.start(seconds: nil)
        for _ in 0..<4 { timer.tick() }
        #expect(timer.elapsedSeconds == 4)
        timer.start(seconds: 60)
        #expect(timer.elapsedSeconds == 0)
        timer.tick()
        #expect(timer.elapsedSeconds == 1)
        timer.stop()
        timer.tick()
        #expect(timer.elapsedSeconds == 1)
    }

    @Test func freeplayNeverRunsOut() {
        let timer = GameTimer(tickInterval: .seconds(3600))
        var fired = false
        timer.onTimeOver = { fired = true }
        timer.start(seconds: nil)
        for _ in 0..<10 { timer.tick() }
        #expect(!fired)
        #expect(timer.isFreeplay)
    }
}
