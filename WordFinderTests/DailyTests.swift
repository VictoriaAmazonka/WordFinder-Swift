import Foundation
import Testing
@testable import WordFinder

/// A `daily/{n}` source that answers from a dictionary (or never, to test the timeout).
final class FakeDailySource: DailySource, @unchecked Sendable {
    var days: [Int: DailyDocument] = [:]
    var fetched: [Int] = []
    var delay: Duration?

    func fetchDay(_ number: Int) async throws -> DailyDocument? {
        fetched.append(number)
        if let delay { try await Task.sleep(for: delay) }
        return days[number]
    }
}

final class FakeReminders: ReminderScheduling {
    var status: ReminderAuthorization = .notDetermined
    var grant = true
    var requests = 0
    var scheduled: [PlannedReminder] = []

    func authorizationStatus() async -> ReminderAuthorization { status }
    func requestAuthorization() async -> Bool {
        requests += 1
        status = grant ? .authorized : .denied
        return grant
    }
    func replace(with plan: [PlannedReminder]) async { scheduled = plan }
}

/// Daily Challenge (Phase 7): the shared pick, seeded grids, streaks and freezes, results, reminders, the daily board.
@MainActor
struct DailyTests {
    let folder: URL
    let defaults: UserDefaults
    let repository: GameRepository
    let analytics = SpyAnalytics()
    var calendar: Calendar

    init() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("DailyTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defaults = UserDefaults(suiteName: "DailyTests-\(UUID().uuidString)")!
        let bundled = Bundle.main.url(forResource: "Words", withExtension: "db")!
        let outcome = try DatabaseBootstrap.open(directory: folder, bundledDatabase: bundled, defaults: defaults,
                                                 contentVersion: "20000")
        repository = GameRepository(database: outcome.database) { .english }
        calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Kyiv")!
        calendar.locale = Locale(identifier: "en_US")
    }

    private func date(_ number: Int, hour: Int = 12) -> Date {
        DailyCalendar.date(for: number, calendar: calendar).addingTimeInterval(TimeInterval(hour * 3600))
    }

    private func service(day: Int, hour: Int = 12, source: (any DailySource)? = nil, isPro: Bool = false,
                         reminders: (any ReminderScheduling)? = nil) -> DailyService {
        let repository = repository
        return DailyService(defaults: defaults, source: source, repository: { repository }, isPro: { isPro },
                            analytics: analytics, reminders: reminders, calendar: calendar,
                            now: { [calendar] in DailyCalendar.date(for: day, calendar: calendar).addingTimeInterval(TimeInterval(hour * 3600)) })
    }

    // MARK: - Calendar and the shared pick

    @Test func dayNumbersStartOnFirstDecember2026() {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let first = utc.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 23, minute: 59))!
        #expect(DailyCalendar.number(for: first, calendar: utc) == 1)
        #expect(DailyCalendar.number(for: first.addingTimeInterval(120), calendar: utc) == 2)
        #expect(DailyCalendar.number(for: utc.date(from: DateComponents(year: 2026, month: 12, day: 13))!, calendar: utc) == 13)
        #expect(DailyCalendar.number(for: DailyCalendar.date(for: 300, calendar: calendar), calendar: calendar) == 300)
    }

    /// Same answers as `wordgen daily` (vectors from the real CSVs: phase7-daily-vectors.json).
    @Test func pickMatchesWordgenVectors() {
        let vectors: [Language: (pool: Int, days: [Int: ([Int], UInt32)])] = [
            .english: (1324, [1: ([4607, 2309, 4615, 253, 624], 2_433_363_436),
                              2: ([3940, 172, 166, 4111, 4343], 2_539_140_574),
                              13: ([1434, 403, 4344, 1325, 1305], 3_301_586_871),
                              300: ([3815, 4604, 126, 1032, 4330], 800_410_708)]),
            .ukrainian: (1338, [1: ([3918, 1506, 59, 172, 4548], 2_433_363_436),
                                2: ([1323, 4516, 4048, 4522, 61], 2_539_140_574),
                                13: ([4440, 4349, 4012, 1524, 578], 3_301_586_871),
                                300: ([2812, 2739, 278, 1628, 3626], 800_410_708)]),
        ]
        for (language, vector) in vectors {
            let pool = repository.dailyPoolIds(language: language)
            #expect(pool.count == vector.pool)
            let order = DailyPicker.shuffled(pool: pool, language: language)
            for (day, expected) in vector.days {
                #expect(DailyPicker.ids(day: day, shuffled: order) == expected.0, "\(language) day \(day)")
                #expect(DailyPicker.seed(day: day) == expected.1)
            }
        }
    }

    @Test func consecutiveDaysDontRepeatWordsUntilThePoolRunsOut() {
        let order = DailyPicker.shuffled(pool: repository.dailyPoolIds(language: .english), language: .english)
        let days = order.count / DailyPicker.wordsPerDay
        let ids = (1...days).flatMap { DailyPicker.ids(day: $0, shuffled: order) }
        #expect(Set(ids).count == ids.count)
    }

    @Test func dailyPoolWordsFitTheBoard() {
        for language in Language.allCases {
            let words = repository.liveWords(ids: repository.dailyPoolIds(language: language), language: language)
            #expect(words.count >= 300)
            #expect(words.allSatisfy { (4...8).contains($0.word.count) && $0.isPro })
        }
    }

    // MARK: - Same doc, same grids

    /// Two devices with the same daily doc build identical boards and deal identical words.
    @Test func twoEnginesWithTheSameDailyDocMatch() async throws {
        let document = DailyDocument(number: 13, seed: 3_301_586_871, words: [.english: [1434, 403, 4344, 1325, 1305]])
        func play() async throws -> (words: [String], boards: [[String]], paths: [[Int]]) {
            // Separate services and engines, as on two phones.
            let defaults = UserDefaults(suiteName: "DailyTests-device-\(UUID().uuidString)")!
            let source = FakeDailySource()
            source.days[13] = document
            let repository = repository
            let service = DailyService(defaults: defaults, source: source, repository: { repository }, isPro: { false })
            let daily = try #require(await service.puzzle(13, language: .english))
            #expect(daily.source == .published)
            let engine = GameEngine(data: FakeData(["noise"]), hints: HintPolicy(defaults: defaults, isPro: { true }),
                                    timer: GameTimer(tickInterval: .seconds(3600)), isPro: { true }, daily: daily)
            engine.start(mode: .daily(number: 13))
            var words: [String] = [], boards: [[String]] = [], paths: [[Int]] = []
            while !engine.isOver {
                words.append(engine.guessWord.word)
                boards.append(engine.tiles.map(\.letter))
                paths.append(engine.answerPath)
                engine.selectPath(engine.answerPath)
            }
            #expect(engine.result?.score == 5)
            return (words, boards, paths)
        }
        let first = try await play()
        let second = try await play()
        #expect(first.words.count == 5)
        #expect(first.words == second.words)
        #expect(first.boards == second.boards)
        #expect(first.paths == second.paths)
        #expect(first.boards.allSatisfy { $0.count == 25 })
        // A different seed gives different boards.
        let other = DailyPuzzle(number: 13, language: .english, seed: 1,
                                words: repository.liveWords(ids: document.words[.english]!, language: .english), source: .published)
        let sameSeed = DailyPuzzle(number: 13, language: .english, seed: document.seed, words: other.words, source: .published)
        #expect((0..<5).contains { other.board(at: $0).map(\.character) != sameSeed.board(at: $0).map(\.character) })
    }

    @Test func dailyEngineCountsUpAddsHintPenaltiesAndNeverSavesScores() throws {
        let words = ["level", "beat", "song", "river", "stone"].enumerated().map {
            GameWord(id: $0.offset + 1, word: $0.element, description: "clue")
        }
        let puzzle = DailyPuzzle(number: 3, language: .english, seed: 42, words: words, source: .bundled)
        let data = FakeData(["noise"])
        let timer = GameTimer(tickInterval: .seconds(3600))
        let engine = GameEngine(data: data, hints: HintPolicy(defaults: defaults, isPro: { true }), timer: timer,
                                isPro: { true }, daily: puzzle)
        var events: [GameEvent] = []
        engine.onEvent = { events.append($0) }
        engine.start(mode: .daily(number: 3))
        #expect(engine.gridSize == 5)
        engine.hint()
        #expect(events.contains(.penalty(seconds: 3)))
        timer.tick(); timer.tick()
        #expect(engine.dailyClockSeconds == 5)
        engine.selectPath(engine.answerPath) // word 1, with a hint
        engine.skipWord()                     // word 2, missed
        engine.selectPath(engine.answerPath) // word 3
        #expect(engine.dailyWordIndex == 3)
        engine.endGame()                      // leaves with words 4 and 5 untouched
        let result = try #require(engine.result)
        #expect(result.score == 2)
        #expect(result.elapsedSeconds == 5)
        #expect(result.playedSeconds == 2)
        #expect(result.previousBest == nil)
        #expect(data.scores.isEmpty)
        #expect(data.played.isEmpty)
        let daily = DailyResult(number: 3, language: .english, result: result, finishedAt: .now, isOnTime: true)
        #expect(daily.marks == [.hinted, .missed, .solved, .missed, .missed])
        #expect(daily.solved == 2)
    }

    // MARK: - Puzzles: published, cached, fallback

    @Test func publishedDayIsUsedAndCached() async {
        let source = FakeDailySource()
        source.days[13] = DailyDocument(number: 13, seed: 7, words: [.english: [1434, 403, 4344, 1325, 1305],
                                                                      .ukrainian: [4440, 4349, 4012, 1524, 578]])
        let service = service(day: 13, source: source)
        let puzzle = await service.puzzle(13, language: .english)
        #expect(puzzle?.source == .published)
        #expect(puzzle?.seed == 7)
        #expect(puzzle?.words.map(\.id) == [1434, 403, 4344, 1325, 1305])
        let uk = await service.puzzle(13, language: .ukrainian)
        #expect(uk?.words.map(\.id) == [4440, 4349, 4012, 1524, 578])
        #expect(source.fetched == [13]) // the second read came from the cache
    }

    @Test func unpublishedUnknownOrSlowDaysFallBackToTheBundledPick() async {
        let source = FakeDailySource()
        source.days[14] = DailyDocument(number: 14, seed: 7, words: [.english: [999_999, 403, 4344, 1325, 1305]])
        let service = service(day: 14, source: source)
        let unknown = await service.puzzle(14, language: .english)
        #expect(unknown?.source == .bundled)
        #expect(unknown?.seed == DailyPicker.seed(day: 14))
        let missing = await service.puzzle(15, language: .english)
        #expect(missing?.source == .bundled)
        let offline = await DailyService(defaults: defaults, source: nil, repository: { [repository] in repository },
                                         isPro: { false }).puzzle(15, language: .english)
        #expect(offline?.words == missing?.words)
    }

    @Test func documentParsing() {
        let fields: [String: Any] = ["number": NSNumber(value: 13), "seed": NSNumber(value: 3_301_586_871 as Int64),
                                     "grid": NSNumber(value: 5), "date": "2026-12-13",
                                     "words": ["en": [1, 2, 3, 4, 5].map { NSNumber(value: $0) }, "uk": [1, 2]]]
        let document = DailyDocument(fields: fields)
        #expect(document?.number == 13)
        #expect(document?.seed == 3_301_586_871)
        #expect(document?.words[.english] == [1, 2, 3, 4, 5])
        #expect(document?.words[.ukrainian] == nil) // not five ids
        #expect(DailyDocument(fields: ["number": 13, "seed": -1, "words": ["en": [1, 2, 3, 4, 5]]]) == nil)
        #expect(DailyDocument(fields: ["number": 13, "seed": 1, "grid": 6, "words": ["en": [1, 2, 3, 4, 5]]]) == nil)
    }

    // MARK: - Streaks and freezes

    @Test func streakCountsOnTimeDaysAndBridgesFrozenOnes() {
        #expect(DailyStreak.current(today: 10, completed: [7, 8, 9], frozen: []) == 3) // today not played yet
        #expect(DailyStreak.current(today: 10, completed: [7, 8, 9, 10], frozen: []) == 4)
        #expect(DailyStreak.current(today: 10, completed: [7, 9, 10], frozen: [8]) == 3)
        #expect(DailyStreak.current(today: 10, completed: [7, 8], frozen: []) == 0) // yesterday missed
    }

    @Test func freezeIsOneMissedDayAWeek() {
        let week: (Int) -> Int = { ($0 - 1) / 7 }
        #expect(DailyStreak.freezeDay(today: 10, completed: [7, 8], frozen: [], weekOf: week) == 9)
        #expect(DailyStreak.freezeDay(today: 10, completed: [7, 8, 9], frozen: [], weekOf: week) == nil) // not missed
        #expect(DailyStreak.freezeDay(today: 10, completed: [], frozen: [], weekOf: week) == nil)         // no streak
        #expect(DailyStreak.freezeDay(today: 12, completed: [9, 10], frozen: [8], weekOf: week) == nil)   // week used
        #expect(DailyStreak.freezeDay(today: 11, completed: [7, 8], frozen: [], weekOf: week) == nil)     // two days missed
    }

    @Test func premiumFreezeIsAppliedFreePlayersLoseTheStreak() {
        // Days 9 and 10 played on time, day 11 missed.
        let onTime = [9, 10].map { DailyResult(number: $0, language: .english, marks: [.solved], seconds: 60,
                                                finishedAt: date($0), isOnTime: true) }
        defaults.set(try? JSONEncoder().encode(Dictionary(uniqueKeysWithValues: onTime.map { (String($0.number), $0) })),
                     forKey: DailyService.Keys.results)
        let free = service(day: 12)
        free.refreshDay()
        #expect(free.streak == 0)
        let premium = service(day: 12, isPro: true)
        premium.refreshDay()
        #expect(premium.frozen == [11])
        #expect(premium.streak == 2)
        #expect(analytics.events.contains(.streakFreezeUsed(number: 11)))
    }

    // MARK: - Results

    @Test func recordKeepsTheFirstOnTimeResultAndMarksArchivePlays() {
        let service = service(day: 20)
        let puzzle = DailyPuzzle(number: 20, language: .ukrainian, seed: 1, words: [], source: .bundled)
        let round = GameResult(score: 4, mode: .daily(number: 20), previousBest: nil,
                               words: [RoundWord(word: "a", hintsUsed: 0, isSolved: true),
                                       RoundWord(word: "b", hintsUsed: 1, isSolved: true),
                                       RoundWord(word: "c", hintsUsed: 0, isSolved: false),
                                       RoundWord(word: "d", hintsUsed: 0, isSolved: true),
                                       RoundWord(word: "e", hintsUsed: 0, isSolved: true)], elapsedSeconds: 102)
        let first = service.record(round, puzzle: puzzle, leaderboard: nil)
        #expect(first.isOnTime)
        #expect(first.marks == [.solved, .hinted, .missed, .solved, .solved])
        #expect(service.pendingCelebration == 20)
        #expect(service.streak == 1)
        let again = service.record(GameResult(score: 5, mode: .daily(number: 20), previousBest: nil, elapsedSeconds: 50),
                                   puzzle: puzzle, leaderboard: nil)
        #expect(again == first)
        #expect(service.boardLanguage(for: 20, current: .english) == .ukrainian, "the board of the words played")
        #expect(service.boardLanguage(for: 21, current: .english) == .english, "not played: the current language")
        let archive = service.record(round, puzzle: DailyPuzzle(number: 15, language: .english, seed: 1, words: [],
                                                                source: .bundled), leaderboard: nil)
        #expect(!archive.isOnTime)
        #expect(service.streak == 1)
        // Stored under the new keys and read back by a new service.
        let reloaded = self.service(day: 20)
        #expect(reloaded.results[20] == first)
        #expect(reloaded.results[15]?.isOnTime == false)
        #expect(reloaded.archiveDays.first == 19)
    }

    @Test func weekStartsOnMondayWithStates() {
        // 2026-12-13 (#13) is a Sunday: the week is #7 (Mon) … #13 (Sun).
        let onTime = [8, 9, 10, 12].map { DailyResult(number: $0, language: .english, marks: [.solved], seconds: 60,
                                                       finishedAt: date($0), isOnTime: true) }
        defaults.set(try? JSONEncoder().encode(Dictionary(uniqueKeysWithValues: onTime.map { (String($0.number), $0) })),
                     forKey: DailyService.Keys.results)
        defaults.set([11], forKey: DailyService.Keys.frozen)
        let week = service(day: 13).week()
        #expect(week.map(\.number) == Array(7...13))
        #expect(week.map(\.state) == [.missed, .done, .done, .done, .frozen, .done, .today])
        #expect(week.first?.letter == "M")
    }

    // MARK: - Share text and summary

    @Test func shareTextHasNoSpoilers() {
        let result = DailyResult(number: 13, language: .english, marks: [.solved, .solved, .hinted, .solved, .missed],
                                 seconds: 102, finishedAt: .now, isOnTime: true)
        let summary = DailySummary(result: result, streak: 8, date: .now)
        #expect(summary.time == "1:42")
        #expect(summary.shareText.contains("#13"))
        #expect(summary.shareText.contains("4/5"))
        #expect(summary.shareText.contains("🟩🟩🟦🟩⬜"))
        #expect(DailySummary.clock(5) == "0:05")
        #expect(DailySummary.clock(3_725) == "62:05")
    }

    @Test func pluralForms() {
        #expect(L10n.pluralForm(1, languageCode: "en") == .one)
        #expect(L10n.pluralForm(2, languageCode: "en") == .many)
        #expect(L10n.pluralForm(1, languageCode: "uk") == .one)
        #expect(L10n.pluralForm(21, languageCode: "uk") == .one)
        #expect(L10n.pluralForm(11, languageCode: "uk") == .many)
        #expect(L10n.pluralForm(3, languageCode: "uk") == .few)
        #expect(L10n.pluralForm(13, languageCode: "uk") == .many)
        #expect(L10n.pluralForm(24, languageCode: "uk") == .few)
        #expect(L10n.pluralForm(8, languageCode: "uk") == .many)
    }

    // MARK: - Reminders

    @Test func reminderPlanReadyEveryMorningStreakInTheEvening() {
        let morning = date(13, hour: 10)
        let open = DailyReminderPlan.make(now: morning, calendar: calendar, isTodayDone: false, streak: 4)
        #expect(open.map(\.kind) == [.ready, .streak])
        #expect(open[0].repeats && open[0].components.hour == 9)
        #expect(open[1].components.day == calendar.component(.day, from: morning))
        #expect(open[1].components.hour == 20)
        let done = DailyReminderPlan.make(now: morning, calendar: calendar, isTodayDone: true, streak: 5)
        #expect(done[1].components.day == calendar.component(.day, from: date(14)))
        let late = DailyReminderPlan.make(now: date(13, hour: 21), calendar: calendar, isTodayDone: false, streak: 4)
        #expect(late.map(\.kind) == [.ready]) // tonight's reminder time has passed
        #expect(DailyReminderPlan.make(now: morning, calendar: calendar, isTodayDone: false, streak: 0).count == 1)
    }

    @Test func permissionIsAskedAfterTheSecondDailyAndTheSettingControlsReminders() async {
        let reminders = FakeReminders()
        let service = service(day: 13, reminders: reminders)
        let words = Array(repeating: RoundWord(word: "x", hintsUsed: 0, isSolved: true), count: 5)
        service.record(GameResult(score: 5, mode: .daily(number: 13), previousBest: nil, words: words, elapsedSeconds: 80),
                       puzzle: DailyPuzzle(number: 13, language: .english, seed: 1, words: [], source: .bundled),
                       leaderboard: nil)
        await service.updateReminders()
        #expect(reminders.requests == 0)
        #expect(reminders.scheduled.isEmpty)
        service.record(GameResult(score: 5, mode: .daily(number: 12), previousBest: nil, words: words, elapsedSeconds: 80),
                       puzzle: DailyPuzzle(number: 12, language: .english, seed: 1, words: [], source: .bundled),
                       leaderboard: nil)
        try? await Task.sleep(for: .milliseconds(200))
        #expect(reminders.requests == 1)
        #expect(reminders.scheduled.map(\.kind) == [.ready, .streak])
        service.isReminderOn = false
        await service.updateReminders()
        #expect(reminders.scheduled.isEmpty)
        #expect(defaults.object(forKey: DailyService.Keys.reminder) as? Bool == false)
    }

    // MARK: - Daily board

    @Test func dailyResultsGoToTheDailyBoardOnlyOnTime() async {
        let source = FakeLeaderboardSource()
        let leaderboard = LeaderboardService(source: source, defaults: defaults, analytics: analytics, isOnline: { true })
        let onTime = DailyResult(number: 13, language: .ukrainian, marks: [.solved, .hinted, .solved, .solved, .missed],
                                 seconds: 102, finishedAt: .now, isOnTime: true)
        await leaderboard.submitDaily(onTime, playedSeconds: 94)?.value
        #expect(source.dailySubmissions == [DailySubmission(number: 13, language: .ukrainian, solved: 4, timeMs: 102_000,
                                                             playedMs: 94_000)])
        #expect(source.dailySubmissions.first?.payload["mode"] as? String == "daily")
        #expect(leaderboard.daily[13] == .ranked(LeaderboardStanding(score: 4, rank: 3, total: 25, timeMs: 102_000)))
        let archive = DailyResult(number: 12, language: .english, marks: [.solved], seconds: 60, finishedAt: .now, isOnTime: false)
        #expect(leaderboard.submitDaily(archive) == nil)
        let empty = DailyResult(number: 13, language: .english, marks: [], seconds: 60, finishedAt: .now, isOnTime: true)
        #expect(leaderboard.submitDaily(empty) == nil)
        #expect(LeaderboardBoard.dailyId(13, language: .english) == "daily-13-en")
        #expect(LeaderboardBoard.dailyId(13, language: .ukrainian) == "daily-13-uk")
        #expect(source.dailySubmissions.first?.boardId == "daily-13-uk")
    }

    @Test func eachLanguageHasItsOwnDailyBoard() async throws {
        let source = FakeLeaderboardSource()
        let leaderboard = LeaderboardService(source: source, defaults: defaults, analytics: analytics, isOnline: { true })
        _ = try await leaderboard.loadDailyPage(13, language: .english)
        _ = try await leaderboard.loadDailyPage(13, language: .ukrainian)
        #expect(source.fetchedDailyBoards == ["daily-13-en", "daily-13-uk"])
        let english = DailyResult(number: 14, language: .english, marks: [.solved, .solved], seconds: 40,
                                  finishedAt: .now, isOnTime: true)
        await leaderboard.submitDaily(english)?.value
        #expect(source.dailySubmissions.map(\.boardId) == ["daily-14-en"])
        #expect(source.dailySubmissions.first?.payload["lang"] as? String == "en")
    }

    @Test func dailyRowsRankByWordsThenTime() {
        let rows = FirebaseLeaderboardSource.dailyRows([("a", "A", 5, 80_000), ("b", "B", 5, 80_000), ("c", "C", 5, 95_000),
                                                        ("d", "D", 4, 60_000)])
        #expect(rows.map(\.rank) == [1, 1, 3, 4])
        #expect(rows.first?.timeMs == 80_000)
        let answer: [String: Any] = ["standings": [["boardId": "daily-13-uk", "period": "daily", "score": 4, "timeMs": 102_000,
                                                    "improved": true, "rank": 12, "total": 340]]]
        #expect(FirebaseLeaderboardSource.dailyStanding(from: answer)
                == LeaderboardStanding(score: 4, rank: 12, total: 340, timeMs: 102_000))
    }
}
