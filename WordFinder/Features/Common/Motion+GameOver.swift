import SwiftUI

/// Game over motion (CLAUDE.md Motion table: "score counts up from 0, New best badge stamps in,
/// confetti burst, heavy haptic"). Sequence: count-up → stamp + confetti + heavy haptic → automatic
/// paywall (if the triggers ask for one). Nothing here blocks input: buttons work from the first frame.
/// Reduce Motion: no count-up movement (the final score fades in), badge fades in, confetti off.
extension Motion {
    // MARK: Count-up

    /// Count-up length for a score: longer for bigger scores, clamped to 0.5…1.0 s.
    static func scoreCountUpDuration(for score: Int) -> Double {
        min(1.0, max(0.5, 0.35 + 0.05 * Double(score)))
    }

    /// Count-up curve (fast start, gentle landing).
    static func scoreCountUp(for score: Int) -> Animation {
        .timingCurve(0.2, 0.8, 0.3, 1, duration: scoreCountUpDuration(for: score))
    }

    // MARK: Stamp

    /// "New best" badge stamp: drops from a big, tilted badge onto the page with a bounce.
    static let badgeStamp = Animation.spring(duration: 0.4, bounce: 0.45)
    /// Badge scale/rotation before the stamp lands.
    static let badgeStampStartScale: CGFloat = 1.9
    static let badgeStampStartRotation: Double = -10

    // MARK: Confetti

    /// Resting pieces fly from the score to their place.
    static let confettiSettle = Animation.spring(duration: 0.6, bounce: 0.2)
    /// Delay between resting pieces.
    static let confettiStagger: Double = 0.02
    /// Extra pieces shoot out past the resting ones...
    static let confettiBurst = Animation.easeOut(duration: 0.55)
    /// ...then fall a little and fade out.
    static let confettiFade = Animation.easeIn(duration: 0.5).delay(0.35)

    // MARK: Words list / upsell

    /// "+N more" chip expanding into the full word list.
    static let wordsExpand = Animation.spring(duration: 0.35, bounce: 0.2)
    /// Stats, words and upsell fade up after the score.
    static let gameOverReveal = Animation.spring(duration: 0.45, bounce: 0.15)

    // MARK: Automatic paywall

    /// Earliest moment an automatic paywall may cover Game over (after the celebration).
    static let gameOverPaywallDelay: Double = 1.5

    /// When the automatic paywall opens for a given score: after the count-up and the stamp have settled.
    static func gameOverPaywallDelay(for score: Int) -> Double {
        max(gameOverPaywallDelay, scoreCountUpDuration(for: score) + 0.6)
    }
}

/// Integer text that counts smoothly while its `value` animates (drive it with `Motion.scoreCountUp`).
struct CountingNumberText: View, Animatable {
    var value: Double

    var animatableData: Double {
        get { value }
        set { value = newValue }
    }

    var body: some View {
        Text(verbatim: "\(Int(value.rounded()))")
    }
}

extension View {
    /// "New best" badge stamp: scale + tilt → rest with a bounce. With Reduce Motion it only fades in.
    /// Toggle `isStamped` inside `withWFAnimation(Motion.badgeStamp, …)`.
    func badgeStamp(_ isStamped: Bool) -> some View {
        modifier(BadgeStampModifier(isStamped: isStamped))
    }

    /// Section reveal after the score: fades up 12 pt (fade only with Reduce Motion).
    func gameOverReveal(_ isRevealed: Bool) -> some View {
        modifier(RevealModifier(isRevealed: isRevealed))
    }
}

private struct BadgeStampModifier: ViewModifier {
    let isStamped: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let moving = !reduceMotion && !isStamped
        content
            .scaleEffect(moving ? Motion.badgeStampStartScale : 1)
            .rotationEffect(.degrees(moving ? Motion.badgeStampStartRotation : 0))
            .opacity(isStamped ? 1 : 0)
    }
}

private struct RevealModifier: ViewModifier {
    let isRevealed: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .offset(y: isRevealed || reduceMotion ? 0 : 12)
            .opacity(isRevealed ? 1 : 0)
    }
}
