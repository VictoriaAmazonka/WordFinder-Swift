import SwiftUI

/// Look of a pill chip.
struct ChipStyle: Sendable {
    var foreground: Color
    var background: Color
    var iconColor: Color? = nil
    var textStyle: TypeStyle
    var horizontalPadding: CGFloat
    var verticalPadding: CGFloat
    var radius: CGFloat
    /// Fixed height (overrides vertical padding), e.g. 36 for the streak chip.
    var height: CGFloat? = nil
    var iconSize: CGFloat = 14
    var spacing: CGFloat = 6
    var strikethrough = false

    /// Home streak chip: `emberSoft` 15/800 on `emberBackground`, ember flame, 36 pt, radius 18.
    static let streak = ChipStyle(foreground: Ink.emberSoft, background: Ink.emberBackground, iconColor: Ink.ember,
                                  textStyle: .streak, horizontalPadding: 12, verticalPadding: 0, radius: 18, height: 36, iconSize: 16)
    /// Time penalty "−5 s": ember 13/800 on `emberBackground`, padding 3/8, radius 10.
    static let penalty = ChipStyle(foreground: Ink.ember, background: Ink.emberBackground,
                                   textStyle: .footnoteHeavy, horizontalPadding: 8, verticalPadding: 3, radius: 10)
    /// Teal hint-related chip: teal 13/800 on `tealBackground` (e.g. "−5 s" for a hint penalty, hints only).
    static let hint = ChipStyle(foreground: Ink.teal, background: Ink.tealBackground,
                                textStyle: .footnoteHeavy, horizontalPadding: 8, verticalPadding: 3, radius: 10)
    /// Category/difficulty label above the clue: teal 12/800 uppercase tracking 1.2 on `tealBackground`, padding 5/10, radius 10.
    static let category = ChipStyle(foreground: Ink.teal, background: Ink.tealBackground,
                                    textStyle: .chipLabel, horizontalPadding: 10, verticalPadding: 5, radius: 10)
    /// "New best" badge: on-gold 13/800 uppercase tracking 1.2 on gold, padding 6/12, radius 14, star icon.
    static let newBest = ChipStyle(foreground: Ink.onGold, background: Ink.gold,
                                   textStyle: .badge, horizontalPadding: 12, verticalPadding: 6, radius: 14)
    /// Found word: success 14/700 on `successBackground`, padding 7/12, radius 12.
    static let success = ChipStyle(foreground: Ink.success, background: Ink.successBackground,
                                   textStyle: .calloutStrong, horizontalPadding: 12, verticalPadding: 7, radius: 12)
    /// Missed/skipped word: `emberSoft` 14/700 struck through on `emberBackground`.
    static let missed = ChipStyle(foreground: Ink.emberSoft, background: Ink.emberBackground,
                                  textStyle: .calloutStrong, horizontalPadding: 12, verticalPadding: 7, radius: 12, strikethrough: true)
    /// Muted/neutral chip: `textSecondary` 14/700 on `surfaceRaised` ("+9 more").
    static let muted = ChipStyle(foreground: Ink.textSecondary, background: Ink.surfaceRaised,
                                 textStyle: .calloutStrong, horizontalPadding: 12, verticalPadding: 7, radius: 12)
    /// Small action chip: `textSecondary` 13/800 on `surfaceRaised`, padding 6/10, radius 10 ("Look it up").
    static let action = ChipStyle(foreground: Ink.textSecondary, background: Ink.surfaceRaised,
                                  textStyle: .footnoteHeavy, horizontalPadding: 10, verticalPadding: 6, radius: 10)
    /// Count badge inside the Hint button: `textOnLight` 13/800 on teal, padding 1/7, radius 9.
    static let count = ChipStyle(foreground: Ink.textOnLight, background: Ink.teal,
                                 textStyle: .footnoteHeavy, horizontalPadding: 7, verticalPadding: 1, radius: 9)
    /// Premium lock label: gold 14/800 with a lock, no background ("Premium" with a lock on the archive row).
    static let premiumLock = ChipStyle(foreground: Ink.gold, background: .clear,
                                       textStyle: .calloutHeavy, horizontalPadding: 0, verticalPadding: 0, radius: 0)
    /// Solid "PRO" badge: on-gold 11/800 uppercase on gold, padding 2/6, radius 6.
    static let pro = ChipStyle(foreground: Ink.onGold, background: Ink.gold,
                               textStyle: TypeStyle(family: .manrope, size: 11, weight: .heavy, tracking: 0.8, uppercase: true, relativeTo: .caption2),
                               horizontalPadding: 6, verticalPadding: 2, radius: 6, iconSize: 10, spacing: 3)
    /// Score chip in the Game header: 16/800 on `surface`, 44 pt, radius 22, green star.
    static let score = ChipStyle(foreground: Ink.text, background: Ink.surface, iconColor: Ink.success,
                                 textStyle: .scoreChip, horizontalPadding: 12, verticalPadding: 0, radius: 22, height: 44, iconSize: 16)
}

/// Small pill with optional leading SF Symbol. Text is shown as given (pass localized strings).
struct Chip: View {
    let text: String
    var systemImage: String? = nil
    var style: ChipStyle = .muted

    init(_ text: String, systemImage: String? = nil, style: ChipStyle = .muted) {
        self.text = text
        self.systemImage = systemImage
        self.style = style
    }

    var body: some View {
        HStack(spacing: style.spacing) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: style.iconSize, weight: .bold))
                    .foregroundStyle(style.iconColor ?? style.foreground)
                    .accessibilityHidden(true)
            }
            Text(text)
                .textStyle(style.textStyle)
                .strikethrough(style.strikethrough)
                .monospacedDigit()
                .lineLimit(1)
        }
        .foregroundStyle(style.foreground)
        .padding(.horizontal, style.horizontalPadding)
        .padding(.vertical, style.height == nil ? style.verticalPadding : 0)
        .frame(minHeight: style.height)
        .background(style.background, in: RoundedRectangle(cornerRadius: style.radius, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}
