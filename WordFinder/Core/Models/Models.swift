import Foundation

/// Dictionary language. Raw values match the integers the MAUI app stored under the `Language` preference.
enum Language: Int, CaseIterable, Sendable {
    case english = 0
    case ukrainian = 1

    /// Table-name suffix used by the bundled database. Only ever built from this enum, never from user input.
    nonisolated var tableSuffix: String {
        switch self {
        case .english: ""
        case .ukrainian: "_uk_UA"
        }
    }

    /// Letters used to fill the grid cells that hold no word.
    nonisolated var alphabet: [String] {
        switch self {
        case .english:
            ["Q", "W", "E", "R", "T", "Y", "U", "I", "O", "P",
             "A", "S", "D", "F", "G", "H", "J", "K", "L", "Z",
             "X", "C", "V", "B", "N", "M"]
        case .ukrainian:
            // The MAUI list had the Macedonian "Ѓ" by mistake; Ukrainian uses "Ґ".
            ["Й", "Ц", "У", "К", "Е", "Н", "Г", "Ґ", "Ш", "Щ",
             "З", "Х", "Ї", "Ф", "І", "В", "А", "П", "Р", "О",
             "Л", "Д", "Ж", "Є", "Я", "Ч", "С", "М", "И", "Т",
             "Ь", "Б", "Ю"]
        }
    }
}

enum Complexity: Int, Sendable {
    case easy = 0
    case medium = 1
    case hard = 2
}

struct WordCategory: Identifiable, Hashable, Sendable {
    let id: Int
    let name: String
}

/// A category with its live word counts (Categories & difficulty screen).
struct CategorySummary: Identifiable, Hashable, Sendable {
    let id: Int
    let name: String
    /// Open to free players (`IsFree`).
    let isFree: Bool
    /// Every live word in the category.
    let total: Int
    /// Live words this player can be dealt (free players: free words only).
    let available: Int
    /// Of `available`, the ones the player has found.
    let found: Int
}

struct GameWord: Identifiable, Hashable, Sendable {
    let id: Int
    let word: String
    let description: String
    var isPro: Bool = false
    var categoryId: Int? = nil
    var complexity: Complexity = .easy
    var category: WordCategory? = nil

    static let empty = GameWord(id: 0, word: "", description: "")
}

/// Game length. Stored in the score tables as minutes, with -1 for freeplay (same as the MAUI app).
enum GameMode: Hashable, Sendable {
    case timed(minutes: Int)
    case freeplay
    /// The Daily Challenge (Phase 7): five fixed words, a clock that counts up, never saved to the score tables.
    case daily(number: Int)
    /// Review of missed words (Phase 9, My words): no clock, missed words only, never saved to the score
    /// tables or rated. Ends when the missed words run out.
    case review

    static let all: [GameMode] = [.freeplay, .timed(minutes: 10), .timed(minutes: 5), .timed(minutes: 2)]

    init(storedDuration: Int) {
        self = storedDuration > 0 ? .timed(minutes: storedDuration) : .freeplay
    }

    /// The score-table duration (and the analytics `mode` value). Daily games are never stored; they log -2.
    var storedDuration: Int {
        switch self {
        case .timed(let minutes): minutes
        case .freeplay: -1
        case .daily: -2
        case .review: -3
        }
    }

    /// Countdown length; `nil` when the clock doesn't run out (freeplay, daily).
    var seconds: Int? {
        switch self {
        case .timed(let minutes): minutes * 60
        case .freeplay, .daily, .review: nil
        }
    }

    var isFreeplay: Bool { self == .freeplay }
    var isTimed: Bool { seconds != nil }

    /// The daily puzzle number, for `.daily`.
    var dailyNumber: Int? {
        if case .daily(let number) = self { number } else { nil }
    }
}

/// One word of a round, for Game over ("Words this round") and sharing.
struct RoundWord: Hashable, Sendable {
    let word: String
    /// Hints spent on this word (penalty-free hints in freeplay count too).
    let hintsUsed: Int
    /// False when the player skipped the word or the game ended on it.
    let isSolved: Bool

    /// Stars per word: 0 hints = 3★, 1 hint = 2★, 2 or more = 1★. Unsolved words get 0.
    var stars: Int { isSolved ? Self.stars(forHints: hintsUsed) : 0 }

    static func stars(forHints hints: Int) -> Int { max(1, 3 - max(0, hints)) }
}

struct GameResult: Hashable, Sendable {
    let score: Int
    let mode: GameMode
    /// Best score for this mode *before* this game was saved (MAUI bug #4 read it after saving).
    let previousBest: Int?
    /// Words shown this round, in order (solved and skipped).
    var words: [RoundWord] = []
    /// Seconds actually played (timed: mode length minus time left; freeplay: wall time without pauses;
    /// daily: wall time without pauses plus hint penalties).
    var elapsedSeconds: Int = 0
    /// Seconds added by "+30 s" rewarded videos (Phase 8). Such games are not sent to the global rating.
    var extraSeconds: Int = 0
    /// Seconds that really passed while playing (no pauses, no hint penalties). The rating's rate limit uses it:
    /// penalties make `elapsedSeconds` longer than the real game.
    var playedSeconds: Int? = nil

    var bestScore: Int { max(previousBest ?? 0, score) }
    /// Review games (Phase 9) are practice: never a record.
    var isRecord: Bool { mode != .review && score > 0 && score > (previousBest ?? 0) }
    var hintsUsed: Int { words.reduce(0) { $0 + $1.hintsUsed } }
    /// Solved words with no hint (★★★).
    var noHintWords: Int { words.filter { $0.isSolved && $0.hintsUsed == 0 }.count }
    /// Average seconds per solved word; `nil` before the first one.
    var averageSecondsPerWord: Int? { score > 0 ? elapsedSeconds / score : nil }
}
