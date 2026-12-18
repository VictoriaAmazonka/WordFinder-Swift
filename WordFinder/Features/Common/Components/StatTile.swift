import SwiftUI

/// Big number over a caption, on a `surface` card (Game over, My words, Me).
/// `.regular`: radius 18, padding 14/10, 4 pt gap (Game over). `.compact`: radius 16, padding 12/6 (My words, Me).
struct StatTile: View {
    enum Size: Sendable {
        case regular
        case compact
    }

    let value: String
    let caption: String
    var valueColor: Color = Ink.text
    var size: Size = .regular
    /// Set on tab pages: shown instead of `value`, counting up each time the page opens.
    var count: Int?

    init(value: String, caption: String, valueColor: Color = Ink.text, size: Size = .regular) {
        self.value = value
        self.caption = caption
        self.valueColor = valueColor
        self.size = size
    }

    init(count: Int, caption: String, valueColor: Color = Ink.text, size: Size = .regular) {
        self.init(value: "\(count)", caption: caption, valueColor: valueColor, size: size)
        self.count = count
    }

    var body: some View {
        VStack(spacing: size == .regular ? 4 : 0) {
            number
                .textStyle(.stat)
                .foregroundStyle(valueColor)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(caption)
                .textStyle(.caption)
                .foregroundStyle(Ink.textMuted)
                .lineLimit(2)
                .multilineTextAlignment(.center)
        }
        .padding(.vertical, size == .regular ? 14 : 12)
        .padding(.horizontal, size == .regular ? 10 : 6)
        .frame(maxWidth: .infinity)
        .background(Ink.surface, in: RoundedRectangle(cornerRadius: size == .regular ? 18 : Ink.Radius.row, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var number: some View {
        if let count {
            PageCountText(count: count)
        } else {
            Text(value).contentTransition(.numericText())
        }
    }
}
