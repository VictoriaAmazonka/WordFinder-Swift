import SwiftUI

/// Wrapping row of chips (8 pt gaps), left-aligned, used for "Words this round".
struct ChipFlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, maxX: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(ProposedViewSize(width: width.isFinite ? width : nil, height: nil))
            if x + size.width > width, x > 0 {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width
            maxX = max(maxX, x)
            x += spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: width.isFinite ? width : maxX, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
            if x + size.width > bounds.maxX, x > bounds.minX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

/// Square score card rendered with `ImageRenderer` for the share sheet. No words (no spoilers):
/// brand, mode, score, "New best" and the stars of the round.
struct GameOverShareCard: View {
    let summary: GameOverSummary

    static let side: CGFloat = 340

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center) {
                Text(verbatim: "WordFinder")
                    .textStyle(.logo)
                    .foregroundStyle(Ink.text)
                Spacer(minLength: 8)
                Chip(summary.modeLabel, systemImage: summary.result.mode.isFreeplay ? "infinity" : "timer", style: .muted)
            }

            Spacer(minLength: 0)

            if summary.result.isRecord {
                Chip(L10n.gameOverNewBest, systemImage: "star.fill", style: .newBest)
                    .padding(.bottom, 10)
            }
            Text(verbatim: "\(summary.result.score)")
                .textStyle(.scoreHuge)
                .foregroundStyle(Ink.text)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            Text(L10n.gameOverShareWordsCaption)
                .textStyle(.body)
                .foregroundStyle(Ink.textMuted)
                .padding(.top, 4)

            Spacer(minLength: 0)

            HStack(spacing: 6) {
                ForEach(Array("WORD".enumerated()), id: \.offset) { index, letter in
                    Text(String(letter))
                        .textStyle(TypeStyle(family: .unbounded, size: 14, weight: .heavy, relativeTo: nil))
                        .foregroundStyle(index == 0 ? Ink.onEmber : Ink.text)
                        .frame(width: 28, height: 28)
                        .background(index == 0 ? Ink.ember : Ink.surfaceRaised,
                                    in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                Spacer(minLength: 8)
                if !summary.starLine.isEmpty {
                    Text(summary.starLine)
                        .textStyle(.calloutStrong)
                        .foregroundStyle(Ink.success)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
        }
        .padding(24)
        .frame(width: Self.side, height: Self.side)
        .background(Ink.background)
        .environment(\.dynamicTypeSize, .large)
    }

    /// Renders the card at 3× for sharing.
    @MainActor
    static func render(_ summary: GameOverSummary) -> Image? {
        let renderer = ImageRenderer(content: GameOverShareCard(summary: summary))
        renderer.scale = 3
        return renderer.uiImage.map { Image(uiImage: $0) }
    }
}
