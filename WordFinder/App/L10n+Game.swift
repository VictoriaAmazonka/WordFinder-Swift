import Foundation

/// Strings for the Game and Game over screens (keys prefixed `Game.`).
extension L10n {
    /// English default keeps the UI readable until the key is merged into the catalog.
    private static func game(_ key: StaticString, _ english: String) -> String {
        String(localized: key, defaultValue: String.LocalizationValue(english))
    }
    private static func game(_ key: StaticString, _ english: String, _ args: CVarArg...) -> String {
        String(format: String(localized: key, defaultValue: String.LocalizationValue(english)), locale: .current, arguments: args)
    }

    // MARK: Game

    static var gameLeave: String { game("Game.Leave", "Leave game") }
    static func gameWordsFound(_ count: Int) -> String { game("Game.WordsFound", "Words found: %d", count) }
    static func gameTimeLeft(_ time: String) -> String { game("Game.TimeLeftFormat", "Time left: %@", time) }
    static func gamePenalty(_ seconds: Int) -> String { game("Game.Penalty", "−%d s", seconds) }
    static var gameHint: String { game("Game.Hint", "Hint") }
    static func gameHintsLeft(_ count: Int) -> String { game("Game.HintsLeft", "Hints left for this word: %d", count) }
    static var gameSkip: String { game("Game.Skip", "Skip") }
    static var gameHelper: String { game("Game.Helper", "Tap the letters · swipe left to undo") }
    static var gameHelperSwipe: String { game("Game.HelperSwipe", "Tap or swipe along the letters · swipe left to undo") }
    static func gameLetterHint(_ letter: String) -> String { game("Game.LetterHint", "Letter %@, next letter by hint", letter) }
    static func gameSkippedAnswer(_ word: String) -> String { game("Game.SkippedAnswer", "Answer: %@", word) }
    /// Solved banner text before the stars: "LINGUIST · +1 word, no hints" / "LINGUIST · +1 word".
    static func gameSolvedBanner(word: String, hints: Int) -> String {
        hints == 0
            ? game("Game.Solved.NoHints", "%@ · +1 word, no hints", word)
            : game("Game.Solved.WithHints", "%@ · +1 word", word)
    }
    static func gameSolvedA11y(word: String, stars: Int) -> String {
        game("Game.Solved.A11y", "%1$@ solved. Stars: %2$d", word, stars)
    }
    static func gameAnswer(_ answer: String) -> String { game("Game.Answer", "Your answer: %@", answer) }
    static var gameAnswerEmpty: String { game("Game.AnswerEmpty", "empty") }
    static func gameLetter(_ letter: String) -> String { game("Game.Letter", "Letter %@", letter) }

    static func gameComplexity(_ complexity: Complexity) -> String {
        switch complexity {
        case .easy: game("Game.Complexity.Easy", "Easy")
        case .medium: game("Game.Complexity.Medium", "Medium")
        case .hard: game("Game.Complexity.Hard", "Hard")
        }
    }

    static var gameExitMessage: String { game("Game.Exit.Message", "The game ends now and your score is saved.") }
    static var gameExitKeepPlaying: String { game("Game.Exit.KeepPlaying", "Keep playing") }
    static var gameExitEnd: String { game("Game.Exit.End", "End game") }

    // MARK: Game over

    static var gameNewBest: String { game("Game.NewBest", "New best") }
    static func gameOverFoundTimed(minutes: Int) -> String { game("Game.Over.FoundTimed", "found in %d min", minutes) }
    static var gameOverFoundFreeplay: String { game("Game.Over.FoundFreeplay", "found in freeplay") }
    static func gameOverPreviousBest(_ score: Int) -> String { game("Game.Over.PreviousBest", "previous best %d", score) }
    static func gameOverBest(_ score: Int) -> String { game("Game.Over.Best", "best %d", score) }
    static var gameOverBestScore: String { game("Game.Over.BestScore", "best score") }
    static var gameOverLength: String { game("Game.Over.Length", "game length") }
    static func gameOverMinutes(_ minutes: Int) -> String { game("Game.Over.Minutes", "%d min", minutes) }
    static var gameOverSolvedTotal: String { game("Game.Over.SolvedTotal", "solved in total") }
    static var gameOverUpsellLead: String { game("Game.Over.UpsellLead", "On a roll?") }
    static func gameOverUpsellBody(freeLeft: Int, premiumWords: Int) -> String {
        game("Game.Over.UpsellBody", "%1$d free words left. Premium adds %2$d more.", freeLeft, premiumWords)
    }
    static var gameOverPlayAgain: String { game("Game.Over.PlayAgain", "Play again") }
    static var gameOverShare: String { game("Game.Over.Share", "Share") }
    static var gameSoon: String { game("Game.Soon", "Soon") }
}
