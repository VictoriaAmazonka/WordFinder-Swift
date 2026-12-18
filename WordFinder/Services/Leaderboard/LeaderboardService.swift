import Foundation
import Network
import Observation
import os

/// Global rating (Phase 6): submits finished timed games, loads boards, keeps the nickname and deletes the
/// player's rating data. Backed by a `LeaderboardSource` (Firebase in the app, fakes in tests); with no
/// source (Firebase off) or no network, every call is a no-op and the screen shows its offline state.
@Observable
@MainActor
final class LeaderboardService {
    /// The latest submitted game and how it went, for the Game over rank row.
    struct LatestSubmission: Equatable {
        enum State: Equatable {
            case sending
            /// Standings per board (all time and this week).
            case ranked([BoardStanding])
            case failed(LeaderboardError)
        }
        let result: GameResult
        var state: State

        /// This week's standing (what Game over shows), if the server answered.
        var weekStanding: BoardStanding? {
            if case .ranked(let standings) = state { standings.first { $0.period == .week } } else { nil }
        }
    }

    /// A daily result sent to `daily-{n}-{lang}` and how it went (the Daily screen's rank row).
    enum DailyState: Equatable {
        case sending
        case ranked(LeaderboardStanding)
        case failed(LeaderboardError)
    }

    /// Whether boards can be shown at all (Firebase on or the DEBUG fake).
    var isAvailable: Bool { source != nil }
    private(set) var nickname: String?
    private(set) var latest: LatestSubmission?
    /// Daily submissions of this session, by day number.
    private(set) var daily: [Int: DailyState] = [:]
    /// Bumped after a submission or deletion, so an open board reloads.
    private(set) var revision = 0

    @ObservationIgnored private let source: (any LeaderboardSource)?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let analytics: (any AnalyticsService)?
    @ObservationIgnored private let isOnline: @MainActor () -> Bool
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored let policy: NicknamePolicy
    @ObservationIgnored private let log = Logger(subsystem: "com.seniuk.wordfinder", category: "leaderboard")

    /// How many rows a board shows.
    static let pageSize = 50

    enum Keys {
        /// The nickname the player picked (mirrors `players/{uid}.nickname`).
        static let nickname = "Leaderboard.Nickname"
        /// Set once the first-visit nickname picker was shown, so "Later" is respected.
        static let nicknamePrompted = "Leaderboard.NicknamePrompted"
    }

    init(source: (any LeaderboardSource)?,
         defaults: UserDefaults = .standard,
         analytics: (any AnalyticsService)? = nil,
         policy: NicknamePolicy = .standard,
         isOnline: @escaping @MainActor () -> Bool = { NetworkStatus.shared.isOnline },
         now: @escaping () -> Date = Date.init) {
        self.source = source
        self.defaults = defaults
        self.analytics = analytics
        self.policy = policy
        self.isOnline = isOnline
        self.now = now
        nickname = defaults.string(forKey: Keys.nickname).flatMap { $0.isEmpty ? nil : $0 }
    }

    /// First visit: the player has not picked a nickname yet (the board shows their generated handle until then).
    var needsNickname: Bool { isAvailable && nickname == nil }

    /// True once: on the first rating visit without a nickname (the picker opens by itself).
    func takeNicknamePrompt() -> Bool {
        guard needsNickname, !defaults.bool(forKey: Keys.nicknamePrompted) else { return false }
        defaults.set(true, forKey: Keys.nicknamePrompted)
        return true
    }

    // MARK: - Submitting

    /// After a timed game with at least one word: sends it in the background. Freeplay, score 0, Firebase off
    /// or offline: nothing happens. Never blocks the game; Game over reads `latest`.
    @discardableResult
    func submitIfEligible(_ result: GameResult, language: Language) -> Task<Void, Never>? {
        // Games extended with a "+30 s" video (Phase 8) are not rated: the server's time limits would refuse them.
        guard let source, let mode = LeaderboardMode(result.mode), result.score > 0, result.extraSeconds == 0 else { return nil }
        guard isOnline() else {
            log.info("Offline: result not submitted")
            return nil
        }
        let submission = ScoreSubmission(mode: mode, language: language, score: result.score,
                                         timeMs: max(result.elapsedSeconds, 1) * 1000,
                                         playedMs: max(result.playedSeconds ?? result.elapsedSeconds, 1) * 1000)
        latest = LatestSubmission(result: result, state: .sending)
        return Task {
            do {
                let standings = try await source.submit(submission)
                if latest?.result == result { latest?.state = .ranked(standings) }
                revision += 1
                analytics?.track(.scoreSubmitted(mode: mode, accepted: true))
            } catch {
                let failure = Self.leaderboardError(error)
                log.error("submitScore failed: \(String(describing: failure), privacy: .public)")
                if latest?.result == result { latest?.state = .failed(failure) }
                if case .refused = failure { analytics?.track(.scoreSubmitted(mode: mode, accepted: false)) }
            }
        }
    }

    /// After an on-time daily with at least one word: sends it to `daily-{n}-{lang}` (the language of its words)
    /// in the background.
    /// `playedSeconds`: the round without hint penalties. Archive plays, 0 words, Firebase off or offline: nothing is sent (never queued).
    @discardableResult
    func submitDaily(_ result: DailyResult, playedSeconds: Int? = nil) -> Task<Void, Never>? {
        guard let source, result.isOnTime, result.solved > 0 else { return nil }
        guard isOnline() else {
            log.info("Offline: daily result not submitted")
            return nil
        }
        let submission = DailySubmission(number: result.number, language: Language(rawValue: result.language) ?? .english,
                                         solved: result.solved, timeMs: max(result.seconds, 1) * 1000,
                                         playedMs: max(playedSeconds ?? result.seconds, 1) * 1000)
        daily[result.number] = .sending
        return Task {
            do {
                let standing = try await source.submitDaily(submission)
                daily[result.number] = .ranked(standing)
                revision += 1
                analytics?.track(.dailyScoreSubmitted(accepted: true))
            } catch {
                let failure = Self.leaderboardError(error)
                log.error("daily submitScore failed: \(String(describing: failure), privacy: .public)")
                daily[result.number] = .failed(failure)
                if case .refused = failure { analytics?.track(.dailyScoreSubmitted(accepted: false)) }
            }
        }
    }

    // MARK: - Boards

    /// The board of day `number` in `language` (`daily-{n}-{lang}`).
    func loadDailyPage(_ number: Int, language: Language) async throws -> LeaderboardPage {
        guard let source, isOnline() else { throw LeaderboardError.offline }
        do {
            return try await source.fetchDailyPage(boardId: LeaderboardBoard.dailyId(number, language: language),
                                                   limit: Self.pageSize)
        } catch {
            throw Self.leaderboardError(error)
        }
    }

    func loadPage(_ board: LeaderboardBoard) async throws -> LeaderboardPage {
        guard let source, isOnline() else { throw LeaderboardError.offline }
        do {
            return try await source.fetchPage(boardId: board.id(at: now()), limit: Self.pageSize)
        } catch {
            throw Self.leaderboardError(error)
        }
    }

    /// Picks up a nickname saved on another install of the same account (or after a reinstall).
    func refreshNickname() async {
        guard let source, nickname == nil, isOnline() else { return }
        if let stored = try? await source.fetchNickname(), policy.problem(stored) == nil {
            setLocalNickname(stored)
        }
    }

    // MARK: - Nickname

    /// Validates, then saves to `players/{uid}`. Returns the problem instead of saving a bad nickname.
    func saveNickname(_ raw: String) async throws -> NicknamePolicy.Problem? {
        let cleaned = NicknamePolicy.clean(raw)
        if let problem = policy.problem(cleaned) { return problem }
        guard let source, isOnline() else { throw LeaderboardError.offline }
        do {
            try await source.saveNickname(cleaned)
        } catch {
            throw Self.leaderboardError(error)
        }
        setLocalNickname(cleaned)
        revision += 1
        analytics?.track(.nicknameSet)
        return nil
    }

    private func setLocalNickname(_ value: String?) {
        nickname = value
        if let value { defaults.set(value, forKey: Keys.nickname) } else { defaults.removeObject(forKey: Keys.nickname) }
    }

    // MARK: - Deleting (App Store 5.1.1(v))

    /// Deletes `players/{uid}` and every entry through the `deletePlayerData` function, then forgets the nickname.
    func deleteMyData() async throws {
        guard let source, isOnline() else { throw LeaderboardError.offline }
        do {
            try await source.deleteMyData()
        } catch {
            throw Self.leaderboardError(error)
        }
        setLocalNickname(nil)
        latest = nil
        daily = [:]
        revision += 1
        analytics?.track(.ratingDataDeleted)
    }

    private static func leaderboardError(_ error: any Error) -> LeaderboardError {
        if let error = error as? LeaderboardError { return error }
        if let error = error as? URLError, [.notConnectedToInternet, .networkConnectionLost, .timedOut,
                                             .cannotConnectToHost, .dataNotAllowed].contains(error.code) {
            return .offline
        }
        return .failed(String(describing: error))
    }
}

/// Current reachability (one shared `NWPathMonitor`). Starts optimistic: the first path update follows at once.
@MainActor
final class NetworkStatus {
    static let shared = NetworkStatus()
    private(set) var isOnline = true
    private let monitor = NWPathMonitor()

    private init() {
        monitor.pathUpdateHandler = { path in
            let online = path.status == .satisfied
            Task { @MainActor in NetworkStatus.shared.isOnline = online }
        }
        monitor.start(queue: DispatchQueue(label: "com.seniuk.wordfinder.network"))
    }
}
