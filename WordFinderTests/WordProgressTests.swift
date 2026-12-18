import Foundation
import Testing
@testable import WordFinder

/// Phase 9: word history (My words), review dealing, schema v5 and iCloud sync merge rules.
@MainActor
struct WordProgressTests {
    let bundled = Bundle.main.url(forResource: "Words", withExtension: "db")!

    /// A device: its own database folder and defaults.
    final class Device {
        let folder: URL
        let defaults: UserDefaults
        let db: SQLiteDatabase
        let repository: GameRepository
        let daily: DailyService
        let local: AppSyncLocalData

        @MainActor
        init(bundled: URL) throws {
            folder = FileManager.default.temporaryDirectory.appendingPathComponent("WordProgressTests-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            defaults = UserDefaults(suiteName: "WordProgressTests-\(UUID().uuidString)")!
            db = try DatabaseBootstrap.open(directory: folder, bundledDatabase: bundled, defaults: defaults,
                                            contentVersion: "20000").database
            let db = db
            repository = GameRepository(database: db) { .english }
            let repository = repository
            daily = DailyService(defaults: defaults, source: nil, repository: { repository }, isPro: { false })
            local = AppSyncLocalData(repository: repository, daily: daily)
        }

        func sync(through store: InMemoryKeyValueStore) {
            SyncService(store: store, local: local, defaults: defaults, accountAvailable: { true }).syncNow()
        }
    }

    private func liveIds(_ device: Device, _ count: Int, language: Language = .english) throws -> [Int] {
        let table = "GameWords\(language.tableSuffix)"
        return try device.db.query("SELECT Id FROM \(table) WHERE IsRetired = 0 AND IsPro = 0 ORDER BY Id LIMIT ?",
                                   [.int(count)]) { $0.int(0) }
    }

    private func answer(_ device: Device, _ id: Int, hints: Int, language: Language = .english) {
        let table = "GameWords\(language.tableSuffix)"
        _ = try? device.db.execute("UPDATE \(table) SET IsPlayed = 1, IsAnswered = 1 WHERE Id = ?", [.int(id)])
        device.repository.recordOutcome(wordId: id, solved: true, hintsUsed: hints, language: language, now: Date())
    }

    private func miss(_ device: Device, _ id: Int, language: Language = .english) {
        let table = "GameWords\(language.tableSuffix)"
        _ = try? device.db.execute("UPDATE \(table) SET IsPlayed = 1 WHERE Id = ?", [.int(id)])
        device.repository.recordOutcome(wordId: id, solved: false, hintsUsed: 0, language: language, now: Date())
    }

    private func dailyResult(_ number: Int, onTime: Bool, at seconds: TimeInterval, solved: Int = 5) -> DailyResult {
        DailyResult(number: number, language: .english,
                    marks: Array(repeating: DailyMark.solved, count: solved), seconds: 90,
                    finishedAt: Date(timeIntervalSince1970: seconds), isOnTime: onTime)
    }

    // MARK: - Schema v5

    @Test func upgradeFromVersion4AddsProgressTablesAndKeepsProgress() throws {
        let device = try Device(bundled: bundled)
        try device.db.execute("UPDATE GameWords SET IsPlayed = 1, IsAnswered = 1 WHERE Id IN (1, 2, 1001)")
        try device.db.execute("INSERT INTO GameScore (Score, GameDuration) VALUES (12, 5)")
        for language in Language.allCases { try device.db.execute("DROP TABLE WordProgress\(language.tableSuffix)") }
        try device.db.execute("DROP TABLE ProgressCycle")
        try device.db.setUserVersion(4)

        let db = try DatabaseBootstrap.open(directory: device.folder, bundledDatabase: bundled, defaults: device.defaults,
                                            contentVersion: "20000").database
        #expect(db.userVersion == Migrations.latestVersion)
        #expect(try db.tableExists("WordProgress"))
        #expect(try db.tableExists("WordProgress_uk_UA"))
        #expect(try db.tableExists("ProgressCycle"))
        #expect(try db.scalarInt("SELECT COUNT(*) FROM GameWords WHERE IsAnswered = 1") == 3)
        let repository = GameRepository(database: db) { .english }
        #expect(repository.bestScore(duration: 5) == 12)
        // Words found before 2.5 count as found, with unknown hints.
        let counts = repository.myWordCounts(language: .english, includePro: true)
        #expect(counts == MyWordCounts(found: 3, noHints: 0, toReview: 0))
        #expect(repository.myWords(language: .english).allSatisfy { $0.status == .found(hints: nil) })
    }

    // MARK: - Word history

    @Test func outcomesFeedMyWordsAndCounts() throws {
        let device = try Device(bundled: bundled)
        let ids = try liveIds(device, 4)
        answer(device, ids[0], hints: 0)
        answer(device, ids[1], hints: 2)
        answer(device, ids[1], hints: 1)          // a better solve keeps the fewest hints
        miss(device, ids[2])
        miss(device, ids[3])
        device.repository.recordOutcome(wordId: ids[3], solved: true, hintsUsed: 3, language: .english, now: Date())
        _ = try device.db.execute("UPDATE GameWords SET IsAnswered = 1 WHERE Id = ?", [.int(ids[3])])

        let counts = device.repository.myWordCounts(language: .english, includePro: false)
        #expect(counts == MyWordCounts(found: 3, noHints: 1, toReview: 1))
        let list = Dictionary(uniqueKeysWithValues: device.repository.myWords(language: .english).map { ($0.id.wordId, $0) })
        #expect(list[ids[0]]?.stars == 3)
        #expect(list[ids[1]]?.status == .found(hints: 1))
        #expect(list[ids[2]]?.isMissed == true)
        #expect(list[ids[3]]?.stars == 1)
        #expect(list[ids[0]]?.matches(list[ids[0]]!.word.uppercased()) == true)
        #expect(list[ids[0]]?.matches("zzzz-no-such") == false)
        // Ukrainian history is separate.
        #expect(device.repository.myWords(language: .ukrainian).isEmpty)
    }

    @Test func myWordsMixesLanguagesByDate() throws {
        let device = try Device(bundled: bundled)
        let ids = try liveIds(device, 2)
        // The same id exists in both languages and must give two separate rows.
        for (id, language, time) in [(ids[0], Language.english, 100.0), (ids[0], .ukrainian, 200), (ids[1], .english, 300)] {
            device.repository.recordOutcome(wordId: id, solved: true, hintsUsed: 0, language: language,
                                            now: Date(timeIntervalSince1970: time))
        }
        #expect(device.repository.myWords().map(\.id) == [
            .init(language: .english, wordId: ids[1]),
            .init(language: .ukrainian, wordId: ids[0]),
            .init(language: .english, wordId: ids[0])
        ])
    }

    // MARK: - Review dealing

    @Test func reviewGameDealsOnlyMissedWordsThenEnds() throws {
        let device = try Device(bundled: bundled)
        let ids = try liveIds(device, 3)
        ids.forEach { miss(device, $0) }
        let engine = GameEngine(data: device.repository,
                                hints: HintPolicy(defaults: device.defaults, isPro: { false }),
                                timer: GameTimer(tickInterval: .seconds(3600)), isPro: { false })
        engine.start(mode: .review)
        var dealt: [Int] = []
        while !engine.isOver {
            dealt.append(engine.guessWord.id)
            engine.selectPath(engine.answerPath)
        }
        #expect(Set(dealt) == Set(ids))
        #expect(dealt.count == 3)
        #expect(engine.result?.score == 3)
        #expect(engine.result?.isRecord == false)
        #expect(device.repository.bestScore(duration: GameMode.review.storedDuration) == nil) // never stored
        #expect(device.repository.myWordCounts(language: .english, includePro: false).toReview == 0)
    }

    @Test func quickPlayBringsMissedWordsBackSooner() throws {
        let device = try Device(bundled: bundled)
        let missed = try liveIds(device, 2)
        missed.forEach { miss(device, $0) }
        let engine = GameEngine(data: device.repository,
                                hints: HintPolicy(defaults: device.defaults, isPro: { false }),
                                timer: GameTimer(tickInterval: .seconds(3600)), isPro: { false })
        engine.start(mode: .freeplay)
        var dealt: [Int] = [engine.guessWord.id]
        for _ in 0..<(GameEngine.reviewEvery * 3) {
            engine.skipWord()
            dealt.append(engine.guessWord.id)
        }
        // Every 5th word is a missed one while any is left from earlier games, and never the same one twice.
        #expect(dealt[GameEngine.reviewEvery - 1] == missed[0] || dealt[GameEngine.reviewEvery - 1] == missed[1])
        #expect(Set(dealt.filter(missed.contains)) == Set(missed))
        #expect(dealt.filter(missed.contains).count == 2)
        #expect(Set(dealt).count == dealt.count)
    }

    // MARK: - Sync merge rules (pure)

    @Test func wordProgressMergeIsAUnionThatNeverLosesProgress() {
        let a = WordProgressSnapshot(cycle: 0, answered: [1, 2], bestHints: [1: 0, 2: 2], missed: [3, 4])
        let b = WordProgressSnapshot(cycle: 0, answered: [2, 3], bestHints: [2: 1, 3: 5], missed: [5])
        let merged = a.merged(with: b)
        #expect(merged.answered == [1, 2, 3])
        #expect(merged.bestHints == [1: 0, 2: 1, 3: 2])    // min, capped at 2
        #expect(merged.missed == [4, 5])                    // 3 was found on the other device
        #expect(merged == b.merged(with: a))                // commutative
        #expect(merged.merged(with: a) == merged)           // idempotent
        #expect(merged.merged(with: b) == merged)
    }

    @Test func higherCycleWinsTheAnswersButKeepsHintsAndMissed() {
        let restarted = WordProgressSnapshot(cycle: 1, answered: [7], bestHints: [7: 0], missed: [8])
        let stale = WordProgressSnapshot(cycle: 0, answered: [1, 2, 3], bestHints: [1: 1], missed: [9])
        let merged = stale.merged(with: restarted)
        #expect(merged.cycle == 1)
        #expect(merged.answered == [7])
        #expect(merged.bestHints == [1: 1, 7: 0])
        #expect(merged.missed == [8, 9])
    }

    @Test func scoresAndDailyResultsMerge() {
        var a = SyncSnapshot()
        a.scores = [.english: [2: 7, 5: 14], .ukrainian: [-1: 30]]
        a.dailyResults = [10: dailyResult(10, onTime: false, at: 100), 11: dailyResult(11, onTime: true, at: 500)]
        a.frozenDays = [4]
        var b = SyncSnapshot()
        b.scores = [.english: [2: 9, 10: 26]]
        b.dailyResults = [10: dailyResult(10, onTime: true, at: 900), 11: dailyResult(11, onTime: true, at: 300, solved: 3),
                          12: dailyResult(12, onTime: true, at: 1000)]
        b.frozenDays = [6]
        let merged = a.merged(with: b)
        #expect(merged.scores[.english] == [2: 9, 5: 14, 10: 26])
        #expect(merged.scores[.ukrainian] == [-1: 30])
        #expect(merged.dailyResults[10]?.isOnTime == true)                     // on time beats an archive play
        #expect(merged.dailyResults[11]?.finishedAt == Date(timeIntervalSince1970: 300)) // the first on-time result stays
        #expect(merged.dailyResults.keys.sorted() == [10, 11, 12])
        #expect(merged.frozenDays == [4, 6])
        #expect(merged == b.merged(with: a))
    }

    @Test func codecRoundTripsAndStaysSmall() {
        var snapshot = SyncSnapshot()
        for language in Language.allCases {
            let ids = Set(1...683).union(1001...4000)
            snapshot.words[language] = WordProgressSnapshot(
                cycle: 2, answered: ids, bestHints: Dictionary(uniqueKeysWithValues: ids.map { ($0, $0 % 3) }),
                missed: Set(4001...4100))
            snapshot.scores[language] = [2: 7, 5: 14, 10: 26, -1: 40]
        }
        for number in 1...800 { snapshot.dailyResults[number] = dailyResult(number, onTime: true, at: Double(number)) }
        snapshot.frozenDays = [3, 9]
        let encoded = SyncCodec.encode(snapshot)
        #expect(SyncCodec.decode(encoded) == snapshot)
        #expect(encoded.count <= 4)
        let bytes = encoded.values.reduce(0) { $0 + $1.count }
        #expect(bytes < 300_000)                       // well under the 1 MB store
        #expect(encoded[SyncCodec.Key.words(.english)]!.count < 8_000)
        #expect(SyncCodec.decode(["Sync.v1.Words.0": Data("garbage".utf8)]) == SyncSnapshot())
    }

    // MARK: - Two devices through one store

    @Test func twoDevicesWithConflictingProgressConverge() throws {
        let store = InMemoryKeyValueStore()
        let phone = try Device(bundled: bundled)
        let tablet = try Device(bundled: bundled)
        let ids = try liveIds(phone, 6)

        answer(phone, ids[0], hints: 2)
        answer(phone, ids[1], hints: 0)
        miss(phone, ids[2])
        phone.repository.addScore(7, duration: 2)
        phone.daily.mergeSynced(results: [20: dailyResult(20, onTime: true, at: 50)], frozen: [])

        answer(tablet, ids[0], hints: 0)    // a better solve elsewhere
        answer(tablet, ids[2], hints: 1)    // the phone's missed word, found on the tablet
        miss(tablet, ids[3])
        tablet.repository.addScore(9, duration: 2)
        tablet.repository.addScore(4, duration: 5)
        answer(tablet, ids[4], hints: 0, language: .ukrainian)

        phone.sync(through: store)
        tablet.sync(through: store)
        phone.sync(through: store)

        for device in [phone, tablet] {
            let snapshot = device.repository.progressSnapshot(language: .english)
            #expect(snapshot.answered.isSuperset(of: [ids[0], ids[1], ids[2]]))
            #expect(snapshot.bestHints[ids[0]] == 0)
            #expect(snapshot.bestHints[ids[2]] == 1)
            #expect(snapshot.missed == [ids[3]])
            #expect(device.repository.bestScores(language: .english) == [2: 9, 5: 4])
            #expect(device.repository.progressSnapshot(language: .ukrainian).answered == [ids[4]])
            #expect(device.daily.results[20]?.isOnTime == true)
            #expect(device.repository.myWordCounts(language: .english, includePro: false).toReview == 1)
        }
        #expect(phone.local.snapshot() == tablet.local.snapshot())

        // Nothing new: another sync writes nothing.
        let writes = store.writes
        phone.sync(through: store)
        tablet.sync(through: store)
        #expect(store.writes == writes)
    }

    @Test func restartOnOneDeviceIsNotUndoneByTheOther() throws {
        let store = InMemoryKeyValueStore()
        let phone = try Device(bundled: bundled)
        let tablet = try Device(bundled: bundled)
        let ids = try liveIds(phone, 3)
        ids.forEach { answer(phone, $0, hints: 0) }
        phone.sync(through: store)
        tablet.sync(through: store)
        #expect(tablet.repository.countAnswered(includePro: true) == 3)

        phone.repository.resetAnswered()    // every word found: the list starts over
        answer(phone, ids[0], hints: 1)
        phone.sync(through: store)
        tablet.sync(through: store)
        for device in [phone, tablet] {
            #expect(device.repository.countAnswered(includePro: true) == 1)
            #expect(device.repository.progressSnapshot(language: .english).cycle == 1)
            // My words keeps the history across the restart.
            #expect(device.repository.myWordCounts(language: .english, includePro: true).found == 3)
        }
    }

    @Test func switchedOffSyncNeitherReadsNorWrites() throws {
        let store = InMemoryKeyValueStore()
        let device = try Device(bundled: bundled)
        answer(device, try liveIds(device, 1)[0], hints: 0)
        let service = SyncService(store: store, local: device.local, defaults: device.defaults, accountAvailable: { true })
        service.isEnabled = false
        service.syncNow()
        #expect(store.values.isEmpty)
        #expect(device.defaults.object(forKey: SyncService.Keys.enabled) as? Bool == false)
        service.isEnabled = true            // switching on syncs at once
        #expect(store.values[SyncCodec.Key.words(.english)] != nil)
    }
}
