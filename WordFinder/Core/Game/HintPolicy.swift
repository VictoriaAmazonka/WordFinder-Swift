import Foundation
import Observation

/// Hint limits. Port of `GameHintsModel`.
///
/// Free: 20 hints per day, up to 3 per word. Premium: unlimited per day, up to 5 per word.
/// At least 1 hint per day is always available.
///
/// Uses the MAUI preference keys (`HintsLeftPerDay`, `LastUsedDay`), so a player's daily count
/// survives the upgrade. The day check now compares calendar days (stored under `LastHintDate`)
/// instead of the old `Month * 100 + Day` number.
@Observable
final class HintPolicy {
    static let freeDailyLimit = 20
    static let freePerWord = 3
    static let proPerWord = 5

    private enum Key {
        static let hintsLeftToday = "HintsLeftPerDay"
        static let legacyLastUsedDay = "LastUsedDay"
        static let lastHintDate = "LastHintDate"
    }

    /// Hints left for the current word.
    private(set) var hintsLeft = 0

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

    /// Hints left today. `Int.max` for Premium.
    var hintsLeftToday: Int {
        if isPro() { return Int.max }
        rollOverIfNewDay()
        let stored = defaults.object(forKey: Key.hintsLeftToday) as? Int ?? Self.freeDailyLimit
        return max(1, stored)
    }

    private var perWordLimit: Int { isPro() ? Self.proPerWord : Self.freePerWord }

    /// Call when a new word is shown.
    func prepare(forWordLength length: Int) {
        hintsLeft = max(0, min(hintsLeftToday, min(perWordLimit, length - 2)))
    }

    /// Spends one hint. Returns false if none is left for this word.
    func useHint() -> Bool {
        guard hintsLeft > 0 else { return false }
        hintsLeft -= 1
        if !isPro() {
            let today = hintsLeftToday
            defaults.set(max(1, today - 1), forKey: Key.hintsLeftToday)
        }
        return true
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
