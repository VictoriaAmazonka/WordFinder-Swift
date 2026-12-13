import Foundation
import Observation
import os

/// Where the manifest and packs come from. Firebase in the app (`FirebaseContentSource`), fakes in tests.
nonisolated protocol RemoteContentSource: Sendable {
    func fetchManifest() async throws -> RemoteContentManifest
    func download(path: String, maxBytes: Int64) async throws -> Data
}

/// New words without an app update (Phase 4).
///
/// On launch and on returning to the foreground (at most once every 7 days; every time in DEBUG) it reads the
/// manifest, skips it when it needs a newer build or carries nothing newer than the words we have, downloads the
/// packs, verifies their SHA-256 and upserts them by `Id` (`ContentPackApplier`, never touching progress).
/// Offline, Firebase off or any failure: logged, nothing changes, the app keeps its words.
@Observable
@MainActor
final class RemoteContentService {
    enum Outcome: Equatable {
        case notConfigured
        case throttled
        case alreadyRunning
        case upToDate
        case needsNewerApp(minAppBuild: Int)
        case applied(version: Int, added: [Language: Int])
        case failed(String)
    }

    /// Words added by the last applied pack(s) per language, until the Home banner is dismissed.
    private(set) var bannerCounts: [Language: Int] = [:]
    /// Bumped whenever content changes, so screens can refresh their counts.
    private(set) var contentRevision = 0

    @ObservationIgnored private let source: (any RemoteContentSource)?
    @ObservationIgnored private let database: SQLiteDatabase?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let cache: ContentPackCache
    @ObservationIgnored private let appBuild: Int
    @ObservationIgnored private let bundledVersion: Int
    @ObservationIgnored private let analytics: (any AnalyticsService)?
    @ObservationIgnored private let now: () -> Date
    /// Ignore the 7-day limit (DEBUG app builds, so a fresh publish shows up at once).
    @ObservationIgnored private let alwaysCheck: Bool
    @ObservationIgnored private var isRunning = false
    @ObservationIgnored private let log = Logger(subsystem: "com.seniuk.wordfinder", category: "remote-content")

    static let checkInterval: TimeInterval = 7 * 24 * 60 * 60

    enum Keys {
        static let version = "RemoteContentVersion"
        static let lastCheck = "RemoteContentLastCheck"
        static let history = "RemoteContentHistory"
        static let banner = "RemoteContentBanner"
    }

    init(source: (any RemoteContentSource)?,
         database: SQLiteDatabase?,
         defaults: UserDefaults = .standard,
         cache: ContentPackCache = .standard,
         appBuild: Int = Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "") ?? 0,
         bundledVersion: Int = BundledContent.version(),
         analytics: (any AnalyticsService)? = nil,
         alwaysCheck: Bool = false,
         now: @escaping () -> Date = Date.init) {
        self.source = source
        self.database = database
        self.defaults = defaults
        self.cache = cache
        self.appBuild = appBuild
        self.bundledVersion = bundledVersion
        self.analytics = analytics
        self.now = now
        self.alwaysCheck = alwaysCheck
        bannerCounts = Self.decodeCounts(defaults.dictionary(forKey: Keys.banner))
    }

    /// Content version the database holds: the bundled words or the last applied pack, whichever is newer.
    var currentVersion: Int { max(bundledVersion, appliedVersion) }
    var appliedVersion: Int { defaults.integer(forKey: Keys.version) }

    /// Checks for new words. `force` skips the 7-day limit.
    @discardableResult
    func refresh(force: Bool = false) async -> Outcome {
        guard let source, let database else { return .notConfigured }
        if !force, !alwaysCheck, let last = defaults.object(forKey: Keys.lastCheck) as? Date,
           now().timeIntervalSince(last) < Self.checkInterval {
            return .throttled
        }
        guard !isRunning else { return .alreadyRunning }
        isRunning = true
        defer { isRunning = false }

        let outcome: Outcome
        do {
            outcome = try await update(source: source, database: database)
        } catch {
            log.error("Remote words not updated: \(String(describing: error), privacy: .public)")
            return .failed(String(describing: error))
        }
        // Count the day only once the manifest was read, so an offline launch retries on the next foreground.
        defaults.set(now(), forKey: Keys.lastCheck)
        return outcome
    }

    private func update(source: any RemoteContentSource, database: SQLiteDatabase) async throws -> Outcome {
        let manifest = try await source.fetchManifest()
        guard manifest.format == ContentPack.supportedFormat, manifest.minAppBuild <= appBuild else {
            log.notice("Words v\(manifest.version) need build \(manifest.minAppBuild) (this is \(self.appBuild))")
            return .needsNewerApp(minAppBuild: manifest.minAppBuild)
        }
        guard manifest.version > currentVersion else { return .upToDate }

        var downloaded: [(data: Data, pack: ContentPack)] = []
        for entry in manifest.packs where Language(contentCode: entry.lang) != nil {
            let data = try await source.download(path: entry.path, maxBytes: ContentPack.maxBytes)
            let pack = try await Self.decode(data, entry: entry, version: manifest.version)
            downloaded.append((data, pack))
        }
        guard !downloaded.isEmpty else { return .upToDate }

        let added = try ContentPackApplier.apply(downloaded.map(\.pack), to: database)
        defaults.set(manifest.version, forKey: Keys.version)
        for item in downloaded {
            do { try cache.save(item.data, lang: item.pack.lang) } catch {
                log.error("Could not cache pack \(item.pack.lang, privacy: .public): \(String(describing: error), privacy: .public)")
            }
        }
        record(added)
        contentRevision += 1
        let total = added.values.reduce(0, +)
        analytics?.track(.contentUpdated(version: manifest.version, words: total))
        log.info("Applied words v\(manifest.version): \(total) new")
        return .applied(version: manifest.version, added: added)
    }

    /// Hash and JSON decoding run off the main actor (packs are ~0.7 MB).
    @concurrent
    private nonisolated static func decode(_ data: Data, entry: RemoteContentManifest.Pack, version: Int) async throws -> ContentPack {
        try ContentPack.decode(data, expected: entry, version: version)
    }

    // MARK: - Banner and "new this month"

    func dismissBanner() {
        bannerCounts = [:]
        defaults.removeObject(forKey: Keys.banner)
    }

    /// Words added by remote packs in the current calendar month, for one language (Me screen).
    func wordsAddedThisMonth(language: Language, calendar: Calendar = .current) -> Int {
        let today = now()
        return history().reduce(0) { sum, entry in
            guard entry.lang == language.contentCode,
                  calendar.isDate(entry.date, equalTo: today, toGranularity: .month) else { return sum }
            return sum + entry.count
        }
    }

    private struct HistoryEntry: Codable {
        let date: Date
        let lang: String
        let count: Int
    }

    private func history() -> [HistoryEntry] {
        guard let data = defaults.data(forKey: Keys.history) else { return [] }
        return (try? JSONDecoder().decode([HistoryEntry].self, from: data)) ?? []
    }

    private func record(_ added: [Language: Int]) {
        let fresh = added.filter { $0.value > 0 }
        guard !fresh.isEmpty else { return }
        let date = now()
        // Keep about a year; only the current month is shown.
        var entries = history().filter { date.timeIntervalSince($0.date) < 400 * 24 * 60 * 60 }
        entries += fresh.map { HistoryEntry(date: date, lang: $0.key.contentCode, count: $0.value) }
        defaults.set(try? JSONEncoder().encode(entries), forKey: Keys.history)

        var banner = bannerCounts
        for (language, count) in fresh { banner[language, default: 0] += count }
        bannerCounts = banner
        defaults.set(Dictionary(uniqueKeysWithValues: banner.map { ($0.key.contentCode, $0.value) }), forKey: Keys.banner)
    }

    private static func decodeCounts(_ stored: [String: Any]?) -> [Language: Int] {
        var counts: [Language: Int] = [:]
        for (code, value) in stored ?? [:] {
            if let language = Language(contentCode: code), let count = value as? Int, count > 0 { counts[language] = count }
        }
        return counts
    }

    // MARK: - After a bundled content sync

    /// `ContentSync` copies the bundled words over the database. When the last remote pack is newer than the
    /// bundle (an app update built before that pack), put the remote content back from the cached packs.
    static func reapplyCachedPacks(to db: SQLiteDatabase, bundledVersion: Int, defaults: UserDefaults,
                                   cache: ContentPackCache = .standard) throws {
        let applied = defaults.integer(forKey: Keys.version)
        guard applied > bundledVersion else { return }
        let packs = cache.packs(newerThan: bundledVersion).filter { $0.version == applied }
        guard !packs.isEmpty else {
            // Nothing cached to restore: forget the version so the next check downloads it again.
            defaults.removeObject(forKey: Keys.version)
            defaults.removeObject(forKey: Keys.lastCheck)
            return
        }
        try ContentPackApplier.apply(packs, to: db)
    }
}

#if DEBUG
extension RemoteContentService {
    /// `-wfNewWords N`: pretend a pack just added N words in both languages (Home banner, Me row).
    func applyDebugLaunchArguments() {
        let count = defaults.integer(forKey: "wfNewWords")
        guard count > 0 else { return }
        defaults.removeObject(forKey: Keys.history)
        defaults.removeObject(forKey: Keys.banner)
        bannerCounts = [:]
        record(Dictionary(uniqueKeysWithValues: Language.allCases.map { ($0, count) }))
    }
}
#endif
