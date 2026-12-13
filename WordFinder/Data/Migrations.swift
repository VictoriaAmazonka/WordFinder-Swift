import Foundation

/// Schema migrations keyed on `PRAGMA user_version`, like the MAUI `DbUpdater`.
/// Version 1 is the MAUI schema with Ukrainian tables, so a database the MAUI app left behind
/// starts at 1 (or 0 if it predates Ukrainian).
enum Migrations {
    static let latestVersion = 5

    static func migrate(_ db: SQLiteDatabase) throws {
        let current = db.userVersion
        guard current < latestVersion else { return }

        if current < 1 {
            try addUkrainianTables(db)
            try db.setUserVersion(1)
        }
        if current < 2 {
            try addScoreTables(db)
            try db.setUserVersion(2)
        }
        if current < 3 {
            try addContentColumns(db)
            try db.setUserVersion(3)
        }
        if current < 4 {
            try addCategoryFreeFlag(db)
            try db.setUserVersion(4)
        }
        if current < 5 {
            try addWordProgressTables(db)
            try db.setUserVersion(5)
        }
    }

    /// Phase 9 (My words, iCloud sync): per-word history next to the content tables, so content updates
    /// (`ContentSync`, remote packs) never touch it. `IsPlayed`/`IsAnswered` stay where they are.
    /// - `WordProgress{suffix}`: `BestHints` = fewest hints on a solve (`NULL` = never solved since 2.5),
    ///   `IsMissed` = skipped or left unsolved and not solved since (the review list), `LastSeen` = Unix seconds.
    /// - `ProgressCycle`: per language, how many times the player found every word and the list started over
    ///   (`resetAnswered`); iCloud sync lets the higher cycle win so a restart is not undone by another device.
    private static func addWordProgressTables(_ db: SQLiteDatabase) throws {
        for language in Language.allCases {
            let table = "WordProgress\(language.tableSuffix)"
            try db.execute("""
                CREATE TABLE IF NOT EXISTS \(table) (
                    WordId INTEGER NOT NULL PRIMARY KEY,
                    BestHints INTEGER NULL,
                    IsMissed INTEGER NOT NULL DEFAULT 0,
                    LastSeen INTEGER NOT NULL DEFAULT 0)
                """)
            try db.execute("CREATE INDEX IF NOT EXISTS IX_\(table)_IsMissed ON \(table) (IsMissed)")
        }
        try db.execute("""
            CREATE TABLE IF NOT EXISTS ProgressCycle (
                Language INTEGER NOT NULL PRIMARY KEY,
                Cycle INTEGER NOT NULL DEFAULT 0)
            """)
    }

    /// Phase 5: `IsFree` on the category tables (the 5 categories open to free players, from
    /// `Content/categories.csv`). Existing rows get 0 until `ContentSync` copies the bundled flags,
    /// which `DatabaseBootstrap` runs right after this step.
    private static func addCategoryFreeFlag(_ db: SQLiteDatabase) throws {
        for language in Language.allCases {
            let table = "GameWordCategories\(language.tableSuffix)"
            let existing = Set(try db.query("SELECT name FROM pragma_table_info(?)", [.text(table)]) { $0.string(0) })
            if !existing.contains("IsFree") {
                try db.execute("ALTER TABLE \(table) ADD COLUMN IsFree INTEGER NOT NULL DEFAULT 0")
            }
        }
    }

    /// Columns added with the 2.x word content (Phase 3). The bundled database already has them,
    /// so each one is added only when missing.
    static let contentColumns: [(name: String, definition: String)] = [
        ("EasierClue", "TEXT NULL"),                     // simpler clue (learning mode, "easier clue" hint)
        ("Translation", "TEXT NULL"),                    // the word in the other language
        ("AddedInVersion", "INTEGER NULL"),              // content version that first shipped the word
        ("IsDaily", "INTEGER NOT NULL DEFAULT 0"),       // reserved for the Daily Challenge pool
        ("IsRetired", "INTEGER NOT NULL DEFAULT 0"),     // kept for progress, never dealt again
    ]

    private static func addContentColumns(_ db: SQLiteDatabase) throws {
        for language in Language.allCases {
            let table = "GameWords\(language.tableSuffix)"
            let existing = Set(try db.query("SELECT name FROM pragma_table_info(?)", [.text(table)]) { $0.string(0) })
            for column in contentColumns where !existing.contains(column.name) {
                try db.execute("ALTER TABLE \(table) ADD COLUMN \(column.name) \(column.definition)")
            }
        }
    }

    /// Port of `DbUpdaterUALanguage`. The words themselves are copied by `ContentSync`,
    /// which runs right after migrations.
    private static func addUkrainianTables(_ db: SQLiteDatabase) throws {
        try db.execute("""
            CREATE TABLE IF NOT EXISTS GameWordCategories_uk_UA (
                Id INTEGER NOT NULL CONSTRAINT PK_GameWordCategories_uk_UA PRIMARY KEY AUTOINCREMENT,
                Name TEXT NULL)
            """)
        try db.execute("""
            CREATE TABLE IF NOT EXISTS GameWords_uk_UA (
                Id INTEGER NOT NULL CONSTRAINT PK_GameWords_uk_UA PRIMARY KEY AUTOINCREMENT,
                Word TEXT NULL,
                Description TEXT NULL,
                IsPlayed INTEGER NOT NULL,
                IsAnswered INTEGER NOT NULL,
                IsPro INTEGER NOT NULL,
                CategoryId INTEGER NULL,
                Complexity INTEGER NOT NULL,
                CONSTRAINT FK_GameWords_uk_UA_GameWordCategories_uk_UA_CategoryId
                    FOREIGN KEY (CategoryId) REFERENCES GameWordCategories_uk_UA (Id))
            """)
        try db.execute("CREATE INDEX IF NOT EXISTS IX_GameWords_uk_UA_CategoryId ON GameWords_uk_UA (CategoryId)")
    }

    private static func addScoreTables(_ db: SQLiteDatabase) throws {
        for language in Language.allCases {
            let table = "GameScore\(language.tableSuffix)"
            try db.execute("""
                CREATE TABLE IF NOT EXISTS \(table) (
                    Id INTEGER PRIMARY KEY AUTOINCREMENT,
                    Score INTEGER,
                    GameDuration INTEGER)
                """)
            try db.execute("CREATE INDEX IF NOT EXISTS IX_\(table)_GameDuration ON \(table) (GameDuration, Score)")
        }
    }
}

/// Brings word content up to date with the bundled database while keeping the player's
/// progress (`IsPlayed`, `IsAnswered`). Words are upserted by `Id`: new words are added, the text and
/// flags of existing words are refreshed, and nothing is deleted (a word leaves the game through
/// `IsRetired`). Categories the bundle no longer has are removed. This is how new word packs reach
/// existing players with an app update; the source of truth is `Content/*.csv` (`Tools/wordgen`).
enum ContentSync {
    static func sync(_ db: SQLiteDatabase, bundledDatabasePath: String) throws {
        try db.execute("ATTACH DATABASE ? AS bundle", [.text(bundledDatabasePath)])
        defer { _ = try? db.execute("DETACH DATABASE bundle") }

        try db.transaction {
            for language in Language.allCases {
                let categories = "GameWordCategories\(language.tableSuffix)"
                let words = "GameWords\(language.tableSuffix)"
                try db.execute("""
                    INSERT OR IGNORE INTO main.\(categories) (Id, Name, IsFree)
                    SELECT Id, Name, IsFree FROM bundle.\(categories)
                    """)
                try db.execute("""
                    UPDATE main.\(categories) AS m SET Name = b.Name, IsFree = b.IsFree
                    FROM bundle.\(categories) AS b WHERE m.Id = b.Id
                    """)
                try db.execute("""
                    INSERT INTO main.\(words)
                        (Id, Word, Description, IsPlayed, IsAnswered, IsPro, CategoryId, Complexity,
                         EasierClue, Translation, AddedInVersion, IsDaily, IsRetired)
                    SELECT Id, Word, Description, 0, 0, IsPro, CategoryId, Complexity,
                           EasierClue, Translation, AddedInVersion, IsDaily, IsRetired
                    FROM bundle.\(words) WHERE true
                    ON CONFLICT (Id) DO UPDATE SET
                        Word = excluded.Word, Description = excluded.Description, IsPro = excluded.IsPro,
                        CategoryId = excluded.CategoryId, Complexity = excluded.Complexity,
                        EasierClue = excluded.EasierClue, Translation = excluded.Translation,
                        AddedInVersion = excluded.AddedInVersion, IsDaily = excluded.IsDaily,
                        IsRetired = excluded.IsRetired
                    """)
                try db.execute("""
                    DELETE FROM main.\(categories)
                    WHERE Id NOT IN (SELECT Id FROM bundle.\(categories))
                    """)
            }
        }
    }
}
