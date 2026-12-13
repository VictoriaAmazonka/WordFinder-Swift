import Foundation
import Observation

/// Data the game loop needs. `GameRepository` implements it; tests use an in-memory fake.
protocol GameDataSource: AnyObject {
    var language: Language { get }
    /// A random unplayed live word matching `filter` exactly (the engine widens the filter itself).
    func randomUnplayedWord(_ filter: WordFilter) -> GameWord?
    func randomWords(count: Int) -> [GameWord]
    func setPlayed(wordId: Int, _ value: Bool)
    /// Marks played-but-unanswered words as unplayed. Returns how many changed.
    func resetPlayed() -> Int
    func setAnswered(wordId: Int, _ value: Bool)
    func bestScore(duration: Int) -> Int?
    func addScore(_ score: Int, duration: Int)
    /// My words (Phase 9): how a dealt word ended (solved with `hintsUsed` hints, or missed).
    func recordOutcome(wordId: Int, solved: Bool, hintsUsed: Int)
    /// Review (Phase 9): a random missed word (missed, not found since) matching `filter`, not in `excluding`.
    func randomMissedWord(_ filter: WordFilter, excluding: Set<Int>) -> GameWord?
}

extension GameDataSource {
    func recordOutcome(wordId: Int, solved: Bool, hintsUsed: Int) {}
    func randomMissedWord(_ filter: WordFilter, excluding: Set<Int>) -> GameWord? { nil }
}

/// How a word left the screen. Carried by `.correctWord` and `.wordSkipped`, so the view can keep
/// drawing the old board for a moment (green wave, slide out) while the engine has already moved on.
struct WordOutcome: Equatable {
    let word: String
    let isSolved: Bool
    let hintsUsed: Int
    /// Tile indices in answer order: the player's path when solved, the answer path when skipped.
    let path: [Int]
    /// The board's letters, row-major.
    let letters: [String]

    var stars: Int { RoundWord(word: word, hintsUsed: hintsUsed, isSolved: isSolved).stars }
}

/// Something the UI should react to (sound, haptics, animation). Sent synchronously, after the
/// state it describes has changed; the engine never waits for the UI.
enum GameEvent: Equatable {
    /// The word was solved. Sent before the next word is loaded.
    case correctWord(WordOutcome)
    /// Every slot is filled and the word is wrong.
    case wrongWord
    /// The player skipped. Sent before the next word is loaded.
    case wordSkipped(WordOutcome)
    /// A hint highlighted `tile` (`spent == false`: it was already highlighted, nothing was spent).
    case hintShown(tile: Int, spent: Bool)
    /// Timed modes: a hint cost `seconds`.
    case penalty(seconds: Int)
    /// No hint was given. `daily`: the free daily allowance is used up (show the Out-of-hints sheet);
    /// otherwise only this word's allowance is.
    case hintsExhausted(daily: Bool)
    /// A timed game ran out of time close to the best (`previousBest`): the "+30 s" video may be offered.
    /// Play is paused until `extendTime(seconds:)` or `endGame()`.
    case timeUp(previousBest: Int)
}

struct Tile: Identifiable, Equatable {
    let id = UUID()
    let letter: String
    let isMain: Bool
    let letterIndex: Int
    var isChecked = false

    init(_ placed: PlacedLetter) {
        letter = placed.character
        isMain = placed.isMain
        letterIndex = placed.letterIndex
    }
}

/// Core game loop, UI-free. Every player action is synchronous and always accepted (no busy state):
/// views animate from the state changes and `onEvent`, the engine never sleeps or waits.
@Observable
final class GameEngine {
    /// The classic board side (5×5).
    static let defaultGridSize = GridSize.regular.side
    /// Quick play deals a missed word (from an earlier game) every this many words, so missed words come back
    /// sooner than the rest (Phase 9). Review games deal only missed words.
    static let reviewEvery = 5
    let hintPenaltySeconds = 5

    /// Category, difficulty and board size of this game (Phase 5).
    let setup: GameSetup
    /// Tiles per side: 4, 5 or 6.
    var gridSize: Int { setup.grid.side }

    private(set) var tiles: [Tile]
    /// The player's answer as tile indices. `nil` is a gap left by removing a letter.
    private(set) var slots: [Int?] = []
    private(set) var guessWord: GameWord = .empty
    /// Increments with every new word (view identity for board transitions).
    private(set) var wordSerial = 0
    private(set) var score = 0
    private(set) var mode: GameMode = .freeplay
    private(set) var result: GameResult?
    /// The tile highlighted by the last hint (teal dashed outline) until it is selected or the word changes.
    private(set) var hintedTile: Int?
    /// Hints spent on the current word.
    private(set) var hintsUsedThisWord = 0
    /// Words finished this round (solved and skipped), in order.
    private(set) var roundWords: [RoundWord] = []
    /// The Daily Challenge being played (Phase 7), or `nil` for Quick play.
    let daily: DailyPuzzle?
    /// Daily: seconds added by hints (the clock counts up, so a hint costs time instead of taking it).
    private(set) var penaltySeconds = 0
    /// The clock ran out and "+30 s" is offered: input is ignored until `extendTime` or `endGame` (Phase 8).
    private(set) var isAwaitingExtraTime = false
    /// Seconds added by "+30 s" videos this game (offered once per game).
    private(set) var extraSeconds = 0

    let timer: GameTimer
    let hints: HintPolicy

    /// Called synchronously after the state change it describes.
    @ObservationIgnored var onEvent: ((GameEvent) -> Void)?
    /// Asked when a timed game runs out of time (mode, score, previous best): true pauses the game and
    /// sends `.timeUp` instead of ending it. `nil` (default) always ends the game. Never asked for Daily.
    @ObservationIgnored var offersExtraTime: ((GameMode, Int, Int?) -> Bool)?

    @ObservationIgnored private let data: any GameDataSource
    @ObservationIgnored private let isPro: () -> Bool
    /// (target, noise words, language, grid side) -> row-major board.
    @ObservationIgnored private var makeBoard: (String, [String], Language, Int) -> [PlacedLetter]
    /// True once the player selected a letter or used a hint on the current word.
    @ObservationIgnored private var isCurrentWordTouched = false
    /// Ids dealt this game: a word missed in this game never comes back in the same game.
    @ObservationIgnored private var dealtIds: Set<Int> = []
    /// Words dealt since the last missed word came back (Quick play).
    @ObservationIgnored private var wordsSinceReview = 0

    init(data: any GameDataSource,
         hints: HintPolicy,
         timer: GameTimer = GameTimer(),
         isPro: @escaping () -> Bool,
         setup: GameSetup = .standard,
         daily: DailyPuzzle? = nil,
         makeBoard: ((String, [String], Language, Int) -> [PlacedLetter])? = nil) {
        self.data = data
        self.hints = hints
        self.timer = timer
        self.isPro = isPro
        // Daily boards are always the standard 5×5, whatever the Quick play setup.
        self.setup = daily == nil ? setup : GameSetup(categoryId: nil, difficulty: .medium, grid: DailyPicker.grid)
        self.daily = daily
        self.makeBoard = makeBoard ?? { target, noise, language, size in
            WordFitter.makeBoard(target: target, noise: noise, language: language, gridSize: size,
                                 rng: SystemRandomNumberGenerator())
        }
        let blank = WordFitter.makeBoard(target: "", noise: [], language: daily?.language ?? data.language,
                                         gridSize: self.setup.grid.side,
                                         rng: SystemRandomNumberGenerator())
        tiles = blank.map(Tile.init)
        timer.onTimeOver = { [weak self] in self?.timeRanOut() }
    }

    // MARK: - State

    var isOver: Bool { result != nil }
    /// Player input is accepted (not over, not waiting on the "+30 s" offer).
    var isPlayable: Bool { result == nil && !isAwaitingExtraTime }
    /// Hints left for the current word.
    var hintsLeft: Int { hints.hintsLeft }
    var secondsLeft: Int { timer.secondsLeft }
    /// Daily: the clock shown in the header (seconds played plus hint penalties).
    var dailyClockSeconds: Int { timer.elapsedSeconds + penaltySeconds }
    /// Daily: index of the word on screen (0–4), or 5 once the round is over.
    var dailyWordIndex: Int { roundWords.count }

    /// Selected tiles in answer order (gaps skipped). Used for the path line.
    var selectedPath: [Int] { slots.compactMap { $0 } }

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

    /// The target word's own tiles, in letter order (the path `WordFitter` laid out).
    var answerPath: [Int] {
        tiles.indices.filter { tiles[$0].isMain }.sorted { tiles[$0].letterIndex < tiles[$1].letterIndex }
    }

    /// 8-neighbour adjacency on the square grid.
    static func areAdjacent(_ a: Int, _ b: Int, size: Int = defaultGridSize) -> Bool {
        guard a != b, a >= 0, b >= 0, a < size * size, b < size * size else { return false }
        return abs(a / size - b / size) <= 1 && abs(a % size - b % size) <= 1
    }

    // MARK: - Game flow

    func start(mode: GameMode) {
        self.mode = mode
        score = 0
        result = nil
        roundWords = []
        penaltySeconds = 0
        extraSeconds = 0
        isAwaitingExtraTime = false
        dealtIds = []
        wordsSinceReview = 0
        nextWord()
        guard !isOver else { return }
        timer.start(seconds: mode.seconds)
    }

    /// The words this game deals, before any widening (see `WordFilter.fallbacks`).
    var wordFilter: WordFilter { WordFilter(setup: setup, includePro: isPro()) }

    /// Picks the next unplayed word for the setup. When the chosen words run out the filter widens
    /// (`WordFilter.fallbacks`); when every level is played out, skipped words come back
    /// (`resetPlayed`). Ends the game when every word that fits has been answered.
    func nextWord() {
        if let daily {
            nextDailyWord(daily)
            return
        }
        var word = dealWord()
        if word == nil, mode != .review, data.resetPlayed() > 0 {
            word = dealWord()
        }
        guard let word else {
            endGame()
            return
        }
        data.setPlayed(wordId: word.id, true)
        dealtIds.insert(word.id)
        guessWord = word
        slots = []
        hintedTile = nil
        hintsUsedThisWord = 0
        isCurrentWordTouched = false
        let noise = data.randomWords(count: gridSize).map(\.word)
        tiles = makeBoard(word.word, noise, data.language, gridSize).map(Tile.init)
        hints.prepare(forWordLength: word.word.count)
        wordSerial += 1
    }

    /// Saves the score and publishes `result`. The word on screen is logged as unsolved only if the
    /// player started it (selected a letter or used a hint); an untouched word was never really played.
    func endGame() {
        guard result == nil else { return }
        isAwaitingExtraTime = false
        timer.stop()
        if isCurrentWordTouched, !guessWord.word.isEmpty {
            roundWords.append(RoundWord(word: guessWord.word, hintsUsed: hintsUsedThisWord, isSolved: false))
            data.recordOutcome(wordId: guessWord.id, solved: false, hintsUsed: hintsUsedThisWord)
            isCurrentWordTouched = false
        }
        let elapsed: Int
        if let total = mode.seconds {
            elapsed = max(0, total + extraSeconds - timer.secondsLeft)
        } else {
            elapsed = timer.elapsedSeconds + penaltySeconds
        }
        // Read the best score before saving this one, so a new record can be detected.
        // Daily results are kept by `DailyService` and review games are practice: never in the score tables.
        var previousBest: Int?
        if daily == nil, mode != .review {
            previousBest = data.bestScore(duration: mode.storedDuration)
            data.addScore(score, duration: mode.storedDuration)
        }
        result = GameResult(score: score, mode: mode, previousBest: previousBest,
                            words: roundWords, elapsedSeconds: elapsed, extraSeconds: extraSeconds)
    }

    /// The timed clock reached 0: offer "+30 s" once per game when `offersExtraTime` agrees, else end.
    private func timeRanOut() {
        guard result == nil else { return }
        if extraSeconds == 0, daily == nil, mode.isTimed, let offersExtraTime {
            let best = data.bestScore(duration: mode.storedDuration)
            if offersExtraTime(mode, score, best) {
                isAwaitingExtraTime = true
                onEvent?(.timeUp(previousBest: best ?? 0))
                return
            }
        }
        endGame()
    }

    /// The "+30 s" reward: the clock runs again for `seconds` (only while `.timeUp` is pending).
    func extendTime(seconds: Int) {
        guard isAwaitingExtraTime, result == nil, seconds > 0 else { return }
        isAwaitingExtraTime = false
        extraSeconds += seconds
        timer.extend(by: seconds)
    }

    /// The reward callback of the Out-of-hints video: refills today's free hints and gives the hint the
    /// player had tapped for.
    func refillHintsFromVideo() {
        guard isPlayable else { return }
        hints.refillDaily()
        hint()
    }

    // MARK: - Player actions

    /// Tap: selects the tile (fills the first gap or appends) or removes it, leaving a gap.
    func tapTile(at index: Int) {
        guard isPlayable, tiles.indices.contains(index) else { return }
        guard toggle(index) else { return }
        checkAnswer()
    }

    /// Swipe: the finger entered `index`. Adds it if it is adjacent to the last selected tile;
    /// moving back onto the previous tile of the path removes the last one. Returns true if the answer changed.
    @discardableResult
    func extendPath(to index: Int) -> Bool {
        guard isPlayable, tiles.indices.contains(index) else { return false }
        let path = selectedPath
        if path.last == index { return false }
        if path.count >= 2, path[path.count - 2] == index, let last = path.last {
            return toggle(last)
        }
        guard !tiles[index].isChecked else { return false }
        if let last = path.last, !Self.areAdjacent(last, index, size: gridSize) { return false }
        guard toggle(index) else { return false }
        checkAnswer()
        return true
    }

    /// Selects a path of tiles as one swipe (for tests and accessibility). Stops when the word changes.
    func selectPath(_ indices: [Int]) {
        let serial = wordSerial
        for index in indices {
            guard wordSerial == serial, !isOver else { return }
            if selectedPath.isEmpty, !tiles[index].isChecked {
                tapTile(at: index)
            } else {
                extendPath(to: index)
            }
        }
    }

    /// Removes wrong letters and highlights the next correct tile (it is not placed for the player).
    /// If that tile is already highlighted, it pulses again and nothing is spent.
    func hint() {
        guard isPlayable else { return }
        let position = firstEmptyPosition
        if wrongLetterSlots().isEmpty, let hinted = hintedTile, !tiles[hinted].isChecked,
           position < targetLetters.count, tiles[hinted].letter == targetLetters[position] {
            onEvent?(.hintShown(tile: hinted, spent: false))
            return
        }
        switch hints.useHint() {
        case .wordLimit:
            onEvent?(.hintsExhausted(daily: false))
            return
        case .dailyLimit:
            onEvent?(.hintsExhausted(daily: true))
            return
        case .granted:
            break
        }
        hintsUsedThisWord += 1
        isCurrentWordTouched = true
        wrongLetterSlots().forEach { toggle($0) }
        guard let target = tileIndex(forPosition: firstEmptyPosition) else { return }
        hintedTile = target
        onEvent?(.hintShown(tile: target, spent: true))
        if daily != nil {
            penaltySeconds += hintPenaltySeconds
            onEvent?(.penalty(seconds: hintPenaltySeconds))
        } else if !mode.isFreeplay {
            timer.addPenalty(seconds: hintPenaltySeconds)
            onEvent?(.penalty(seconds: hintPenaltySeconds))
        }
    }

    /// Skips to the next word at once; `.wordSkipped` carries the answer path so the view can show it.
    func skipWord() {
        guard isPlayable else { return }
        let outcome = WordOutcome(word: guessWord.word, isSolved: false, hintsUsed: hintsUsedThisWord,
                                  path: answerPath, letters: tiles.map(\.letter))
        roundWords.append(RoundWord(word: guessWord.word, hintsUsed: hintsUsedThisWord, isSolved: false))
        data.recordOutcome(wordId: guessWord.id, solved: false, hintsUsed: hintsUsedThisWord)
        isCurrentWordTouched = false
        onEvent?(.wordSkipped(outcome))
        guard !isOver else { return }
        nextWord()
    }

    func removeLastLetter() {
        guard isPlayable, let last = selectedPath.last else { return }
        toggle(last)
    }

    func clearAnswer() {
        guard isPlayable else { return }
        for index in selectedPath.reversed() { toggle(index) }
        slots = []
    }

    /// Re-reads the hint allowance (after a Premium purchase or a new day).
    func refreshHints() {
        hints.refresh()
    }

    // MARK: - Internals

    /// Daily: the next of the day's five words on its seeded board; the round ends after the fifth.
    /// Daily words are not marked played (Quick play may still deal them); a solved one counts as found.
    private func nextDailyWord(_ daily: DailyPuzzle) {
        let index = roundWords.count
        guard daily.words.indices.contains(index) else {
            endGame()
            return
        }
        guessWord = daily.words[index]
        slots = []
        hintedTile = nil
        hintsUsedThisWord = 0
        isCurrentWordTouched = false
        tiles = daily.board(at: index).map(Tile.init)
        hints.prepare(forWordLength: guessWord.word.count)
        wordSerial += 1
    }

    /// Review games: missed words only (any category and difficulty this player can be dealt on this board).
    /// Quick play: every `reviewEvery`-th word is a missed word from an earlier game when one fits the
    /// setup, else an unplayed word (widening per `WordFilter.fallbacks`).
    private func dealWord() -> GameWord? {
        if mode == .review {
            let filter = WordFilter(includePro: wordFilter.includePro, maxLength: wordFilter.maxLength)
            return data.randomMissedWord(filter, excluding: dealtIds)
        }
        wordsSinceReview += 1
        if wordsSinceReview >= Self.reviewEvery {
            // The chosen category stays (any difficulty in it); without one, any missed word that fits.
            for filter in wordFilter.fallbacks.prefix(2) {
                if let word = data.randomMissedWord(filter, excluding: dealtIds) {
                    wordsSinceReview = 0
                    return word
                }
            }
        }
        for filter in wordFilter.fallbacks {
            if let word = data.randomUnplayedWord(filter) { return word }
        }
        return nil
    }

    /// Adds or removes a tile from the answer. Returns false if nothing changed.
    @discardableResult
    private func toggle(_ index: Int) -> Bool {
        if tiles[index].isChecked {
            if let position = slots.firstIndex(of: index) { slots[position] = nil }
            // Trailing gaps carry no information; dropping them keeps `slots` tidy.
            while let last = slots.last, last == nil { slots.removeLast() }
        } else if let gap = slots.firstIndex(where: { $0 == nil }) {
            slots[gap] = index
        } else if slots.count < guessWord.word.count {
            slots.append(index)
        } else {
            return false
        }
        tiles[index].isChecked.toggle()
        if tiles[index].isChecked {
            isCurrentWordTouched = true
            if hintedTile == index { hintedTile = nil }
        }
        return true
    }

    private func checkAnswer() {
        if isAnswerCorrect {
            score += 1
            data.setAnswered(wordId: guessWord.id, true)
            data.recordOutcome(wordId: guessWord.id, solved: true, hintsUsed: hintsUsedThisWord)
            let outcome = WordOutcome(word: guessWord.word, isSolved: true, hintsUsed: hintsUsedThisWord,
                                      path: selectedPath, letters: tiles.map(\.letter))
            roundWords.append(RoundWord(word: guessWord.word, hintsUsed: hintsUsedThisWord, isSolved: true))
            isCurrentWordTouched = false
            onEvent?(.correctWord(outcome))
            guard !isOver else { return }
            nextWord()
        } else if !guessWord.word.isEmpty, !userWord.contains("_") {
            onEvent?(.wrongWord)
        }
    }

    /// After removing wrong letters the answer is a correct prefix, so this is its length.
    private var firstEmptyPosition: Int {
        slots.firstIndex(where: { $0 == nil }) ?? slots.count
    }

    /// Letters in the wrong place and everything after a gap.
    private func wrongLetterSlots() -> [Int] {
        let target = targetLetters
        var seenGap = false
        var wrong: [Int] = []
        for (position, slot) in slots.enumerated() {
            guard let slot else { seenGap = true; continue }
            if seenGap || position >= target.count || tiles[slot].letter != target[position] {
                wrong.append(slot)
            }
        }
        return wrong
    }

    /// The best unused tile for a position: the word's own tile first, then a matching tile next to
    /// the last selected one (so a swipe can continue), then any matching tile.
    /// (The MAUI app always took the lowest unused letter index, which broke on repeated letters.)
    private func tileIndex(forPosition position: Int) -> Int? {
        let target = targetLetters
        guard position < target.count else { return nil }
        let letter = target[position]
        let free = tiles.indices.filter { !tiles[$0].isChecked && tiles[$0].letter == letter }
        let last = selectedPath.last
        return free.first { tiles[$0].isMain && tiles[$0].letterIndex == position }
            ?? free.first { candidate in last.map { Self.areAdjacent($0, candidate, size: gridSize) } ?? false }
            ?? free.first { tiles[$0].isMain }
            ?? free.first
    }
}
