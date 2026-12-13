import SwiftUI

/// Global rating motion (Phase 6). Rows rise in one after another when a board loads, the player's pinned row
/// slides up from the bottom, rank numbers roll (`numericText`), and the Game over rank row pops in when the
/// server answers. Haptics in the views: `select()` on a switcher change, `soft()` when the rank arrives,
/// `success()` after a nickname is saved, `tap()` elsewhere. Reduce Motion: everything cross-fades, nothing moves.
extension Motion {
    /// One row rising into place.
    static let leaderboardRow = Animation.spring(duration: 0.35, bounce: 0.2)
    /// Delay between rows; only the first `leaderboardStaggeredRows` are staggered (the rest are off screen).
    static let leaderboardRowStagger: Double = 0.025
    static let leaderboardStaggeredRows = 14
    /// How far a row rises.
    static let leaderboardRowOffset: CGFloat = 14
    /// The pinned "You" row sliding up, and the Game over rank row popping in.
    static let leaderboardPinned = Animation.spring(duration: 0.4, bounce: 0.25)
    /// Board switch: old rows fade out before the new ones rise in.
    static let leaderboardSwitch = Animation.easeOut(duration: 0.15)

    static func leaderboardRowDelay(_ index: Int) -> Double {
        Double(min(index, leaderboardStaggeredRows)) * leaderboardRowStagger
    }
}

/// A board row rising into place after `delay` when `isShown` turns on. Reduce Motion: fade only.
private struct LeaderboardRowAppear: ViewModifier {
    let isShown: Bool
    let delay: Double

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(isShown ? 1 : 0)
            .offset(y: isShown || reduceMotion ? 0 : Motion.leaderboardRowOffset)
            .animation(reduceMotion ? Motion.fade : Motion.leaderboardRow.delay(delay), value: isShown)
    }
}

extension View {
    /// Staggered rise of board row `index` (see `Motion.leaderboardRow`).
    func leaderboardRowAppear(_ isShown: Bool, index: Int) -> some View {
        modifier(LeaderboardRowAppear(isShown: isShown, delay: Motion.leaderboardRowDelay(index)))
    }
}
