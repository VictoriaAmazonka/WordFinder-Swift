import SwiftUI

/// Look of a card container: fill, optional (dashed) border, radius, padding.
struct CardStyle: Sendable {
    var fill: Color
    var border: Color? = nil
    var borderWidth: CGFloat = 1
    var dashed = false
    var radius: CGFloat
    var padding: EdgeInsets

    /// Standard card: `surface`, radius 20, padding 14/16 (quick-play tile, free-words card).
    static let standard = CardStyle(fill: Ink.surface, radius: Ink.Radius.card, padding: EdgeInsets(top: 14, leading: 16, bottom: 14, trailing: 16))
    /// Section card: `surface`, radius 22, padding 16 (Daily "This week").
    static let section = CardStyle(fill: Ink.surface, radius: 22, padding: EdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16))
    /// List item card: `surface`, radius 18, padding 14/16 (word list row on My words).
    static let listItem = CardStyle(fill: Ink.surface, radius: 18, padding: EdgeInsets(top: 14, leading: 16, bottom: 14, trailing: 16))
    /// Row card: `surface`, radius 16, padding 10/14 (category tile, archive row).
    static let row = CardStyle(fill: Ink.surface, radius: Ink.Radius.row, padding: EdgeInsets(top: 10, leading: 14, bottom: 10, trailing: 14))
    /// Hero card: `surfaceHero`, 1 pt `border`, radius 28, padding 20 (Daily challenge on Home).
    static let hero = CardStyle(fill: Ink.surfaceHero, border: Ink.border, borderWidth: 1, radius: Ink.Radius.cardHero, padding: EdgeInsets(top: 20, leading: 20, bottom: 20, trailing: 20))
    /// Premium card: `goldCard`, 1.5 pt `goldBorder`, radius 24, padding 18 (out-of-hints offer, Me "Premium · Founder").
    static let premium = CardStyle(fill: Ink.goldCard, border: Ink.goldBorder, borderWidth: 1.5, radius: Ink.Radius.cardLarge, padding: EdgeInsets(top: 18, leading: 18, bottom: 18, trailing: 18))
    /// Compact Premium banner: radius 18, padding 14/16 ("On a roll?" on Game over).
    static let premiumBanner = CardStyle(fill: Ink.goldCard, border: Ink.goldBorder, borderWidth: 1.5, radius: 18, padding: EdgeInsets(top: 14, leading: 16, bottom: 14, trailing: 16))
    /// Premium row: 1 pt `goldBorder`, radius 16, padding 10/14 ("+21 more" category, archive upsell).
    static let premiumRow = CardStyle(fill: Ink.goldCard, border: Ink.goldBorder, borderWidth: 1, radius: Ink.Radius.row, padding: EdgeInsets(top: 10, leading: 14, bottom: 10, trailing: 14))
    /// Ember soft card: `emberBackground`, radius 18, padding 14/16 ("Review 11 missed words").
    static let emberSoft = CardStyle(fill: Ink.emberBackground, radius: 18, padding: EdgeInsets(top: 14, leading: 16, bottom: 14, trailing: 16))
    /// Selected row: `emberBackground` with a 2 pt ember border, radius 16, padding 10/12 (selected category).
    static let selected = CardStyle(fill: Ink.emberBackground, border: Ink.ember, borderWidth: 2, radius: Ink.Radius.row, padding: EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))
    /// Locked row: `surfaceLocked` with a dashed 1 pt `goldLockedBorder`, radius 16, padding 10/14 (locked category).
    static let locked = CardStyle(fill: Ink.surfaceLocked, border: Ink.goldLockedBorder, borderWidth: 1, dashed: true, radius: Ink.Radius.row, padding: EdgeInsets(top: 10, leading: 14, bottom: 10, trailing: 14))
}

/// Card container. Expands to the available width; content aligns per `alignment`.
struct Card<Content: View>: View {
    var style: CardStyle = .standard
    var alignment: Alignment = .leading
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(style.padding)
            .frame(maxWidth: .infinity, alignment: alignment)
            .cardBackground(style)
    }
}

extension View {
    /// Draws a card background (fill, border, clip) behind any view, without padding.
    func cardBackground(_ style: CardStyle) -> some View {
        let shape = RoundedRectangle(cornerRadius: style.radius, style: .continuous)
        return background(style.fill, in: shape)
            .overlay {
                if let border = style.border {
                    shape.strokeBorder(border, style: StrokeStyle(lineWidth: style.borderWidth, dash: style.dashed ? [4, 3] : []))
                }
            }
            .clipShape(shape)
            .contentShape(shape)
    }
}
