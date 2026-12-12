import SwiftUI

/// Section title with an optional trailing link or note, baseline aligned.
/// `.section` = "Quick play | Categories & difficulty" (17/800 + teal 14/700 link, inset 2 pt).
/// `.small` = "Words this round" / "This week" (15/800). `.group` = "DIFFICULTY" (13/800 uppercase muted, trailing note 13 muted).
struct SectionHeader: View {
    enum Style: Sendable {
        case section
        case small
        case group
    }

    let title: String
    var style: Style = .section
    /// Trailing link title; shown as a teal link when `action` is set, as a muted note otherwise.
    var trailing: String? = nil
    var trailingColor: Color? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .textStyle(titleStyle)
                .foregroundStyle(style == .group ? Ink.textMuted : Ink.text)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            if let trailing {
                if let action {
                    Button(trailing, action: action)
                        .buttonStyle(TextLinkButtonStyle(color: trailingColor ?? Ink.teal,
                                                         textStyle: style == .group ? .footnote : .calloutStrong))
                } else {
                    Text(trailing)
                        .textStyle(style == .group ? .footnoteRegular : .footnote)
                        .foregroundStyle(trailingColor ?? Ink.textMuted)
                }
            }
        }
        .padding(.horizontal, style == .section ? 2 : 0)
    }

    private var titleStyle: TypeStyle {
        switch style {
        case .section: .section
        case .small: .sectionSmall
        case .group: .groupLabel
        }
    }
}
