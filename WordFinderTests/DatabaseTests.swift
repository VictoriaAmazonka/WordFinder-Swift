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

        var language = Language.english
        let repo = GameRepository(database: outcome.database) { language }
        #expect(repo.countWords(includePro: true) == 683)
        #expect(repo.countWords(includePro: false) == 100)
        #expect(repo.countProWords() == 583)
        language = .ukrainian
        #expect(repo.countWords(includePro: true) == 683)
        let word = try #require(repo.randomUnplayedWord(includePro: false))
        #expect(!word.isPro)
        #expect(word.category != nil)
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
        #expect(ukrainian.countWords(includePro: true) == 683)

        // Second launch: nothing is imported again.
        #expect(!(try open()).importedLegacyData)
    }

    @Test func unreadableMauiFileIsReplaced() throws {
        try Data("not a database".utf8).write(to: dbURL)
        let outcome = try open()
        #expect(!outcome.importedLegacyData)
        let repo = GameRepository(database: outcome.database) { .english }
        #expect(repo.countWords(includePro: true) == 683)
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
        #expect(rows[0].1 == "A regular rhythmic sound in music.")
        #expect(rows[0].2)
        #expect(!rows[1].2)
    }
}
