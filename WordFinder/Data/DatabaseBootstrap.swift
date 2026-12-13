import Foundation
import os

/// Opens the working database, keeping whatever the MAUI app left behind.
///
/// The MAUI app kept its database at `FileSystem.AppDataDirectory/Words.db`, which on iOS is
/// the app's `Library` folder. This app uses the same file, so scores and word progress
/// carry over with no copying. On the first launch after the upgrade (`LegacyImporter`) the
/// file is checked, and replaced with a fresh copy only if it cannot be read.
enum DatabaseBootstrap {
    static let fileName = "Words.db"
    private static let log = Logger(subsystem: "com.seniuk.wordfinder", category: "database")

    struct Outcome {
        let database: SQLiteDatabase
        /// True when a database from the MAUI app was found and kept.
        let importedLegacyData: Bool
    }

    static func open(directory: URL? = nil,
                     bundledDatabase: URL? = Bundle.main.url(forResource: "Words", withExtension: "db"),
                     defaults: UserDefaults = .standard,
                     contentVersion: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0",
                     bundledContentVersion: Int = BundledContent.version(),
                     packCache: ContentPackCache = .standard) throws -> Outcome {
        guard let bundledDatabase else {
            throw SQLiteDatabase.DatabaseError(message: "Words.db is missing from the app bundle")
        }
        let fileManager = FileManager.default
        let folder = try directory ?? fileManager.url(for: .libraryDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let url = folder.appendingPathComponent(fileName)
        // Sync when the build or the bundled words change (a content-only rebuild keeps the build number).
        let syncStamp = "\(contentVersion)+\(bundledContentVersion)"

        let imported = LegacyImporter.run(databaseURL: url, defaults: defaults)

        var isFreshCopy = false
        if !fileManager.fileExists(atPath: url.path) {
            try fileManager.copyItem(at: bundledDatabase, to: url)
            defaults.set(syncStamp, forKey: Keys.contentVersion)
            isFreshCopy = true
        }

        let db = try SQLiteDatabase(path: url.path)
        let versionBefore = db.userVersion
        try Migrations.migrate(db)
        // A schema step that adds content columns (v4: category `IsFree`) needs the bundled values.
        let needsContentAfterMigration = !isFreshCopy && versionBefore < Migrations.latestVersion

        if defaults.string(forKey: Keys.contentVersion) != syncStamp || imported || needsContentAfterMigration {
            try ContentSync.sync(db, bundledDatabasePath: bundledDatabase.path)
            // Words that arrived remotely after this build was made win over the older bundled copy.
            do {
                try RemoteContentService.reapplyCachedPacks(to: db, bundledVersion: bundledContentVersion,
                                                            defaults: defaults, cache: packCache)
            } catch {
                log.error("Could not re-apply remote words: \(String(describing: error), privacy: .public)")
            }
            defaults.set(syncStamp, forKey: Keys.contentVersion)
        }
        return Outcome(database: db, importedLegacyData: imported)
    }

    enum Keys {
        static let contentVersion = "ContentVersion"
        static let legacyImported = "LegacyImported"
    }
}

/// One-time check of the database the MAUI app left behind.
enum LegacyImporter {
    private static let log = Logger(subsystem: "com.seniuk.wordfinder", category: "legacy-import")

    /// Returns true if a usable MAUI database was found and kept.
    static func run(databaseURL url: URL, defaults: UserDefaults) -> Bool {
        guard !defaults.bool(forKey: DatabaseBootstrap.Keys.legacyImported) else { return false }
        defer { defaults.set(true, forKey: DatabaseBootstrap.Keys.legacyImported) }

        guard FileManager.default.fileExists(atPath: url.path) else { return false }

        if isReadable(url) {
            log.info("Keeping the database from the previous version")
            return true
        }

        // Unreadable: keep a copy for support, then start fresh.
        let backup = url.deletingLastPathComponent()
            .appendingPathComponent("Words-unreadable-\(Int(Date().timeIntervalSince1970)).db")
        do {
            try FileManager.default.moveItem(at: url, to: backup)
            log.error("Previous database could not be read; moved to \(backup.lastPathComponent, privacy: .public)")
        } catch {
            try? FileManager.default.removeItem(at: url)
        }
        return false
    }

    private static func isReadable(_ url: URL) -> Bool {
        guard let db = try? SQLiteDatabase(path: url.path, readOnly: true) else { return false }
        return (try? db.scalarInt("SELECT COUNT(*) FROM GameWords")) != nil
    }
}
