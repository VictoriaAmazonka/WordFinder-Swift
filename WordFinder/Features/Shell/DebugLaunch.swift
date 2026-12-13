#if DEBUG
import Foundation

/// DEBUG-only launch argument `-wfScreen <name>` that opens one screen directly (for screenshots):
/// home, daily, words, me, game (2-minute game), outOfHints (game + Out-of-hints sheet), gameOver (sample result), paywall, howToPlay, classic (Home + duration sheet),
/// categories (Categories & difficulty), leaderboard (global rating with fake boards; the nickname picker opens on the first
/// visit unless `-Leaderboard.Nickname <name>` is passed; `-wfLeaderboardMode timed2|timed5|timed10`).
/// `-wfFakeLeaderboard YES` uses the fake boards on other screens too (e.g. the Game over rank row, Me).
/// Daily (Phase 7): `-wfScreen daily` (fake daily board) with `-wfDaily fresh|done|streak` for a fake history
/// (also on `home`); `-wfScreen dailyGame` plays today's puzzle.
/// Ads (Phase 8): `-wfFakeAds YES` uses a fake ad that is always loaded (Out-of-hints video button, "+30 s");
/// `-wfScreen extraTime` (the "+30 s" offer), `-wfScreen trackingExplainer` (the tracking explainer on Game over).
enum DebugLaunch {
    enum Screen: String {
        case home, daily, words, me, game, gameOver, paywall, howToPlay
        /// A 2-minute game with the Out-of-hints sheet open.
        case outOfHints
        /// Home with the Classic duration sheet open.
        case classic
        /// Categories & difficulty.
        case categories
        /// Global rating sheet (fake data, Phase 6).
        case leaderboard
        /// Today's Daily Challenge, being played (Phase 7).
        case dailyGame
        /// A 2-minute game with the "+30 s" offer open (Phase 8; add `-wfFakeAds YES` for a loaded fake ad).
        case extraTime
        /// Game over with the tracking explainer open (Phase 8).
        case trackingExplainer
    }

    static var leaderboardMode: LeaderboardMode {
        UserDefaults.standard.string(forKey: "wfLeaderboardMode").flatMap(LeaderboardMode.init(rawValue:)) ?? .timed5
    }

    /// Read from the launch arguments (`-wfScreen me` lands in the arguments domain of `UserDefaults`).
    static var screen: Screen? {
        UserDefaults.standard.string(forKey: "wfScreen").flatMap(Screen.init(rawValue:))
    }

    /// `-wfGrid 4|5|6` with `-wfScreen game`: stores that grid size before the game starts
    /// (a locked size still falls back to 5×5 for free players: add `-IsPro '<true/>'`).
    static var grid: GridSize? {
        GridSize(rawValue: UserDefaults.standard.integer(forKey: "wfGrid")) // launch arguments arrive as strings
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
