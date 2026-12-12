import SwiftUI

/// Shared animation timings (CLAUDE.md "Motion" table). Every animation in the app comes from here.
///
/// Rules: nothing in the game loop is longer than `Motion.maxDuration`; animations never block input;
/// with Reduce Motion on, movement/scale becomes a fade or nothing (see `wfAnimation`, `wfTransition`).
enum Motion {
    // MARK: Durations (seconds)
    /// Upper bound for any animation in the game loop.
    static let maxDuration: Double = 0.6
    /// Delay between tiles when a new word's tiles drop in.
    static let newWordStagger: Double = 0.025
    /// New word tiles / clue spring duration.
    static let newWordDuration: Double = 0.35
    /// Path line draw between selected tiles.
    static let pathLineDuration: Double = 0.15
    /// Undo / clear: tile shrinks back, slot letter falls out.
    static let undoDuration: Double = 0.2
    /// Skip: grid slides out left, new grid slides in.
    static let skipDuration: Double = 0.3
    /// Delay between tiles when they flip green after a correct word.
    static let correctWaveStagger: Double = 0.04
    /// Fade used instead of movement when Reduce Motion is on.
    static let fadeDuration: Double = 0.2

    // MARK: Animations
    /// New word: tiles drop in, clue fades up.
    static let newWord = Animation.spring(duration: newWordDuration, bounce: 0.25)
    /// Tile pop when tapped/swiped (scale 1.0 → 1.08 → 1.0) and selection color change.
    static let tilePop = Animation.snappy(duration: 0.2)
    /// Peak scale of the tile pop.
    static let tilePopScale: CGFloat = 1.08
    /// Scale of the last selected tile while selected (mockup: 1.06).
    static let tileCurrentScale: CGFloat = 1.06
    /// Path line `trim` animation.
    static let pathLine = Animation.easeOut(duration: pathLineDuration)
    /// Undo / clear.
    static let undo = Animation.easeIn(duration: undoDuration)
    /// Skip grid slide.
    static let skip = Animation.smooth(duration: skipDuration)
    /// Correct word bounce.
    static let correct = Animation.spring(duration: 0.4, bounce: 0.45)
    /// Wrong word shake (drive `ShakeEffect.shakes` from 0 to 1 with this).
    static let shake = Animation.linear(duration: 0.4)
    /// Hint glow pulse (repeat 2×).
    static let hintPulse = Animation.easeInOut(duration: 0.3).repeatCount(4, autoreverses: true)
    /// "−5 s" chip slide up and fade.
    static let penaltyChip = Animation.easeOut(duration: 0.5)
    /// Timer bar shrinking each tick.
    static let timerBar = Animation.linear(duration: 1)
    /// Score counter roll (`contentTransition(.numericText())`).
    static let score = Animation.snappy(duration: 0.3)
    /// Button press feedback.
    static let press = Animation.easeOut(duration: 0.12)
    /// Popups, sheets and small state changes.
    static let sheet = Animation.spring(duration: 0.3, bounce: 0.15)
    /// Game over score count-up, "New best" badge stamp.
    static let stamp = Animation.spring(duration: 0.45, bounce: 0.5)
    /// Fade used as the Reduce Motion fallback.
    static let fade = Animation.easeInOut(duration: fadeDuration)

    /// Stagger delay for the tile at `index` (row-major, so rows drop in one after another).
    static func newWordDelay(index: Int) -> Double {
        Double(index) * newWordStagger
    }

    /// Delay for the step `index` of the correct-word wave (tiles turn green in path order).
    static func waveDelay(index: Int) -> Double {
        min(Double(index) * correctWaveStagger, maxDuration / 2)
    }

    /// The animation to use given Reduce Motion: `animation` normally, a short fade (or nil) when reduced.
    static func resolved(_ animation: Animation?, reduceMotion: Bool, fallback: ReduceMotionFallback = .fade) -> Animation? {
        guard reduceMotion else { return animation }
        switch fallback {
        case .fade: return fade
        case .none: return nil
        }
    }
}

/// What an animation becomes when Reduce Motion is on.
enum ReduceMotionFallback: Sendable {
    /// Short cross-fade.
    case fade
    /// No animation at all.
    case none
}

extension View {
    /// `.animation(_:value:)` that swaps to a fade (or nothing) when Reduce Motion is on.
    func wfAnimation<V: Equatable>(_ animation: Animation?, value: V, reduced fallback: ReduceMotionFallback = .fade) -> some View {
        modifier(ReduceMotionAnimation(animation: animation, value: value, fallback: fallback))
    }

    /// Transition that becomes `.opacity` when Reduce Motion is on.
    func wfTransition(_ transition: AnyTransition) -> some View {
        modifier(ReduceMotionTransition(transition: transition))
    }

    /// Scale effect that is ignored when Reduce Motion is on (movement/scale is replaced by no motion).
    func wfScale(_ scale: CGFloat, anchor: UnitPoint = .center) -> some View {
        modifier(ReduceMotionScale(scale: scale, anchor: anchor))
    }

    /// Horizontal shake for a wrong answer; when Reduce Motion is on the row briefly dims instead.
    /// Increment `trigger` (e.g. `shakes += 1`) inside `withAnimation(Motion.shake)`.
    func shake(_ trigger: CGFloat) -> some View {
        modifier(ShakeModifier(trigger: trigger))
    }
}

/// `withAnimation` that respects Reduce Motion. Pass `reduceMotion` from `@Environment(\.accessibilityReduceMotion)`.
@MainActor
func withWFAnimation<Result>(_ animation: Animation?, reduceMotion: Bool, fallback: ReduceMotionFallback = .fade, _ body: () throws -> Result) rethrows -> Result {
    try withAnimation(Motion.resolved(animation, reduceMotion: reduceMotion, fallback: fallback), body)
}

private struct ReduceMotionAnimation<V: Equatable>: ViewModifier {
    let animation: Animation?
    let value: V
    let fallback: ReduceMotionFallback
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.animation(Motion.resolved(animation, reduceMotion: reduceMotion, fallback: fallback), value: value)
    }
}

private struct ReduceMotionTransition: ViewModifier {
    let transition: AnyTransition
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.transition(reduceMotion ? .opacity : transition)
    }
}

private struct ReduceMotionScale: ViewModifier {
    let scale: CGFloat
    let anchor: UnitPoint
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.scaleEffect(reduceMotion ? 1 : scale, anchor: anchor)
    }
}

/// Horizontal shake for a wrong answer. Animate `shakes` by whole numbers; each unit is 3 oscillations.
struct ShakeEffect: GeometryEffect {
    var shakes: CGFloat
    var amplitude: CGFloat = 10

    var animatableData: CGFloat {
        get { shakes }
        set { shakes = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: amplitude * sin(shakes * .pi * 6), y: 0))
    }
}

private struct ShakeModifier: ViewModifier {
    let trigger: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if reduceMotion {
            // Calm fallback: a brief dim instead of movement.
            content.keyframeAnimator(initialValue: 1.0, trigger: trigger) { view, opacity in
                view.opacity(opacity)
            } keyframes: { _ in
                LinearKeyframe(0.45, duration: 0.1)
                LinearKeyframe(1.0, duration: 0.2)
            }
        } else {
            content.modifier(ShakeEffect(shakes: trigger))
        }
    }
}

/// Press feedback for buttons: scale 0.97 (opacity dip instead when Reduce Motion is on).
struct PressFeedback: ViewModifier {
    let isPressed: Bool
    var scale: CGFloat = 0.97
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .scaleEffect(isPressed && !reduceMotion ? scale : 1)
            .opacity(isPressed ? (reduceMotion ? 0.7 : 0.9) : 1)
            .animation(Motion.press, value: isPressed)
    }
}
