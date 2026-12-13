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

    /// A random unplayed live word that matches `filter` exactly (no fallback: `GameEngine` widens the filter).
    func randomUnplayedWord(_ filter: WordFilter) -> GameWord? {
        let (predicate, values) = Self.predicate(filter)
        return fetchWords("""
            SELECT \(Self.wordColumns) FROM \(words)
            WHERE IsPlayed = 0 AND IsRetired = 0 AND \(predicate) ORDER BY RANDOM() LIMIT 1
            """, values).first
    }

    func randomUnplayedWord(includePro: Bool) -> GameWord? {
        randomUnplayedWord(WordFilter(includePro: includePro, maxLength: Int(Int32.max)))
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

    // MARK: - Daily Challenge (Phase 7)

    /// Ids of the live daily pool (`IsDaily = 1`) of `language`, ascending (the input of `DailyPicker`).
    func dailyPoolIds(language: Language) -> [Int] {
        let table = "GameWords\(language.tableSuffix)"
        do {
            return try db.query("SELECT Id FROM \(table) WHERE IsDaily = 1 AND IsRetired = 0 ORDER BY Id") { $0.int(0) }
        } catch {
            log.error("Daily pool query failed: \(String(describing: error), privacy: .public)")
            return []
        }
    }

    /// Live words of `language` with these ids, in the order given. Missing or retired ids are left out.
    func liveWords(ids: [Int], language: Language) -> [GameWord] {
        guard !ids.isEmpty else { return [] }
        let table = "GameWords\(language.tableSuffix)"
        let marks = Array(repeating: "?", count: ids.count).joined(separator: ", ")
        let found = fetchWords("""
            SELECT \(Self.wordColumns) FROM \(table) WHERE IsRetired = 0 AND Id IN (\(marks))
            """, ids.map { .int($0) }, language: language)
        let byId = Dictionary(found.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return ids.compactMap { byId[$0] }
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

    /// Live words matching `filter` (`answered`: only the ones the player has found).
    func countWords(_ filter: WordFilter, answered: Bool = false) -> Int {
        let (predicate, values) = Self.predicate(filter)
        return count(answered ? "IsAnswered = 1 AND \(predicate)" : predicate, values)
    }

    // MARK: - Categories (Phase 5)

    /// Every category of the current language with its word counts, sorted by name.
    /// `available` / `found` count the words this player can be dealt (free players: free words only).
    func categorySummaries(includePro: Bool) -> [CategorySummary] {
        let sql = """
            SELECT c.Id, c.Name, c.IsFree,
                   COUNT(w.Id),
                   COALESCE(SUM(w.IsPro = 0 OR ?), 0),
                   COALESCE(SUM(w.IsAnswered = 1 AND (w.IsPro = 0 OR ?)), 0)
            FROM GameWordCategories\(language.tableSuffix) AS c
            LEFT JOIN \(words) AS w ON w.CategoryId = c.Id AND w.IsRetired = 0
            GROUP BY c.Id
            """
        let flag = SQLiteDatabase.Value.int(includePro ? 1 : 0)
        do {
            return try db.query(sql, [flag, flag]) { row in
                CategorySummary(id: row.int(0), name: row.string(1), isFree: row.bool(2),
                                total: row.int(3), available: row.int(4), found: row.int(5))
            }
            .filter { $0.total > 0 }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        } catch {
            log.error("Category query failed: \(String(describing: error), privacy: .public)")
            return []
        }
    }

    /// Ids of the categories open to free players.
    func freeCategoryIds() -> Set<Int> {
        Set((try? db.query("SELECT Id FROM GameWordCategories\(language.tableSuffix) WHERE IsFree = 1") { $0.int(0) }) ?? [])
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

    private func categories(_ language: Language) -> [Int: WordCategory] {
        if let cached = categoryCache[language] { return cached }
        let list = (try? db.query("SELECT Id, Name FROM GameWordCategories\(language.tableSuffix)") {
            WordCategory(id: $0.int(0), name: $0.string(1))
        }) ?? []
        let map = Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        categoryCache[language] = map
        return map
    }

    private func fetchWords(_ sql: String, _ values: [SQLiteDatabase.Value], language: Language? = nil) -> [GameWord] {
        let categories = categories(language ?? self.language)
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

    /// SQL condition for a filter (without `IsRetired`, which every query adds). Values are bound.
    private static func predicate(_ filter: WordFilter) -> (String, [SQLiteDatabase.Value]) {
        var parts = ["(IsPro = 0 OR ?)", "length(Word) <= ?"]
        var values: [SQLiteDatabase.Value] = [.int(filter.includePro ? 1 : 0), .int(filter.maxLength)]
        if let categoryId = filter.categoryId {
            parts.append("CategoryId = ?")
            values.append(.int(categoryId))
        }
        if let complexity = filter.complexity {
            parts.append("Complexity = ?")
            values.append(.int(complexity.rawValue))
        }
        return (parts.joined(separator: " AND "), values)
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
