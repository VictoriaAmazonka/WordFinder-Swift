import SwiftUI

/// Small "Soon" pill on entry points for features from later phases.
struct SoonChip: View {
    enum Variant {
        /// Muted text on `surfaceRaised` (cards, rows).
        case muted
        /// On-ember text on a translucent dark pill (inside ember buttons).
        case onEmber
    }

    var variant: Variant = .muted

    var body: some View {
        Chip(L10n.shellSoon, style: style)
    }

    private var style: ChipStyle {
        switch variant {
        case .muted:
            ChipStyle(foreground: Ink.textMuted, background: Ink.surfaceRaised, textStyle: .chipLabel,
                      horizontalPadding: 8, verticalPadding: 3, radius: 8)
        case .onEmber:
            ChipStyle(foreground: Ink.onEmber, background: Ink.onEmber.opacity(0.14), textStyle: .chipLabel,
                      horizontalPadding: 8, verticalPadding: 3, radius: 8)
        }
    }
}
