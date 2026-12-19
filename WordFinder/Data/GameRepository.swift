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

    #if DEBUG
    /// DEBUG helpers (`GameRepository+Debug.swift`) only.
    var database: SQLiteDatabase { db }
    #endif

    private var words: String { "GameWords\(language.tableSuffix)" }
    private var scores: String { "GameScore\(language.tableSuffix)" }

    private static let wordColumns = "Id, Word, Description, IsPro, CategoryId, Complexity"

    // MARK: - Words

    /// A random unplayed live word that matches `filter` exactly (no fallback: `GameEngine` widens the filter).
    func randomUnplayedWord(_ filter: WordFilter) -> GameWord? {
        #if DEBUG
        if let word = debugWord() { return word }
        #endif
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

    /// Every word was found: the list starts over. The progress cycle goes up so iCloud sync does not bring
    /// the old answers back (`WordProgressSnapshot.merged`). My words keeps its history (`WordProgress`).
    func resetAnswered() {
        do {
            try db.transaction {
                _ = try db.execute("UPDATE \(words) SET IsAnswered = 0")
                _ = try db.execute("""
                    INSERT INTO ProgressCycle (Language, Cycle) VALUES (?, 1)
                    ON CONFLICT (Language) DO UPDATE SET Cycle = Cycle + 1
                    """, [.int(language.rawValue)])
            }
        } catch {
            log.error("resetAnswered failed: \(String(describing: error), privacy: .public)")
        }
    }

    #if DEBUG
    /// `-wfWord <word>`: always deals this word of the current language (App Store screenshots, `Marketing/Tools`).
    private func debugWord() -> GameWord? {
        guard let word = UserDefaults.standard.string(forKey: "wfWord") else { return nil }
        return fetchWords("SELECT \(Self.wordColumns) FROM \(words) WHERE Word = ? AND IsRetired = 0 LIMIT 1", [.text(word)]).first
    }
    #endif

    // MARK: - Word history (Phase 9: My words, review)

    private func progressTable(_ language: Language) -> String { "WordProgress\(language.tableSuffix)" }

    /// Logs how a dealt word ended: solved (best hints kept, no longer missed) or missed (comes back for review).
    func recordOutcome(wordId: Int, solved: Bool, hintsUsed: Int) {
        recordOutcome(wordId: wordId, solved: solved, hintsUsed: hintsUsed, language: language, now: Date())
    }

    func recordOutcome(wordId: Int, solved: Bool, hintsUsed: Int, language: Language, now: Date) {
        let table = progressTable(language)
        let seen = Int(now.timeIntervalSince1970)
        if solved {
            run("""
                INSERT INTO \(table) (WordId, BestHints, IsMissed, LastSeen) VALUES (?, ?, 0, ?)
                ON CONFLICT (WordId) DO UPDATE SET
                    BestHints = MIN(COALESCE(BestHints, excluded.BestHints), excluded.BestHints),
                    IsMissed = 0, LastSeen = excluded.LastSeen
                """, [.int(wordId), .int(max(0, hintsUsed)), .int(seen)])
        } else {
            run("""
                INSERT INTO \(table) (WordId, BestHints, IsMissed, LastSeen) VALUES (?, NULL, 1, ?)
                ON CONFLICT (WordId) DO UPDATE SET IsMissed = 1, LastSeen = excluded.LastSeen
                """, [.int(wordId), .int(seen)])
        }
    }

    /// A random missed word (missed and not found since) matching `filter`, not in `excluding`.
    /// Review dealing: missed words are already marked played, so the ordinary deal skips them.
    func randomMissedWord(_ filter: WordFilter, excluding: Set<Int>) -> GameWord? {
        let (predicate, values) = Self.predicate(filter)
        let excluded = excluding.sorted()
        let notIn = excluded.isEmpty ? "" : "AND Id NOT IN (\(Array(repeating: "?", count: excluded.count).joined(separator: ", ")))"
        return fetchWords("""
            SELECT \(Self.wordColumns) FROM \(words)
            WHERE IsRetired = 0 AND IsAnswered = 0 AND \(predicate) \(notIn)
              AND Id IN (SELECT WordId FROM \(progressTable(language)) WHERE IsMissed = 1)
            ORDER BY RANDOM() LIMIT 1
            """, values + excluded.map { .int($0) }).first
    }

    /// The My words list: the words of every language together, most recent first.
    func myWords() -> [MyWord] {
        Language.allCases.flatMap { myWords(language: $0) }.sorted { $0.lastSeen > $1.lastSeen }
    }

    /// The My words list of `language`: live words found or missed, most recent first (words found before
    /// 2.5 have no date and come last).
    func myWords(language: Language) -> [MyWord] {
        let table = "GameWords\(language.tableSuffix)"
        let sql = """
            SELECT w.Id, w.Word, w.Description, p.BestHints,
                   COALESCE(p.IsMissed, 0) = 1 AND w.IsAnswered = 0, COALESCE(p.LastSeen, 0)
            FROM \(table) AS w LEFT JOIN \(progressTable(language)) AS p ON p.WordId = w.Id
            WHERE w.IsRetired = 0 AND (w.IsAnswered = 1 OR p.BestHints IS NOT NULL
                                       OR (p.IsMissed = 1 AND w.IsAnswered = 0))
            ORDER BY COALESCE(p.LastSeen, 0) DESC, w.Id DESC
            """
        do {
            return try db.query(sql) { row in
                MyWord(id: .init(language: language, wordId: row.int(0)), word: row.string(1), clue: row.string(2),
                       status: row.bool(4) ? .missed : .found(hints: row.optionalInt(3)), lastSeen: row.int(5))
            }
        } catch {
            log.error("My words query failed: \(String(describing: error), privacy: .public)")
            return []
        }
    }

    /// Found / no hints / to review for `language`. "To review" counts the missed words this player can be dealt.
    func myWordCounts(language: Language, includePro: Bool) -> MyWordCounts {
        let table = "GameWords\(language.tableSuffix)"
        let progress = progressTable(language)
        let sql = """
            SELECT COALESCE(SUM(w.IsAnswered = 1 OR p.BestHints IS NOT NULL), 0),
                   COALESCE(SUM(p.BestHints = 0), 0),
                   COALESCE(SUM(p.IsMissed = 1 AND w.IsAnswered = 0 AND (w.IsPro = 0 OR ?)), 0)
            FROM \(table) AS w LEFT JOIN \(progress) AS p ON p.WordId = w.Id
            WHERE w.IsRetired = 0
            """
        let rows = (try? db.query(sql, [.int(includePro ? 1 : 0)]) { row in
            MyWordCounts(found: row.int(0), noHints: row.int(1), toReview: row.int(2))
        }) ?? []
        return rows.first ?? MyWordCounts()
    }

    // MARK: - iCloud sync (Phase 9)

    /// This device's word progress of `language` (retired words included: their progress is kept too).
    func progressSnapshot(language: Language) -> WordProgressSnapshot {
        let table = "GameWords\(language.tableSuffix)"
        let progress = progressTable(language)
        var snapshot = WordProgressSnapshot()
        do {
            snapshot.cycle = try db.scalarInt("SELECT Cycle FROM ProgressCycle WHERE Language = ?",
                                              [.int(language.rawValue)]) ?? 0
            snapshot.answered = Set(try db.query("SELECT Id FROM \(table) WHERE IsAnswered = 1") { $0.int(0) })
            for (id, hints) in try db.query("SELECT WordId, BestHints FROM \(progress) WHERE BestHints IS NOT NULL",
                                            map: { ($0.int(0), $0.int(1)) }) {
                snapshot.bestHints[id] = min(hints, WordProgressSnapshot.maxHints)
            }
            snapshot.missed = Set(try db.query("""
                SELECT p.WordId FROM \(progress) AS p JOIN \(table) AS w ON w.Id = p.WordId
                WHERE p.IsMissed = 1 AND w.IsAnswered = 0
                """) { $0.int(0) })
        } catch {
            log.error("Progress snapshot failed: \(String(describing: error), privacy: .public)")
        }
        return snapshot
    }

    /// Applies a merged snapshot (`WordProgressSnapshot.merged`, which already contains this device's progress).
    /// Only adds: found words, better hints and missed words; a higher cycle first clears this cycle's answers.
    /// Ids this device doesn't have (newer content) are skipped by the joins and arrive with the content.
    func applyProgress(_ snapshot: WordProgressSnapshot, language: Language, now: Date = Date()) {
        let table = "GameWords\(language.tableSuffix)"
        let progress = progressTable(language)
        // Only the differences are written (a full set is a few thousand rows).
        let local = progressSnapshot(language: language)
        let isNewCycle = snapshot.cycle > local.cycle
        let answered = isNewCycle ? snapshot.answered : snapshot.answered.subtracting(local.answered)
        let hints = snapshot.bestHints.filter { id, value in (local.bestHints[id] ?? Int.max) > value }
        let missed = snapshot.missed.subtracting(local.missed)
        do {
            try db.transaction {
                if isNewCycle {
                    _ = try db.execute("UPDATE \(table) SET IsAnswered = 0")
                    _ = try db.execute("""
                        INSERT INTO ProgressCycle (Language, Cycle) VALUES (?, ?)
                        ON CONFLICT (Language) DO UPDATE SET Cycle = excluded.Cycle
                        """, [.int(language.rawValue), .int(snapshot.cycle)])
                }
                for id in answered {
                    _ = try db.execute("UPDATE \(table) SET IsAnswered = 1, IsPlayed = 1 WHERE Id = ? AND IsAnswered = 0",
                                       [.int(id)])
                    _ = try db.execute("UPDATE \(progress) SET IsMissed = 0 WHERE WordId = ?", [.int(id)])
                }
                for (id, value) in hints {
                    _ = try db.execute("""
                        INSERT INTO \(progress) (WordId, BestHints, IsMissed, LastSeen)
                        SELECT Id, ?, 0, 0 FROM \(table) WHERE Id = ?
                        ON CONFLICT (WordId) DO UPDATE SET
                            BestHints = MIN(COALESCE(BestHints, excluded.BestHints), excluded.BestHints)
                        """, [.int(value), .int(id)])
                }
                let seen = Int(now.timeIntervalSince1970)
                for id in missed {
                    // Missed elsewhere: comes back here too (marked played so the ordinary deal waits for review).
                    _ = try db.execute("""
                        INSERT INTO \(progress) (WordId, BestHints, IsMissed, LastSeen)
                        SELECT Id, NULL, 1, ? FROM \(table) WHERE Id = ? AND IsAnswered = 0
                        ON CONFLICT (WordId) DO UPDATE SET IsMissed = 1
                        """, [.int(seen), .int(id)])
                    _ = try db.execute("UPDATE \(table) SET IsPlayed = 1 WHERE Id = ? AND IsAnswered = 0", [.int(id)])
                }
            }
        } catch {
            log.error("Applying synced progress failed: \(String(describing: error), privacy: .public)")
        }
    }

    /// Best score per stored game length for `language` (Zen = -1).
    func bestScores(language: Language) -> [Int: Int] {
        let table = "GameScore\(language.tableSuffix)"
        let rows = (try? db.query("SELECT GameDuration, MAX(Score) FROM \(table) WHERE GameDuration IS NOT NULL GROUP BY GameDuration") {
            ($0.int(0), $0.int(1))
        }) ?? []
        return Dictionary(rows, uniquingKeysWith: { max($0, $1) })
    }

    /// Adds a score row for every synced best this device hasn't reached (scores are only ever added).
    func applyBestScores(_ best: [Int: Int], language: Language) {
        let table = "GameScore\(language.tableSuffix)"
        let local = bestScores(language: language)
        for (duration, score) in best where score > (local[duration] ?? 0) {
            run("INSERT INTO \(table) (Score, GameDuration) VALUES (?, ?)", [.int(score), .int(duration)])
        }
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
        if !filter.categoryIds.isEmpty {
            let marks = Array(repeating: "?", count: filter.categoryIds.count).joined(separator: ", ")
            parts.append("CategoryId IN (\(marks))")
            values += filter.categoryIds.sorted().map { .int($0) }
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
