import Foundation

/// Strings for the Daily Challenge (Phase 7): the Daily tab, Home's hero and streak chip, the daily game header,
/// the share card, the daily board and the reminders. Keys `Daily.*`.
extension L10n {
    private static func daily(_ key: StaticString, _ english: String) -> String {
        String(localized: key, defaultValue: String.LocalizationValue(english))
    }

    private static func daily(_ key: StaticString, _ english: String, _ args: CVarArg...) -> String {
        String(format: String(localized: key, defaultValue: String.LocalizationValue(english)), locale: .current, arguments: args)
    }

    /// CLDR plural category for counts in the UI language (English: one/other; Ukrainian: one/few/many).
    /// Keys come in `.One` / `.Few` / `.Many` triples (English `Few` and `Many` are the same text).
    enum PluralForm { case one, few, many }

    static func pluralForm(_ count: Int, languageCode: String? = Locale.current.language.languageCode?.identifier) -> PluralForm {
        let n = abs(count)
        guard languageCode == "uk" else { return n == 1 ? .one : .many }
        if n % 10 == 1 && n % 100 != 11 { return .one }
        if (2...4).contains(n % 10) && !(12...14).contains(n % 100) { return .few }
        return .many
    }

    // MARK: Home and Daily tab

    static func dailyOverline(_ number: Int) -> String { daily("Daily.Overline", "Daily challenge · #%d", number) }
    static func dailyTitle(_ number: Int) -> String { daily("Daily.NumberTitle", "Daily #%d", number) }
    static func dailyNextIn(hours: Int, minutes: Int) -> String {
        hours > 0 ? daily("Daily.NextIn.HoursMinutes", "Next in %1$d h %2$d min", hours, minutes)
            : daily("Daily.NextIn.Minutes", "Next in %d min", max(1, minutes))
    }
    static var dailyHomeTitle: String { daily("Daily.Home.Title", "Daily challenge") }
    static func dailyTimeLeft(hours: Int, minutes: Int) -> String {
        hours > 0 ? daily("Daily.Home.Left", "%1$d h %2$d min left", hours, minutes)
            : daily("Daily.Home.LeftMinutes", "%d min left", max(1, minutes))
    }
    static func dailyHomeDone(solved: Int, time: String) -> String {
        daily("Daily.Home.Done", "Done for today: %1$d/5 in %2$@", solved, time)
    }
    static var dailyHomePlay: String { daily("Daily.Home.Play", "Play") }
    static var dailyHomeResult: String { daily("Daily.Home.Result", "Result") }
    static func dailyStreakChip(_ days: Int) -> String { daily("Daily.Home.StreakLabel", "Streak: %d", days) }

    static var dailyToday: String { daily("Daily.Today", "Today's challenge") }
    static func dailyTodayText(penalty: Int) -> String {
        daily("Daily.TodayText", "5 words, the same for everyone. The clock counts up; a hint adds %d s.", penalty)
    }
    static var dailyLoading: String { daily("Daily.Loading", "Loading today's puzzle…") }
    static var dailyUnavailable: String { daily("Daily.Unavailable", "Today's puzzle couldn't be loaded.") }

    // MARK: Share card

    static var dailySolved: String { daily("Daily.Solved", "solved") }
    static var dailyTime: String { daily("Daily.Time", "time") }
    static var dailyDayStreak: String { daily("Daily.DayStreak", "day streak") }
    static var dailyShare: String { daily("Daily.Share", "Share result") }
    static var dailyShareTitle: String { daily("Daily.ShareTitle", "My WordFinder Daily") }
    static func dailyShareHeadline(number: Int, solved: Int, time: String) -> String {
        daily("Daily.ShareHeadline", "WordFinder Daily #%1$d · %2$d/5 · %3$@", number, solved, time)
    }
    static func dailyCardLabel(solved: Int, clean: Int, hinted: Int, missed: Int) -> String {
        daily("Daily.CardLabel", "Solved %1$d of 5: %2$d without hints, %3$d with a hint, %4$d missed",
              solved, clean, hinted, missed)
    }

    // MARK: Week and streak

    static var dailyThisWeek: String { daily("Daily.ThisWeek", "This week") }
    static func dailyDaysInARow(_ days: Int) -> String {
        switch pluralForm(days) {
        case .one: daily("Daily.DaysInARow.One", "%d day in a row", days)
        case .few: daily("Daily.DaysInARow.Few", "%d days in a row", days)
        case .many: daily("Daily.DaysInARow.Many", "%d days in a row", days)
        }
    }
    static var dailyNoStreak: String { daily("Daily.NoStreak", "Start a streak today") }
    static var dailyFreezeNote: String { daily("Daily.FreezeNote", "Miss a day? Premium includes one streak freeze a week.") }
    static var dailyFreezeNotePremium: String {
        daily("Daily.FreezeNotePremium", "Your weekly streak freeze is ready: one missed day won't break the streak.")
    }
    static var dailyFreezeUsed: String { daily("Daily.FreezeUsed", "This week's streak freeze saved your streak.") }
    static func dailyDayDone(_ weekday: String) -> String { daily("Daily.Day.Done", "%@, played", weekday) }
    static func dailyDayFrozen(_ weekday: String) -> String { daily("Daily.Day.Frozen", "%@, streak freeze", weekday) }
    static func dailyDayToday(_ weekday: String) -> String { daily("Daily.Day.Today", "%@, today", weekday) }
    static func dailyDayMissed(_ weekday: String) -> String { daily("Daily.Day.Missed", "%@, missed", weekday) }

    // MARK: Archive

    static var dailyArchive: String { daily("Daily.Archive", "Archive") }
    static func dailyEarlierPuzzles(_ count: Int) -> String {
        switch pluralForm(count) {
        case .one: daily("Daily.Earlier.One", "%d earlier puzzle", count)
        case .few: daily("Daily.Earlier.Few", "%d earlier puzzles", count)
        case .many: daily("Daily.Earlier.Many", "%d earlier puzzles", count)
        }
    }
    static var dailyArchivePlay: String { daily("Daily.ArchivePlay", "Play") }
    static var dailyArchiveNote: String {
        daily("Daily.ArchiveNote", "Past puzzles don't count for your streak or the rating.")
    }
    static var dailyArchiveClose: String { daily("Daily.ArchiveClose", "Close") }

    // MARK: Daily board

    static var dailyRating: String { daily("Daily.Rating", "Today's rating") }
    static func dailyRatingRank(_ rank: Int, _ total: Int) -> String {
        daily("Daily.RatingRank", "#%1$@ of %2$@", rank.formatted(), total.formatted())
    }
    static var dailyRatingSending: String { daily("Daily.RatingSending", "Sending your time…") }
    static var dailyRatingOffline: String { daily("Daily.RatingOffline", "Offline: today's time wasn't rated") }
    static var dailyRatingFailed: String { daily("Daily.RatingFailed", "Couldn't rate today's time") }
    static var dailyRatingOpen: String { daily("Daily.RatingOpen", "See the board") }
    static var dailyBoardSubtitle: String { daily("Daily.Board.Subtitle", "Most words first, then the fastest time") }
    static var dailyBoardNoResult: String { daily("Daily.Board.NoResult", "You're not on today's board yet") }
    static var dailyBoardNoResultHint: String { daily("Daily.Board.NoResultHint", "Finish today's 5 words to get a time.") }
    static func dailyBoardRowLabel(_ nickname: String, rank: Int, solved: Int, time: String) -> String {
        daily("Daily.Board.RowLabel", "%1$@, place %2$d, %3$d of 5 in %4$@", nickname, rank, solved, time)
    }

    // MARK: Daily game

    static func dailyPenalty(_ seconds: Int) -> String { daily("Daily.Game.Penalty", "+%d s", seconds) }
    static func dailyWordOf(_ index: Int, _ total: Int) -> String { daily("Daily.Game.WordOf", "Word %1$d of %2$d", index, total) }
    static func dailyClock(_ time: String) -> String { daily("Daily.Game.Clock", "Time %@", time) }
    static var dailyExitTitle: String { daily("Daily.Game.ExitTitle", "Leave today's Daily?") }
    static var dailyExitMessage: String {
        daily("Daily.Game.ExitMessage", "Unsolved words count as missed, and your time is final.")
    }

    // MARK: Reminders (local notifications) and Me

    static var dailyReminderReadyTitle: String { daily("Daily.Reminder.ReadyTitle", "Daily is ready") }
    static var dailyReminderReadyBody: String {
        daily("Daily.Reminder.ReadyBody", "5 new words, the same for everyone. How fast can you go?")
    }
    static func dailyReminderStreakTitle(_ days: Int) -> String {
        switch pluralForm(days) {
        case .one: daily("Daily.Reminder.Streak.One", "Keep your %d-day streak", days)
        case .few: daily("Daily.Reminder.Streak.Few", "Keep your %d-day streak", days)
        case .many: daily("Daily.Reminder.Streak.Many", "Keep your %d-day streak", days)
        }
    }
    static var dailyReminderStreakBody: String { daily("Daily.Reminder.StreakBody", "Today's Daily is still waiting.") }
    static var dailyReminderDenied: String {
        daily("Daily.Me.ReminderDenied", "Notifications are off for WordFinder. Allow them in Settings.")
    }
    static var dailyOpenSettings: String { daily("Daily.Me.OpenSettings", "Open Settings") }
}
