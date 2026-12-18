import Foundation
import Observation

/// Hint limits.
///
/// Free: 5 hints per day, up to 2 per word. Premium: unlimited per day, up to 5 per word.
/// Every word allows at least 1 hint while daily hints remain (short words included); the per-word
/// limit is otherwise `wordLength - 2`. The free daily count can reach 0: then no hint is given and the
/// game offers Premium or a video that refills today's hints (the MAUI app floored it at 1, which made free hints unlimited).
///
/// Uses the MAUI preference keys (`HintsLeftPerDay`, `LastUsedDay`), so a player's daily count
/// survives the upgrade. A stored count above today's limit (MAUI allowed 20) is clamped to 5 on read.
/// The day check compares calendar days (stored under `LastHintDate`) instead of the old `Month * 100 + Day` number.
@Observable
final class HintPolicy {
    static let freeDailyLimit = 5
    static let freePerWord = 2
    static let proPerWord = 5
    /// Seconds the 1st, 2nd and every later hint on one word costs in timed games and the Daily Challenge
    /// (same for free and Premium). The first hint is cheap; leaning on hints in rated games is not.
    static let penaltySteps = [3, 5, 8]

    /// The cost of the next hint on a word that already used `used` hints.
    static func penaltySeconds(afterHints used: Int) -> Int {
        penaltySteps[min(max(0, used), penaltySteps.count - 1)]
    }

    /// Result of asking for a hint.
    enum Use: Equatable {
        case granted
        /// This word's allowance is used up (daily hints may remain).
        case wordLimit
        /// Free player with no daily hints left.
        case dailyLimit
    }

    private enum Key {
        static let hintsLeftToday = "HintsLeftPerDay"
        static let legacyLastUsedDay = "LastUsedDay"
        static let lastHintDate = "LastHintDate"
    }

    /// Hints left for the current word.
    private(set) var hintsLeft = 0

    @ObservationIgnored private var wordLength = 0
    @ObservationIgnored private var usedThisWord = 0
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let isPro: () -> Bool
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let calendar: Calendar

    init(defaults: UserDefaults = .standard,
         calendar: Calendar = .current,
         now: @escaping () -> Date = Date.init,
         isPro: @escaping () -> Bool) {
        self.defaults = defaults
        self.calendar = calendar
        self.now = now
        self.isPro = isPro
    }

    /// Hints left today, 0…`freeDailyLimit`. `Int.max` for Premium.
    var hintsLeftToday: Int {
        if isPro() { return Int.max }
        rollOverIfNewDay()
        let stored = defaults.object(forKey: Key.hintsLeftToday) as? Int ?? Self.freeDailyLimit
        return min(Self.freeDailyLimit, max(0, stored))
    }

    /// True when a free player has used every hint for today (the Out-of-hints sheet case).
    var isDailyExhausted: Bool { !isPro() && hintsLeftToday == 0 }

    /// Hints a word of `length` letters allows, ignoring the daily count: at least 1.
    func perWordAllowance(forWordLength length: Int) -> Int {
        max(1, min(isPro() ? Self.proPerWord : Self.freePerWord, length - 2))
    }

    /// Call when a new word is shown.
    func prepare(forWordLength length: Int) {
        wordLength = length
        usedThisWord = 0
        refresh()
    }

    /// Recomputes `hintsLeft` (after a purchase or a new day).
    func refresh() {
        let today = isPro() ? Int.max : hintsLeftToday
        hintsLeft = max(0, min(today, perWordAllowance(forWordLength: wordLength) - usedThisWord))
    }

    /// The reward callback of the Out-of-hints video (Phase 8): today's free hints are back to `freeDailyLimit`.
    /// The per-word allowance is unchanged.
    func refillDaily() {
        guard !isPro() else { return }
        resetDay(now())
        refresh()
    }

    /// Spends one hint if this word and today allow it.
    func useHint() -> Use {
        refresh()
        guard hintsLeft > 0 else {
            // This word's allowance comes first: refilling today's hints wouldn't help this word.
            if usedThisWord >= perWordAllowance(forWordLength: wordLength) { return .wordLimit }
            return isDailyExhausted ? .dailyLimit : .wordLimit
        }
        usedThisWord += 1
        if !isPro() { defaults.set(hintsLeftToday - 1, forKey: Key.hintsLeftToday) }
        refresh()
        return .granted
    }

    private func rollOverIfNewDay() {
        let today = now()
        if let last = defaults.object(forKey: Key.lastHintDate) as? Date {
            if !calendar.isDate(last, inSameDayAs: today) { resetDay(today) }
            return
        }
        // First run after the upgrade: trust the MAUI counter only if it was written today.
        let parts = calendar.dateComponents([.month, .day], from: today)
        let legacyToday = (parts.month ?? 0) * 100 + (parts.day ?? 0)
        if defaults.integer(forKey: Key.legacyLastUsedDay) == legacyToday,
           defaults.object(forKey: Key.hintsLeftToday) != nil {
            defaults.set(today, forKey: Key.lastHintDate)
        } else {
            resetDay(today)
        }
    }

    private func resetDay(_ date: Date) {
        defaults.set(Self.freeDailyLimit, forKey: Key.hintsLeftToday)
        defaults.set(date, forKey: Key.lastHintDate)
    }
}
