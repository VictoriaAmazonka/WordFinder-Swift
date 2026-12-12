import Foundation
import Observation

/// Data the game loop needs. `GameRepository` implements it; tests use an in-memory fake.
protocol GameDataSource: AnyObject {
    var language: Language { get }
    func randomUnplayedWord(includePro: Bool) -> GameWord?
    func randomWords(count: Int) -> [GameWord]
    func setPlayed(wordId: Int, _ value: Bool)
    /// Marks played-but-unanswered words as unplayed. Returns how many changed.
    func resetPlayed() -> Int
    func setAnswered(wordId: Int, _ value: Bool)
    func bestScore(duration: Int) -> Int?
    func addScore(_ score: Int, duration: Int)
}

/// Something the UI should react to (sound, haptics, animation).
enum GameEvent: Equatable {
    case correctWord
    case wrongWord
    case penalty(seconds: Int)
    case letterAutoToggled
    case answerRevealed
    case hintsExhausted
}

struct Tile: Identifiable, Equatable {
    let id = UUID()
    let letter: String
    let isMain: Bool
    let letterIndex: Int
    var isChecked = false
    var isFixed = false

    init(_ placed: PlacedLetter) {
        letter = placed.character
        isMain = placed.isMain
        letterIndex = placed.letterIndex
    }
}

/// Core game loop. Port of `GameModel`, without UI types.
@Observable
final class GameEngine {
    static let gridSize = 5
    let hintPenaltySeconds = 5

    private(set) var tiles: [Tile]
    /// The player's answer as tile indices. `nil` is a gap left by removing a letter.
    private(set) var slots: [Int?] = []
    private(set) var guessWord: GameWord = .empty
    private(set) var score = 0
    private(set) var mode: GameMode = .freeplay
    private(set) var isBusy = false
    private(set) var result: GameResult?

    let timer: GameTimer
    let hints: HintPolicy

    /// Awaited, so the UI can finish an animation before the game moves on.
    @ObservationIgnored var onEvent: ((GameEvent) async -> Void)?

    @ObservationIgnored private let data: any GameDataSource
    @ObservationIgnored private let isPro: () -> Bool
    @ObservationIgnored private let stepDelay: Duration
    @ObservationIgnored private let revealPause: Duration
    @ObservationIgnored private var makeBoard: (String, [String], Language) -> [PlacedLetter]

    init(data: any GameDataSource,
         hints: HintPolicy,
         timer: GameTimer = GameTimer(),
         isPro: @escaping () -> Bool,
         stepDelay: Duration = .milliseconds(40),
         revealPause: Duration = .milliseconds(750),
         makeBoard: ((String, [String], Language) -> [PlacedLetter])? = nil) {
        self.data = data
        self.hints = hints
        self.timer = timer
        self.isPro = isPro
        self.stepDelay = stepDelay
        self.revealPause = revealPause
        self.makeBoard = makeBoard ?? { target, noise, language in
            WordFitter.makeBoard(target: target, noise: noise, language: language, rng: SystemRandomNumberGenerator())
        }
        let blank = WordFitter.makeBoard(target: "", noise: [], language: data.language, rng: SystemRandomNumberGenerator())
        tiles = blank.map(Tile.init)
        timer.onTimeOver = { [weak self] in
            Task { await self?.endGame() }
        }
    }

    // MARK: - State

    var isOver: Bool { result != nil }
    var hintsLeft: Int { hints.hintsLeft }
    var secondsLeft: Int { timer.secondsLeft }

    private var targetLetters: [String] { WordFitter<SystemRandomNumberGenerator>.letters(of: guessWord.word) }

    /// The answer with `_` for missing letters.
    var userWord: String {
        var text = slots.map { $0.map { tiles[$0].letter } ?? "_" }.joined()
        let missing = guessWord.word.count - slots.count
        if missing > 0 { text += String(repeating: "_", count: missing) }
        return text
    }

    var isAnswerCorrect: Bool {
        !guessWord.word.isEmpty && guessWord.word.compare(userWord, options: .caseInsensitive) == .orderedSame
    }

    // MARK: - Game flow

    func start(mode: GameMode) async {
        self.mode = mode
        score = 0
        result = nil
        await nextWord()
        guard !isOver else { return }
        timer.start(seconds: mode.seconds)
    }

    /// Picks the next unplayed word. Ends the game when every word has been answered.
    func nextWord() async {
        var word = data.randomUnplayedWord(includePro: isPro())
        if word == nil, data.resetPlayed() > 0 {
            word = data.randomUnplayedWord(includePro: isPro())
        }
        guard let word else {
            await endGame()
            return
        }
        data.setPlayed(wordId: word.id, true)
        guessWord = word
        slots = []
        let noise = data.randomWords(count: 5).map(\.word)
        tiles = makeBoard(word.word, noise, data.language).map(Tile.init)
        hints.prepare(forWordLength: word.word.count)
    }

    func endGame() async {
        guard result == nil else { return }
        timer.stop()
        // Read the best score before saving this one, so a new record can be detected.
        let previousBest = data.bestScore(duration: mode.storedDuration)
        data.addScore(score, duration: mode.storedDuration)
        result = GameResult(score: score, mode: mode, previousBest: previousBest)
    }

    // MARK: - Player actions

    func tapTile(at index: Int) async {
        guard !isBusy, !isOver, tiles.indices.contains(index) else { return }
        isBusy = true
        defer { isBusy = false }
        guard toggle(index) else { return }
        await checkAnswer()
    }

    func hint() async {
        guard !isBusy, !isOver else { return }
        isBusy = true
        defer { isBusy = false }

        guard hints.useHint() else {
            await onEvent?(.hintsExhausted)
            return
        }
        removeWrongLetters()
        let position = firstEmptyPosition
        if let index = tileIndex(forPosition: position) {
            toggle(index)
            tiles[index].isFixed = true
            for case let slot? in slots.prefix(position) { tiles[slot].isFixed = true }
        }
        if !mode.isFreeplay {
            timer.addPenalty(seconds: hintPenaltySeconds)
            await onEvent?(.penalty(seconds: hintPenaltySeconds))
        }
        await checkAnswer()
    }

    /// "Next": show the answer, wait, then move on.
    func skipWord() async {
        guard !isBusy, !isOver else { return }
        isBusy = true
        defer { isBusy = false }
        await revealAnswer()
        await onEvent?(.answerRevealed)
        try? await Task.sleep(for: revealPause)
        guard !isOver else { return }
        await nextWord()
    }

    func removeLastLetter() {
        guard !isBusy, !isOver else { return }
        guard let last = slots.last(where: { $0 != nil }) ?? nil, !tiles[last].isFixed else { return }
        toggle(last)
    }

    func clearAnswer() async {
        guard !isBusy, !isOver else { return }
        isBusy = true
        defer { isBusy = false }
        for case let index? in slots.reversed() where !tiles[index].isFixed {
            toggle(index)
            await onEvent?(.letterAutoToggled)
            try? await Task.sleep(for: stepDelay)
        }
    }

    // MARK: - Internals

    /// Adds or removes a tile from the answer. Returns false if nothing changed.
    @discardableResult
    private func toggle(_ index: Int) -> Bool {
        let tile = tiles[index]
        if tile.isFixed && tile.isChecked { return false }

        if tile.isChecked {
            if let position = slots.firstIndex(of: index) { slots[position] = nil }
        } else if let gap = slots.firstIndex(where: { $0 == nil }) {
            slots[gap] = index
        } else if slots.count < guessWord.word.count {
            slots.append(index)
        } else {
            return false
        }
        tiles[index].isChecked.toggle()
        return true
    }

    private func checkAnswer() async {
        if isAnswerCorrect {
            score += 1
            for case let index? in slots { tiles[index].isFixed = true }
            data.setAnswered(wordId: guessWord.id, true)
            await onEvent?(.correctWord)
            guard !isOver else { return }
            await nextWord()
        } else if !userWord.contains("_") {
            await onEvent?(.wrongWord)
        }
    }

    /// After `removeWrongLetters` the answer is a correct prefix, so this is its length.
    private var firstEmptyPosition: Int {
        slots.firstIndex(where: { $0 == nil }) ?? slots.count
    }

    /// Removes letters in the wrong place and everything after a gap.
    private func removeWrongLetters() {
        let target = targetLetters
        var seenGap = false
        var wrong: [Int] = []
        for (position, slot) in slots.enumerated() {
            guard let slot else { seenGap = true; continue }
            if seenGap || position >= target.count || tiles[slot].letter != target[position] {
                wrong.append(slot)
            }
        }
        wrong.forEach { toggle($0) }
    }

    /// The best unused tile for a position: the word's own letter first, then any matching letter.
    /// (The MAUI app always took the lowest unused letter index, which broke on repeated letters.)
    private func tileIndex(forPosition position: Int) -> Int? {
        let target = targetLetters
        guard position < target.count else { return nil }
        let letter = target[position]
        let free = tiles.indices.filter { !tiles[$0].isChecked && tiles[$0].letter == letter }
        return free.first { tiles[$0].isMain && tiles[$0].letterIndex == position }
            ?? free.first { tiles[$0].isMain }
            ?? free.first
    }

    private func revealAnswer() async {
        removeWrongLetters()
        let target = targetLetters
        while firstEmptyPosition < target.count {
            guard let index = tileIndex(forPosition: firstEmptyPosition) else { break }
            toggle(index)
            await onEvent?(.letterAutoToggled)
            try? await Task.sleep(for: stepDelay)
        }
        for index in tiles.indices { tiles[index].isFixed = false }
        for case let index? in slots { tiles[index].isFixed = true }
    }
}
