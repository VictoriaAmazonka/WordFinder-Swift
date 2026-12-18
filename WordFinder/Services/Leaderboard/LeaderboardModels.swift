import Foundation

// Global rating (Phase 6). Board ids are built the same way as in functions/src/boards.ts:
//   {mode}-{lang}-all  ·  {mode}-{lang}-week-YYYY-WW (ISO 8601 week, UTC)  ·  daily-{n}-{lang} (Phase 7)

/// Rated modes. Survival has boards in the scheme but stays "Soon" in the app, so it is not listed here yet.
nonisolated enum LeaderboardMode: String, CaseIterable, Hashable, Sendable {
    case timed2, timed5, timed10

    init?(_ mode: GameMode) {
        switch mode {
        case .timed(2): self = .timed2
        case .timed(5): self = .timed5
        case .timed(10): self = .timed10
        default: return nil
        }
    }

    var minutes: Int {
        switch self {
        case .timed2: 2
        case .timed5: 5
        case .timed10: 10
        }
    }

    var gameMode: GameMode { .timed(minutes: minutes) }
}

nonisolated enum LeaderboardPeriod: String, CaseIterable, Hashable, Sendable {
    case week
    case allTime = "all"
}

nonisolated extension Language {
    /// Board language code (`en`, `uk`), shared with the functions.
    var boardCode: String {
        switch self {
        case .english: "en"
        case .ukrainian: "uk"
        }
    }
}

nonisolated struct LeaderboardBoard: Hashable, Sendable {
    let mode: LeaderboardMode
    let language: Language
    let period: LeaderboardPeriod

    /// The board's Firestore id for the week that contains `date` (weekly boards).
    func id(at date: Date) -> String {
        switch period {
        case .allTime: "\(mode.rawValue)-\(language.boardCode)-all"
        case .week: "\(mode.rawValue)-\(language.boardCode)-\(Self.weekPeriod(date))"
        }
    }

    /// The Daily Challenge board of day `number` in one word language (ranked by words solved, then the fastest
    /// time). Each language has its own five words, so players are ranked only against the same words.
    static func dailyId(_ number: Int, language: Language) -> String { "daily-\(number)-\(language.boardCode)" }

    /// `week-YYYY-WW` with the ISO 8601 week-numbering year, in UTC (the functions use the same).
    static func weekPeriod(_ date: Date) -> String {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let parts = calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: date)
        return String(format: "week-%04d-%02d", parts.yearForWeekOfYear ?? 0, parts.weekOfYear ?? 0)
    }
}

/// One row on a board.
nonisolated struct LeaderboardRow: Hashable, Sendable, Identifiable {
    /// Player uid (or `seed_NNN`).
    let id: String
    let nickname: String
    let score: Int
    /// 1-based; ties share a rank.
    let rank: Int
    /// Daily boards: the result's time (they rank by `score`, then the shortest time).
    var timeMs: Int? = nil
}

/// The player's own place on a board ("You · #128 of 3,402").
nonisolated struct LeaderboardStanding: Hashable, Sendable {
    let score: Int
    let rank: Int
    let total: Int
    /// Daily boards: the player's time.
    var timeMs: Int? = nil
}

/// What the leaderboard screen shows for one board: the top rows, the board size and the player's place.
nonisolated struct LeaderboardPage: Hashable, Sendable {
    let rows: [LeaderboardRow]
    let total: Int
    /// `nil` when the player has no result on this board yet.
    let me: LeaderboardStanding?
}

/// A finished timed game, as sent to `submitScore`.
nonisolated struct ScoreSubmission: Hashable, Sendable {
    let mode: LeaderboardMode
    let language: Language
    let score: Int
    /// The game's clock, hint penalties included (the board's time).
    let timeMs: Int
    /// Time really played, without hint penalties (the server's rate limit).
    let playedMs: Int

    var payload: [String: Any] {
        ["mode": mode.rawValue, "lang": language.boardCode, "score": score, "timeMs": timeMs, "playedMs": playedMs]
    }
}

/// A finished Daily Challenge, as sent to `submitScore` (`mode: "daily"`). One result per player per day and language.
nonisolated struct DailySubmission: Hashable, Sendable {
    let number: Int
    let language: Language
    /// Words solved, 1–5.
    let solved: Int
    /// The daily clock, hint penalties included (the board's time).
    let timeMs: Int
    /// Time really played, without hint penalties (the server's rate limit).
    let playedMs: Int

    var boardId: String { LeaderboardBoard.dailyId(number, language: language) }

    var payload: [String: Any] {
        ["mode": "daily", "number": number, "lang": language.boardCode, "score": solved, "timeMs": timeMs,
         "playedMs": playedMs]
    }
}

/// `submitScore`'s answer per board (all time and this week).
nonisolated struct BoardStanding: Hashable, Sendable {
    let period: LeaderboardPeriod
    let standing: LeaderboardStanding
    /// This game improved the player's stored best on this board.
    let improved: Bool
}

nonisolated enum LeaderboardError: Error, Equatable, Sendable {
    /// No network (or Firebase off): nothing was sent.
    case offline
    /// Not signed in yet.
    case notSignedIn
    /// The server refused the result or request (`reason` from the function).
    case refused(String)
    case failed(String)
}

/// Where boards come from and where results go. Firebase in the app (`FirebaseLeaderboardSource`),
/// `DebugLeaderboardSource` for screenshots (DEBUG), fakes in tests.
nonisolated protocol LeaderboardSource: Sendable {
    /// Top `limit` rows and the player's own standing (Firestore `count()` for rank and size).
    func fetchPage(boardId: String, limit: Int) async throws -> LeaderboardPage
    /// The nickname stored in `players/{uid}` (`nil` if the player never picked one).
    func fetchNickname() async throws -> String?
    func saveNickname(_ nickname: String) async throws
    func submit(_ submission: ScoreSubmission) async throws -> [BoardStanding]
    /// Deletes `players/{uid}` and every entry (callable `deletePlayerData`).
    func deleteMyData() async throws
    /// Daily board `daily-{n}-{lang}` (`LeaderboardBoard.dailyId`): top `limit` by words solved, then time; the
    /// player's standing with their time.
    func fetchDailyPage(boardId: String, limit: Int) async throws -> LeaderboardPage
    /// Sends a daily result; the answer is the player's standing on `daily-{n}-{lang}` (their first result if they
    /// had one already).
    func submitDaily(_ submission: DailySubmission) async throws -> LeaderboardStanding
}

nonisolated extension LeaderboardSource {
    func fetchDailyPage(boardId: String, limit: Int) async throws -> LeaderboardPage {
        throw LeaderboardError.failed("daily boards not supported")
    }

    func submitDaily(_ submission: DailySubmission) async throws -> LeaderboardStanding {
        throw LeaderboardError.failed("daily boards not supported")
    }
}
