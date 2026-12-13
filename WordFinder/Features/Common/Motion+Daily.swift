import SwiftUI

/// Daily Challenge motion (Phase 7), per the Motion table's "Streak / Daily" row: the streak flame on Home
/// flickers, and a finished day's dot fills with a ring burst on the Daily screen. The share card's blocks fill
/// in one after another. Haptics in the views: `success()` with the ring burst, `tap()` elsewhere.
/// Reduce Motion: the flame stays still, the dot fades to filled with no ring, the blocks appear at once.
extension Motion {
    /// The day dot filling (scale 0.6 → 1 with a little overshoot).
    static let dailyDotFill = Animation.spring(duration: 0.4, bounce: 0.45)
    /// The ring expanding and fading around the dot.
    static let dailyRingDuration: Double = 0.6
    /// How far the ring grows (× the dot size).
    static let dailyRingScale: CGFloat = 1.9
    /// Wait after the screen appears before the burst, so the player sees it.
    static let dailyBurstDelay: Double = 0.35
    /// Share card blocks: one after another.
    static let dailyBlock = Animation.spring(duration: 0.35, bounce: 0.3)
    static let dailyBlockStagger: Double = 0.06
    /// Flame flicker: one cycle (scale and tilt), repeating while Home is on screen.
    static let flameCycle: Double = 1.6
}

// MARK: - Ring burst

/// The fill layer of a day dot: hidden until `isFilled`, then it springs in (0.6 → 1) and throws a ring.
/// Reduce Motion: a fade to filled, no ring.
private struct RingBurstModifier: ViewModifier {
    let isBursting: Bool
    let color: Color

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var ringProgress: CGFloat = 1

    func body(content: Content) -> some View {
        content
            .scaleEffect(isBursting || reduceMotion ? 1 : 0.6)
            .opacity(isBursting ? 1 : 0)
            .background {
                if !reduceMotion {
                    Circle()
                        .stroke(color, lineWidth: 3)
                        .scaleEffect(1 + (Motion.dailyRingScale - 1) * ringProgress)
                        .opacity(ringProgress < 1 ? Double(1 - ringProgress) : 0)
                        .allowsHitTesting(false)
                }
            }
            .onChange(of: isBursting) { _, bursting in
                guard bursting, !reduceMotion else { return }
                ringProgress = 0
                withAnimation(.easeOut(duration: Motion.dailyRingDuration)) { ringProgress = 1 }
            }
            .animation(reduceMotion ? Motion.fade : Motion.dailyDotFill, value: isBursting)
    }
}

// MARK: - Flame flicker

/// The streak flame's flicker: a small, slow scale and tilt loop. Reduce Motion: still.
private struct FlameFlickerModifier: ViewModifier {
    let isActive: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if reduceMotion || !isActive {
            content
        } else {
            content.phaseAnimator([0, 1, 2, 3]) { view, phase in
                view
                    .scaleEffect(x: [1, 0.94, 1.04, 0.97][phase], y: [1, 1.08, 0.96, 1.04][phase], anchor: .bottom)
                    .rotationEffect(.degrees([0, -4, 3, -1][phase]), anchor: .bottom)
            } animation: { _ in
                .easeInOut(duration: Motion.flameCycle / 4)
            }
        }
    }
}

// MARK: - Share card blocks

/// A share card block popping in after its turn. Reduce Motion: shown at once.
private struct DailyBlockAppear: ViewModifier {
    let isShown: Bool
    let index: Int

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .scaleEffect(isShown || reduceMotion ? 1 : 0.4)
            .opacity(isShown || reduceMotion ? 1 : 0)
            .animation(reduceMotion ? nil : Motion.dailyBlock.delay(Double(index) * Motion.dailyBlockStagger), value: isShown)
    }
}

extension View {
    /// Day dot fill + ring burst (see `Motion.dailyDotFill`).
    func dailyRingBurst(_ isBursting: Bool, color: Color) -> some View {
        modifier(RingBurstModifier(isBursting: isBursting, color: color))
    }

    /// The streak flame flicker (Home chip). Off when `isActive` is false (no streak) or with Reduce Motion.
    func flameFlicker(_ isActive: Bool = true) -> some View {
        modifier(FlameFlickerModifier(isActive: isActive))
    }

    /// Share card block `index` popping in (staggered).
    func dailyBlockAppear(_ isShown: Bool, index: Int) -> some View {
        modifier(DailyBlockAppear(isShown: isShown, index: index))
    }
}
