#if DEBUG
import Foundation

/// DEBUG-only launch argument `-wfScreen <name>` that opens one screen directly (for screenshots):
/// home, daily, words, me, game (2-minute game), gameOver (sample result), paywall, howToPlay, classic (Home + duration sheet).
enum DebugLaunch {
    enum Screen: String {
        case home, daily, words, me, game, gameOver, paywall, howToPlay
        /// Home with the Classic duration sheet open.
        case classic
    }

    /// Read from the launch arguments (`-wfScreen me` lands in the arguments domain of `UserDefaults`).
    static var screen: Screen? {
        UserDefaults.standard.string(forKey: "wfScreen").flatMap(Screen.init(rawValue:))
    }

    /// Sample result for `-wfScreen gameOver`: a new best in a 2-minute game.
    static let sampleResult = GameResult(score: 12, mode: .timed(minutes: 2), previousBest: 9)
}
#endif
