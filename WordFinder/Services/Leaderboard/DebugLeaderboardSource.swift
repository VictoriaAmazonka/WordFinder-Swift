#if DEBUG
import Foundation

/// DEBUG-only fake boards for screenshots without Firebase (`-wfScreen leaderboard`, or `-wfFakeLeaderboard YES`
/// with Firebase on). Deterministic: scores follow the seed distribution; the player has the median + 1 word.
nonisolated final class DebugLeaderboardSource: LeaderboardSource, @unchecked Sendable {
    private let lock = NSLock()
    private var nickname: String?
    private let handles = NicknamePolicy.standard.handles

    @MainActor static var isRequested: Bool {
        UserDefaults.standard.bool(forKey: "wfFakeLeaderboard") || DebugLaunch.screen == .leaderboard
            || DebugLaunch.screen == .daily
    }

    func fetchPage(boardId: String, limit: Int) async throws -> LeaderboardPage {
        try await Task.sleep(for: .milliseconds(350))
        let isUkrainian = boardId.contains("-uk-")
        let mode = LeaderboardMode.allCases.first { boardId.hasPrefix($0.rawValue + "-") } ?? .timed5
        let total = boardId.contains("-week-") ? 812 : 3402
        var generator = SeededGenerator(seed: UInt64(truncatingIfNeeded: boardId.hashValueStable))
        // Same shape as the seeds (functions/seed-config.json): log-normal truncated at the 90th percentile, so the
        // top score is the cap (7 / 14 / 26) and row i sits at the (i+1)/total share of that truncated curve.
        let rows = (0..<limit).map { index -> (id: String, nickname: String, score: Int) in
            (id: "fake_\(index)", nickname: name(index, isUkrainian: isUkrainian, using: &generator),
             score: Self.score(mode, rankShare: 0.1 + 0.9 * Double(index + 1) / Double(total)))
        }
        let mine = Self.median(mode) + 1
        return LeaderboardPage(rows: FirebaseLeaderboardSource.rows(rows), total: total,
                               me: LeaderboardStanding(score: mine, rank: Self.rank(mode, score: mine, total: total), total: total))
    }

    func fetchNickname() async throws -> String? { lock.withLock { nickname } }

    func saveNickname(_ nickname: String) async throws {
        try await Task.sleep(for: .milliseconds(250))
        lock.withLock { self.nickname = nickname }
    }

    func submit(_ submission: ScoreSubmission) async throws -> [BoardStanding] {
        try await Task.sleep(for: .milliseconds(600))
        let score = submission.score, mode = submission.mode
        return [
            BoardStanding(period: .allTime, standing: LeaderboardStanding(score: score, rank: Self.rank(mode, score: score, total: 3402), total: 3402), improved: true),
            BoardStanding(period: .week, standing: LeaderboardStanding(score: score, rank: Self.rank(mode, score: score, total: 812), total: 812), improved: true),
        ]
    }

    /// Daily boards: 340 players, mostly 5/5, times log-normal around 2:30 (like the daily seeds); the player has
    /// the DEBUG result (4/5 in 1:42).
    func fetchDailyPage(boardId: String, limit: Int) async throws -> LeaderboardPage {
        try await Task.sleep(for: .milliseconds(350))
        let total = 340
        let isUkrainianBoard = boardId.hasSuffix("-uk")
        let seed = boardId.unicodeScalars.reduce(UInt64(0)) { $0 &* 31 &+ UInt64($1.value) }
        var generator = SeededGenerator(seed: seed &* 0x9E37)
        let rows = (0..<limit).map { index -> (id: String, nickname: String, score: Int, timeMs: Int) in
            let share = Double(index + 1) / Double(total)
            let seconds = 150 * exp(0.4 * Self.normalQuantile(0.1 + 0.9 * share) * -1)
            return (id: "fake_\(index)", nickname: name(index, isUkrainian: isUkrainianBoard, using: &generator),
                    score: 5, timeMs: Int(seconds.rounded()) * 1000)
        }.sorted { $0.timeMs < $1.timeMs }
        return LeaderboardPage(rows: FirebaseLeaderboardSource.dailyRows(rows), total: total,
                               me: LeaderboardStanding(score: 4, rank: 212, total: total, timeMs: 102_000))
    }

    func submitDaily(_ submission: DailySubmission) async throws -> LeaderboardStanding {
        try await Task.sleep(for: .milliseconds(600))
        let rank = submission.solved == 5 ? max(1, submission.timeMs / 1000 - 40) : 200 + (5 - submission.solved) * 40
        return LeaderboardStanding(score: submission.solved, rank: min(rank, 340), total: 340, timeMs: submission.timeMs)
    }

    func deleteMyData() async throws {
        try await Task.sleep(for: .milliseconds(400))
        lock.withLock { nickname = nil }
    }

    // MARK: - Seed-like scores (median 4 / 8 / 15, sigma 0.45, as in functions/seed-config.json)

    private static let sigma = 0.45

    private static func median(_ mode: LeaderboardMode) -> Int {
        switch mode {
        case .timed2: 4
        case .timed5: 8
        case .timed10: 15
        }
    }

    /// Score at the top `rankShare` of players (0.1 = the 90th percentile, the seed cap).
    private static func score(_ mode: LeaderboardMode, rankShare: Double) -> Int {
        // Inverse of the normal CDF by bisection (no erfinv in Foundation); plenty for screenshots.
        var low = -6.0, high = 6.0
        for _ in 0..<60 {
            let mid = (low + high) / 2
            if 0.5 * erfc(mid / 2.0.squareRoot()) > rankShare { low = mid } else { high = mid }
        }
        return max(1, Int(floor(Double(median(mode)) * exp(sigma * low))))
    }

    /// z with P(Z > z) = share, by bisection.
    private static func normalQuantile(_ share: Double) -> Double {
        var low = -6.0, high = 6.0
        for _ in 0..<60 {
            let mid = (low + high) / 2
            if 0.5 * erfc(mid / 2.0.squareRoot()) > share { low = mid } else { high = mid }
        }
        return low
    }

    /// Place of `score` among `total` seed-like players: 1 + the share that scored more (truncated at the 90th percentile).
    private static func rank(_ mode: LeaderboardMode, score: Int, total: Int) -> Int {
        let z = log((Double(score) + 0.5) / Double(median(mode))) / sigma
        let above = max(0, 0.5 * erfc(z / 2.0.squareRoot()) - 0.1) / 0.9
        return 1 + Int(Double(total) * above)
    }

    private func name(_ index: Int, isUkrainian: Bool, using generator: inout SeededGenerator) -> String {
        let number = Int.random(in: 1...99, using: &generator)
        if isUkrainian, index.isMultiple(of: 2), let name = handles.namesUk.randomElement(using: &generator) {
            return "\(name)\(number)"
        }
        guard let adjective = handles.adjectives.randomElement(using: &generator),
              let noun = handles.nouns.randomElement(using: &generator) else { return "Player\(number)" }
        return "\(adjective)\(noun)\(number)"
    }
}

private nonisolated struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed == 0 ? 0x9E3779B97F4A7C15 : seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

private nonisolated extension String {
    /// `hashValue` changes per launch; screenshots need the same rows every time.
    var hashValueStable: Int {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in utf8 { hash = (hash ^ UInt64(byte)) &* 0x100000001b3 }
        return Int(truncatingIfNeeded: hash)
    }
}
#endif
