import Foundation
import Testing
@testable import WordFinder

/// In-memory stand-in for the database.
final class FakeData: GameDataSource {
    var language: Language = .english
    var words: [GameWord]
    var played: Set<Int> = []
    var answered: Set<Int> = []
    var scores: [(score: Int, duration: Int)] = []

    init(_ words: [String]) {
        self.words = words.enumerated().map { GameWord(id: $0.offset + 1, word: $0.element, description: "clue \($0.element)") }
    }

    func randomUnplayedWord(_ filter: WordFilter) -> GameWord? {
        words.first { !played.contains($0.id) && FakeData.matches($0, filter) }
    }
    static func matches(_ word: GameWord, _ filter: WordFilter) -> Bool {
        (filter.includePro || !word.isPro)
            && word.word.count <= filter.maxLength
            && (filter.categoryId == nil || word.categoryId == filter.categoryId)
            && (filter.complexity == nil || word.complexity == filter.complexity)
    }
    func randomWords(count: Int) -> [GameWord] { Array(words.prefix(count)) }
    func setPlayed(wordId: Int, _ value: Bool) { if value { played.insert(wordId) } else { played.remove(wordId) } }
    func resetPlayed() -> Int {
        let toReset = played.subtracting(answered)
        played.subtract(toReset)
        return toReset.count
    }
    func setAnswered(wordId: Int, _ value: Bool) { if value { answered.insert(wordId) } }
    func bestScore(duration: Int) -> Int? { scores.filter { $0.duration == duration }.map(\.score).max() }
    func addScore(_ score: Int, duration: Int) { scores.append((score, duration)) }
}

struct GameEngineTests {
    let data: FakeData
    let engine: GameEngine
    let defaults: UserDefaults
    var events: [GameEvent] { recorder.events }
    private let recorder = Recorder()

    final class Recorder { var events: [GameEvent] = [] }

    init() {
        data = FakeData(["level", "beat", "song"])
        defaults = UserDefaults(suiteName: "GameEngineTests-\(UUID().uuidString)")!
        var seed: UInt64 = 0
        engine = GameEngine(
            data: data,
            hints: HintPolicy(defaults: defaults, isPro: { false }),
            timer: GameTimer(tickInterval: .seconds(3600)),
            isPro: { false },
            makeBoard: { target, noise, language, size in
                seed += 1
                return WordFitter.makeBoard(target: target, noise: noise, language: language, gridSize: size,
                                            rng: SplitMix64(seed: seed))
            })
        let recorder = recorder
        engine.onEvent = { recorder.events.append($0) }
    }

    /// Tile indices of the target word, in order.
    private func answerTiles() -> [Int] { engine.answerPath }

    private var outcomes: [WordOutcome] {
        events.compactMap {
            switch $0 {
            case .correctWord(let outcome), .wordSkipped(let outcome): outcome
            default: nil
            }
        }
    }

    // MARK: Basics

    @Test func spellingTheWordScoresAndMovesOn() {
        engine.start(mode: .timed(minutes: 2))
        #expect(engine.guessWord.word == "level")
        #expect(engine.userWord == "_____")
        #expect(data.played.contains(1))
        let path = answerTiles()

        for index in path { engine.tapTile(at: index) }

        #expect(engine.score == 1)
        #expect(data.answered == [1])
        let outcome = try! #require(outcomes.first)
        #expect(outcome.isSolved && outcome.word == "level" && outcome.stars == 3 && outcome.path == path)
        #expect(outcome.letters.count == 25)
        #expect(engine.guessWord.word == "beat")
        #expect(engine.slots.isEmpty)
        #expect(engine.wordSerial == 2)
        engine.timer.stop()
    }

    @Test func actionsAreNeverBlocked() {
        engine.start(mode: .freeplay)
        for index in answerTiles() { engine.tapTile(at: index) }
        // The next word is playable at once: no busy state, no waiting for animations.
        engine.tapTile(at: answerTiles()[0])
        #expect(engine.userWord == "B___")
        engine.skipWord()
        #expect(engine.guessWord.word == "song")
        engine.hint()
        #expect(engine.hintedTile != nil)
    }

    @Test func aFullWrongAnswerIsReported() {
        engine.start(mode: .freeplay)
        let wrong = engine.tiles.indices.filter { !engine.tiles[$0].isMain }.prefix(5)
        for index in wrong { engine.tapTile(at: index) }
        #expect(engine.score == 0)
        #expect(events.last == .wrongWord)
    }

    @Test func tappingASelectedTileLeavesAGapThatIsFilledFirst() {
        engine.start(mode: .freeplay)
        let tiles = answerTiles()
        engine.tapTile(at: tiles[0])
        engine.tapTile(at: tiles[1])
        engine.tapTile(at: tiles[0])
        #expect(engine.userWord == "_E___")
        engine.tapTile(at: tiles[0])
        #expect(engine.userWord == "LE___")
        engine.removeLastLetter()
        #expect(engine.userWord == "L____")
        engine.clearAnswer()
        #expect(engine.userWord == "_____")
        #expect(engine.tiles.allSatisfy { !$0.isChecked })
    }

    // MARK: Swipe

    @Test func adjacencyIsEightNeighbour() {
        #expect(GameEngine.areAdjacent(12, 6) && GameEngine.areAdjacent(12, 7) && GameEngine.areAdjacent(12, 18))
        #expect(GameEngine.areAdjacent(0, 1) && GameEngine.areAdjacent(0, 5) && GameEngine.areAdjacent(0, 6))
        #expect(!GameEngine.areAdjacent(4, 5)) // row wrap
        #expect(!GameEngine.areAdjacent(0, 2) && !GameEngine.areAdjacent(0, 10) && !GameEngine.areAdjacent(3, 3))
        #expect(!GameEngine.areAdjacent(24, 25))
    }

    @Test func swipingTheAnswerPathSolvesTheWord() {
        engine.start(mode: .freeplay)
        let path = answerTiles()
        engine.selectPath(path)
        #expect(engine.score == 1)
        #expect(outcomes.first?.path == path)
        #expect(engine.guessWord.word == "beat")
    }

    @Test func swipeOnlyAddsAdjacentTilesAndBacktracks() {
        engine.start(mode: .freeplay)
        let path = answerTiles()
        engine.tapTile(at: path[0])
        let far = engine.tiles.indices.first { !GameEngine.areAdjacent(path[0], $0) && $0 != path[0] }!
        #expect(!engine.extendPath(to: far))
        #expect(engine.selectedPath == [path[0]])
        #expect(engine.extendPath(to: path[1]))
        #expect(engine.extendPath(to: path[2]))
        #expect(engine.selectedPath == Array(path.prefix(3)))
        // Back onto the previous tile removes the last one.
        #expect(engine.extendPath(to: path[1]))
        #expect(engine.selectedPath == Array(path.prefix(2)))
        // Staying on the last tile or entering an older selected tile changes nothing.
        #expect(!engine.extendPath(to: path[1]))
        #expect(!engine.extendPath(to: path[0]) || engine.selectedPath == [path[0]])
    }

    // MARK: Hints

    @Test func hintHighlightsTheNextTileWithoutPlacingIt() {
        engine.start(mode: .freeplay)
        let path = answerTiles()
        engine.tapTile(at: path[0])
        engine.hint()
        #expect(engine.userWord == "L____")
        #expect(engine.hintedTile == path[1])
        #expect(events.last == .hintShown(tile: path[1], spent: true))
        #expect(engine.hintsLeft == 1)
        #expect(engine.hintsUsedThisWord == 1)
        // Asking again with the same highlight pulses it without spending.
        engine.hint()
        #expect(events.last == .hintShown(tile: path[1], spent: false))
        #expect(engine.hintsLeft == 1)
        // Selecting the highlighted tile clears the highlight.
        engine.extendPath(to: path[1])
        #expect(engine.hintedTile == nil)
    }

    @Test func hintRemovesWrongLettersAndAppliesPenaltyInTimedGames() {
        engine.start(mode: .timed(minutes: 2))
        let wrong = engine.tiles.indices.first { !engine.tiles[$0].isMain && engine.tiles[$0].letter != "L" }!
        engine.tapTile(at: wrong)
        engine.hint()
        #expect(engine.userWord == "_____")
        #expect(engine.hintedTile == answerTiles()[0])
        #expect(events.contains(.penalty(seconds: 5)))
        engine.timer.tick()
        #expect(engine.secondsLeft == 120 - 6)
        engine.timer.stop()
    }

    @Test func hintsWorkWithRepeatedLetters() {
        // "level" repeats L and E; the hint must point at a tile that can still finish the word.
        engine.start(mode: .freeplay)
        let path = answerTiles()
        engine.tapTile(at: path[4]) // second L in first place: right letter, other tile
        engine.hint()
        let hinted = try! #require(engine.hintedTile)
        #expect(engine.tiles[hinted].letter == "E")
        #expect(engine.userWord == "L____")
    }

    @Test func perWordLimitShowsTheSmallToast() {
        engine.start(mode: .freeplay)
        let path = answerTiles()
        engine.hint()
        engine.tapTile(at: path[0])
        engine.hint()
        engine.tapTile(at: path[1])
        engine.hint()
        #expect(events.last == .hintsExhausted(daily: false))
        #expect(engine.hintsUsedThisWord == 2)
    }

    @Test func noDailyHintsAsksForTheSheet() {
        defaults.set(0, forKey: "HintsLeftPerDay")
        defaults.set(Date(), forKey: "LastHintDate")
        engine.start(mode: .freeplay)
        #expect(engine.hintsLeft == 0)
        engine.hint()
        #expect(events.last == .hintsExhausted(daily: true))
        #expect(engine.hintedTile == nil)
    }

    @Test func freeplayHintsHaveNoPenalty() {
        engine.start(mode: .freeplay)
        engine.hint()
        #expect(!events.contains(.penalty(seconds: 5)))
    }

    // MARK: Skip, round log, result

    @Test func skipMovesOnAtOnceAndCarriesTheAnswer() {
        engine.start(mode: .freeplay)
        let path = answerTiles()
        engine.skipWord()
        let outcome = try! #require(outcomes.first)
        #expect(!outcome.isSolved && outcome.word == "level" && outcome.path == path && outcome.stars == 0)
        #expect(engine.guessWord.word == "beat")
        #expect(engine.score == 0)
        #expect(data.answered.isEmpty)
        #expect(engine.roundWords == [RoundWord(word: "level", hintsUsed: 0, isSolved: false)])
    }

    @Test func starsFollowHintsAndTheResultLogsTheRound() {
        engine.start(mode: .timed(minutes: 2))
        // Word 1 with one hint: ★★.
        engine.hint()
        engine.selectPath(answerTiles())
        #expect(outcomes.last?.stars == 2)
        // Word 2 skipped.
        engine.skipWord()
        // Word 3 without hints: ★★★.
        engine.selectPath(answerTiles())
        #expect(outcomes.last?.stars == 3)
        for _ in 0..<30 { engine.timer.tick() }
        engine.endGame()
        let result = try! #require(engine.result)
        #expect(result.words == [
            RoundWord(word: "level", hintsUsed: 1, isSolved: true),
            RoundWord(word: "beat", hintsUsed: 0, isSolved: false),
            RoundWord(word: "song", hintsUsed: 0, isSolved: true),
        ])
        #expect(result.words.map(\.stars) == [2, 0, 3])
        #expect(result.score == 2)
        #expect(result.hintsUsed == 1)
        #expect(result.noHintWords == 1)
        // 30 ticks plus the 5 s hint penalty.
        #expect(result.elapsedSeconds == 35)
        #expect(result.averageSecondsPerWord == 17)
    }

    @Test func untouchedWordOnScreenIsNotLogged() {
        engine.start(mode: .freeplay)
        engine.endGame()
        #expect(engine.result?.words.isEmpty == true)
    }

    @Test func startedWordOnScreenIsLoggedAsUnsolved() {
        engine.start(mode: .freeplay)
        engine.tapTile(at: answerTiles()[0])
        for _ in 0..<7 { engine.timer.tick() }
        engine.endGame()
        #expect(engine.result?.words == [RoundWord(word: "level", hintsUsed: 0, isSolved: false)])
        #expect(engine.result?.elapsedSeconds == 7)
    }

    @Test func newRecordIsDetectedBeforeTheScoreIsSaved() {
        data.scores = [(1, 2)]
        engine.start(mode: .timed(minutes: 2))
        for index in answerTiles() { engine.tapTile(at: index) }
        for index in answerTiles() { engine.tapTile(at: index) }
        engine.endGame()
        let result = try! #require(engine.result)
        #expect(result.score == 2)
        #expect(result.previousBest == 1)
        #expect(result.isRecord)
        #expect(result.bestScore == 2)
        #expect(data.scores.last?.score == 2 && data.scores.last?.duration == 2)
    }

    @Test func notBeatingTheBestIsNotARecord() {
        data.scores = [(9, -1)]
        engine.start(mode: .freeplay)
        engine.endGame()
        #expect(engine.result?.isRecord == false)
        #expect(engine.result?.bestScore == 9)
    }

    @Test func gameEndsWhenEveryWordIsAnswered() {
        data.answered = [1, 2, 3]
        data.played = [1, 2, 3]
        engine.start(mode: .timed(minutes: 5))
        #expect(engine.isOver)
        #expect(data.scores.count == 1)
    }

    @Test func timeRunningOutEndsTheGame() {
        engine.start(mode: .timed(minutes: 2))
        for _ in 0..<120 { engine.timer.tick() }
        #expect(engine.isOver)
        #expect(engine.result?.mode == .timed(minutes: 2))
        #expect(engine.result?.elapsedSeconds == 120)
        // Actions after the end do nothing.
        engine.tapTile(at: 0)
        engine.skipWord()
        #expect(engine.slots.isEmpty)
    }
}
