import Foundation

// Daily Challenge (Phase 7). Five words a day, the same for everyone. The puzzle for day `n` comes from the
// Firestore doc `daily/{n}` (published ahead by `Tools/wordgen daily`) or, offline / unpublished, from the same
// deterministic pick over the bundled pool (`IsDaily`). Both sides use the algorithm below, so a published day
// and the fallback agree as long as the pool is the same. Grids are built from the day's seed (`SplitMix64`).

/// Day numbers: #1 is 1 December 2026; each local calendar day is the next number.
enum DailyCalendar {
    static let epoch = DateComponents(year: 2026, month: 12, day: 1)

    /// The puzzle number for `date` in `calendar`'s time zone (the player's local day). Days before the epoch give ≤ 0.
    static func number(for date: Date, calendar: Calendar = .current) -> Int {
        guard let start = calendar.date(from: epoch) else { return 1 }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: start),
                                           to: calendar.startOfDay(for: date)).day ?? 0
        return days + 1
    }

    /// Start of the local day of puzzle `number`.
    static func date(for number: Int, calendar: Calendar = .current) -> Date {
        let start = calendar.startOfDay(for: calendar.date(from: epoch) ?? .distantPast)
        return calendar.date(byAdding: .day, value: number - 1, to: start) ?? start
    }

    /// When the next puzzle opens: the next local midnight after `date`.
    static func nextPuzzleDate(after date: Date, calendar: Calendar = .current) -> Date {
        calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: date)) ?? date.addingTimeInterval(86_400)
    }
}

/// The deterministic pick shared with `Tools/wordgen daily` (see `wordgen.py`, `daily_pick`).
enum DailyPicker {
    static let wordsPerDay = 5
    /// Daily boards are always 5×5.
    static let grid = GridSize.regular

    /// The pool in a fixed shuffled order per language (Fisher–Yates with `SplitMix64(0x5EEDDA11_00000000 + language)`).
    static func shuffled(pool: [Int], language: Language) -> [Int] {
        var order = pool.sorted()
        guard order.count > 1 else { return order }
        var rng = SplitMix64(seed: 0x5EED_DA11_0000_0000 &+ UInt64(language.rawValue))
        for i in stride(from: order.count - 1, to: 0, by: -1) {
            let j = Int(rng.next() % UInt64(i + 1))
            order.swapAt(i, j)
        }
        return order
    }

    /// Word ids of day `number`: the next five of the shuffled pool, wrapping around.
    static func ids(day number: Int, shuffled order: [Int]) -> [Int] {
        guard !order.isEmpty else { return [] }
        let count = order.count
        let start = ((max(number, 1) - 1) * wordsPerDay) % count
        return (0..<min(wordsPerDay, count)).map { order[(start + $0) % count] }
    }

    /// The grid seed of day `number` (top 32 bits of the first `SplitMix64(number)` output, JSON-safe).
    static func seed(day number: Int) -> UInt32 {
        var rng = SplitMix64(seed: UInt64(bitPattern: Int64(number)))
        return UInt32(truncatingIfNeeded: rng.next() >> 32)
    }
}

/// `daily/{n}` in Firestore: `{number, date, seed, grid, words: {en: [ids], uk: [ids]}, contentVersion}`.
nonisolated struct DailyDocument: Sendable {
    let number: Int
    let seed: UInt32
    let words: [Language: [Int]]

    init(number: Int, seed: UInt32, words: [Language: [Int]]) {
        self.number = number
        self.seed = seed
        self.words = words
    }

    /// Parses the Firestore fields; `nil` when anything required is missing or malformed.
    init?(fields: [String: Any]) {
        guard let number = (fields["number"] as? NSNumber)?.intValue, number >= 1,
              let seed = (fields["seed"] as? NSNumber)?.int64Value, seed >= 0, seed <= Int64(UInt32.max),
              let lists = fields["words"] as? [String: Any] else { return nil }
        var words: [Language: [Int]] = [:]
        for language in [Language.english, .ukrainian] {
            guard let ids = lists[language.boardCode] as? [Any] else { continue }
            let parsed = ids.compactMap { ($0 as? NSNumber)?.intValue }
            if parsed.count == 5, parsed.count == ids.count { words[language] = parsed }
        }
        guard !words.isEmpty else { return nil }
        if let grid = (fields["grid"] as? NSNumber)?.intValue, grid != 5 { return nil } // daily boards are 5×5
        self.init(number: number, seed: UInt32(seed), words: words)
    }
}

/// One day's puzzle in one language: five words and the seed their grids are built from.
struct DailyPuzzle: Hashable, Identifiable, Sendable {
    enum Source: String, Sendable {
        /// From `daily/{n}` in Firestore.
        case published
        /// The deterministic pick over the bundled pool (offline or not published).
        case bundled
    }

    let number: Int
    let language: Language
    let seed: UInt32
    let words: [GameWord]
    let source: Source

    var id: String { "\(number)-\(language.boardCode)" }

    /// The board of word `index`: built only from the day's words and seed, so every device draws the same grid.
    func board(at index: Int) -> [PlacedLetter] {
        guard words.indices.contains(index) else { return [] }
        let target = words[index].word
        let noise = words.indices.filter { $0 != index }.map { words[$0].word }
        let rng = SplitMix64(seed: (UInt64(seed) << 8) | UInt64(index))
        return WordFitter.makeBoard(target: target, noise: noise, language: language,
                                    gridSize: DailyPicker.grid.side, rng: rng)
    }
}

/// How a word of the daily ended (the share card's colored blocks).
enum DailyMark: String, Codable, Hashable, Sendable {
    /// Solved with no hint (green).
    case solved
    /// Solved with a hint (teal).
    case hinted
    /// Skipped, or the game ended before it was solved (grey).
    case missed
}

/// A finished daily, as stored on this device.
struct DailyResult: Codable, Hashable, Sendable {
    let number: Int
    /// `Language.rawValue` of the words played.
    let language: Int
    let marks: [DailyMark]
    /// Seconds played plus hint penalties (the board's time).
    let seconds: Int
    let finishedAt: Date
    /// Played on its own day: only these count for the streak and the daily board (archive plays don't).
    let isOnTime: Bool

    var solved: Int { marks.filter { $0 != .missed }.count }

    init(number: Int, language: Language, marks: [DailyMark], seconds: Int, finishedAt: Date, isOnTime: Bool) {
        self.number = number
        self.language = language.rawValue
        // Always five marks: words never reached count as missed.
        self.marks = Array((marks + Array(repeating: .missed, count: DailyPicker.wordsPerDay)).prefix(DailyPicker.wordsPerDay))
        self.seconds = max(0, seconds)
        self.finishedAt = finishedAt
        self.isOnTime = isOnTime
    }

    /// From a finished engine round: each word in order (solved with or without hints, or not); the time
    /// already includes hint penalties (`GameEngine` adds them in daily mode).
    init(number: Int, language: Language, result: GameResult, finishedAt: Date, isOnTime: Bool) {
        let marks = result.words.map { word -> DailyMark in
            guard word.isSolved else { return .missed }
            return word.hintsUsed == 0 ? .solved : .hinted
        }
        self.init(number: number, language: language, marks: marks, seconds: result.elapsedSeconds,
                  finishedAt: finishedAt, isOnTime: isOnTime)
    }
}

/// Streaks: consecutive days with an on-time daily, bridged by streak freezes (Premium, one a week).
enum DailyStreak {
    /// Length of the streak that is alive on `today`: it ends today, or yesterday if today isn't played yet.
    /// Frozen days keep the chain but add nothing.
    static func current(today: Int, completed: Set<Int>, frozen: Set<Int>) -> Int {
        var day = completed.contains(today) ? today : today - 1
        var count = 0
        while completed.contains(day) || frozen.contains(day) {
            if completed.contains(day) { count += 1 }
            day -= 1
        }
        return count
    }

    /// The day to freeze on `today`, if any: yesterday was missed, the streak before it is alive, and no freeze
    /// was used in yesterday's week (`weekOf` maps a day number to its week).
    static func freezeDay(today: Int, completed: Set<Int>, frozen: Set<Int>, weekOf: (Int) -> Int) -> Int? {
        let yesterday = today - 1
        guard !completed.contains(yesterday), !frozen.contains(yesterday),
              current(today: yesterday - 1, completed: completed, frozen: frozen) > 0,
              completed.contains(yesterday - 1) || frozen.contains(yesterday - 1) else { return nil }
        let week = weekOf(yesterday)
        guard !frozen.contains(where: { weekOf($0) == week }) else { return nil }
        return yesterday
    }
}
