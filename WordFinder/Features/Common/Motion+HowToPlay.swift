import SwiftUI

/// "How to play" motion: a finger traces the first word until the player touches the board.
/// Reduce Motion: no finger and no loop, the whole path is shown as a still picture.
extension Motion {
    /// Wait before the finger starts (the tiles have landed by then).
    static let demoStartDelay: Double = 0.9
    /// One letter of the traced path.
    static let demoStep: Double = 0.42
    /// How long the traced word stays before the finger lifts, and the pause before the next loop.
    static let demoHold: Double = 0.8
    static let demoPause: Double = 0.6
    /// The finger comes back when the board is left empty for this long.
    static let demoIdle: Double = 4
    /// The finger sliding to the next letter.
    static let demoFinger = Animation.easeInOut(duration: 0.36)

    /// How long a solved practice word stays before the next step.
    static let practiceSolvedHold: Double = 1.7
    /// A wrong practice word is cleared after its shake; the explanation stays a little longer.
    static let practiceWrongHold: Double = 1.2

    /// The Hint button breathing until it is tapped (one way).
    static let invitePulseDuration: Double = 0.8
    static let invitePulseScale: CGFloat = 1.03
}

/// Invites a tap: the view slowly breathes with a glow. Reduce Motion: a still glow.
private struct InvitePulseModifier: ViewModifier {
    let isActive: Bool
    let color: Color
    let cornerRadius: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if !isActive {
            content
        } else if reduceMotion {
            content.background { glow(1) }
        } else {
            content.phaseAnimator([false, true]) { view, isUp in
                view
                    .background { glow(isUp ? 1 : 0) }
                    .scaleEffect(isUp ? Motion.invitePulseScale : 1)
            } animation: { _ in
                .easeInOut(duration: Motion.invitePulseDuration)
            }
        }
    }

    private func glow(_ amount: Double) -> some View {
        RoundedRectangle(cornerRadius: cornerRadius + 6, style: .continuous)
            .fill(color.opacity(0.28 * amount))
            .padding(-6)
    }
}

extension View {
    /// Slow breathing glow that invites a tap (see `Motion.invitePulseDuration`).
    func invitePulse(_ isActive: Bool, color: Color, cornerRadius: CGFloat) -> some View {
        modifier(InvitePulseModifier(isActive: isActive, color: color, cornerRadius: cornerRadius))
    }
}
