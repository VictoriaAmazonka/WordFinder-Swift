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

    static let all: [GameMode] = [.freeplay, .timed(minutes: 10), .timed(minutes: 5), .timed(minutes: 2)]

    init(storedDuration: Int) {
        self = storedDuration > 0 ? .timed(minutes: storedDuration) : .freeplay
    }

    var storedDuration: Int {
        switch self {
        case .timed(let minutes): minutes
        case .freeplay: -1
        }
    }

    var seconds: Int? {
        switch self {
        case .timed(let minutes): minutes * 60
        case .freeplay: nil
        }
    }

    var isFreeplay: Bool { self == .freeplay }
}

struct GameResult: Hashable, Sendable {
    let score: Int
    let mode: GameMode
    /// Best score for this mode *before* this game was saved (MAUI bug #4 read it after saving).
    let previousBest: Int?

    var bestScore: Int { max(previousBest ?? 0, score) }
    var isRecord: Bool { score > 0 && score > (previousBest ?? 0) }
}
