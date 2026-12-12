#if DEBUG
import Foundation

/// DEBUG-only launch argument `-wfScreen <name>` that opens one screen directly (for screenshots):
/// home, daily, words, me, game (2-minute game), outOfHints (game + Out-of-hints sheet), gameOver (sample result), paywall, howToPlay, classic (Home + duration sheet).
enum DebugLaunch {
    enum Screen: String {
        case home, daily, words, me, game, gameOver, paywall, howToPlay
        /// A 2-minute game with the Out-of-hints sheet open.
        case outOfHints
        /// Home with the Classic duration sheet open.
        case classic
    }

    /// Read from the launch arguments (`-wfScreen me` lands in the arguments domain of `UserDefaults`).
    static var screen: Screen? {
        UserDefaults.standard.string(forKey: "wfScreen").flatMap(Screen.init(rawValue:))
    }

    /// Source for `-wfScreen paywall` (`-wfPaywallSource <raw value>`, e.g. `soft_session`; default `settings`).
    /// Premium / Founder on Me: add `-IsPro '<true/>' -IsFounder '<true/>'`.
    static var paywallSource: PaywallSource {
        UserDefaults.standard.string(forKey: "wfPaywallSource").flatMap(PaywallSource.init(rawValue:)) ?? .settings
    }

    /// Sample result for `-wfScreen gameOver`: a new best in a 2-minute game.
    static let sampleResult = GameResult(
        score: 5, mode: .timed(minutes: 2), previousBest: 4,
        words: [
            RoundWord(word: "LINGUIST", hintsUsed: 0, isSolved: true),
            RoundWord(word: "HARBOUR", hintsUsed: 0, isSolved: true),
            RoundWord(word: "CHAMELEON", hintsUsed: 1, isSolved: true),
            RoundWord(word: "BAKER", hintsUsed: 0, isSolved: true),
            RoundWord(word: "GLACIER", hintsUsed: 2, isSolved: false),
            RoundWord(word: "ORBIT", hintsUsed: 2, isSolved: true),
        ],
        elapsedSeconds: 104)
}
#endif
