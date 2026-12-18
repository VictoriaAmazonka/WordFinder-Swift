import SwiftUI

/// "Daily challenge #18": the title of the Daily panels, in the style of the Daily row on Home.
struct DailyPanelTitle: View {
    let number: Int

    var body: some View {
        Text("\(Text(L10n.dailyHomeTitle)) \(Text(verbatim: "#\(number)").foregroundStyle(Ink.emberSoft))")
            .textStyle(.modeRowTitle)
            .foregroundStyle(Ink.text)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Today's result on the Daily screen: number and date, one bar per word (green no hint, teal with a hint,
/// grey missed), solved and time. Calm like the Home rows; the streak is in "This week" just below.
/// The image that is shared is the light `DailyShareCard`.
struct DailyResultCard: View {
    let summary: DailySummary
    /// Bars pop in one after another.
    var barsShown = true

    var body: some View {
        Card(style: .dailyPanel) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    DailyPanelTitle(number: summary.result.number)
                    Spacer(minLength: 8)
                    Text(summary.dateLabel)
                        .textStyle(.footnoteLight)
                        .foregroundStyle(Ink.textMuted)
                }
                HStack(spacing: 6) {
                    ForEach(Array(summary.result.marks.enumerated()), id: \.offset) { index, mark in
                        Capsule()
                            .fill(color(mark))
                            .frame(height: 8)
                            .dailyBlockAppear(barsShown, index: index)
                    }
                }
                .accessibilityElement()
                .accessibilityLabel(summary.accessibilityLabel)
                HStack(alignment: .firstTextBaseline, spacing: 20) {
                    stat("\(summary.result.solved)/\(DailyPicker.wordsPerDay)", L10n.dailySolved)
                    stat(summary.time, L10n.dailyTime)
                }
            }
        }
    }

    private func stat(_ value: String, _ label: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text(value)
                .textStyle(.dailyRowTitle)
                .foregroundStyle(Ink.text)
                .monospacedDigit()
            Text(label)
                .textStyle(.footnoteLight)
                .foregroundStyle(Ink.textMuted)
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }

    private func color(_ mark: DailyMark) -> Color {
        switch mark {
        case .solved: Ink.success
        case .hinted: Ink.teal
        case .missed: Ink.dash
        }
    }
}

extension CardStyle {
    /// Main panel of the Daily screen: `surface`, radius 24, padding 20 (like the Home rows).
    static let dailyPanel = CardStyle(fill: Ink.surface, radius: Ink.Radius.cardLarge,
                                      padding: EdgeInsets(top: 20, leading: 20, bottom: 20, trailing: 20))
}
