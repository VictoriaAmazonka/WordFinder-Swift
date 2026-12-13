import Foundation
import Testing
@testable import WordFinder

/// Remote word packs (Phase 4): apply, keep progress, reject bad packs, skip newer builds, idempotency, offline.
@MainActor
struct RemoteContentTests {
    let folder: URL
    let defaults: UserDefaults
    let cache: ContentPackCache
    let bundled = Bundle.main.url(forResource: "Words", withExtension: "db")!
    let bundledVersion = BundledContent.version()

    init() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("RemoteContentTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defaults = UserDefaults(suiteName: "RemoteContentTests-\(UUID().uuidString)")!
        cache = ContentPackCache(folder: folder.appendingPathComponent("RemoteContent"))
    }

    // MARK: - Fixtures

    private func openDatabase(appVersion: String = "20000") throws -> SQLiteDatabase {
        try DatabaseBootstrap.open(directory: folder, bundledDatabase: bundled, defaults: defaults,
                                   contentVersion: appVersion, bundledContentVersion: bundledVersion,
                                   packCache: cache).database
    }

    private static func word(_ id: Int, _ word: String, clue: String = "A clue for a test word.",
                             category: Int = 1, isPro: Int = 1, retired: String = "") -> [String: Any] {
        ["id": id, "word": word, "clue": clue, "easier_clue": "An easier clue.", "translation": "переклад",
         "category": category, "complexity": "medium", "is_pro": isPro, "is_daily": 0, "added_in": 3, "retired": retired]
    }

    /// English pack: id 1 (beat) gets a new clue, id 2 (lyrics) is retired, 5001 and 5002 are new.
    private static func englishWords() -> [[String: Any]] {
        [word(1, "beat", clue: "Remote clue for the pulse of a song.", isPro: 0),
         word(2, "lyrics", retired: "test"),
         word(5001, "anthem"),
         word(5002, "ballad")]
    }

    private static func packData(lang: String = "en", version: Int, words: [[String: Any]],
                                 corrections: [[String: Any]] = []) throws -> Data {
        let pack: [String: Any] = [
            "format": 1, "lang": lang, "version": version,
            "categories": [["id": 1, "name_en": "Music", "name_uk": "Музика", "is_free": 0],
                           ["id": 99, "name_en": "Remote category", "name_uk": "Нова категорія", "is_free": 0]],
            "corrections": corrections,
            "words": words,
        ]
        return try JSONSerialization.data(withJSONObject: pack, options: [.sortedKeys])
    }

    private func source(version: Int, minAppBuild: Int = 20000, words: [[String: Any]] = englishWords(),
                        corrections: [[String: Any]] = [], sha: String? = nil) throws -> FakeSource {
        let data = try Self.packData(version: version, words: words, corrections: corrections)
        let live = words.count { ($0["retired"] as? String ?? "").isEmpty }
        let path = "content/en/v\(version).json"
        let manifest = RemoteContentManifest(version: version, minAppBuild: minAppBuild, packs: [
            .init(lang: "en", path: path, sha256: sha ?? ContentPack.sha256Hex(data), count: live),
        ])
        return FakeSource(manifest: manifest, files: [path: data])
    }

    private func service(_ source: (any RemoteContentSource)?, db: SQLiteDatabase?, now: Date = Date()) -> RemoteContentService {
        RemoteContentService(source: source, database: db, defaults: defaults, cache: cache, appBuild: 20000,
                             bundledVersion: bundledVersion, now: { now })
    }

    private func row(_ db: SQLiteDatabase, _ id: Int, table: String = "GameWords")
        throws -> (word: String, clue: String, played: Int, answered: Int, retired: Int)? {
        try db.query("SELECT Word, Description, IsPlayed, IsAnswered, IsRetired FROM \(table) WHERE Id = ?", [.int(id)]) {
            ($0.string(0), $0.string(1), $0.int(2), $0.int(3), $0.int(4))
        }.first
    }

    // MARK: - Tests

    @Test func bundledContentVersionMatchesTheManifest() throws {
        #expect(bundledVersion == (try ContentManifest.load()).version)
        #expect(bundledVersion >= 2)
    }

    @Test func appliesANewerPack() async throws {
        let db = try openDatabase()
        let before = try #require(try db.scalarInt("SELECT COUNT(*) FROM GameWords WHERE IsRetired = 0"))
        let fake = try source(version: bundledVersion + 1)
        let service = service(fake, db: db)

        let outcome = await service.refresh()

        #expect(outcome == .applied(version: bundledVersion + 1, added: [.english: 2]))
        #expect(try row(db, 1)?.clue == "Remote clue for the pulse of a song.")
        #expect(try row(db, 2)?.retired == 1)
        #expect(try row(db, 5001)?.word == "anthem")
        #expect(try db.scalarInt("SELECT COUNT(*) FROM GameWords WHERE IsRetired = 0") == before + 1)
        #expect(try db.scalarInt("SELECT COUNT(*) FROM GameWordCategories WHERE Id = 99") == 1)
        #expect(try db.scalarInt("SELECT COUNT(*) FROM GameWords_uk_UA WHERE Id = 5001") == 0)
        #expect(defaults.integer(forKey: RemoteContentService.Keys.version) == bundledVersion + 1)
        #expect(service.bannerCounts == [.english: 2])
        #expect(service.wordsAddedThisMonth(language: .english) == 2)
        #expect(service.wordsAddedThisMonth(language: .ukrainian) == 0)
        #expect(FileManager.default.fileExists(atPath: cache.folder.appendingPathComponent("en.json").path))

        service.dismissBanner()
        #expect(service.bannerCounts.isEmpty)
        #expect(self.service(fake, db: db).bannerCounts.isEmpty)
    }

    @Test func keepsPlayerProgress() async throws {
        let db = try openDatabase()
        try db.execute("UPDATE GameWords SET IsPlayed = 1, IsAnswered = 1 WHERE Id IN (1, 2)")
        try db.execute("UPDATE GameWords SET IsPlayed = 1 WHERE Id = 3")
        let progressBefore = try db.query("SELECT Id, IsPlayed, IsAnswered FROM GameWords ORDER BY Id") { [$0.int(0), $0.int(1), $0.int(2)] }

        let outcome = await service(try source(version: bundledVersion + 1), db: db).refresh()

        guard case .applied = outcome else { Issue.record("not applied: \(outcome)"); return }
        let progressAfter = try db.query("SELECT Id, IsPlayed, IsAnswered FROM GameWords WHERE Id < 5000 ORDER BY Id") { [$0.int(0), $0.int(1), $0.int(2)] }
        #expect(progressAfter == progressBefore)
        #expect(try row(db, 5001)?.played == 0)
        #expect(try row(db, 5001)?.answered == 0)
    }

    @Test func rejectsABadChecksum() async throws {
        let db = try openDatabase()
        let fake = try source(version: bundledVersion + 1, sha: String(repeating: "0", count: 64))

        let outcome = await service(fake, db: db).refresh()

        guard case .failed(let message) = outcome else { Issue.record("expected failure, got \(outcome)"); return }
        #expect(message.contains("SHA-256"))
        #expect(try row(db, 5001) == nil)
        #expect(try row(db, 2)?.retired == 0)
        #expect(defaults.object(forKey: RemoteContentService.Keys.version) == nil)
        #expect(!FileManager.default.fileExists(atPath: cache.folder.path))
    }

    @Test func skipsAManifestForANewerBuild() async throws {
        let db = try openDatabase()
        let fake = try source(version: bundledVersion + 1, minAppBuild: 30000)

        let outcome = await service(fake, db: db).refresh()

        #expect(outcome == .needsNewerApp(minAppBuild: 30000))
        #expect(fake.downloads.isEmpty)
        #expect(try row(db, 5001) == nil)
        #expect(defaults.object(forKey: RemoteContentService.Keys.version) == nil)
    }

    @Test func applyingTwiceChangesNothing() async throws {
        let db = try openDatabase()
        let fake = try source(version: bundledVersion + 1)
        let service = service(fake, db: db)
        _ = await service.refresh()
        let snapshot = try db.query("SELECT * FROM GameWords ORDER BY Id") { row in (0..<13).map { row.string(Int32($0)) } }

        #expect(await service.refresh(force: true) == .upToDate)
        #expect(fake.downloads.count == 1)

        // The same pack applied again directly: no new words, same rows.
        let pack = try ContentPack.decode(try #require(fake.files.values.first), expected: fake.manifest.packs[0],
                                          version: bundledVersion + 1)
        #expect(try ContentPackApplier.apply([pack], to: db) == [.english: 0])
        #expect(try db.query("SELECT * FROM GameWords ORDER BY Id") { row in (0..<13).map { row.string(Int32($0)) } } == snapshot)
        #expect(service.wordsAddedThisMonth(language: .english) == 2)
    }

    @Test func notNewerThanTheBundleIsUpToDate() async throws {
        let db = try openDatabase()
        let fake = try source(version: bundledVersion)
        #expect(await service(fake, db: db).refresh() == .upToDate)
        #expect(fake.downloads.isEmpty)
    }

    @Test func offlineIsANoOpAndRetriesLater() async throws {
        let db = try openDatabase()
        let offline = FakeSource(error: URLError(.notConnectedToInternet))
        let service = service(offline, db: db)

        guard case .failed = await service.refresh() else { Issue.record("expected failure"); return }
        #expect(defaults.object(forKey: RemoteContentService.Keys.lastCheck) == nil)
        #expect(defaults.object(forKey: RemoteContentService.Keys.version) == nil)
        #expect(try row(db, 1)?.clue != "Remote clue for the pulse of a song.")
        guard case .failed = await service.refresh() else { Issue.record("offline check should not be throttled"); return }
    }

    @Test func checksAtMostOnceEverySevenDays() async throws {
        let db = try openDatabase()
        let start = Date()
        let fake = try source(version: bundledVersion)
        #expect(await service(fake, db: db, now: start).refresh() == .upToDate)
        #expect(await service(fake, db: db, now: start.addingTimeInterval(6 * 86_400)).refresh() == .throttled)
        #expect(await service(fake, db: db, now: start.addingTimeInterval(3_600)).refresh(force: true) == .upToDate)
        #expect(await service(fake, db: db, now: start.addingTimeInterval(7 * 86_400 + 3_600)).refresh() == .upToDate)
    }

    @Test func withoutFirebaseItIsANoOp() async throws {
        let db = try openDatabase()
        #expect(await service(nil, db: db).refresh() == .notConfigured)
        // A developer Mac may have the (gitignored) GoogleService-Info.plist; then Firebase is on by design.
        if Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist") == nil {
            #expect(FirebaseContentSource.makeIfAvailable() == nil)
        }
    }

    @Test func refusesToReuseAnId() async throws {
        let db = try openDatabase()
        let fake = try source(version: bundledVersion + 1, words: [Self.word(1, "drum"), Self.word(5001, "anthem")])

        guard case .failed(let message) = await service(fake, db: db).refresh() else { Issue.record("expected failure"); return }
        #expect(message.contains("id 1"))
        #expect(try row(db, 1)?.word == "beat")
        #expect(try row(db, 5001) == nil)
    }

    @Test func allowsAListedSpellingFix() async throws {
        let db = try openDatabase()
        let fake = try source(version: bundledVersion + 1, words: [Self.word(1, "beet")],
                              corrections: [["id": 1, "old_word": "beat", "new_word": "beet"]])
        guard case .applied = await service(fake, db: db).refresh() else { Issue.record("expected apply"); return }
        #expect(try row(db, 1)?.word == "beet")
    }

    /// An app update whose bundled words are older than the last remote pack keeps the remote content.
    @Test func remoteWordsSurviveAnAppUpdateWithOlderBundledWords() async throws {
        let db = try openDatabase(appVersion: "20000")
        try db.execute("UPDATE GameWords SET IsAnswered = 1 WHERE Id = 1")
        guard case .applied = await service(try source(version: bundledVersion + 1), db: db).refresh() else {
            Issue.record("expected apply"); return
        }

        let updated = try openDatabase(appVersion: "20100")  // new build, same bundled content version

        #expect(try row(updated, 5001)?.word == "anthem")
        #expect(try row(updated, 2)?.retired == 1)
        #expect(try row(updated, 1)?.clue == "Remote clue for the pulse of a song.")
        #expect(try row(updated, 1)?.answered == 1)
        #expect(try updated.scalarInt("SELECT COUNT(*) FROM GameWordCategories WHERE Id = 99") == 1)
    }

    /// A rebuild with new bundled words but the same build number still syncs them.
    @Test func newBundledContentSyncsWithoutABuildBump() throws {
        let db = try openDatabase()
        try db.execute("UPDATE GameWords SET Description = 'stale' WHERE Id = 3")
        #expect(try row(try openDatabase(), 3)?.clue == "stale")

        let rebuilt = try DatabaseBootstrap.open(directory: folder, bundledDatabase: bundled, defaults: defaults,
                                                 contentVersion: "20000", bundledContentVersion: bundledVersion + 1,
                                                 packCache: cache).database
        #expect(try row(rebuilt, 3)?.clue != "stale")
    }

    @Test func parsesTheFirestoreManifest() throws {
        let manifest = try FirebaseContentSource.manifest(from: [
            "format": NSNumber(value: 1), "version": NSNumber(value: 4), "minAppBuild": 20000,
            "publishedAt": "2026-12-13T10:00:00Z",
            "packs": [["lang": "uk", "path": "content/uk/v4.json", "sha256": "ab", "count": NSNumber(value: 2556), "bytes": 1]],
        ])
        #expect(manifest == RemoteContentManifest(version: 4, minAppBuild: 20000,
                                                  packs: [.init(lang: "uk", path: "content/uk/v4.json", sha256: "ab", count: 2556)]))
        #expect(throws: (any Error).self) { try FirebaseContentSource.manifest(from: ["version": 1]) }
    }

    @Test func rejectsAPackWhoseCountDiffersFromTheManifest() throws {
        let data = try Self.packData(version: 9, words: Self.englishWords())
        let entry = RemoteContentManifest.Pack(lang: "en", path: "p", sha256: ContentPack.sha256Hex(data), count: 7)
        #expect(throws: ContentPack.PackError.self) { try ContentPack.decode(data, expected: entry, version: 9) }
    }
}

/// In-memory manifest and files; records downloads.
final class FakeSource: RemoteContentSource, @unchecked Sendable {
    let manifest: RemoteContentManifest
    let files: [String: Data]
    let error: (any Error)?
    private(set) var downloads: [String] = []

    init(manifest: RemoteContentManifest, files: [String: Data]) {
        self.manifest = manifest
        self.files = files
        error = nil
    }

    init(error: any Error) {
        manifest = RemoteContentManifest(version: 0, minAppBuild: 0, packs: [])
        files = [:]
        self.error = error
    }

    func fetchManifest() async throws -> RemoteContentManifest {
        if let error { throw error }
        return manifest
    }

    func download(path: String, maxBytes: Int64) async throws -> Data {
        if let error { throw error }
        downloads.append(path)
        guard let data = files[path] else { throw URLError(.fileDoesNotExist) }
        return data
    }
}
