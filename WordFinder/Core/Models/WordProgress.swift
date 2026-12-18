import Foundation

/// One word on the My words list (Phase 9): a word the player found or missed, with its clue.
struct MyWord: Identifiable, Hashable, Sendable {
    enum Status: Hashable, Sendable {
        /// Solved; `hints` is the fewest hints on a solve (`nil`: found before 2.5, hints unknown).
        case found(hints: Int?)
        /// Skipped or left unsolved, and not found since: it comes back sooner (review).
        case missed
    }

    /// Word ids repeat across languages, so the list is keyed by both.
    struct ID: Hashable, Sendable {
        let language: Language
        let wordId: Int
    }

    let id: ID
    let word: String
    let clue: String
    let status: Status
    /// When the word last ended a deal (seconds since 1970; 0: found before 2.5, no date).
    let lastSeen: Int

    var language: Language { id.language }

    var isMissed: Bool { status == .missed }

    /// Stars of the best solve (0 hints 3★, 1 hint 2★, 2+ 1★); `nil` when missed or unknown.
    var stars: Int? {
        guard case .found(let hints?) = status else { return nil }
        return RoundWord.stars(forHints: hints)
    }

    /// Matches the search field: the word or its clue (case and diacritics ignored).
    func matches(_ query: String) -> Bool {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return true }
        return [word, clue].contains {
            $0.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
    }
}

/// The three counts at the top of My words.
struct MyWordCounts: Hashable, Sendable {
    /// Words found at least once (this cycle, or ever since 2.5).
    var found = 0
    /// Of those, found with no hint at least once (★★★).
    var noHints = 0
    /// Missed words waiting for review (that this player can be dealt).
    var toReview = 0

    static func + (a: MyWordCounts, b: MyWordCounts) -> MyWordCounts {
        MyWordCounts(found: a.found + b.found, noHints: a.noHints + b.noHints, toReview: a.toReview + b.toReview)
    }
}
