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

    @Test func freePlayersGetThreeHintsPerWord() {
        let hints = policy()
        hints.prepare(forWordLength: 8)
        #expect(hints.hintsLeft == 3)
        #expect(hints.useHint() && hints.useHint() && hints.useHint())
        #expect(!hints.useHint())
        #expect(hints.hintsLeftToday == 17)
    }

    @Test func shortWordsGetFewerHints() {
        let hints = policy()
        hints.prepare(forWordLength: 4)
        #expect(hints.hintsLeft == 2)
        hints.prepare(forWordLength: 2)
        #expect(hints.hintsLeft == 0)
    }

    @Test func dailyLimitKeepsAtLeastOneHint() {
        defaults.set(1, forKey: "HintsLeftPerDay")
        defaults.set(now, forKey: "LastHintDate")
        let hints = policy()
        hints.prepare(forWordLength: 8)
        #expect(hints.hintsLeft == 1)
        #expect(hints.useHint())
        #expect(hints.hintsLeftToday == 1)
    }

    @Test func newDayResetsTheDailyLimit() {
        defaults.set(2, forKey: "HintsLeftPerDay")
        defaults.set(now, forKey: "LastHintDate")
        let tomorrow = policy(at: now.addingTimeInterval(86_400))
        #expect(tomorrow.hintsLeftToday == HintPolicy.freeDailyLimit)
    }

    @Test func premiumGetsFivePerWordAndNoDailyLimit() {
        let hints = policy(isPro: true)
        hints.prepare(forWordLength: 12)
        #expect(hints.hintsLeft == 5)
        for _ in 0..<5 { #expect(hints.useHint()) }
        #expect(hints.hintsLeftToday == Int.max)
    }

    @Test func mauiCounterFromTodayIsKept() {
        let parts = Calendar(identifier: .gregorian).dateComponents([.month, .day], from: now)
        defaults.set(parts.month! * 100 + parts.day!, forKey: "LastUsedDay")
        defaults.set(7, forKey: "HintsLeftPerDay")
        #expect(policy().hintsLeftToday == 7)
    }

    @Test func mauiCounterFromAnotherDayIsReset() {
        defaults.set(101, forKey: "LastUsedDay")
        defaults.set(7, forKey: "HintsLeftPerDay")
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
