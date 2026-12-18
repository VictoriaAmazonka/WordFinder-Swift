import Foundation
import Testing
@testable import WordFinder

/// Covers the upgrade path from the MAUI app: same file, same tables, progress kept.
struct DatabaseTests {
    let folder: URL
    let defaults: UserDefaults
    let bundled = Bundle.main.url(forResource: "Words", withExtension: "db")!

    init() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("DatabaseTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defaults = UserDefaults(suiteName: "DatabaseTests-\(UUID().uuidString)")!
    }

    private var dbURL: URL { folder.appendingPathComponent("Words.db") }

    private func open(version: String = "20000") throws -> DatabaseBootstrap.Outcome {
        try DatabaseBootstrap.open(directory: folder, bundledDatabase: bundled, defaults: defaults, contentVersion: version)
    }

    @Test func freshInstallCopiesTheBundledWords() throws {
        let outcome = try open()
        #expect(!outcome.importedLegacyData)
        #expect(outcome.database.userVersion == Migrations.latestVersion)

        let manifest = try ContentManifest.load()
        for language in Language.allCases {
            let repo = GameRepository(database: outcome.database) { language }
            let expected = try #require(manifest.languages[language.manifestKey])
            #expect(repo.countWords(includePro: true) == expected.count)
            #expect(repo.countWords(includePro: false) == expected.free)
            #expect(repo.countProWords() == expected.count - expected.free)
            #expect(expected.count >= 2_400)
            #expect(expected.free == 200)
            let word = try #require(repo.randomUnplayedWord(includePro: false))
            #expect(!word.isPro)
            #expect(word.category != nil)
        }
    }

    /// The bundled database is built from `Content/*.csv` by `Tools/wordgen build`; its counts must
    /// match `Content/manifest.json` (`wordgen verify` checks the rows themselves).
    @Test func bundledDatabaseMatchesTheContentManifest() throws {
        let manifest = try ContentManifest.load()
        let db = try SQLiteDatabase(path: bundled.path, readOnly: true)
        for language in Language.allCases {
            let expected = try #require(manifest.languages[language.manifestKey])
            let table = "GameWords\(language.tableSuffix)"
            #expect(try db.scalarInt("SELECT COUNT(*) FROM \(table) WHERE IsRetired = 0") == expected.count)
            #expect(try db.scalarInt("SELECT COUNT(*) FROM \(table) WHERE IsRetired = 1") == expected.retired)
            #expect(try db.scalarInt("SELECT COUNT(*) FROM \(table) WHERE IsRetired = 0 AND IsPro = 0") == expected.free)
            #expect(try db.scalarInt("SELECT COUNT(*) FROM \(table) WHERE IsPlayed = 1 OR IsAnswered = 1") == 0)
            #expect(try db.scalarInt("SELECT COUNT(*) FROM \(table) WHERE Id BETWEEN 684 AND 1000") == 0)
            for (category, count) in expected.byCategory {
                #expect(try db.scalarInt("SELECT COUNT(*) FROM \(table) WHERE IsRetired = 0 AND CategoryId = ?",
                                         [.int(Int(category)!)]) == count)
                #expect(count >= 50)
            }
            let categories = try db.scalarInt("SELECT COUNT(*) FROM GameWordCategories\(language.tableSuffix)")
            #expect(categories == manifest.categories.count)
        }
    }

    /// A 2.0/2.1 database (schema v2, 1.x words only) upgrades to v3: the new columns appear,
    /// progress of ids 1-683 is untouched and the new words arrive unplayed.
    @Test func upgradeFromVersion2KeepsProgress() throws {
        do {
            let old = try SQLiteDatabase(path: dbURL.path)
            try old.execute("ATTACH DATABASE ? AS bundle", [.text(bundled.path)])
            for language in Language.allCases {
                let s = language.tableSuffix
                try old.execute("CREATE TABLE GameWordCategories\(s) (Id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, Name TEXT NULL)")
                try old.execute("""
                    CREATE TABLE GameWords\(s) (Id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, Word TEXT NULL,
                        Description TEXT NULL, IsPlayed INTEGER NOT NULL, IsAnswered INTEGER NOT NULL,
                        IsPro INTEGER NOT NULL, CategoryId INTEGER NULL, Complexity INTEGER NOT NULL)
                    """)
                // An old category id that no longer exists in the bundle.
                try old.execute("INSERT INTO GameWordCategories\(s) (Id, Name) VALUES (3, 'Old category')")
                try old.execute("""
                    INSERT INTO GameWords\(s) (Id, Word, Description, IsPlayed, IsAnswered, IsPro, CategoryId, Complexity)
                    SELECT Id, Word || 'x', 'old clue', Id % 2, Id % 3 = 0, IsPro, 3, Complexity FROM bundle.GameWords\(s) WHERE Id <= 683
                    """)
                try old.execute("CREATE TABLE GameScore\(s) (Id INTEGER PRIMARY KEY AUTOINCREMENT, Score INTEGER, GameDuration INTEGER)")
            }
            try old.execute("INSERT INTO GameScore (Score, GameDuration) VALUES (21, 2)")
            try old.execute("DETACH DATABASE bundle")
            try old.setUserVersion(2)
        }
        defaults.set(true, forKey: DatabaseBootstrap.Keys.legacyImported)
        defaults.set("2100", forKey: DatabaseBootstrap.Keys.contentVersion)

        let db = try open(version: "2200").database
        #expect(db.userVersion == Migrations.latestVersion)
        try db.execute("ATTACH DATABASE ? AS bundle_check", [.text(bundled.path)])
        defer { _ = try? db.execute("DETACH DATABASE bundle_check") }
        for language in Language.allCases {
            let s = language.tableSuffix
            let columns = Set(try db.query("SELECT name FROM pragma_table_info(?)", [.text("GameWords\(s)")]) { $0.string(0) })
            #expect(columns.isSuperset(of: Migrations.contentColumns.map(\.name)))

            let progress = try db.query("SELECT Id, IsPlayed, IsAnswered FROM GameWords\(s) WHERE Id <= 683") {
                ($0.int(0), $0.int(1), $0.int(2))
            }
            #expect(progress.count == 683)
            #expect(progress.allSatisfy { $0.1 == $0.0 % 2 && $0.2 == ($0.0 % 3 == 0 ? 1 : 0) })

            #expect(try db.scalarInt("SELECT COUNT(*) FROM GameWords\(s) WHERE Description = 'old clue'") == 0)
            // Word text (spelling fixes such as «Хідгник» → «Хідник») follows the bundle; progress stays.
            #expect(try db.scalarInt("""
                SELECT COUNT(*) FROM GameWords\(s) AS m JOIN bundle_check.GameWords\(s) AS b USING (Id)
                WHERE m.Word IS NOT b.Word
                """) == 0)
            #expect(try db.scalarInt("SELECT COUNT(*) FROM GameWords\(s) WHERE CategoryId = 3") == 0)
            #expect(try db.scalarInt("SELECT COUNT(*) FROM GameWordCategories\(s) WHERE Id = 3") == 0)
            #expect(try db.scalarInt("SELECT COUNT(*) FROM GameWordCategories\(s) WHERE IsFree = 1") == 5)
            #expect(try db.scalarInt("SELECT COUNT(*) FROM GameWords\(s) WHERE Id >= 1001 AND (IsPlayed = 1 OR IsAnswered = 1)") == 0)
            #expect(try db.scalarInt("SELECT COUNT(*) FROM GameWords\(s) WHERE Id >= 1001") ?? 0 > 1_500)
            #expect(try db.scalarInt("SELECT COUNT(*) FROM GameWords\(s) WHERE IsRetired = 0 AND (EasierClue IS NULL OR Translation IS NULL)") == 0)
        }
        let repo = GameRepository(database: db) { .english }
        #expect(repo.bestScore(duration: 2) == 21)

        // Retired words keep their progress but are never dealt or counted.
        let retired = try #require(try db.scalarInt("SELECT MIN(Id) FROM GameWords WHERE IsRetired = 1"))
        let answered = try db.scalarInt("SELECT COUNT(*) FROM GameWords WHERE IsAnswered = 1 AND IsRetired = 0")
        #expect(repo.countAnswered(includePro: true) == answered)
        #expect(try db.scalarInt("SELECT IsPlayed FROM GameWords WHERE Id = ?", [.int(retired)]) == retired % 2)
    }

    // MARK: - Phase 5: free categories, filters

    /// A v3 database (2.1) gets the category `IsFree` flags on upgrade, even when the build number
    /// did not change (the sync runs because a schema step ran), and keeps its progress.
    @Test func upgradeFromVersion3AddsFreeCategories() throws {
        do {
            let db = try open().database
            try db.execute("UPDATE GameWords SET IsPlayed = 1, IsAnswered = 1 WHERE Id IN (1, 2, 1001)")
            for language in Language.allCases {
                try db.execute("ALTER TABLE GameWordCategories\(language.tableSuffix) DROP COLUMN IsFree")
            }
            try db.setUserVersion(3)
        }
        let db = try open().database
        #expect(db.userVersion == Migrations.latestVersion)
        for language in Language.allCases {
            let repo = GameRepository(database: db) { language }
            #expect(repo.freeCategoryIds() == [5, 8, 9, 18, 24])
        }
        #expect(try db.scalarInt("SELECT COUNT(*) FROM GameWords WHERE IsAnswered = 1") == 3)
    }

    @Test func freeCategoriesMatchCategoriesCsvAndHoldMostFreeWords() throws {
        let db = try open().database
        for language in Language.allCases {
            let repo = GameRepository(database: db) { language }
            let summaries = repo.categorySummaries(includePro: false)
            #expect(summaries.count == 33)
            let free = summaries.filter(\.isFree)
            #expect(Set(free.map(\.id)) == repo.freeCategoryIds())
            #expect(free.count == 5)
            // Free players can be dealt the free words only; the free categories hold most of them.
            #expect(summaries.reduce(0) { $0 + $1.available } == repo.countWords(includePro: false))
            #expect(free.reduce(0) { $0 + $1.available } * 2 > repo.countWords(includePro: false))
            #expect(summaries.reduce(0) { $0 + $1.total } == repo.countWords(includePro: true))
            #expect(summaries.allSatisfy { $0.found == 0 && $0.total >= 50 })
            let pro = repo.categorySummaries(includePro: true)
            #expect(pro.allSatisfy { $0.available == $0.total })
        }
    }

    @Test func filtersDealOnlyMatchingLiveWords() throws {
        let db = try open().database
        let repo = GameRepository(database: db) { .english }
        // Retire a medium Animals word so it must never be dealt.
        let retired = try #require(try db.scalarInt(
            "SELECT MIN(Id) FROM GameWords WHERE CategoryId = 24 AND Complexity = 1 AND IsRetired = 0"))
        try db.execute("UPDATE GameWords SET IsRetired = 1 WHERE Id = ?", [.int(retired)])

        let filter = WordFilter(includePro: true, categoryIds: [24], complexity: .medium, maxLength: 7)
        let expected = repo.countWords(filter)
        #expect(expected == (try db.scalarInt("""
            SELECT COUNT(*) FROM GameWords WHERE IsRetired = 0 AND CategoryId = 24 AND Complexity = 1
            AND length(Word) <= 7
            """)))
        #expect(expected > 5)
        var dealt: Set<Int> = []
        while let word = repo.randomUnplayedWord(filter) {
            #expect(word.categoryId == 24 && word.complexity == .medium && word.word.count <= 7)
            #expect(word.id != retired)
            #expect(dealt.insert(word.id).inserted)
            repo.setPlayed(wordId: word.id, true)
        }
        #expect(dealt.count == expected)

        // Several categories: every word of each, and nothing else.
        let mix = WordFilter(includePro: true, categoryIds: [5, 18], complexity: nil, maxLength: 25)
        let single = [5, 18].map { repo.countWords(WordFilter(includePro: true, categoryIds: [$0], maxLength: 25)) }
        #expect(repo.countWords(mix) == single[0] + single[1])
        var mixed: Set<Int> = []
        for _ in 0..<60 {
            guard let word = repo.randomUnplayedWord(mix), let category = word.categoryId else { break }
            mixed.insert(category)
        }
        #expect(mixed == [5, 18])

        // Free players: free words only.
        let free = WordFilter(includePro: false, categoryIds: [18], complexity: nil, maxLength: 25)
        #expect(repo.countWords(free) == (try db.scalarInt(
            "SELECT COUNT(*) FROM GameWords WHERE IsRetired = 0 AND IsPro = 0 AND CategoryId = 18")))
        while let word = repo.randomUnplayedWord(free) {
            #expect(!word.isPro && word.categoryId == 18)
            repo.setPlayed(wordId: word.id, true)
        }
        // 4×4 never deals a word longer than 16 letters (the Ukrainian list has one with 18).
        let uk = GameRepository(database: db) { .ukrainian }
        #expect(try db.scalarInt("SELECT MAX(length(Word)) FROM GameWords_uk_UA WHERE IsRetired = 0") ?? 0 > 16)
        #expect(uk.countWords(WordFilter(includePro: true, maxLength: 16)) < uk.countWords(includePro: true))
        #expect(uk.countWords(WordFilter(includePro: true, maxLength: 16), answered: true) == 0)
    }

    /// The engine on the real words: a free player in a free category deals that category's words of
    /// the chosen difficulty first, then the rest of the category, then other categories.
    @Test func engineFallsBackWhenTheChosenWordsRunOut() throws {
        let db = try open().database
        let repo = GameRepository(database: db) { .english }
        let setup = GameSetup(categoryIds: [5], difficulty: .medium, grid: .regular)
        let exact = repo.countWords(WordFilter(setup: setup, includePro: false))
        let category = repo.countWords(WordFilter(includePro: false, categoryIds: [5], complexity: nil, maxLength: 25))
        #expect(exact > 0 && category > exact)
        let engine = GameEngine(data: repo,
                                hints: HintPolicy(defaults: UserDefaults(suiteName: "db-\(UUID().uuidString)")!,
                                                  isPro: { false }),
                                timer: GameTimer(tickInterval: .seconds(3600)),
                                isPro: { false }, setup: setup)
        engine.start(mode: .freeplay)
        var dealt: [GameWord] = [engine.guessWord]
        for _ in 0..<(category + 3) {
            engine.skipWord()
            dealt.append(engine.guessWord)
        }
        #expect(dealt.prefix(exact).allSatisfy { $0.categoryId == 5 && $0.complexity == .medium })
        #expect(dealt.prefix(category).allSatisfy { $0.categoryId == 5 })
        #expect(dealt[category].categoryId != 5 && dealt[category].complexity == .medium)
        #expect(dealt.allSatisfy { !$0.isPro })
    }

    @Test func playedAndAnsweredFlagsAndScores() throws {
        let repo = GameRepository(database: try open().database) { .english }
        let word = try #require(repo.randomUnplayedWord(includePro: true))
        repo.setPlayed(wordId: word.id, true)
        repo.setAnswered(wordId: word.id, true)
        let other = try #require(repo.randomUnplayedWord(includePro: true))
        #expect(other.id != word.id)
        repo.setPlayed(wordId: other.id, true)
        #expect(repo.resetPlayed() == 1)  // only the unanswered one
        #expect(repo.countAnswered(includePro: true) == 1)

        #expect(repo.bestScore(duration: 2) == nil)
        repo.addScore(3, duration: 2)
        repo.addScore(7, duration: 2)
        repo.addScore(9, duration: 5)
        #expect(repo.bestScore(duration: 2) == 7)
    }

    @Test func mauiDatabaseIsKeptWithItsProgress() throws {
        // Simulate what the MAUI app left in Library/: a v0 database (before Ukrainian)
        // with answered words and scores.
        try FileManager.default.copyItem(at: bundled, to: dbURL)
        do {
            let legacy = try SQLiteDatabase(path: dbURL.path)
            try legacy.execute("DROP TABLE GameWords_uk_UA")
            try legacy.execute("DROP TABLE GameWordCategories_uk_UA")
            try legacy.setUserVersion(0)
            try legacy.execute("UPDATE GameWords SET IsAnswered = 1, IsPlayed = 1 WHERE Id <= 42")
            try legacy.execute("CREATE TABLE GameScore (Id INTEGER PRIMARY KEY AUTOINCREMENT, Score INTEGER, GameDuration INTEGER)")
            try legacy.execute("INSERT INTO GameScore (Score, GameDuration) VALUES (12, 5)")
        }

        let outcome = try open()
        #expect(outcome.importedLegacyData)
        let repo = GameRepository(database: outcome.database) { .english }
        #expect(repo.countAnswered(includePro: true) == 42)
        #expect(repo.bestScore(duration: 5) == 12)

        let ukrainian = GameRepository(database: outcome.database) { .ukrainian }
        #expect(ukrainian.countWords(includePro: true) == (try ContentManifest.load()).languages["uk"]?.count)

        // Second launch: nothing is imported again.
        #expect(!(try open()).importedLegacyData)
    }

    @Test func unreadableMauiFileIsReplaced() throws {
        try Data("not a database".utf8).write(to: dbURL)
        let outcome = try open()
        #expect(!outcome.importedLegacyData)
        let repo = GameRepository(database: outcome.database) { .english }
        #expect(repo.countWords(includePro: true) == (try ContentManifest.load()).languages["en"]?.count)
        let backups = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasPrefix("Words-unreadable") }
        #expect(backups.count == 1)
    }

    @Test func contentUpdateAddsWordsAndKeepsProgress() throws {
        let first = try open(version: "1")
        try first.database.execute("UPDATE GameWords SET IsAnswered = 1, Description = 'old clue' WHERE Id = 1")
        try first.database.execute("DELETE FROM GameWords WHERE Id = 2")

        let updated = try open(version: "2")
        let rows = try updated.database.query("SELECT Id, Description, IsAnswered FROM GameWords WHERE Id IN (1, 2) ORDER BY Id") {
            ($0.int(0), $0.string(1), $0.bool(2))
        }
        #expect(rows.count == 2)
        let bundledClue = try SQLiteDatabase(path: bundled.path, readOnly: true)
            .query("SELECT Description FROM GameWords WHERE Id = 1") { $0.string(0) }.first
        #expect(rows[0].1 == bundledClue)
        #expect(rows[0].1 != "old clue")
        #expect(rows[0].2)
        #expect(!rows[1].2)
    }
}

/// `Content/manifest.json`, read from the source tree (written by `Tools/wordgen build`).
struct ContentManifest: Decodable {
    struct LanguageStats: Decodable {
        let count: Int
        let retired: Int
        let free: Int
        let byCategory: [String: Int]
    }
    let version: Int
    let categories: [String: [String: AnyCodableValue]]
    let languages: [String: LanguageStats]

    static func load(file: String = #filePath) throws -> ContentManifest {
        let url = URL(fileURLWithPath: file).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Content/manifest.json")
        return try JSONDecoder().decode(ContentManifest.self, from: Data(contentsOf: url))
    }
}

/// Category entries mix strings and a bool; the tests only count them.
enum AnyCodableValue: Decodable {
    case string(String), bool(Bool)
    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let value = try? container.decode(Bool.self) { self = .bool(value) } else { self = .string(try container.decode(String.self)) }
    }
}

extension Language {
    var manifestKey: String { self == .english ? "en" : "uk" }
}
