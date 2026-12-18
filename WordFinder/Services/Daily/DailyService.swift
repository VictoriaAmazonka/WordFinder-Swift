import Foundation
import Observation
import os

/// Where published days come from: `daily/{n}` in Firestore (`FirebaseDailySource`), fakes in tests.
nonisolated protocol DailySource: Sendable {
    /// The published doc of day `number`, or `nil` if that day isn't published.
    func fetchDay(_ number: Int) async throws -> DailyDocument?
}

/// Daily Challenge (Phase 7): today's puzzle (published doc or the bundled fallback), this device's results,
/// the streak and its Premium freeze, the share card data, and the reminders. Results are local only
/// (`UserDefaults` keys in `Keys`); the daily board gets on-time results through `LeaderboardService`.
@Observable
@MainActor
final class DailyService {
    /// Stored `UserDefaults` keys (new in 2.3): never rename them.
    enum Keys {
        /// JSON `[String(n): DailyResult]`: every finished daily (on its day or from the archive).
        static let results = "Daily.Results"
        /// `[Int]`: days bridged by a streak freeze (Premium, one a week).
        static let frozen = "Daily.Frozen"
        /// JSON `[String(n): CachedDay]`: published docs seen, so a day replays the same offline (last 60 days).
        static let published = "Daily.Published"
        /// Me → Daily reminder (default on; nothing is scheduled without notification permission).
        static let reminder = "Daily.Reminder"
        /// Set once the notification permission was asked (after the 2nd finished daily).
        static let permissionAsked = "Daily.PermissionAsked"
    }

    /// Ask for notification permission after this many finished dailies.
    static let permissionAfterDailies = 2
    /// How long to wait for `daily/{n}` before using the bundled pick.
    static let fetchTimeout: Duration = .seconds(4)

    private(set) var results: [Int: DailyResult] = [:]
    private(set) var frozen: Set<Int> = []
    /// Today's puzzle number; refreshed on `refreshDay()` (app foreground, Daily screen).
    private(set) var today: Int
    /// A day dot to celebrate on the Daily screen (ring burst), set when a day was just finished.
    var pendingCelebration: Int?
    var isReminderOn: Bool {
        didSet {
            defaults.set(isReminderOn, forKey: Keys.reminder)
            Task { await updateReminders() }
        }
    }
    /// The system said no to notifications (Me shows how to allow them).
    private(set) var isNotificationDenied = false
    /// Bumped whenever results change (screens reload).
    private(set) var revision = 0

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let source: (any DailySource)?
    @ObservationIgnored private let repository: () -> GameRepository?
    @ObservationIgnored private let isPro: () -> Bool
    @ObservationIgnored private let analytics: (any AnalyticsService)?
    @ObservationIgnored private let reminders: (any ReminderScheduling)?
    @ObservationIgnored let calendar: Calendar
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var shuffledPools: [Language: [Int]] = [:]
    @ObservationIgnored private let log = Logger(subsystem: "com.seniuk.wordfinder", category: "daily")

    init(defaults: UserDefaults = .standard,
         source: (any DailySource)?,
         repository: @escaping () -> GameRepository?,
         isPro: @escaping () -> Bool,
         analytics: (any AnalyticsService)? = nil,
         reminders: (any ReminderScheduling)? = nil,
         calendar: Calendar = .current,
         now: @escaping () -> Date = Date.init) {
        self.defaults = defaults
        self.source = source
        self.repository = repository
        self.isPro = isPro
        self.analytics = analytics
        self.reminders = reminders
        self.calendar = calendar
        self.now = now
        today = DailyCalendar.number(for: now(), calendar: calendar)
        isReminderOn = defaults.object(forKey: Keys.reminder) as? Bool ?? true
        results = Self.decode([String: DailyResult].self, defaults.data(forKey: Keys.results))
            .reduce(into: [:]) { map, entry in if let n = Int(entry.key) { map[n] = entry.value } }
        frozen = Set(defaults.array(forKey: Keys.frozen) as? [Int] ?? [])
    }

    // MARK: - Day

    /// Re-reads the date (a new day may have started) and applies a streak freeze if one is due.
    func refreshDay() {
        let number = DailyCalendar.number(for: now(), calendar: calendar)
        if number != today { today = number }
        applyFreezeIfNeeded()
    }

    /// When the next puzzle opens (local midnight).
    var nextPuzzleDate: Date { DailyCalendar.nextPuzzleDate(after: now(), calendar: calendar) }
    func date(of number: Int) -> Date { DailyCalendar.date(for: number, calendar: calendar) }

    var todayResult: DailyResult? { results[today] }

    /// The word language of day `number`'s board (`daily-{n}-{lang}`): the language the player's result was in,
    /// otherwise the current word language (the puzzle they would play now).
    func boardLanguage(for number: Int, current: Language) -> Language {
        results[number].flatMap { Language(rawValue: $0.language) } ?? current
    }

    /// Days with an on-time result (they make the streak).
    var completedDays: Set<Int> { Set(results.values.filter(\.isOnTime).map(\.number)) }

    var streak: Int { DailyStreak.current(today: today, completed: completedDays, frozen: frozen) }

    /// Past days the archive lists, newest first (#1 up to yesterday).
    var archiveDays: [Int] { today > 1 ? Array((1..<today).reversed()) : [] }

    // MARK: - Week (the "This week" dots, Monday first)

    struct WeekDay: Hashable, Identifiable {
        enum State: Hashable { case done, frozen, today, missed, future }
        let number: Int
        let letter: String
        let state: State
        var id: Int { number }
    }

    func week() -> [WeekDay] {
        var monday = calendar
        monday.firstWeekday = 2
        let todayDate = DailyCalendar.date(for: today, calendar: calendar)
        let start = monday.dateInterval(of: .weekOfYear, for: todayDate)?.start ?? todayDate
        let letters = calendar.veryShortStandaloneWeekdaySymbols
        let completed = completedDays
        return (0..<7).map { offset in
            let date = calendar.date(byAdding: .day, value: offset, to: start) ?? start
            let number = DailyCalendar.number(for: date, calendar: calendar)
            let weekday = calendar.component(.weekday, from: date)
            let state: WeekDay.State = if completed.contains(number) { .done }
                else if frozen.contains(number) { .frozen }
                else if number == today { .today }
                else if number < today { .missed }
                else { .future }
            return WeekDay(number: number, letter: letters[(weekday - 1) % letters.count], state: state)
        }
    }

    // MARK: - Puzzles

    /// Day `number` in `language`: the published doc when it loads in time and every word exists here,
    /// otherwise the deterministic pick from the bundled pool. `nil` without a database or pool.
    func puzzle(_ number: Int, language: Language) async -> DailyPuzzle? {
        if let cached = cachedDocument(number), let puzzle = makePuzzle(cached, language: language) {
            return puzzle
        }
        if let source, let document = await fetchWithTimeout(source, number) {
            cache(document)
            if let puzzle = makePuzzle(document, language: language) { return puzzle }
            log.info("daily/\(number) has words this build doesn't know: using the bundled pick")
        }
        return bundledPuzzle(number, language: language)
    }

    /// The fallback: `DailyPicker` over this device's pool (same algorithm as `wordgen daily`).
    func bundledPuzzle(_ number: Int, language: Language) -> DailyPuzzle? {
        guard let repository = repository() else { return nil }
        let order = shuffledPools[language] ?? {
            let order = DailyPicker.shuffled(pool: repository.dailyPoolIds(language: language), language: language)
            shuffledPools[language] = order
            return order
        }()
        let ids = DailyPicker.ids(day: number, shuffled: order)
        let words = repository.liveWords(ids: ids, language: language)
        guard words.count == DailyPicker.wordsPerDay else { return nil }
        return DailyPuzzle(number: number, language: language, seed: DailyPicker.seed(day: number),
                           words: words, source: .bundled)
    }

    /// Content changed (a remote pack): the pool order is rebuilt on next use.
    func contentDidChange() { shuffledPools.removeAll() }

    private func makePuzzle(_ document: DailyDocument, language: Language) -> DailyPuzzle? {
        guard let ids = document.words[language], let repository = repository() else { return nil }
        let words = repository.liveWords(ids: ids, language: language)
        guard words.count == DailyPicker.wordsPerDay else { return nil }
        return DailyPuzzle(number: document.number, language: language, seed: document.seed,
                           words: words, source: .published)
    }

    private func fetchWithTimeout(_ source: any DailySource, _ number: Int) async -> DailyDocument? {
        await withTaskGroup(of: DailyDocument?.self) { group in
            group.addTask { try? await source.fetchDay(number) }
            group.addTask {
                try? await Task.sleep(for: Self.fetchTimeout)
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    // MARK: - Results

    /// Records a finished daily. On its own day it counts for the streak, is sent to the daily board and
    /// may ask for notification permission (after the 2nd); archive plays are kept for the archive only.
    @discardableResult
    func record(_ result: GameResult, puzzle: DailyPuzzle, leaderboard: LeaderboardService?) -> DailyResult {
        refreshDay()
        // On time: today's puzzle, or yesterday's finished within 10 minutes after midnight.
        let sinceMidnight = now().timeIntervalSince(date(of: today))
        let isOnTime = puzzle.number == today || (puzzle.number == today - 1 && sinceMidnight < 600)
        if let existing = results[puzzle.number], existing.isOnTime {
            // The first on-time result stays (the board keeps one result per player per day).
            return existing
        }
        let daily = DailyResult(number: puzzle.number, language: puzzle.language, result: result,
                                finishedAt: now(), isOnTime: isOnTime)
        results[puzzle.number] = daily
        save()
        if daily.isOnTime {
            pendingCelebration = daily.number
            leaderboard?.submitDaily(daily, playedSeconds: result.playedSeconds)
        }
        analytics?.track(.dailyFinished(number: daily.number, solved: daily.solved, seconds: daily.seconds,
                                        isOnTime: daily.isOnTime))
        Task { await afterResult() }
        return daily
    }

    // MARK: - iCloud sync (Phase 9)

    /// Adds results and freezes from another device (`SyncSnapshot.merged`: on time first, then the earlier
    /// finish; freezes are a union). Synced results are never sent to the daily board again.
    func mergeSynced(results incoming: [Int: DailyResult], frozen incomingFrozen: Set<Int>) {
        var merged = results
        for (number, result) in incoming {
            merged[number] = merged[number].map { SyncSnapshot.preferred($0, result) } ?? result
        }
        let mergedFrozen = frozen.union(incomingFrozen)
        guard merged != results || mergedFrozen != frozen else { return }
        if merged != results {
            results = merged
            save()
        }
        if mergedFrozen != frozen {
            frozen = mergedFrozen
            defaults.set(frozen.sorted(), forKey: Keys.frozen)
        }
        revision += 1
    }

    // MARK: - Streak freeze (Premium)

    /// Premium: if yesterday was missed and the streak before it is alive, one freeze a week bridges it.
    func applyFreezeIfNeeded() {
        guard isPro() else { return }
        let day = DailyStreak.freezeDay(today: today, completed: completedDays, frozen: frozen, weekOf: weekIndex)
        guard let day else { return }
        frozen.insert(day)
        defaults.set(frozen.sorted(), forKey: Keys.frozen)
        revision += 1
        analytics?.track(.streakFreezeUsed(number: day))
    }

    /// A week number for day `n` (Monday-first weeks counted from the epoch).
    private func weekIndex(_ number: Int) -> Int {
        var monday = calendar
        monday.firstWeekday = 2
        let date = DailyCalendar.date(for: number, calendar: calendar)
        let start = monday.dateInterval(of: .weekOfYear, for: date)?.start ?? date
        return Int((start.timeIntervalSinceReferenceDate / 86_400).rounded())
    }

    // MARK: - Reminders

    /// Called on foreground and after results: schedules (or clears) "Daily is ready" and "Keep your streak".
    func updateReminders() async {
        guard let reminders else { return }
        let status = await reminders.authorizationStatus()
        isNotificationDenied = status == .denied
        guard isReminderOn, status == .authorized else {
            await reminders.replace(with: [])
            return
        }
        let plan = DailyReminderPlan.make(now: now(), calendar: calendar, isTodayDone: todayResult?.isOnTime == true,
                                          streak: streak)
        await reminders.replace(with: plan)
    }

    /// Me → Daily reminder switched on: asks for permission if it was never asked.
    func enableReminders() async {
        isReminderOn = true
        guard let reminders else { return }
        if await reminders.authorizationStatus() == .notDetermined {
            defaults.set(true, forKey: Keys.permissionAsked)
            let granted = await reminders.requestAuthorization()
            analytics?.track(.reminderPermission(granted: granted))
        }
        await updateReminders()
    }

    private func afterResult() async {
        if let reminders, !defaults.bool(forKey: Keys.permissionAsked), isReminderOn,
           results.count >= Self.permissionAfterDailies,
           await reminders.authorizationStatus() == .notDetermined {
            defaults.set(true, forKey: Keys.permissionAsked)
            let granted = await reminders.requestAuthorization()
            analytics?.track(.reminderPermission(granted: granted))
        }
        await updateReminders()
    }

    // MARK: - Storage

    private nonisolated struct CachedDay: Codable {
        let number: Int
        let seed: UInt32
        let en: [Int]?
        let uk: [Int]?
    }

    private func cachedDocument(_ number: Int) -> DailyDocument? {
        let days = Self.decode([String: CachedDay].self, defaults.data(forKey: Keys.published))
        guard let day = days[String(number)] else { return nil }
        var words: [Language: [Int]] = [:]
        words[.english] = day.en
        words[.ukrainian] = day.uk
        return DailyDocument(number: day.number, seed: day.seed, words: words)
    }

    private func cache(_ document: DailyDocument) {
        var days = Self.decode([String: CachedDay].self, defaults.data(forKey: Keys.published))
        days[String(document.number)] = CachedDay(number: document.number, seed: document.seed,
                                                  en: document.words[.english], uk: document.words[.ukrainian])
        let keep = days.keys.compactMap(Int.init).sorted().suffix(60).map(String.init)
        days = days.filter { keep.contains($0.key) }
        defaults.set(try? JSONEncoder().encode(days), forKey: Keys.published)
    }

    private func save() {
        let map = Dictionary(uniqueKeysWithValues: results.map { (String($0.key), $0.value) })
        defaults.set(try? JSONEncoder().encode(map), forKey: Keys.results)
        revision += 1
    }

    private static func decode<Value: Decodable>(_ type: [String: Value].Type, _ data: Data?) -> [String: Value] {
        guard let data, let value = try? JSONDecoder().decode(type, from: data) else { return [:] }
        return value
    }

    // MARK: - DEBUG

    #if DEBUG
    /// `-wfDaily fresh|done|streak` (with `-wfScreen daily` or `home`): fake history for screenshots.
    /// fresh: a 4-day streak, today not played; done: the same plus today's 4/5 in 1:42; streak: done + a freeze.
    func applyDebugState(_ state: String) {
        let marks: [[DailyMark]] = [[.solved, .solved, .hinted, .solved, .solved],
                                    [.solved, .hinted, .solved, .solved, .missed],
                                    [.solved, .solved, .solved, .solved, .solved],
                                    [.hinted, .solved, .solved, .missed, .solved]]
        results = [:]
        frozen = []
        for (offset, mark) in marks.enumerated() {
            let number = today - 1 - offset
            guard number >= 1 else { continue }
            if state == "streak" && offset == 1 { frozen.insert(number); continue }
            results[number] = DailyResult(number: number, language: .english, marks: mark, seconds: 95 + offset * 17,
                                          finishedAt: date(of: number).addingTimeInterval(9 * 3600), isOnTime: true)
        }
        if state == "done" || state == "streak" {
            results[today] = DailyResult(number: today, language: .english,
                                         marks: [.solved, .solved, .hinted, .solved, .missed], seconds: 102,
                                         finishedAt: now(), isOnTime: true)
            pendingCelebration = today
        }
        revision += 1
    }
    #endif
}
