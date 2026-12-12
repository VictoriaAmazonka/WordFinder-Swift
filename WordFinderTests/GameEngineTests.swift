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

    func randomUnplayedWord(includePro: Bool) -> GameWord? {
        words.first { !played.contains($0.id) && (includePro || !$0.isPro) }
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
    var events: [GameEvent] { recorder.events }
    private let recorder = Recorder()

    final class Recorder { var events: [GameEvent] = [] }

    init() {
        data = FakeData(["level", "beat", "song"])
        let defaults = UserDefaults(suiteName: "GameEngineTests-\(UUID().uuidString)")!
        var seed: UInt64 = 0
        engine = GameEngine(
            data: data,
            hints: HintPolicy(defaults: defaults, isPro: { false }),
            timer: GameTimer(tickInterval: .seconds(3600)),
            isPro: { false },
            stepDelay: .zero,
            revealPause: .zero,
            makeBoard: { target, noise, language in
                seed += 1
                return WordFitter.makeBoard(target: target, noise: noise, language: language, rng: SplitMix64(seed: seed))
            })
        let recorder = recorder
        engine.onEvent = { recorder.events.append($0) }
    }

    /// Tile indices of the target word, in order.
    private func answerTiles() -> [Int] {
        engine.tiles.indices.filter { engine.tiles[$0].isMain }.sorted { engine.tiles[$0].letterIndex < engine.tiles[$1].letterIndex }
    }

    @Test func spellingTheWordScoresAndMovesOn() async {
        await engine.start(mode: .timed(minutes: 2))
        #expect(engine.guessWord.word == "level")
        #expect(engine.userWord == "_____")
        #expect(data.played.contains(1))

        for index in answerTiles() { await engine.tapTile(at: index) }

        #expect(engine.score == 1)
        #expect(data.answered == [1])
        #expect(events.contains(.correctWord))
        #expect(engine.guessWord.word == "beat")
        #expect(engine.slots.isEmpty)
        engine.timer.stop()
    }

    @Test func aFullWrongAnswerIsReported() async {
        await engine.start(mode: .freeplay)
        let wrong = engine.tiles.indices.filter { !engine.tiles[$0].isMain }.prefix(5)
        for index in wrong { await engine.tapTile(at: index) }
        #expect(engine.score == 0)
        #expect(events.last == .wrongWord)
    }

    @Test func tappingASelectedTileLeavesAGapThatIsFilledFirst() async {
        await engine.start(mode: .freeplay)
        let tiles = answerTiles()
        await engine.tapTile(at: tiles[0])
        await engine.tapTile(at: tiles[1])
        await engine.tapTile(at: tiles[0])
        #expect(engine.userWord == "_E___")
        await engine.tapTile(at: tiles[0])
        #expect(engine.userWord == "LE___")
        engine.removeLastLetter()
        #expect(engine.userWord == "L____")
    }

    @Test func hintsSolveWordsWithRepeatedLetters() async {
        // "level" repeats L and E; the MAUI hint could place the wrong copy and get stuck.
        await engine.start(mode: .freeplay)
        let tiles = answerTiles()
        await engine.tapTile(at: tiles[4]) // second L in first place: right letter, other tile
        await engine.hint()
        await engine.hint()
        #expect(engine.userWord.hasPrefix("LEV"))
        #expect(engine.slots.prefix(3).allSatisfy { $0.map { engine.tiles[$0].isFixed } == true })
        await engine.hint()
        #expect(engine.userWord == "LEVE_")
        await engine.hint()
        #expect(events.contains(.hintsExhausted))
        // The one tile left is the first L; tapping it completes the word.
        await engine.tapTile(at: tiles[0])
        #expect(engine.score == 1)
        #expect(engine.guessWord.word == "beat")
    }

    @Test func hintRemovesWrongLettersAndAppliesPenaltyInTimedGames() async {
        await engine.start(mode: .timed(minutes: 2))
        let wrong = engine.tiles.indices.first { !engine.tiles[$0].isMain && engine.tiles[$0].letter != "L" }!
        await engine.tapTile(at: wrong)
        await engine.hint()
        #expect(engine.userWord == "L____")
        #expect(engine.hintsLeft == 2)
        #expect(events.contains(.penalty(seconds: 5)))
        engine.timer.tick()
        #expect(engine.secondsLeft == 120 - 6)
        engine.timer.stop()
    }

    @Test func freeplayHintsHaveNoPenalty() async {
        await engine.start(mode: .freeplay)
        await engine.hint()
        #expect(!events.contains(.penalty(seconds: 5)))
    }

    @Test func skipRevealsTheAnswerAndShowsTheNextWord() async {
        await engine.start(mode: .freeplay)
        await engine.skipWord()
        #expect(events.contains(.answerRevealed))
        #expect(engine.guessWord.word == "beat")
        #expect(engine.score == 0)
        #expect(data.answered.isEmpty)
    }

    @Test func newRecordIsDetectedBeforeTheScoreIsSaved() async {
        data.scores = [(1, 2)]
        await engine.start(mode: .timed(minutes: 2))
        for index in answerTiles() { await engine.tapTile(at: index) }
        for index in answerTiles() { await engine.tapTile(at: index) }
        await engine.endGame()
        let result = try! #require(engine.result)
        #expect(result.score == 2)
        #expect(result.previousBest == 1)
        #expect(result.isRecord)
        #expect(result.bestScore == 2)
        #expect(data.scores.last?.score == 2 && data.scores.last?.duration == 2)
    }

    @Test func notBeatingTheBestIsNotARecord() async {
        data.scores = [(9, -1)]
        await engine.start(mode: .freeplay)
        await engine.endGame()
        #expect(engine.result?.isRecord == false)
        #expect(engine.result?.bestScore == 9)
    }

    @Test func gameEndsWhenEveryWordIsAnswered() async {
        data.answered = [1, 2, 3]
        data.played = [1, 2, 3]
        await engine.start(mode: .timed(minutes: 5))
        #expect(engine.isOver)
        #expect(data.scores.count == 1)
    }

    @Test func timeRunningOutEndsTheGame() async throws {
        await engine.start(mode: .timed(minutes: 2))
        for _ in 0..<120 { engine.timer.tick() }
        try await Task.sleep(for: .milliseconds(50))
        #expect(engine.isOver)
        #expect(engine.result?.mode == .timed(minutes: 2))
    }
}
