import Foundation
import Observation
import os

/// The iCloud key-value store, behind a protocol so tests use an in-memory one.
protocol CloudKeyValueStore: AnyObject {
    func data(forKey key: String) -> Data?
    func set(_ data: Data?, forKey key: String)
    @discardableResult func synchronize() -> Bool
}

extension NSUbiquitousKeyValueStore: CloudKeyValueStore {}

/// This device's side of sync: reads everything that syncs and applies a merged snapshot.
@MainActor
protocol SyncLocalData: AnyObject {
    func snapshot() -> SyncSnapshot
    /// Applies `merged`, which already contains this device's data: only ever adds progress.
    func apply(_ merged: SyncSnapshot)
}

/// Word progress and best scores from the database (both languages), daily results from `DailyService`.
@MainActor
final class AppSyncLocalData: SyncLocalData {
    private let repository: GameRepository
    private let daily: DailyService

    init(repository: GameRepository, daily: DailyService) {
        self.repository = repository
        self.daily = daily
    }

    func snapshot() -> SyncSnapshot {
        var snapshot = SyncSnapshot()
        for language in Language.allCases {
            snapshot.words[language] = repository.progressSnapshot(language: language)
            snapshot.scores[language] = repository.bestScores(language: language)
        }
        snapshot.dailyResults = daily.results
        snapshot.frozenDays = daily.frozen
        // Same shape as a merge result (empty parts dropped), so "nothing new" compares equal.
        return snapshot.merged(with: SyncSnapshot())
    }

    func apply(_ merged: SyncSnapshot) {
        for language in Language.allCases {
            if let words = merged.words[language] { repository.applyProgress(words, language: language) }
            if let best = merged.scores[language] { repository.applyBestScores(best, language: language) }
        }
        daily.mergeSynced(results: merged.dailyResults, frozen: merged.frozenDays)
    }
}

/// iCloud sync of scores, streaks/daily results and word progress through `NSUbiquitousKeyValueStore`
/// (Phase 9). Every sync reads the cloud copy, merges it with this device's data (`SyncSnapshot.merged`:
/// unions, maxima and minima, so nothing is ever lost), applies what is new here and writes back what changed.
/// Runs on launch, on every return to the foreground, after each game and when iCloud reports a change.
/// Me → iCloud sync turns it off for this device (`Sync.Enabled`); local data is never removed.
@Observable
@MainActor
final class SyncService {
    enum Keys {
        /// Me → iCloud sync (default on). Stored: never rename.
        static let enabled = "Sync.Enabled"
    }

    var isEnabled: Bool {
        didSet {
            guard isEnabled != oldValue else { return }
            defaults.set(isEnabled, forKey: Keys.enabled)
            analytics?.track(.syncEnabled(isEnabled))
            if isEnabled { syncNow() }
        }
    }
    /// An iCloud account is signed in on this device (without one the store keeps data on the device only).
    private(set) var isAccountAvailable: Bool
    /// Bumped when synced data from another device was applied here (screens reload).
    private(set) var revision = 0
    private(set) var lastSyncedAt: Date?

    @ObservationIgnored private let store: (any CloudKeyValueStore)?
    @ObservationIgnored private var local: (any SyncLocalData)?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let analytics: (any AnalyticsService)?
    @ObservationIgnored private let accountAvailable: () -> Bool
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private let log = Logger(subsystem: "com.seniuk.wordfinder", category: "sync")

    init(store: (any CloudKeyValueStore)?,
         local: (any SyncLocalData)?,
         defaults: UserDefaults = .standard,
         analytics: (any AnalyticsService)? = nil,
         accountAvailable: @escaping () -> Bool = { FileManager.default.ubiquityIdentityToken != nil }) {
        self.store = store
        self.local = local
        self.defaults = defaults
        self.analytics = analytics
        self.accountAvailable = accountAvailable
        isEnabled = defaults.object(forKey: Keys.enabled) as? Bool ?? true
        isAccountAvailable = accountAvailable()
    }

    /// Listens for changes from other devices and account changes (once; `AppShell` calls `syncNow` on every foreground).
    func start() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        if let cloud = store as? NSUbiquitousKeyValueStore {
            observers.append(center.addObserver(forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
                                                object: cloud, queue: .main) { [weak self] note in
                let reason = note.userInfo?[NSUbiquitousKeyValueStoreChangeReasonKey] as? Int
                MainActor.assumeIsolated { self?.externalChange(reason: reason) }
            })
        }
        observers.append(center.addObserver(forName: .NSUbiquityIdentityDidChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.isAccountAvailable = self.accountAvailable()
                self.syncNow()
            }
        })
    }

    /// Merges this device's data with the cloud copy. Does nothing when switched off.
    func syncNow() {
        guard isEnabled, let store, let local else { return }
        isAccountAvailable = accountAvailable()
        let keys = SyncCodec.Key.all
        let remoteValues = Dictionary(uniqueKeysWithValues: keys.compactMap { key in store.data(forKey: key).map { (key, $0) } })
        let mine = local.snapshot()
        let merged = mine.merged(with: SyncCodec.decode(remoteValues))
        if merged != mine {
            local.apply(merged)
            // Ids this device doesn't have yet (newer content) stay in the cloud copy only: count a change
            // only when something here actually changed.
            if local.snapshot() != mine {
                revision += 1
                analytics?.track(.syncApplied)
            }
        }
        var wrote = false
        for (key, value) in SyncCodec.encode(merged) where remoteValues[key] != value {
            store.set(value, forKey: key)
            wrote = true
        }
        if wrote { store.synchronize() }
        lastSyncedAt = Date()
    }

    private func externalChange(reason: Int?) {
        if reason == NSUbiquitousKeyValueStoreQuotaViolationChange {
            log.error("iCloud key-value quota exceeded")
        }
        if reason == NSUbiquitousKeyValueStoreAccountChange { isAccountAvailable = accountAvailable() }
        syncNow()
    }
}

/// A store in memory: DEBUG screenshots and tests (`-wfSync off` style fakes need no iCloud).
final class InMemoryKeyValueStore: CloudKeyValueStore {
    private(set) var values: [String: Data] = [:]
    private(set) var writes = 0

    init(values: [String: Data] = [:]) { self.values = values }

    func data(forKey key: String) -> Data? { values[key] }
    func set(_ data: Data?, forKey key: String) {
        values[key] = data
        writes += 1
    }
    func synchronize() -> Bool { true }
}
