import Foundation

/// Strings of the "How to play" practice round (keys prefixed `HowTo.`).
extension L10n {
    private static func howTo(_ key: StaticString, _ english: String) -> String {
        String(localized: key, defaultValue: String.LocalizationValue(english))
    }

    static var howToClue: String { howTo("HowTo.Clue", "Clue") }
    static var howToSkip: String { howTo("HowTo.Skip", "Skip") }
    static var howToTraceTitle: String { howTo("HowTo.Trace.Title", "Find the word") }
    static var howToTraceText: String { howTo("HowTo.Trace.Text", "Slide from letter to letter:\nup, down, left or right.") }
    static var howToTraceSolvedTitle: String { howTo("HowTo.Trace.SolvedTitle", "That’s it!") }
    static var howToTraceSolvedText: String { howTo("HowTo.Trace.SolvedText", "One clue, one hidden word.") }
    static var howToHintTitle: String { howTo("HowTo.Hint.Title", "Stuck? Take a hint") }
    static var howToHintText: String { howTo("HowTo.Hint.Text", "Tap Hint to reveal the next letter.") }
    static var howToHintFinish: String { howTo("HowTo.Hint.Finish", "Now finish the word. You can tap Hint again.") }
    static var howToHintSolvedTitle: String { howTo("HowTo.Hint.SolvedTitle", "Got it!") }
    static var howToHintSolvedText: String { howTo("HowTo.Hint.SolvedText", "A hint is always one tap away.") }
    static var howToReadyTitle: String { howTo("HowTo.Ready.Title", "You’re ready") }
    static var howToReadyText: String { howTo("HowTo.Ready.Text", "Solve as many words as you can.") }
    static var howToReadyHintsTimed: String { howTo("HowTo.Ready.HintsTimed", "In timed games each one costs seconds.") }
    static var howToReadySkip: String { howTo("HowTo.Ready.Skip", "Too hard? Move on to the next word.") }
    static var howToNotTouching: String { howTo("HowTo.NotTouching", "Letters must touch: up, down, left or right.") }
    static var howToWrongWord: String { howTo("HowTo.WrongWord", "Not this word. Try again.") }

    /// "5 free a day. In timed games each one costs seconds."
    static func howToReadyHints(freePerDay: Int) -> String {
        String(format: howTo("HowTo.Ready.Hints", "%d free a day. In timed games each one costs seconds."),
               locale: .current, arguments: [freePerDay])
    }
}
