import Foundation

/// Strings for the global rating (Phase 6): the board sheet, nickname picker and the entry points on
/// Home, Game over and Me. Keys `Leaderboard.*`.
extension L10n {
    private static func leaderboard(_ key: StaticString, _ english: String) -> String {
        String(localized: key, defaultValue: String.LocalizationValue(english))
    }

    private static func leaderboard(_ key: StaticString, _ english: String, _ args: CVarArg...) -> String {
        String(format: String(localized: key, defaultValue: String.LocalizationValue(english)), locale: .current, arguments: args)
    }

    // MARK: Board

    static var leaderboardTitle: String { leaderboard("Leaderboard.Title", "Rating") }
    static var leaderboardClose: String { leaderboard("Leaderboard.Close", "Close") }
    static func leaderboardPlayingAs(_ nickname: String) -> String {
        leaderboard("Leaderboard.PlayingAs", "Playing as %@", nickname)
    }
    static var leaderboardChangeNickname: String { leaderboard("Leaderboard.ChangeNickname", "Change") }
    static var leaderboardThisWeek: String { leaderboard("Leaderboard.ThisWeek", "This week") }
    static var leaderboardAllTime: String { leaderboard("Leaderboard.AllTime", "All time") }
    static var leaderboardMode: String { leaderboard("Leaderboard.Mode", "Game length") }
    static var leaderboardPeriod: String { leaderboard("Leaderboard.Period", "Period") }
    static var leaderboardLanguage: String { leaderboard("Leaderboard.Language", "Word language") }
    /// Compact language switch labels.
    static var leaderboardLanguageEnglish: String { leaderboard("Leaderboard.LanguageEN", "EN") }
    static var leaderboardLanguageUkrainian: String { leaderboard("Leaderboard.LanguageUK", "UA") }
    static var leaderboardYou: String { leaderboard("Leaderboard.You", "You") }
    /// Pinned row: "You · #128 of 3,402".
    static func leaderboardYouRank(_ rank: Int, _ total: Int) -> String {
        leaderboard("Leaderboard.YouRank", "You · #%1$@ of %2$@", rank.formatted(), total.formatted())
    }
    static var leaderboardNoResult: String { leaderboard("Leaderboard.NoResult", "You · no result yet") }
    static func leaderboardNoResultHint(_ minutes: Int) -> String {
        leaderboard("Leaderboard.NoResultHint", "Finish a %@ game to get on this board", shellMinutesShort(minutes))
    }
    static var leaderboardPlay: String { leaderboard("Leaderboard.Play", "Play") }
    static var leaderboardEmpty: String { leaderboard("Leaderboard.Empty", "No results yet. Be the first!") }
    static func leaderboardRowLabel(_ nickname: String, rank: Int, score: Int) -> String {
        leaderboard("Leaderboard.RowLabel", "%1$@, place %2$d, %3$d words", nickname, rank, score)
    }
    static func leaderboardWords(_ score: Int) -> String {
        leaderboard("Leaderboard.Words", "%d words", score)
    }

    // MARK: States

    static var leaderboardOfflineTitle: String { leaderboard("Leaderboard.OfflineTitle", "The rating needs the internet") }
    static var leaderboardOfflineText: String {
        leaderboard("Leaderboard.OfflineText", "Connect to see the boards. Games played offline don't count for the rating.")
    }
    static var leaderboardUnavailableTitle: String { leaderboard("Leaderboard.UnavailableTitle", "The rating isn't available") }
    static var leaderboardUnavailableText: String {
        leaderboard("Leaderboard.UnavailableText", "This build can't reach the rating. Your scores are still saved on this device.")
    }
    static var leaderboardErrorTitle: String { leaderboard("Leaderboard.ErrorTitle", "Couldn't load the rating") }
    static var leaderboardRetry: String { leaderboard("Leaderboard.Retry", "Try again") }

    // MARK: Nickname

    static var nicknameTitle: String { leaderboard("Leaderboard.Nickname.Title", "Pick a nickname") }
    static var nicknameText: String {
        leaderboard("Leaderboard.Nickname.Text", "Other players see it in the rating. No real name needed.")
    }
    static var nicknamePlaceholder: String { leaderboard("Leaderboard.Nickname.Placeholder", "Nickname") }
    static var nicknameIdeas: String { leaderboard("Leaderboard.Nickname.Ideas", "Ideas") }
    static var nicknameMoreIdeas: String { leaderboard("Leaderboard.Nickname.MoreIdeas", "More ideas") }
    static var nicknameSave: String { leaderboard("Leaderboard.Nickname.Save", "Save") }
    static var nicknameLater: String { leaderboard("Leaderboard.Nickname.Later", "Later") }
    static var nicknameRule: String { leaderboard("Leaderboard.Nickname.Rule", "3–16 letters or digits") }
    static func nicknameProblem(_ problem: NicknamePolicy.Problem) -> String {
        switch problem {
        case .tooShort: leaderboard("Leaderboard.Nickname.TooShort", "At least 3 characters")
        case .tooLong: leaderboard("Leaderboard.Nickname.TooLong", "At most 16 characters")
        case .characters: leaderboard("Leaderboard.Nickname.Characters", "Only letters, digits, spaces and _ - . '")
        case .letters: leaderboard("Leaderboard.Nickname.Letters", "Use at least two letters")
        case .profane: leaderboard("Leaderboard.Nickname.Profane", "Please pick another nickname")
        }
    }
    static var nicknameSaveFailed: String {
        leaderboard("Leaderboard.Nickname.SaveFailed", "Couldn't save. Check the connection and try again.")
    }

    // MARK: Game over

    /// "#12 this week".
    static func leaderboardWeekRank(_ rank: Int) -> String {
        leaderboard("Leaderboard.WeekRank", "#%@ this week", rank.formatted())
    }
    static func leaderboardOfPlayers(_ total: Int) -> String {
        leaderboard("Leaderboard.OfPlayers", "of %1$@ players · %2$@", total.formatted(), leaderboardTitle)
    }
    static var leaderboardSending: String { leaderboard("Leaderboard.Sending", "Adding to the rating…") }
    static var leaderboardNotAdded: String { leaderboard("Leaderboard.NotAdded", "This game wasn't added to the rating") }

    // MARK: Me

    static var leaderboardMeGroup: String { leaderboard("Leaderboard.MeGroup", "Rating") }
    static var leaderboardMeOpen: String { leaderboard("Leaderboard.MeOpen", "Global rating") }
    static var leaderboardMeNickname: String { leaderboard("Leaderboard.MeNickname", "Nickname") }
    static var leaderboardMeNotSet: String { leaderboard("Leaderboard.MeNotSet", "Not set") }
    static var leaderboardDelete: String { leaderboard("Leaderboard.Delete", "Delete my rating data") }
    static var leaderboardDeleteTitle: String { leaderboard("Leaderboard.DeleteTitle", "Delete your rating data?") }
    static var leaderboardDeleteMessage: String {
        leaderboard("Leaderboard.DeleteMessage",
                    "Your nickname and all your results are removed from every board. Scores on this device stay.")
    }
    static var leaderboardDeleteConfirm: String { leaderboard("Leaderboard.DeleteConfirm", "Delete") }
    static var leaderboardDeleted: String { leaderboard("Leaderboard.Deleted", "Rating data deleted") }
    static var leaderboardDeleteFailed: String {
        leaderboard("Leaderboard.DeleteFailed", "Couldn't delete. Check the connection and try again.")
    }
}
