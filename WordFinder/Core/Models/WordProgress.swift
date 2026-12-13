import Foundation

/// One word on the My words list (Phase 9): a word the player found or missed, with its clue and translation.
struct MyWord: Identifiable, Hashable, Sendable {
    enum Status: Hashable, Sendable {
        /// Solved; `hints` is the fewest hints on a solve (`nil`: found before 2.5, hints unknown).
        case found(hints: Int?)
        /// Skipped or left unsolved, and not found since: it comes back sooner (review).
        case missed
    }

    let id: Int
    let word: String
    let clue: String
    /// The word in the other language (`Translation` column), if the content has one.
    let translation: String?
    let status: Status

    var isMissed: Bool { status == .missed }

    /// Stars of the best solve (0 hints 3★, 1 hint 2★, 2+ 1★); `nil` when missed or unknown.
    var stars: Int? {
        guard case .found(let hints?) = status else { return nil }
        return RoundWord.stars(forHints: hints)
    }

    /// Matches the search field: the word, its clue or its translation (case and diacritics ignored).
    func matches(_ query: String) -> Bool {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return true }
        return [word, clue, translation ?? ""].contains {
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
}
