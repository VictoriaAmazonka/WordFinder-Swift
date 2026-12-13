import Foundation

/// Strings for the app shell: tab bar, Home, Daily/Words placeholders and Me (keys `Shell.*`).
/// English defaults keep the UI readable until the keys are merged into `Localizable.xcstrings`.
extension L10n {
    private static func shell(_ key: StaticString, _ english: String) -> String {
        String(localized: key, defaultValue: String.LocalizationValue(english))
    }

    private static func shell(_ key: StaticString, _ english: String, _ args: CVarArg...) -> String {
        String(format: String(localized: key, defaultValue: String.LocalizationValue(english)), locale: .current, arguments: args)
    }

    static var shellTabPlay: String { shell("Shell.Tab.Play", "Play") }
    static var shellTabDaily: String { shell("Shell.Tab.Daily", "Daily") }
    static var shellTabWords: String { shell("Shell.Tab.Words", "Words") }
    static var shellTabMe: String { shell("Shell.Tab.Me", "Me") }
    static var shellSoon: String { shell("Shell.Soon", "Soon") }
    static var shellDailyOverline: String { shell("Shell.Home.DailyOverline", "Daily challenge") }
    static var shellDailyTitle: String { shell("Shell.Home.DailyTitle", "5 words.\nSame for everyone.") }
    static var shellDailySubtitle: String { shell("Shell.Home.DailySubtitle", "A new puzzle every day, coming soon") }
    static var shellDailyPlay: String { shell("Shell.Home.DailyPlay", "Play today's challenge") }
    static var shellQuickPlay: String { shell("Shell.Home.QuickPlay", "Quick play") }
    static var shellCategories: String { shell("Shell.Home.Categories", "Categories & difficulty") }
    static var shellClassic: String { shell("Shell.Home.Classic", "Classic") }
    static var shellClassicCaption: String { shell("Shell.Home.ClassicCaption", "2 · 5 · 10 min") }
    static var shellSurvival: String { shell("Shell.Home.Survival", "Survival") }
    static var shellSurvivalCaption: String { shell("Shell.Home.SurvivalCaption", "+10 s per word") }
    static var shellZen: String { shell("Shell.Home.Zen", "Zen") }
    static var shellZenCaption: String { shell("Shell.Home.ZenCaption", "No timer, no rush") }
    static var shellMultiWord: String { shell("Shell.Home.MultiWord", "Multi-word") }
    static var shellMultiWordCaption: String { shell("Shell.Home.MultiWordCaption", "3 words, one grid") }
    static func shellFreeWords(answered: Int, total: Int) -> String { shell("Shell.Home.FreeWords", "%1$d / %2$d free words", answered, total) }
    static func shellUnlockWords(_ count: String) -> String { shell("Shell.Home.UnlockWords", "Unlock %@+ →", count) }
    static var shellClassicSheetSubtitle: String { shell("Shell.Home.ClassicSheetSubtitle", "Find as many words as you can before time runs out.") }
    static func shellMinutesShort(_ minutes: Int) -> String { shell("Shell.MinutesShort", "%d min", minutes) }
    static func shellBest(_ score: Int) -> String { shell("Shell.Best", "Best %d", score) }
    static var shellDailyScreenTitle: String { shell("Shell.Daily.Title", "Daily") }
    static var shellDailyComingTitle: String { shell("Shell.Daily.ComingTitle", "Daily Challenge is coming") }
    static var shellDailyComingText: String { shell("Shell.Daily.ComingText", "Five words a day, the same for everyone. Keep a streak going and compare your time with other players.") }
    static var shellWordsTitle: String { shell("Shell.Words.Title", "My words") }
    static var shellWordsComingTitle: String { shell("Shell.Words.ComingTitle", "Your word collection is coming") }
    static var shellWordsComingText: String { shell("Shell.Words.ComingText", "Review the words you found and missed, see English and Ukrainian translations and look up meanings.") }
    static var shellMeTitle: String { shell("Shell.Me.Title", "Me") }
    static var shellMePremium: String { shell("Shell.Me.Premium", "Premium") }
    static var shellMePremiumFounder: String { shell("Shell.Me.PremiumFounder", "Premium · Founder") }
    static var shellMeFounderOwned: String { shell("Shell.Me.FounderOwned", "Bought before 2.0. Everything is yours, forever.") }
    static var shellMePremiumOwned: String { shell("Shell.Me.PremiumOwned", "Everything is yours, forever.") }
    static func shellMeWordsIncluded(_ count: Int) -> String { shell("Shell.Me.WordsIncluded", "%d words included, and every future one", count) }
    static func shellMeNewWordsThisMonth(_ count: Int) -> String { shell("Shell.Me.NewWordsThisMonth", "%d new words added this month, included", count) }
    static func shellNewWordsTitle(_ count: Int) -> String { shell("Shell.Home.NewWordsTitle", "%d new words added", count) }
    static var shellNewWordsText: String { shell("Shell.Home.NewWordsText", "Fresh clues arrived. No app update needed.") }
    static var shellNewWordsIncluded: String { shell("Shell.Home.NewWordsIncluded", "Included in your Premium. No app update needed.") }
    static var shellNewWordsDismiss: String { shell("Shell.Home.NewWordsDismiss", "Dismiss") }
    static var shellMeUpgradeText: String { shell("Shell.Me.UpgradeText", "One payment. No subscription. Family Sharing.") }
    static func shellMeProWords(_ count: Int) -> String { shell("Shell.Me.ProWords", "%d more words with Premium", count) }
    static var shellMeBestScores: String { shell("Shell.Me.BestScores", "Best scores") }
    static var shellMeZenBest: String { shell("Shell.Me.ZenBest", "Zen best") }
    static var shellMeWordsFound: String { shell("Shell.Me.WordsFound", "Words found") }
    static var shellMeSettings: String { shell("Shell.Me.Settings", "Settings") }
    static var shellMeWordLanguage: String { shell("Shell.Me.WordLanguage", "Word language") }
    static var shellMeThemeTiles: String { shell("Shell.Me.ThemeTiles", "Theme & tiles") }
    static var shellMeDailyReminder: String { shell("Shell.Me.DailyReminder", "Daily reminder") }
    static var shellMeSounds: String { shell("Shell.Me.Sounds", "Sounds") }
    static var shellMeHaptics: String { shell("Shell.Me.Haptics", "Haptics") }
    static var shellMeICloudSync: String { shell("Shell.Me.ICloudSync", "iCloud sync") }
}
