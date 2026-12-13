import SwiftUI

/// Categories & difficulty motion: the chosen category tile springs into its ember outline, the Start
/// label rolls to the new choice, and a tapped locked option nudges its gold lock before the paywall
/// opens. Each pairs with a haptic in the view (`select()` for a choice, `tap()` for a locked option).
/// Reduce Motion: the outline and label cross-fade, the lock does not move.
extension Motion {
    /// A category tile becoming the selected one (background, outline, caption color).
    static let categorySelect = Animation.snappy(duration: 0.25)
    /// The Start label changing to the new choice.
    static let categoryStartLabel = Animation.snappy(duration: 0.3)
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

extension View {
    /// Nudges a lock icon when `trigger` changes (tapped locked option).
    func lockNudge(_ trigger: Int) -> some View {
        modifier(LockNudgeModifier(trigger: trigger))
    }
}
