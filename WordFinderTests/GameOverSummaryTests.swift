import Foundation
import Testing
@testable import WordFinder

@MainActor
struct GameOverSummaryTests {
    private func words(_ count: Int, solved: Bool = true, hints: Int = 0) -> [RoundWord] {
        (0..<count).map { RoundWord(word: "WORD\($0)", hintsUsed: hints, isSolved: solved) }
    }

    // MARK: Best note

    @Test func recordShowsPreviousBest() {
        let summary = GameOverSummary(result: GameResult(score: 14, mode: .timed(minutes: 5), previousBest: 11))
        #expect(summary.bestNote == .previousBest(11))
    }

    @Test func firstEverRecordHasNoPreviousBest() {
        #expect(GameOverSummary(result: GameResult(score: 3, mode: .timed(minutes: 2), previousBest: nil)).bestNote == .firstRecord)
        #expect(GameOverSummary(result: GameResult(score: 3, mode: .timed(minutes: 2), previousBest: 0)).bestNote == .firstRecord)
    }

    @Test func nonRecordShowsStandingBest() {
        let summary = GameOverSummary(result: GameResult(score: 6, mode: .timed(minutes: 5), previousBest: 11))
        #expect(summary.bestNote == .best(11))
    }

    @Test func zeroScoreWithoutHistoryHasNoNote() {
        let summary = GameOverSummary(result: GameResult(score: 0, mode: .freeplay, previousBest: nil))
        #expect(summary.bestNote == .none)
    }

    @Test func subtitleJoinsFoundAndBest() {
        let summary = GameOverSummary(result: GameResult(score: 14, mode: .timed(minutes: 5), previousBest: 11))
        #expect(summary.subtitle == "\(L10n.gameOverWordsTimed(score: 14, minutes: 5)) · \(L10n.gameOverPreviousBest(score: 11))")
        let empty = GameOverSummary(result: GameResult(score: 0, mode: .freeplay, previousBest: nil))
        #expect(empty.subtitle == L10n.gameOverWordsFreeplay(score: 0))
    }

    // MARK: Stats

    @Test func averageIsDashBeforeFirstWord() {
        #expect(GameOverSummary(result: GameResult(score: 0, mode: .timed(minutes: 2), previousBest: nil, elapsedSeconds: 120)).averageValue == "—")
        let summary = GameOverSummary(result: GameResult(score: 5, mode: .timed(minutes: 2), previousBest: nil, elapsedSeconds: 105))
        #expect(summary.averageValue == L10n.gameOverSeconds(21))
    }

    @Test func statsCountHintsAndNoHintWords() {
        let result = GameResult(score: 3, mode: .timed(minutes: 2), previousBest: nil,
                                words: words(2) + words(1, hints: 2) + words(1, solved: false, hints: 1))
        let summary = GameOverSummary(result: result)
        #expect(summary.hintsValue == "3")
        #expect(summary.noHintValue == "2 ★★★")
    }

    // MARK: Words list

    @Test func shortListShowsEverything() {
        let summary = GameOverSummary(result: GameResult(score: 5, mode: .freeplay, previousBest: nil, words: words(5)))
        #expect(summary.wordList(expanded: false) == .init(visible: words(5), hiddenCount: 0))
    }

    @Test func oneExtraWordIsShownInsteadOfAPlusOneChip() {
        let summary = GameOverSummary(result: GameResult(score: 6, mode: .freeplay, previousBest: nil, words: words(6)))
        #expect(summary.wordList(expanded: false).hiddenCount == 0)
        #expect(summary.wordList(expanded: false).visible.count == 6)
    }

    @Test func longListCollapsesBehindMoreChip() {
        let all = words(14)
        let summary = GameOverSummary(result: GameResult(score: 14, mode: .freeplay, previousBest: nil, words: all))
        let collapsed = summary.wordList(expanded: false)
        #expect(collapsed.visible == Array(all.prefix(5)))
        #expect(collapsed.hiddenCount == 9)
        #expect(summary.wordList(expanded: true) == .init(visible: all, hiddenCount: 0))
    }

    // MARK: Share

    @Test func starGroupsSkipEmptyAndUnsolved() {
        let result = GameResult(score: 4, mode: .timed(minutes: 5), previousBest: nil,
                                words: words(3) + words(1, hints: 3) + words(2, solved: false))
        let summary = GameOverSummary(result: result)
        #expect(summary.starGroups.map(\.stars) == [3, 1])
        #expect(summary.starGroups.map(\.count) == [3, 1])
        #expect(summary.starLine == "★★★ 3 · ★ 1")
    }

    @Test func shareTextHasNoSpoilers() {
        let result = GameResult(score: 5, mode: .timed(minutes: 2), previousBest: 4,
                                words: [RoundWord(word: "LINGUIST", hintsUsed: 0, isSolved: true),
                                        RoundWord(word: "GLACIER", hintsUsed: 1, isSolved: false)])
        let text = GameOverSummary(result: result).shareText
        #expect(!text.contains("LINGUIST"))
        #expect(!text.contains("GLACIER"))
        #expect(text.contains(L10n.gameOverShareTimed(score: 5, minutes: 2)))
        #expect(text.contains(L10n.gameOverShareNewBest))
        #expect(text.contains("★★★ 1"))
    }

    @Test func shareTextOmitsRecordLineWhenNotARecord() {
        let text = GameOverSummary(result: GameResult(score: 2, mode: .freeplay, previousBest: 9)).shareText
        #expect(text == L10n.gameOverShareFreeplay(score: 2))
    }

    // MARK: Motion

    @Test func countUpDurationStaysInBounds() {
        #expect(Motion.scoreCountUpDuration(for: 0) == 0.5)
        #expect(Motion.scoreCountUpDuration(for: 200) == 1.0)
        #expect(Motion.gameOverPaywallDelay(for: 0) >= Motion.gameOverPaywallDelay)
        #expect(Motion.gameOverPaywallDelay(for: 200) >= Motion.scoreCountUpDuration(for: 200))
    }
}
