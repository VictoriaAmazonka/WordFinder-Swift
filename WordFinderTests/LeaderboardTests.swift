import Foundation
import Testing
@testable import WordFinder

/// Records calls and answers like the functions would. Thread-safe enough for these sequential tests.
final class FakeLeaderboardSource: LeaderboardSource, @unchecked Sendable {
    var submissions: [ScoreSubmission] = []
    var savedNicknames: [String] = []
    var deletions = 0
    var fetchedBoards: [String] = []
    var storedNickname: String?
    var submitError: (any Error)?
    var page = LeaderboardPage(rows: [], total: 0, me: nil)

    func fetchPage(boardId: String, limit: Int) async throws -> LeaderboardPage {
        fetchedBoards.append(boardId)
        return page
    }

    func fetchNickname() async throws -> String? { storedNickname }

    func saveNickname(_ nickname: String) async throws {
        savedNicknames.append(nickname)
        storedNickname = nickname
    }

    func submit(_ submission: ScoreSubmission) async throws -> [BoardStanding] {
        submissions.append(submission)
        if let submitError { throw submitError }
        let standing = LeaderboardStanding(score: submission.score, rank: 7, total: 150)
        return [BoardStanding(period: .allTime, standing: standing, improved: true),
                BoardStanding(period: .week, standing: LeaderboardStanding(score: submission.score, rank: 2, total: 41), improved: true)]
    }

    func deleteMyData() async throws {
        deletions += 1
        storedNickname = nil
    }

    var fetchedDailyBoards: [String] = []
    func fetchDailyPage(boardId: String, limit: Int) async throws -> LeaderboardPage {
        fetchedDailyBoards.append(boardId)
        return page
    }

    var dailySubmissions: [DailySubmission] = []
    func submitDaily(_ submission: DailySubmission) async throws -> LeaderboardStanding {
        dailySubmissions.append(submission)
        if let submitError { throw submitError }
        return LeaderboardStanding(score: submission.solved, rank: 3, total: 25, timeMs: submission.timeMs)
    }
}

/// Global rating (Phase 6): board ids, nickname rules, submitting, nickname, deleting, parsing the functions' answers.
@MainActor
struct LeaderboardTests {
    let defaults = UserDefaults(suiteName: "LeaderboardTests-\(UUID().uuidString)")!
    let source = FakeLeaderboardSource()
    let analytics = SpyAnalytics()
    let policy = NicknamePolicy.standard

    private func service(source: (any LeaderboardSource)? = nil, online: Bool = true) -> LeaderboardService {
        LeaderboardService(source: source ?? self.source, defaults: defaults, analytics: analytics, policy: policy,
                           isOnline: { online }, now: { Self.date("2026-12-13T10:00:00Z") })
    }

    private static func date(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso)! }

    private static func result(_ mode: GameMode, score: Int, elapsed: Int = 300) -> GameResult {
        GameResult(score: score, mode: mode, previousBest: nil, words: [], elapsedSeconds: elapsed)
    }

    // MARK: - Board ids (same as functions/src/boards.ts)

    @Test func weekIdsFollowISOWeeksInUTC() {
        #expect(LeaderboardBoard.weekPeriod(Self.date("2026-12-13T12:00:00Z")) == "week-2026-50")
        #expect(LeaderboardBoard.weekPeriod(Self.date("2027-01-01T00:00:00Z")) == "week-2026-53")
        #expect(LeaderboardBoard.weekPeriod(Self.date("2024-12-30T00:00:00Z")) == "week-2025-01")
        #expect(LeaderboardBoard.weekPeriod(Self.date("2021-01-03T23:59:59Z")) == "week-2020-53")
        #expect(LeaderboardBoard.weekPeriod(Self.date("2026-03-02T00:00:00Z")) == "week-2026-10")
    }

    @Test func boardIdsCombineModeLanguageAndPeriod() {
        let now = Self.date("2026-12-13T10:00:00Z")
        #expect(LeaderboardBoard(mode: .timed5, language: .ukrainian, period: .week).id(at: now) == "timed5-uk-week-2026-50")
        #expect(LeaderboardBoard(mode: .timed2, language: .english, period: .allTime).id(at: now) == "timed2-en-all")
    }

    @Test func onlyTimedModesAreRated() {
        #expect(LeaderboardMode(.timed(minutes: 2)) == .timed2)
        #expect(LeaderboardMode(.timed(minutes: 10)) == .timed10)
        #expect(LeaderboardMode(.timed(minutes: 3)) == nil)
        #expect(LeaderboardMode(.freeplay) == nil)
    }

    // MARK: - Nickname rules (same lists as the functions)

    @Test func nicknameFormat() {
        #expect(policy.problem("Owl") == nil)
        #expect(policy.problem("Тарас_42") == nil)
        #expect(policy.problem("Мар’яна") == nil)
        #expect(policy.problem("ab") == .tooShort)
        #expect(policy.problem(String(repeating: "A", count: 17)) == .tooLong)
        #expect(policy.problem("Owl🦉") == .characters)
        #expect(policy.problem("<b>Owl</b>") == .characters)
        #expect(policy.problem("12345") == .letters)
        #expect(NicknamePolicy.clean("  Quiet   Owl ") == "Quiet Owl")
    }

    @Test(arguments: ["fuck", "FuckYou", "f.u.c.k", "fuuuuck", "fu_ck99", "sh1tty", "BigAss", "Dick42",
                      "хуй", "Хуйло", "xуй", "пизда", "пiзда", "бля", "Сука7", "ебанат", "Їбанько", "мудак", "жид", "nаzi"])
    func profaneNicknamesAreRefused(_ name: String) {
        #expect(policy.isProfane(name))
        #expect(policy.problem(name) != nil)
    }

    @Test(arguments: ["Classic", "Assistant", "Grasshopper", "Dickens", "Peacock", "Cocktail", "Titan", "Sextant",
                      "Analyst", "Тарас", "Страх", "Небо", "Сукня", "Олена", "Лайнер", "QuietOtter42"])
    func innocentNicknamesStayAllowed(_ name: String) {
        #expect(!policy.isProfane(name))
    }

    @Test func suggestionsAreValidAndDistinct() {
        var rng = SystemRandomNumberGenerator()
        for ukrainian in [false, true] {
            let ideas = policy.suggestions(ukrainianNames: ukrainian, using: &rng)
            #expect(ideas.count == 3)
            #expect(Set(ideas).count == 3)
            #expect(ideas.allSatisfy { policy.problem($0) == nil })
        }
    }

    // MARK: - Submitting

    @Test func timedGameIsSubmittedWithItsPlayedTime() async {
        let service = service()
        var game = Self.result(.timed(minutes: 5), score: 12, elapsed: 290)
        game.playedSeconds = 271 // 19 s of hint penalties
        await service.submitIfEligible(game, language: .ukrainian)?.value
        #expect(source.submissions == [ScoreSubmission(mode: .timed5, language: .ukrainian, score: 12, timeMs: 290_000,
                                                        playedMs: 271_000)])
        #expect(source.submissions.first?.payload["lang"] as? String == "uk")
        #expect(source.submissions.first?.payload["playedMs"] as? Int == 271_000)
        #expect(service.latest?.weekStanding?.standing == LeaderboardStanding(score: 12, rank: 2, total: 41))
        #expect(service.revision == 1)
        #expect(analytics.events == [.scoreSubmitted(mode: .timed5, accepted: true)])
    }

    @Test func freeplayZeroScoresOfflineAndNoFirebaseSendNothing() {
        #expect(service().submitIfEligible(Self.result(.freeplay, score: 9), language: .english) == nil)
        #expect(service().submitIfEligible(Self.result(.timed(minutes: 2), score: 0), language: .english) == nil)
        #expect(service(online: false).submitIfEligible(Self.result(.timed(minutes: 2), score: 4), language: .english) == nil)
        let off = LeaderboardService(source: nil, defaults: defaults, isOnline: { true })
        #expect(!off.isAvailable)
        #expect(off.submitIfEligible(Self.result(.timed(minutes: 2), score: 4), language: .english) == nil)
        #expect(source.submissions.isEmpty)
    }

    @Test func refusedResultIsReportedNotRetried() async {
        source.submitError = LeaderboardError.refused("score-jump")
        let service = service()
        let game = Self.result(.timed(minutes: 2), score: 20, elapsed: 120)
        await service.submitIfEligible(game, language: .english)?.value
        #expect(service.latest?.state == .failed(.refused("score-jump")))
        #expect(source.submissions.count == 1)
        #expect(analytics.events == [.scoreSubmitted(mode: .timed2, accepted: false)])
    }

    @Test func networkFailureCountsAsOffline() async {
        source.submitError = URLError(.notConnectedToInternet)
        let service = service()
        await service.submitIfEligible(Self.result(.timed(minutes: 2), score: 3, elapsed: 120), language: .english)?.value
        #expect(service.latest?.state == .failed(.offline))
        #expect(analytics.events.isEmpty)
    }

    // MARK: - Boards

    @Test func loadPageAsksForThisWeeksBoard() async throws {
        source.page = LeaderboardPage(rows: [LeaderboardRow(id: "a", nickname: "Owl", score: 9, rank: 1)], total: 1, me: nil)
        let page = try await service().loadPage(LeaderboardBoard(mode: .timed10, language: .english, period: .week))
        #expect(page.rows.count == 1)
        #expect(source.fetchedBoards == ["timed10-en-week-2026-50"])
    }

    @Test func loadPageOfflineThrowsOffline() async {
        await #expect(throws: LeaderboardError.offline) {
            try await service(online: false).loadPage(LeaderboardBoard(mode: .timed5, language: .english, period: .allTime))
        }
        #expect(source.fetchedBoards.isEmpty)
    }

    // MARK: - Nickname

    @Test func nicknameIsCheckedThenSavedAndKept() async throws {
        let service = service()
        #expect(service.needsNickname)
        #expect(try await service.saveNickname("hi") == .tooShort)
        #expect(try await service.saveNickname("Хуйло") == .profane)
        #expect(source.savedNicknames.isEmpty)
        #expect(try await service.saveNickname("  Quiet   Owl ") == nil)
        #expect(source.savedNicknames == ["Quiet Owl"])
        #expect(service.nickname == "Quiet Owl")
        #expect(!service.needsNickname)
        #expect(LeaderboardService(source: source, defaults: defaults).nickname == "Quiet Owl", "survives a relaunch")
        #expect(analytics.events == [.nicknameSet])
    }

    @Test func firstVisitPromptsOnce() {
        let service = service()
        #expect(service.takeNicknamePrompt())
        #expect(!service.takeNicknamePrompt())
    }

    @Test func nicknameFromAnotherInstallIsPickedUp() async {
        source.storedNickname = "Тарас_42"
        let service = service()
        await service.refreshNickname()
        #expect(service.nickname == "Тарас_42")
    }

    // MARK: - Deleting (5.1.1(v))

    @Test func deletingClearsNicknameAndLatestResult() async throws {
        let service = service()
        _ = try await service.saveNickname("Quiet Owl")
        await service.submitIfEligible(Self.result(.timed(minutes: 5), score: 6, elapsed: 300), language: .english)?.value
        try await service.deleteMyData()
        #expect(source.deletions == 1)
        #expect(service.nickname == nil)
        #expect(service.latest == nil)
        #expect(defaults.string(forKey: LeaderboardService.Keys.nickname) == nil)
        #expect(analytics.events.last == .ratingDataDeleted)
    }

    @Test func deletingOfflineFailsAndKeepsTheNickname() async throws {
        defaults.set("Quiet Owl", forKey: LeaderboardService.Keys.nickname)
        let service = service(online: false)
        await #expect(throws: LeaderboardError.offline) { try await service.deleteMyData() }
        #expect(service.nickname == "Quiet Owl")
        #expect(source.deletions == 0)
    }

    // MARK: - Parsing the functions' answers

    @Test func tiedScoresShareARank() {
        let rows = FirebaseLeaderboardSource.rows([("a", "A", 9), ("b", "B", 8), ("c", "C", 8), ("d", "D", 5)])
        #expect(rows.map(\.rank) == [1, 2, 2, 4])
    }

    @Test func callableStandingsAreParsed() throws {
        let body = #"{"result":{"standings":[{"boardId":"timed5-en-all","period":"all","score":12,"improved":true,"rank":128,"total":3402},{"boardId":"timed5-en-week-2026-50","period":"week","score":12,"improved":false,"rank":12,"total":812}]}}"#
        let result = try FirebaseLeaderboardSource.callableResult(Data(body.utf8), statusCode: 200)
        let standings = FirebaseLeaderboardSource.standings(from: result)
        #expect(standings == [
            BoardStanding(period: .allTime, standing: LeaderboardStanding(score: 12, rank: 128, total: 3402), improved: true),
            BoardStanding(period: .week, standing: LeaderboardStanding(score: 12, rank: 12, total: 812), improved: false),
        ])
    }

    @Test func callableErrorsMapToLeaderboardErrors() {
        func error(_ status: String, _ code: Int) -> String {
            #"{"error":{"status":"\#(status)","message":"score-jump"}}"#
        }
        #expect(throws: LeaderboardError.refused("score-jump")) {
            try FirebaseLeaderboardSource.callableResult(Data(error("INVALID_ARGUMENT", 400).utf8), statusCode: 400)
        }
        #expect(throws: LeaderboardError.refused("score-jump")) {
            try FirebaseLeaderboardSource.callableResult(Data(error("RESOURCE_EXHAUSTED", 429).utf8), statusCode: 429)
        }
        #expect(throws: LeaderboardError.notSignedIn) {
            try FirebaseLeaderboardSource.callableResult(Data(error("UNAUTHENTICATED", 401).utf8), statusCode: 401)
        }
        #expect(throws: LeaderboardError.failed("HTTP 500")) {
            try FirebaseLeaderboardSource.callableResult(Data("oops".utf8), statusCode: 500)
        }
    }

    // MARK: - Analytics

    @Test func ratingEventsHaveSnakeCaseNamesAndNumbers() {
        let viewed = AnalyticsEvent.leaderboardViewed(mode: .timed10, period: .allTime, source: "game_over")
        #expect(viewed.name == "leaderboard_viewed")
        #expect(viewed.firebaseParameters == ["mode": .int(10), "period": .string("all"), "source": .string("game_over")])
        #expect(AnalyticsEvent.scoreSubmitted(mode: .timed2, accepted: false).firebaseParameters
            == ["mode": .int(2), "accepted": .int(0)])
        #expect(AnalyticsEvent.nicknameSet.name == "nickname_set")
        #expect(AnalyticsEvent.ratingDataDeleted.name == "rating_data_deleted")
    }
}
