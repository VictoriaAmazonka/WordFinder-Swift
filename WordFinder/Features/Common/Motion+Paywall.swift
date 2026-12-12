import SwiftUI

/// Paywall motion (CLAUDE.md Motion table, "Paywall"): the gold "BUY ONCE" tiles assemble on appear
/// and the buy button has a slow shimmer. Reduce Motion: tiles fade in together, no shimmer loop.
extension Motion {
    /// Delay between two header tiles assembling.
    static let paywallTileStagger: Double = 0.06
    /// Pause before the first tile (lets the sheet finish sliding up).
    static let paywallTileLead: Double = 0.15
    /// Spring of one tile settling into place.
    static let paywallTile = Animation.spring(duration: 0.45, bounce: 0.4)
    /// One shimmer cycle (band crossing + rest, the band is off the button for about half of it).
    static let paywallShimmerCycle: Double = 3.2

    static func paywallTileDelay(index: Int) -> Double {
        paywallTileLead + Double(index) * paywallTileStagger
    }

    /// Start pose of tile `index`: dropped from above, shrunk and tilted (alternating directions).
    static func paywallTileStart(index: Int) -> (offset: CGSize, scale: CGFloat, rotation: Angle) {
        let direction: CGFloat = index.isMultiple(of: 2) ? -1 : 1
        return (CGSize(width: direction * 14, height: -36), 0.4, .degrees(Double(direction) * 14))
    }
}

/// One "BUY ONCE" header tile that assembles into place after `Motion.paywallTileDelay(index:)`,
/// with a selection haptic as it lands. Reduce Motion: a plain fade, one haptic for the whole header.
struct PaywallAssembleModifier: ViewModifier {
    let index: Int
    let isAssembled: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let start = Motion.paywallTileStart(index: index)
        let moved = !isAssembled && !reduceMotion
        content
            .scaleEffect(moved ? start.scale : 1)
            .rotationEffect(moved ? start.rotation : .zero)
            .offset(moved ? start.offset : .zero)
            .opacity(isAssembled ? 1 : 0)
            .animation(reduceMotion ? Motion.fade : Motion.paywallTile.delay(Motion.paywallTileDelay(index: index)),
                       value: isAssembled)
    }
}

/// Slow light band sweeping across a button (the paywall buy button). Off with Reduce Motion or
/// when `isActive` is false.
struct PaywallShimmerModifier: ViewModifier {
    let isActive: Bool
    let cornerRadius: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var phase: CGFloat = 0

    func body(content: Content) -> some View {
        content.overlay {
            if isActive && !reduceMotion {
                GeometryReader { proxy in
                    let width = proxy.size.width
                    let band = max(width * 0.35, 60)
                    LinearGradient(colors: [Ink.text.opacity(0), Ink.text.opacity(0.38), Ink.text.opacity(0)],
                                   startPoint: .leading, endPoint: .trailing)
                        .frame(width: band)
                        .rotationEffect(.degrees(18))
                        // phase 0→1 moves the band from left of the button to twice its width,
                        // so it is visible for about half of the cycle and rests off-screen for the rest.
                        .offset(x: -band + phase * (width * 2 + band))
                        .frame(maxHeight: .infinity)
                }
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .onAppear {
                    phase = 0
                    withAnimation(.linear(duration: Motion.paywallShimmerCycle).delay(0.8).repeatForever(autoreverses: false)) {
                        phase = 1
                    }
                }
                .transition(.opacity)
            }
        }
    }
}

extension View {
    func paywallAssemble(index: Int, isAssembled: Bool) -> some View {
        modifier(PaywallAssembleModifier(index: index, isAssembled: isAssembled))
    }

    func paywallShimmer(isActive: Bool = true, cornerRadius: CGFloat = Ink.Radius.buttonHuge) -> some View {
        modifier(PaywallShimmerModifier(isActive: isActive, cornerRadius: cornerRadius))
    }
}
