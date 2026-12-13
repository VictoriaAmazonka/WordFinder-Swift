import Foundation
import os

/// Word and score queries. Port of `GameDatabase`.
/// Table names come only from `Language`; every value is a bound parameter.
final class GameRepository: GameDataSource {
    private let db: SQLiteDatabase
    private let languageProvider: () -> Language
    private var categoryCache: [Language: [Int: WordCategory]] = [:]
    private let log = Logger(subsystem: "com.seniuk.wordfinder", category: "repository")

    init(database: SQLiteDatabase, language: @escaping () -> Language) {
        db = database
        languageProvider = language
    }

    var language: Language { languageProvider() }

    private var words: String { "GameWords\(language.tableSuffix)" }
    private var scores: String { "GameScore\(language.tableSuffix)" }

    private static let wordColumns = "Id, Word, Description, IsPro, CategoryId, Complexity"

    // MARK: - Words

    func randomUnplayedWord(includePro: Bool) -> GameWord? {
        fetchWords("""
            SELECT \(Self.wordColumns) FROM \(words)
            WHERE IsPlayed = 0 AND IsRetired = 0 AND (IsPro = 0 OR ?) ORDER BY RANDOM() LIMIT 1
            """, [.int(includePro ? 1 : 0)]).first
    }

    func randomWords(count: Int) -> [GameWord] {
        fetchWords("SELECT \(Self.wordColumns) FROM \(words) WHERE IsRetired = 0 ORDER BY RANDOM() LIMIT ?", [.int(count)])
    }

    func setPlayed(wordId: Int, _ value: Bool) {
        run("UPDATE \(words) SET IsPlayed = ? WHERE Id = ?", [.int(value ? 1 : 0), .int(wordId)])
    }

    func resetPlayed() -> Int {
        run("UPDATE \(words) SET IsPlayed = 0 WHERE IsPlayed = 1 AND IsAnswered = 0")
    }

    func setAnswered(wordId: Int, _ value: Bool) {
        run("UPDATE \(words) SET IsAnswered = ? WHERE Id = ?", [.int(value ? 1 : 0), .int(wordId)])
    }

    func resetAnswered() {
        run("UPDATE \(words) SET IsAnswered = 0")
    }

    // MARK: - Counts (COUNT(*) instead of loading every row)

    func countWords(includePro: Bool) -> Int {
        count("(IsPro = 0 OR ?)", [.int(includePro ? 1 : 0)])
    }

    func countAnswered(includePro: Bool) -> Int {
        count("IsAnswered = 1 AND (IsPro = 0 OR ?)", [.int(includePro ? 1 : 0)])
    }

    func countNotAnswered(includePro: Bool) -> Int {
        count("IsAnswered = 0 AND (IsPro = 0 OR ?)", [.int(includePro ? 1 : 0)])
    }

    func countProWords() -> Int {
        count("IsPro = 1")
    }

    // MARK: - Scores

    func bestScore(duration: Int) -> Int? {
        do {
            return try db.scalarInt("SELECT MAX(Score) FROM \(scores) WHERE GameDuration = ?", [.int(duration)])
        } catch {
            log.error("bestScore failed: \(String(describing: error), privacy: .public)")
            return nil
        }
    }

    func addScore(_ score: Int, duration: Int) {
        run("INSERT INTO \(scores) (Score, GameDuration) VALUES (?, ?)", [.int(score), .int(duration)])
    }

    // MARK: - Private

    /// Call after word content changed underneath (a remote pack was applied).
    func clearCaches() {
        categoryCache.removeAll()
    }

    private func categories() -> [Int: WordCategory] {
        let language = language
        if let cached = categoryCache[language] { return cached }
        let list = (try? db.query("SELECT Id, Name FROM GameWordCategories\(language.tableSuffix)") {
            WordCategory(id: $0.int(0), name: $0.string(1))
        }) ?? []
        let map = Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        categoryCache[language] = map
        return map
    }

    private func fetchWords(_ sql: String, _ values: [SQLiteDatabase.Value]) -> [GameWord] {
        let categories = categories()
        do {
            return try db.query(sql, values) { row in
                let categoryId = row.optionalInt(4)
                return GameWord(
                    id: row.int(0),
                    word: row.string(1),
                    description: row.string(2),
                    isPro: row.bool(3),
                    categoryId: categoryId,
                    complexity: Complexity(rawValue: row.int(5)) ?? .easy,
                    category: categoryId.flatMap { categories[$0] })
            }
        } catch {
            log.error("Word query failed: \(String(describing: error), privacy: .public)")
            return []
        }
    }

    /// Counts live words only: retired words keep their progress but are never dealt or counted.
    private func count(_ predicate: String, _ values: [SQLiteDatabase.Value] = []) -> Int {
        (try? db.scalarInt("SELECT COUNT(*) FROM \(words) WHERE IsRetired = 0 AND \(predicate)", values)) ?? 0
    }

    @discardableResult
    private func run(_ sql: String, _ values: [SQLiteDatabase.Value] = []) -> Int {
        do {
            return try db.execute(sql, values)
        } catch {
            log.error("Update failed: \(String(describing: error), privacy: .public)")
            return 0
        }
    }
}
