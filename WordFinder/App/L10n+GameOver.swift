import Foundation

/// Strings for Game over and the Out-of-hints sheet (keys prefixed `GameOver.` / `OutOfHints.`).
/// English defaults keep the UI readable until the keys are merged into `Localizable.xcstrings`.
extension L10n {
    private static func gameOverString(_ key: StaticString, _ english: String) -> String {
        String(localized: key, defaultValue: String.LocalizationValue(english))
    }
    private static func gameOverString(_ key: StaticString, _ english: String, _ args: CVarArg...) -> String {
        String(format: String(localized: key, defaultValue: String.LocalizationValue(english)), locale: .current, arguments: args)
    }

    // MARK: Game over

    static var gameOverClose: String { gameOverString("GameOver.Close", "Close") }
    static var gameOverNewBest: String { gameOverString("GameOver.NewBest", "New best") }
    /// Subtitle under the big score. `score` picks the singular form in English.
    static func gameOverWordsTimed(score: Int, minutes: Int) -> String {
        score == 1
            ? gameOverString("GameOver.WordsTimedOne", "word in %d minutes", minutes)
            : gameOverString("GameOver.WordsTimed", "words in %d minutes", minutes)
    }
    static func gameOverWordsFreeplay(score: Int) -> String {
        score == 1
            ? gameOverString("GameOver.WordsFreeplayOne", "word in freeplay")
            : gameOverString("GameOver.WordsFreeplay", "words in freeplay")
    }
    static func gameOverPreviousBest(score: Int) -> String { gameOverString("GameOver.PreviousBest", "previous best %d", score) }
    static func gameOverBest(score: Int) -> String { gameOverString("GameOver.Best", "best %d", score) }
    static var gameOverFirstRecord: String { gameOverString("GameOver.FirstRecord", "your first record") }

    static func gameOverSeconds(_ seconds: Int) -> String { gameOverString("GameOver.Seconds", "%d s", seconds) }
    static var gameOverAvgPerWord: String { gameOverString("GameOver.AvgPerWord", "avg per word") }
    static var gameOverHintsUsed: String { gameOverString("GameOver.HintsUsed", "hints used") }
    static var gameOverNoHintWords: String { gameOverString("GameOver.NoHintWords", "no-hint words") }

    static var gameOverWordsThisRound: String { gameOverString("GameOver.WordsThisRound", "Words this round") }
    static func gameOverMoreWords(_ count: Int) -> String { gameOverString("GameOver.MoreWords", "+%d more", count) }
    static var gameOverShowAllWords: String { gameOverString("GameOver.ShowAllWords", "Show all words") }
    static var gameOverWordSolved: String { gameOverString("GameOver.WordSolved", "found") }
    static var gameOverWordMissed: String { gameOverString("GameOver.WordMissed", "missed") }

    static var gameOverRollLead: String { gameOverString("GameOver.UpsellLead", "On a roll?") }
    /// `premiumWords` is pre-formatted (grouping separators).
    static func gameOverRollBody(freeLeft: Int, premiumWords: String) -> String {
        gameOverString("GameOver.UpsellBody", "%1$d free words left. Premium adds %2$@.", freeLeft, premiumWords)
    }

    static var gameOverShareButton: String { gameOverString("GameOver.Share", "Share") }
    static var gameOverPlayAgainButton: String { gameOverString("GameOver.PlayAgain", "Play again") }

    // Share text and card
    static var gameOverShareTitle: String { gameOverString("GameOver.ShareTitle", "My WordFinder result") }
    static func gameOverShareTimed(score: Int, minutes: Int) -> String {
        gameOverString("GameOver.ShareTimed", "I found %1$d words in %2$d minutes in WordFinder.", score, minutes)
    }
    static func gameOverShareFreeplay(score: Int) -> String {
        gameOverString("GameOver.ShareFreeplay", "I found %d words in WordFinder freeplay.", score)
    }
    static var gameOverShareNewBest: String { gameOverString("GameOver.ShareNewBest", "New personal best!") }
    static func gameOverShareMinutes(_ minutes: Int) -> String { gameOverString("GameOver.ShareMinutes", "%d min", minutes) }
    static var gameOverShareFreeplayMode: String { gameOverString("GameOver.ShareFreeplayMode", "Freeplay") }
    static var gameOverShareWordsCaption: String { gameOverString("GameOver.ShareWordsCaption", "words found") }

    // MARK: Out of hints

    static var outOfHintsTitle: String { gameOverString("OutOfHints.Title", "No hints left") }
    static func outOfHintsSubtitle(_ limit: Int) -> String {
        gameOverString("OutOfHints.Subtitle", "You used today's %d free hints. More at midnight.", limit)
    }
    static var outOfHintsPremium: String { gameOverString("OutOfHints.Premium", "WordFinder Premium") }
    static func outOfHintsBenefitHints(perWord: Int) -> String {
        gameOverString("OutOfHints.BenefitHints", "Unlimited hints, %d per word", perWord)
    }
    static var outOfHintsBenefitEasierClue: String { gameOverString("OutOfHints.BenefitEasierClue", "“Easier clue” for any word") }
    /// `count` is pre-formatted (grouping separators).
    static func outOfHintsBenefitWords(_ count: String) -> String {
        gameOverString("OutOfHints.BenefitWords", "%@ words, all categories", count)
    }
    static var outOfHintsBenefitAllWords: String { gameOverString("OutOfHints.BenefitAllWords", "Every word, all categories") }
    static func outOfHintsUnlock(price: String) -> String { gameOverString("OutOfHints.UnlockPrice", "Unlock forever · %@", price) }
    static var outOfHintsUnlockNoPrice: String { gameOverString("OutOfHints.Unlock", "Unlock forever") }
    static var outOfHintsNote: String { gameOverString("OutOfHints.Note", "One payment. No subscription. Family Sharing.") }
    static var outOfHintsPending: String { gameOverString("OutOfHints.Pending", "Waiting for approval. Premium unlocks as soon as it's approved.") }
    static var outOfHintsKeepTrying: String { gameOverString("OutOfHints.KeepTrying", "Keep trying without a hint") }
    static var outOfHintsSoon: String { gameOverString("OutOfHints.Soon", "Soon") }
    static var outOfHintsPurchasing: String { gameOverString("OutOfHints.Purchasing", "Purchasing") }
}
