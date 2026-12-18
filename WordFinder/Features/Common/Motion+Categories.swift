import SwiftUI

/// Categories & difficulty motion: the cards drop in one after another, the ember outline slides to the
/// chosen difficulty or grid, its icon pops and stays alive (leaf sways, flame flickers, bolt strikes),
/// the chosen mini board traces a word. The chosen category tile springs into its ember outline, the Start
/// label rolls to the new choice, and a tapped locked option nudges its gold lock before the paywall
/// opens.
/// Reduce Motion: cards, outline and label cross-fade; icons and the lock do not move.
extension Motion {
    /// A category tile becoming the selected one (background, outline, caption color).
    static let categorySelect = Animation.snappy(duration: 0.25)
    /// The Start label changing to the new choice.
    static let categoryStartLabel = Animation.snappy(duration: 0.3)
    /// The outline sliding to another difficulty or grid card.
    static let setupCardSelect = Animation.spring(duration: 0.35, bounce: 0.25)
    /// Entrance: delay between cards. Cards past the limit (below the fold) are simply there.
    static let setupEntranceStagger: Double = 0.03
    static let setupEntranceLimit = 14
    static func setupEntranceDelay(index: Int) -> Double { Double(index) * setupEntranceStagger }
    /// One tile of the mini board's traced word.
    static func gridTrace(step: Int) -> Animation { .easeOut(duration: 0.15).delay(Double(step) * 0.045) }
    /// A newly chosen icon popping.
    static let selectionPopPeak: CGFloat = 1.18
    static let selectionPopUp: Double = 0.12
    static let selectionPopDown: Double = 0.2
    /// Idle loop of the chosen difficulty icon, one way.
    static func setupIconIdle(_ difficulty: Complexity) -> Animation {
        switch difficulty {
        case .easy: .easeInOut(duration: 1.3)
        case .medium: .easeInOut(duration: 0.5)
        case .hard: .spring(duration: 0.7, bounce: 0.6)
        }
    }
    /// A category's progress bar filling.
    static let categoryProgress = Animation.easeOut(duration: 0.5)
    /// One lock nudge: a quick tilt left, right and back (0.36 s in all).
    static let lockNudgeAngles: [Double] = [-14, 12, -6, 0]
    static let lockNudgeStep: Double = 0.09
}

/// Tilts a lock icon left and right each time `trigger` changes. Reduce Motion: no movement.
struct LockNudgeModifier: ViewModifier {
    let trigger: Int

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if reduceMotion {
            content
        } else {
            content.keyframeAnimator(initialValue: 0.0, trigger: trigger) { view, angle in
                view.rotationEffect(.degrees(angle), anchor: .top)
            } keyframes: { _ in
                KeyframeTrack {
                    for angle in Motion.lockNudgeAngles {
                        CubicKeyframe(angle, duration: Motion.lockNudgeStep)
                    }
                }
            }
        }
    }
}

/// Pops a view once when it becomes selected. Reduce Motion: no movement.
private struct SelectionPopModifier: ViewModifier {
    let isSelected: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if reduceMotion {
            content
        } else {
            // Losing the selection plays nothing (peak 1).
            let peak = isSelected ? Motion.selectionPopPeak : 1
            content.keyframeAnimator(initialValue: CGFloat(1), trigger: isSelected) { view, scale in
                view.scaleEffect(scale)
            } keyframes: { _ in
                CubicKeyframe(peak, duration: Motion.selectionPopUp)
                CubicKeyframe(CGFloat(1), duration: Motion.selectionPopDown)
            }
        }
    }
}

/// Idle loop of the chosen difficulty icon. Reduce Motion: still.
private struct SetupIconIdle: ViewModifier {
    let difficulty: Complexity
    let isActive: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if isActive && !reduceMotion {
            let difficulty = difficulty
            content.phaseAnimator([false, true]) { view, isOn in
                switch difficulty {
                case .easy:
                    view.rotationEffect(.degrees(isOn ? 12 : -12), anchor: .bottom)
                case .medium:
                    view.scaleEffect(x: isOn ? 0.94 : 1.04, y: isOn ? 1.14 : 0.94, anchor: .bottom)
                case .hard:
                    view.scaleEffect(isOn ? 1.16 : 0.92).rotationEffect(.degrees(isOn ? 6 : -6))
                }
            } animation: { _ in
                Motion.setupIconIdle(difficulty)
            }
        } else {
            content
        }
    }
}

extension View {
    /// Pops once when `isSelected` becomes true.
    func selectionPop(_ isSelected: Bool) -> some View {
        modifier(SelectionPopModifier(isSelected: isSelected))
    }

    /// Keeps the chosen difficulty icon moving.
    func setupIconIdle(_ difficulty: Complexity, isActive: Bool) -> some View {
        modifier(SetupIconIdle(difficulty: difficulty, isActive: isActive))
    }

    /// Nudges a lock icon when `trigger` changes (tapped locked option).
    func lockNudge(_ trigger: Int) -> some View {
        modifier(LockNudgeModifier(trigger: trigger))
    }
}
