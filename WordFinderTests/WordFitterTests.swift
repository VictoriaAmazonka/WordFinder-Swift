import Testing
@testable import WordFinder

struct WordFitterTests {
    private func positions(of board: [PlacedLetter], size: Int = 5) -> [(row: Int, col: Int)] {
        board.enumerated()
            .filter { $0.element.isMain }
            .sorted { $0.element.letterIndex < $1.element.letterIndex }
            .map { ($0.offset / size, $0.offset % size) }
    }

    private func isConnectedPath(_ cells: [(row: Int, col: Int)]) -> Bool {
        zip(cells, cells.dropFirst()).allSatisfy { a, b in abs(a.row - b.row) + abs(a.col - b.col) == 1 }
    }

    @Test(arguments: ["cat", "beat", "lyrics", "elephant", "watermelon", "хом'як", "скам'янілість"])
    func targetWordIsAConnectedPathInOrder(word: String) {
        for seed in 0..<200 as Range<UInt64> {
            let board = WordFitter.makeBoard(target: word, noise: ["noise", "decoy"], language: .english, rng: SplitMix64(seed: seed))
            #expect(board.count == 25)
            #expect(board.allSatisfy { !$0.character.isEmpty })
            let main = board.filter(\.isMain).sorted { $0.letterIndex < $1.letterIndex }
            #expect(main.map(\.character).joined() == word.uppercased())
            #expect(isConnectedPath(positions(of: board)), "seed \(seed)")
        }
    }

    @Test func wordsCanStartInTheLastRowAndColumn() {
        // MAUI bug: Random.Next(0, size - 1) never picked the last row or column.
        var rows = Set<Int>(), cols = Set<Int>()
        for seed in 0..<500 as Range<UInt64> {
            var fitter = WordFitter(gridSize: 5, rng: SplitMix64(seed: seed))
            let fitted = fitter.fitWord("a")
            #expect(fitted)
            let index = fitter.flush().firstIndex { $0.isMain }!
            rows.insert(index / 5)
            cols.insert(index % 5)
        }
        #expect(rows == Set(0..<5))
        #expect(cols == Set(0..<5))
    }

    @Test func pathsBendInEveryDirection() {
        // MAUI bug: the last allowed direction was never chosen.
        var steps = Set<String>()
        for seed in 0..<300 as Range<UInt64> {
            let board = WordFitter.makeBoard(target: "watermelon", noise: [], language: .english, rng: SplitMix64(seed: seed))
            let cells = positions(of: board)
            for (a, b) in zip(cells, cells.dropFirst()) {
                steps.insert("\(b.row - a.row),\(b.col - a.col)")
            }
        }
        #expect(steps == ["0,1", "0,-1", "1,0", "-1,0"])
    }

    @Test(arguments: [18, 19, 20, 25])
    func fallbackLayoutStaysOnTheGrid(length: Int) {
        let word = String(repeating: "ab", count: 13).prefix(length)
        var fitter = WordFitter(gridSize: 5, rng: SplitMix64(seed: 1))
        fitter.fitWordFallback(String(word))
        fitter.fillBlanks(language: .english)
        let board = fitter.flush()
        #expect(board.filter(\.isMain).count == length)
        #expect(isConnectedPath(positions(of: board)))
    }

    @Test func decoyWordsNeverOverwriteTheTarget() {
        for seed in 0..<200 as Range<UInt64> {
            let board = WordFitter.makeBoard(target: "lyrics", noise: ["melody", "rhythm", "song", "tempo", "chord"],
                                             language: .english, rng: SplitMix64(seed: seed))
            let main = board.filter(\.isMain).sorted { $0.letterIndex < $1.letterIndex }
            #expect(main.map(\.character).joined() == "LYRICS")
        }
    }

    @Test func blankCellsUseTheDictionaryAlphabet() {
        var fitter = WordFitter(gridSize: 5, rng: SplitMix64(seed: 7))
        fitter.fillBlanks(language: .ukrainian)
        #expect(fitter.flush().allSatisfy { Language.ukrainian.alphabet.contains($0.character) })
        #expect(Language.ukrainian.alphabet.contains("Ґ"))
        #expect(!Language.ukrainian.alphabet.contains("Ѓ"))
    }

    @Test func sameSeedGivesTheSameBoard() {
        let a = WordFitter.makeBoard(target: "beat", noise: ["song"], language: .english, rng: SplitMix64(seed: 42))
        let b = WordFitter.makeBoard(target: "beat", noise: ["song"], language: .english, rng: SplitMix64(seed: 42))
        #expect(a == b)
    }
}
