import SwiftUI

/// What the share card and share text say about one daily: never the words, only how each went.
struct DailySummary: Equatable {
    let result: DailyResult
    let streak: Int
    let date: Date

    /// "1:42".
    static func clock(_ seconds: Int) -> String {
        let seconds = max(0, seconds)
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    var time: String { Self.clock(result.seconds) }

    /// "12 Dec" in the UI language.
    var dateLabel: String { date.formatted(.dateTime.day().month(.abbreviated)) }

    var accessibilityLabel: String {
        L10n.dailyCardLabel(solved: result.solved,
                            clean: result.marks.filter { $0 == .solved }.count,
                            hinted: result.marks.filter { $0 == .hinted }.count,
                            missed: result.marks.filter { $0 == .missed }.count)
    }

    /// Share text without spoilers: number, words solved and time, the five blocks, the streak.
    var shareText: String {
        var lines = [L10n.dailyShareHeadline(number: result.number, solved: result.solved, time: time),
                     result.marks.map(Self.emoji).joined()]
        if streak > 0 { lines.append(L10n.dailyDaysInARow(streak)) }
        return lines.joined(separator: "\n")
    }

    static func emoji(_ mark: DailyMark) -> String {
        switch mark {
        case .solved: "🟩"
        case .hinted: "🟦"
        case .missed: "⬜"
        }
    }
}

/// The light share card (Daily mockup): logo and number, date, five blocks (green no hint, teal with a hint,
/// grey missed), solved / time / streak. Shown on the Daily screen and rendered as an image for sharing.
struct DailyShareCard: View {
    let summary: DailySummary
    /// Blocks pop in one after another on screen; the rendered image always shows them.
    var blocksShown = true

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("\(Text(verbatim: "Word"))\(Text(verbatim: "Finder").foregroundStyle(Ink.Share.ember)) \(Text(verbatim: "#\(summary.result.number)"))")
                    .textStyle(.brandSmall)
                    .foregroundStyle(Ink.Share.text)
                Spacer(minLength: 8)
                Text(summary.dateLabel)
                    .textStyle(.footnoteHeavy)
                    .foregroundStyle(Ink.Share.textMuted)
            }
            HStack(spacing: 8) {
                ForEach(Array(summary.result.marks.enumerated()), id: \.offset) { index, mark in
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(color(mark))
                        .frame(height: 54)
                        .dailyBlockAppear(blocksShown, index: index)
                }
            }
            .padding(.top, 22)
            .padding(.bottom, 18)
            .accessibilityElement()
            .accessibilityLabel(summary.accessibilityLabel)
            HStack(alignment: .bottom, spacing: 22) {
                stat("\(summary.result.solved)/5", L10n.dailySolved)
                stat(summary.time, L10n.dailyTime)
                if summary.streak > 0 {
                    stat("\(summary.streak)", L10n.dailyDayStreak, tint: Ink.Share.ember)
                }
            }
        }
        .padding(22)
        .background(Ink.Share.background, in: RoundedRectangle(cornerRadius: Ink.Radius.cardHero, style: .continuous))
    }

    private func stat(_ value: String, _ label: String, tint: Color = Ink.Share.text) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value)
                .textStyle(.statLarge)
                .foregroundStyle(tint)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(label)
                .textStyle(.captionStrong)
                .foregroundStyle(Ink.Share.textMuted)
                .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }

    private func color(_ mark: DailyMark) -> Color {
        switch mark {
        case .solved: Ink.Share.solved
        case .hinted: Ink.Share.hinted
        case .missed: Ink.Share.empty
        }
    }

    /// Renders the card at 3× (350 pt wide) for sharing.
    @MainActor
    static func render(_ summary: DailySummary) -> Image? {
        let renderer = ImageRenderer(content: DailyShareCard(summary: summary).frame(width: 350).padding(12)
            .background(Ink.background))
        renderer.scale = 3
        return renderer.uiImage.map { Image(uiImage: $0) }
    }
}
