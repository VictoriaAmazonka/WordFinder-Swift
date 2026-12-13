import Foundation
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

    // MARK: - Grid sizes (Phase 5)

    /// Every grid size × category × difficulty of the bundled words, in both languages, gives a
    /// solvable board: 1,000 seeded boards per combination, cycling through that combination's words
    /// (the ones the game deals for it: live, fitting the board; a combination with no such word
    /// falls back like `WordFilter.fallbacks`).
    @Test(arguments: GridSize.allCases)
    func everySizeCategoryAndDifficultyGivesASolvableBoard(grid: GridSize) throws {
        let bundled = try #require(Bundle.main.url(forResource: "Words", withExtension: "db"))
        let db = try SQLiteDatabase(path: bundled.path, readOnly: true)
        var combinations = 0
        for language in Language.allCases {
            let table = "GameWords\(language.tableSuffix)"
            let categories = try db.query("SELECT Id FROM GameWordCategories\(language.tableSuffix) ORDER BY Id") { $0.int(0) }
            #expect(categories.count == 33)
            for category in categories {
                for complexity in Complexity.allCases {
                    let filter = WordFilter(includePro: true, categoryId: category, complexity: complexity,
                                            maxLength: grid.maxWordLength)
                    var words: [String] = []
                    for level in filter.fallbacks where words.isEmpty {
                        var sql = "SELECT Word FROM \(table) WHERE IsRetired = 0 AND length(Word) <= ?"
                        var values: [SQLiteDatabase.Value] = [.int(level.maxLength)]
                        if let id = level.categoryId { sql += " AND CategoryId = ?"; values.append(.int(id)) }
                        if let c = level.complexity { sql += " AND Complexity = ?"; values.append(.int(c.rawValue)) }
                        words = try db.query(sql + " ORDER BY Id", values) { $0.string(0) }
                    }
                    #expect(!words.isEmpty, "no words for \(language) \(category) \(complexity) \(grid)")
                    combinations += 1
                    for run in 0..<1_000 {
                        let word = words[run % words.count]
                        let seed = UInt64(combinations * 1_000 + run)
                        let board = WordFitter.makeBoard(target: word, noise: Array(words.prefix(grid.side)),
                                                         language: language, gridSize: grid.side,
                                                         rng: SplitMix64(seed: seed))
                        guard Self.isSolvable(board, word: word, size: grid.side) else {
                            Issue.record("unsolvable: \(word) \(grid) seed \(seed)")
                            return
                        }
                    }
                }
            }
        }
        #expect(combinations == 2 * 33 * 3)
    }

    /// The target is on the board as a path of neighbouring tiles that spells it in order
    /// (the engine accepts 8-neighbour steps; the fitter lays out 4-neighbour ones).
    static func isSolvable(_ board: [PlacedLetter], word: String, size: Int) -> Bool {
        guard board.count == size * size, board.allSatisfy({ !$0.character.isEmpty }) else { return false }
        let path = board.indices.filter { board[$0].isMain }.sorted { board[$0].letterIndex < board[$1].letterIndex }
        guard path.map({ board[$0].character }).joined() == word.uppercased() else { return false }
        return zip(path, path.dropFirst()).allSatisfy { GameEngine.areAdjacent($0, $1, size: size) }
    }

    @Test(arguments: GridSize.allCases)
    func longestWordThatFitsUsesTheWholeBoard(grid: GridSize) {
        let word = String(String(repeating: "abcdefghij", count: 4).prefix(grid.maxWordLength))
        for seed in 0..<100 as Range<UInt64> {
            let board = WordFitter.makeBoard(target: word, noise: ["noise"], language: .english, gridSize: grid.side,
                                             rng: SplitMix64(seed: seed))
            #expect(Self.isSolvable(board, word: word, size: grid.side), "seed \(seed)")
        }
    }

    @Test func sameSeedGivesTheSameBoard() {
        let a = WordFitter.makeBoard(target: "beat", noise: ["song"], language: .english, rng: SplitMix64(seed: 42))
        let b = WordFitter.makeBoard(target: "beat", noise: ["song"], language: .english, rng: SplitMix64(seed: 42))
        #expect(a == b)
    }
}
