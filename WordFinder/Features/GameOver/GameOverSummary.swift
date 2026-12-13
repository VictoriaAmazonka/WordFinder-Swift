import Foundation

/// Text and lists shown on Game over and in the share sheet, derived from a `GameResult`.
/// Pure (no UI, no services) so it can be unit-tested.
struct GameOverSummary {
    let result: GameResult

    /// Chips shown before the "+N more" chip while the list is collapsed.
    static let collapsedWordLimit = 5

    // MARK: Subtitle

    /// What follows "words in N minutes": previous best for a record, the standing best otherwise.
    enum BestNote: Equatable {
        case previousBest(Int)
        case firstRecord
        case best(Int)
        case none
    }

    var bestNote: BestNote {
        if result.mode == .review { return .none }
        if result.isRecord {
            let previous = result.previousBest ?? 0
            return previous > 0 ? .previousBest(previous) : .firstRecord
        }
        return result.bestScore > 0 ? .best(result.bestScore) : .none
    }

    /// "words in 5 minutes · previous best 11".
    var subtitle: String {
        let found = switch result.mode {
        case .timed(let minutes): L10n.gameOverWordsTimed(score: result.score, minutes: minutes)
        // Daily games end on the Daily tab; review games (Phase 9) have no best.
        case .freeplay, .daily, .review: L10n.gameOverWordsFreeplay(score: result.score)
        }
        let note: String? = switch bestNote {
        case .previousBest(let score): L10n.gameOverPreviousBest(score: score)
        case .firstRecord: L10n.gameOverFirstRecord
        case .best(let score): L10n.gameOverBest(score: score)
        case .none: nil
        }
        return [found, note].compactMap { $0 }.joined(separator: " · ")
    }

    // MARK: Stats

    /// "21 s", or "—" before the first solved word.
    var averageValue: String {
        result.averageSecondsPerWord.map(L10n.gameOverSeconds) ?? "—"
    }

    var hintsValue: String { "\(result.hintsUsed)" }

    /// "9 ★★★".
    var noHintValue: String { "\(result.noHintWords) ★★★" }

    // MARK: Words this round

    struct WordList: Equatable {
        let visible: [RoundWord]
        /// Count behind the "+N more" chip (0 = no chip).
        let hiddenCount: Int
    }

    func wordList(expanded: Bool) -> WordList {
        let words = result.words
        // Never hide a single word behind a chip that takes the same room.
        guard !expanded, words.count > Self.collapsedWordLimit + 1 else {
            return WordList(visible: words, hiddenCount: 0)
        }
        return WordList(visible: Array(words.prefix(Self.collapsedWordLimit)),
                        hiddenCount: words.count - Self.collapsedWordLimit)
    }

    // MARK: Share

    /// Solved words per star count, best first: [(3, 9), (2, 3), (1, 2)], empty groups left out.
    var starGroups: [(stars: Int, count: Int)] {
        [3, 2, 1].compactMap { stars in
            let count = result.words.filter { $0.isSolved && $0.stars == stars }.count
            return count > 0 ? (stars, count) : nil
        }
    }

    /// "★★★ 9 · ★★ 3 · ★ 2".
    var starLine: String {
        starGroups.map { "\(String(repeating: "★", count: $0.stars)) \($0.count)" }.joined(separator: " · ")
    }

    /// Share text without spoilers: score, mode, record and stars, never the words.
    var shareText: String {
        let headline = switch result.mode {
        case .timed(let minutes): L10n.gameOverShareTimed(score: result.score, minutes: minutes)
        case .freeplay, .daily, .review: L10n.gameOverShareFreeplay(score: result.score)
        }
        var lines = [headline]
        if result.isRecord { lines.append(L10n.gameOverShareNewBest) }
        if !starLine.isEmpty { lines.append(starLine) }
        return lines.joined(separator: "\n")
    }

    /// "5 min" / "Freeplay" on the share card.
    var modeLabel: String {
        switch result.mode {
        case .timed(let minutes): L10n.gameOverShareMinutes(minutes)
        case .freeplay, .daily: L10n.gameOverShareFreeplayMode
        case .review: L10n.wordsReviewMode
        }
    }
}
