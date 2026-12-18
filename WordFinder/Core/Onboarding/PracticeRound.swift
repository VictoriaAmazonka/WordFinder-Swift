import Foundation
import Observation

/// A word of the practice round: a 3×3 board whose answer path is fixed.
/// Game content in the word language (like the clues in `Words.db`), so it is not in the string catalog.
struct PracticeWord: Equatable, Sendable {
    let clue: String
    /// Row-major letters.
    let letters: [String]
    /// Tile indices of the answer, in order.
    let answer: [Int]

    var word: String { answer.map { letters[$0] }.joined() }

    private init(clue: String, board: String, answer: [Int]) {
        self.clue = clue
        letters = board.map(String.init)
        self.answer = answer
    }

    /// The word to trace, then the word to solve with a hint.
    static func words(for language: Language) -> [PracticeWord] {
        switch language {
        case .english:
            [PracticeWord(clue: "A sour yellow fruit", board: "LERAMTNOS", answer: [0, 1, 4, 7, 6]),
             PracticeWord(clue: "A tiny light in the night sky", board: "STKEAOLRN", answer: [0, 1, 4, 7])]
        case .ukrainian:
            [PracticeWord(clue: "Кислий жовтий фрукт", board: "ЛИРАМТНОС", answer: [0, 1, 4, 7, 6]),
             PracticeWord(clue: "Маленький вогник у нічному небі", board: "ЗІНЕРОЛКА", answer: [0, 1, 4, 7, 8])]
        }
    }
}

/// "How to play": trace one word, solve one with a hint, then a short summary. Same path rules as
/// `GameEngine`, but nothing is stored, scored or taken from the player's daily hints.
@Observable
final class PracticeRound {
    static let gridSize = 3

    enum Step: Int, CaseIterable, Sendable {
        case trace, hint, ready
    }

    /// Why the last move did not count; cleared by the next move.
    enum Mistake: Equatable, Sendable {
        /// The touched letter is not beside the last one.
        case notTouching
        /// Every slot is filled, but it is another word.
        case wrongWord
    }

    let words: [PracticeWord]
    private(set) var step: Step = .trace
    private(set) var path: [Int] = []
    private(set) var isSolved = false
    private(set) var hasUsedHint = false
    private(set) var mistake: Mistake?

    init(language: Language) {
        words = PracticeWord.words(for: language)
    }

    /// The word on the board (the last one once the round is over).
    var word: PracticeWord { words[min(step.rawValue, words.count - 1)] }

    /// False while a solved or wrong word is being shown.
    var isPlayable: Bool { step != .ready && !isSolved && mistake != .wrongWord }

    /// Tap: adds a tile beside the last one; a selected tile is removed with every letter after it.
    /// Returns true if the answer changed.
    @discardableResult
    func tap(_ index: Int) -> Bool {
        guard isPlayable, word.letters.indices.contains(index) else { return false }
        mistake = nil
        if let position = path.firstIndex(of: index) {
            path = Array(path.prefix(position))
            return true
        }
        guard append(index) else {
            mistake = .notTouching
            return false
        }
        return true
    }

    /// Swipe: the finger entered a tile. Going back to the previous tile removes the last letter.
    @discardableResult
    func enter(_ index: Int) -> Bool {
        guard isPlayable, word.letters.indices.contains(index) else { return false }
        if path.count >= 2, path[path.count - 2] == index {
            path.removeLast()
            mistake = nil
            return true
        }
        guard !path.contains(index), append(index) else { return false }
        return true
    }

    /// Drops the letters that don't lead to the word and selects the next right one. Returns its tile.
    @discardableResult
    func hint() -> Int? {
        guard step == .hint, isPlayable else { return nil }
        mistake = nil
        hasUsedHint = true
        let kept = zip(path, word.answer).prefix { $0 == $1 }.count
        path = Array(path.prefix(kept))
        let next = word.answer[kept]
        _ = append(next)
        return next
    }

    /// Clears a wrong word so the player can try again.
    func retry() {
        guard mistake == .wrongWord else { return }
        path = []
        mistake = nil
    }

    /// Goes on after a solved word.
    func advance() {
        guard isSolved, let next = Step(rawValue: step.rawValue + 1) else { return }
        move(to: next)
    }

    /// "Skip": straight to the summary.
    func skipToEnd() {
        move(to: .ready)
    }

    private func move(to next: Step) {
        step = next
        path = []
        isSolved = false
        mistake = nil
    }

    private func append(_ index: Int) -> Bool {
        if let last = path.last, !GameEngine.areAdjacent(last, index, size: Self.gridSize) { return false }
        path.append(index)
        mistake = nil
        if path.count == word.answer.count {
            if path == word.answer { isSolved = true } else { mistake = .wrongWord }
        }
        return true
    }
}
