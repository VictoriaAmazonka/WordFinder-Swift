import Testing
@testable import WordFinder

@MainActor
struct PracticeRoundTests {
    @Test(arguments: Language.allCases)
    func everyWordIsAConnectedPathOnItsBoard(language: Language) {
        let words = PracticeWord.words(for: language)
        #expect(words.count == 2)
        for word in words {
            #expect(word.letters.count == 9)
            #expect(Set(word.answer).count == word.answer.count)
            for (a, b) in zip(word.answer, word.answer.dropFirst()) {
                #expect(GameEngine.areAdjacent(a, b, size: PracticeRound.gridSize))
            }
        }
        #expect(words.map(\.word) == (language == .english ? ["LEMON", "STAR"] : ["ЛИМОН", "ЗІРКА"]))
    }

    @Test(arguments: Language.allCases)
    func theWholeRound(language: Language) {
        let round = PracticeRound(language: language)
        #expect(round.hint() == nil) // no hint on the first word
        solve(round)
        #expect(round.isSolved)
        round.advance()
        #expect(round.step == .hint)
        #expect(round.path.isEmpty)
        #expect(round.hint() == 0)
        #expect(round.hasUsedHint)
        solve(round)
        round.advance()
        #expect(round.step == .ready)
        #expect(!round.tap(0))
    }

    @Test func aLetterThatDoesNotTouchIsRefused() {
        let round = PracticeRound(language: .english)
        round.tap(0)
        #expect(!round.tap(4)) // diagonal
        #expect(round.mistake == .notTouching)
        #expect(round.path == [0])
        round.tap(1)
        #expect(round.mistake == nil)
    }

    @Test func aWrongWordIsHeldThenCleared() {
        let round = PracticeRound(language: .english)
        round.tap(0)
        for index in [1, 2, 5, 8] { round.enter(index) }
        #expect(round.mistake == .wrongWord)
        #expect(!round.tap(8))
        round.retry()
        #expect(round.path.isEmpty)
        #expect(round.isPlayable)
    }

    @Test func goingBackRemovesLetters() {
        let round = PracticeRound(language: .english)
        for index in [0, 1, 4] { round.enter(index) }
        round.enter(1)
        #expect(round.path == [0, 1])
        round.tap(0)
        #expect(round.path.isEmpty)
    }

    @Test func aHintReplacesWrongLettersAndCanFinishTheWord() {
        let round = PracticeRound(language: .english)
        solve(round)
        round.advance()
        for index in [0, 3] { round.enter(index) } // S, then E instead of T
        #expect(round.hint() == 1)
        #expect(round.path == [0, 1])
        round.hint()
        round.hint()
        #expect(round.isSolved)
        #expect(round.hint() == nil)
    }

    @Test func skipGoesToTheSummary() {
        let round = PracticeRound(language: .ukrainian)
        round.tap(0)
        round.skipToEnd()
        #expect(round.step == .ready)
        #expect(round.path.isEmpty)
    }

    private func solve(_ round: PracticeRound) {
        for index in round.word.answer.dropFirst(round.path.count) { round.enter(index) }
    }
}
