import SwiftUI

/// Shared animation timings (CLAUDE.md "Motion" rules). Every animation in the app comes from here.
///
/// Rules: nothing in the game loop is longer than `Motion.maxDuration`; animations never block input;
/// with Reduce Motion on, movement/scale becomes a fade or nothing (see `wfAnimation`, `wfTransition`).
enum Motion {
    // MARK: Durations (seconds)
    /// Upper bound for any animation in the game loop.
    static let maxDuration: Double = 0.6
    /// Delay between tiles of one row when a new word's tiles drop in.
    static let newWordStagger: Double = 0.025
    /// Delay between rows when a new word's tiles drop in (rows land one after another).
    static let newWordRowStagger: Double = 0.05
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
    /// The last tile of the wave starts at most this late (long words flip with a shorter stagger).
    static let correctWaveSpread: Double = 0.3
    /// One tile's flip: closing until it is edge-on (it turns green there), then opening.
    static let flipInDuration: Double = 0.1
    static let flipOutDuration: Double = 0.15
    /// How long the finished, all-green word stays on screen after the last tile has flipped.
    static let solvedPause: Double = 0.35
    /// Holding the back button this long clears the whole answer.
    static let clearPressDuration: Double = 0.45
    /// How long the "WORD · +1 word ★★★" banner replaces the controls (tap ends it early).
    static let solvedBannerDuration: Double = 1.1
    /// How long a letter revealed by a hint stays teal before it turns into a selected one.
    static let hintReveal: Double = 0.5
    /// How long the "−5 s" chip stays next to the timer.
    static let penaltyChipVisible: Double = 1.0
    /// Small toasts over the grid ("No hints for this word", skipped answer).
    static let toastDuration: Double = 1.6
    /// The timer turns ember and pulses in the last seconds.
    static let timerWarningSeconds = 10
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
    /// The change to green, hidden in the edge-on moment of the flip.
    static let flipColor = Animation.linear(duration: 0.03)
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
    /// Hint glow pulse (2 pulses, see `glowPulse`).
    static let hintPulse = Animation.easeInOut(duration: 0.15)
    /// Correct banner and toasts appearing/disappearing.
    static let banner = Animation.spring(duration: 0.3, bounce: 0.2)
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

    /// Stagger delay for the tile at `index` of a `size`×`size` grid: rows drop in one after another,
    /// tiles within a row 25 ms apart. The last tile starts at 0.3 s, so the whole drop ends by ≈ 0.6 s.
    static func newWordDelay(index: Int, size: Int = 5) -> Double {
        Double(index / size) * newWordRowStagger + Double(index % size) * newWordStagger
    }

    /// Delay for the step `index` of the correct-word wave (tiles turn green in path order).
    static func waveDelay(index: Int, count: Int) -> Double {
        Double(index) * min(correctWaveStagger, correctWaveSpread / Double(max(count - 1, 1)))
    }

    /// How long a solved board of `count` letters stays before the next word drops in (any touch ends it
    /// early): the whole wave, then a pause with every tile green.
    static func correctHold(count: Int) -> Double {
        waveDelay(index: max(count - 1, 0), count: count) + flipInDuration + flipOutDuration + solvedPause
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

    /// Tap/swipe: scale 1.0 → 1.08 → 1.0 each time `trigger` changes (no motion with Reduce Motion).
    func tilePop<T: Equatable & Sendable>(trigger: T) -> some View {
        modifier(KeyframeScale(trigger: trigger, peak: Motion.tilePopScale, up: 0.08, down: 0.14))
    }

    /// Undo / clear: the tile shrinks back (1.0 → 0.86 → 1.0, 0.2 s) when `trigger` changes.
    func tileShrink<T: Equatable & Sendable>(trigger: T) -> some View {
        modifier(KeyframeScale(trigger: trigger, peak: 0.86, up: 0.08, down: 0.12))
    }

    /// Correct word: the answer row bounces once when `trigger` changes.
    func wordBounce<T: Equatable & Sendable>(trigger: T) -> some View {
        modifier(KeyframeScale(trigger: trigger, peak: 1.08, up: 0.12, down: 0.22))
    }

    /// Timer in the last seconds: a short pulse when `trigger` changes.
    func timerPulse<T: Equatable & Sendable>(trigger: T) -> some View {
        modifier(KeyframeScale(trigger: trigger, peak: 1.12, up: 0.1, down: 0.2))
    }

    /// New word: drops in from above after `delay` (Reduce Motion: fades in).
    func dropIn(delay: Double, enabled: Bool = true) -> some View {
        modifier(DropInModifier(delay: delay, enabled: enabled))
    }

    /// Correct word: the tile flips (horizontal squash) after `delay` once `isOn` becomes true.
    /// Pair with a color change delayed by the same amount. No motion with Reduce Motion.
    func flipWave(isOn: Bool, delay: Double) -> some View {
        modifier(FlipWaveModifier(isOn: isOn, delay: delay))
    }

    /// Hint: a teal glow pulses twice when `trigger` changes (Reduce Motion: one soft glow).
    func glowPulse<T: Equatable & Sendable>(trigger: T, color: Color, cornerRadius: CGFloat) -> some View {
        modifier(GlowPulseModifier(trigger: trigger, color: color, cornerRadius: cornerRadius))
    }

    /// Wrong word: the tile flashes briefly when `trigger` changes (light only, no movement).
    func flash<T: Equatable & Sendable>(trigger: T, cornerRadius: CGFloat) -> some View {
        modifier(FlashModifier(trigger: trigger, cornerRadius: cornerRadius))
    }

    /// Horizontal shake for a wrong answer; when Reduce Motion is on the row briefly dims instead.
    /// Increment `trigger` (e.g. `shakes += 1`) inside `withAnimation(Motion.shake)`.
    func shake(_ trigger: CGFloat) -> some View {
        modifier(ShakeModifier(trigger: trigger))
    }
}

/// `withAnimation` that respects Reduce Motion. Pass `reduceMotion` from `@Environment(\.accessibilityReduceMotion)`.
@MainActor
@discardableResult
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

/// Scale keyframes: 1 → `peak` → 1 whenever `trigger` changes. Nothing when Reduce Motion is on.
private struct KeyframeScale<T: Equatable & Sendable>: ViewModifier {
    let trigger: T
    let peak: CGFloat
    let up: Double
    let down: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if reduceMotion {
            content
        } else {
            content.keyframeAnimator(initialValue: CGFloat(1), trigger: trigger) { view, scale in
                view.scaleEffect(scale)
            } keyframes: { _ in
                CubicKeyframe(peak, duration: up)
                // Not a spring: one cut short by its duration would leave the view off scale.
                CubicKeyframe(1, duration: down)
            }
        }
    }
}

private struct DropInModifier: ViewModifier {
    let delay: Double
    let enabled: Bool
    @State private var isIn = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(isIn || !enabled ? 1 : 0)
            .offset(y: isIn || !enabled || reduceMotion ? 0 : -28)
            .onAppear {
                guard !isIn else { return }
                guard enabled else {
                    // Already in place. Without this, `enabled` turning true later would hide the tile.
                    isIn = true
                    return
                }
                let animation = reduceMotion ? Motion.fade.delay(delay / 2) : Motion.newWord.delay(delay)
                withAnimation(animation) { isIn = true }
            }
    }
}

private struct FlipWaveModifier: ViewModifier {
    let isOn: Bool
    let delay: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if reduceMotion {
            content
        } else {
            content.keyframeAnimator(initialValue: CGFloat(1), trigger: isOn) { view, xScale in
                view.scaleEffect(x: xScale, y: 1)
            } keyframes: { _ in
                // Turning green flips; leaving the solved state does nothing (peak 1).
                let peak: CGFloat = isOn ? 0.05 : 1
                LinearKeyframe(CGFloat(1), duration: max(delay, 0.001))
                CubicKeyframe(peak, duration: Motion.flipInDuration)
                CubicKeyframe(CGFloat(1), duration: Motion.flipOutDuration)
            }
        }
    }
}

private struct GlowPulseModifier<T: Equatable & Sendable>: ViewModifier {
    let trigger: T
    let color: Color
    let cornerRadius: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.keyframeAnimator(initialValue: 0.0, trigger: trigger) { view, glow in
            view
                .background {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(color.opacity(0.55 * glow))
                        .blur(radius: 10)
                        .scaleEffect(1 + 0.12 * glow)
                }
        } keyframes: { _ in
            // Two pulses, 0.6 s in all; Reduce Motion: one soft glow (the second pulse stays dark).
            CubicKeyframe(reduceMotion ? 0.6 : 1.0, duration: 0.15)
            CubicKeyframe(reduceMotion ? 0.4 : 0.15, duration: 0.15)
            CubicKeyframe(reduceMotion ? 0.2 : 1.0, duration: 0.15)
            CubicKeyframe(0.0, duration: 0.15)
        }
    }
}

private struct FlashModifier<T: Equatable & Sendable>: ViewModifier {
    let trigger: T
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        // Read on the main actor: the animator's content closure is nonisolated.
        let tint = Ink.text
        return content.keyframeAnimator(initialValue: 0.0, trigger: trigger) { view, amount in
            view.overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(tint.opacity(0.45 * amount))
                    .allowsHitTesting(false)
            }
        } keyframes: { _ in
            LinearKeyframe(1, duration: 0.07)
            LinearKeyframe(0, duration: 0.2)
        }
    }
}

/// "+1" that floats up and fades (Reduce Motion: fades in place). Insert it to play it once.
struct FloatUpLabel: View {
    let text: String
    var color: Color = Ink.success
    @State private var isUp = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Text(text)
            .textStyle(.scoreChip)
            .foregroundStyle(color)
            .offset(y: isUp && !reduceMotion ? -26 : 0)
            .opacity(isUp ? 0 : 1)
            .onAppear {
                withAnimation(.easeOut(duration: Motion.maxDuration)) { isUp = true }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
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
