import Foundation

/// Schema migrations keyed on `PRAGMA user_version`, like the MAUI `DbUpdater`.
/// Version 1 is the MAUI schema with Ukrainian tables, so a database the MAUI app left behind
/// starts at 1 (or 0 if it predates Ukrainian).
enum Migrations {
    static let latestVersion = 2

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
/// progress (`IsPlayed`, `IsAnswered`). New words are added, clue text and flags of existing
/// words are refreshed. This is how new word packs reach existing players with an app update.
enum ContentSync {
    static func sync(_ db: SQLiteDatabase, bundledDatabasePath: String) throws {
        try db.execute("ATTACH DATABASE ? AS bundle", [.text(bundledDatabasePath)])
        defer { _ = try? db.execute("DETACH DATABASE bundle") }

        try db.transaction {
            for language in Language.allCases {
                let categories = "GameWordCategories\(language.tableSuffix)"
                let words = "GameWords\(language.tableSuffix)"
                try db.execute("""
                    INSERT OR IGNORE INTO main.\(categories) (Id, Name)
                    SELECT Id, Name FROM bundle.\(categories)
                    """)
                try db.execute("""
                    UPDATE main.\(categories) AS m SET Name = b.Name
                    FROM bundle.\(categories) AS b WHERE m.Id = b.Id
                    """)
                try db.execute("""
                    INSERT OR IGNORE INTO main.\(words)
                        (Id, Word, Description, IsPlayed, IsAnswered, IsPro, CategoryId, Complexity)
                    SELECT Id, Word, Description, 0, 0, IsPro, CategoryId, Complexity FROM bundle.\(words)
                    """)
                try db.execute("""
                    UPDATE main.\(words) AS m
                    SET Word = b.Word, Description = b.Description, IsPro = b.IsPro,
                        CategoryId = b.CategoryId, Complexity = b.Complexity
                    FROM bundle.\(words) AS b WHERE m.Id = b.Id
                    """)
            }
        }
    }
}
