import SwiftUI

/// Sizes of the Game and How to play screens for the space they have. Phones (and narrow iPad windows) keep the
/// mockup's sizes; from `regularWidth` up the board, slots and clue grow, and a window wider than tall puts the
/// board beside the clue and the buttons.
nonisolated struct GameLayout: Equatable {
    static let regularWidth: CGFloat = 600

    let isRegular: Bool
    let isWide: Bool
    /// Room for larger text and slots too; a low window keeps the slots and makes the clue smaller.
    private let isRoomy: Bool

    init(size: CGSize) {
        isRegular = size.width >= Self.regularWidth
        isWide = isRegular && size.width > size.height
        isRoomy = isRegular && size.height >= Self.regularWidth
    }

    /// Largest board, as a multiple of `GameBoard.maxWidth(for:)`.
    var boardScale: CGFloat { isRegular ? 1.7 : 1 }
    /// Largest answer slot, as a multiple of the 34×44 one.
    var slotScale: CGFloat { isRoomy ? 1.35 : 1 }
    /// Clue text, as a multiple of `TypeStyle.clue`.
    var clueScale: CGFloat { isRoomy ? 1.25 : (isRegular ? 0.85 : 1) }
    var contentWidth: CGFloat { isWide ? 1120 : (isRegular ? 680 : 500) }
}

/// Places four views: clue, answer row, board, controls. Tall: one under the other. Wide: the board on the
/// trailing side, the rest beside it with the controls level with the board's bottom edge. The board takes the
/// space the others leave. One layout for both, so turning the iPad keeps the board and its state.
struct GameStage: Layout {
    let layout: GameLayout
    /// Side of the board when there is room for it.
    let maxBoardSide: CGFloat
    var answerSpacing: CGFloat = 22
    var boardSpacing: CGFloat = 22
    var controlsSpacing: CGFloat = 18
    /// Tall layout: controls at the bottom of the screen instead of right under the board.
    var pinsControls = false

    private static let columnGap: CGFloat = 40
    private static let minColumnWidth: CGFloat = 300

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 4 else { return }
        if layout.isWide {
            placeWide(in: bounds, subviews)
        } else {
            placeTall(in: bounds, subviews)
        }
    }

    private func placeTall(in bounds: CGRect, _ subviews: Subviews) {
        let heights = heights(subviews, width: bounds.width)
        let others = heights.clue + answerSpacing + heights.answer + boardSpacing + controlsSpacing + heights.controls
        let side = max(0, min(maxBoardSide, bounds.width, bounds.height - others))
        // A large screen has room to spare: center the game in it.
        var y = bounds.minY + (layout.isRegular && !pinsControls ? max(0, bounds.height - others - side) / 2 : 0)
        place(subviews[0], x: bounds.midX, y: y, width: bounds.width, height: heights.clue)
        y += heights.clue + answerSpacing
        place(subviews[1], x: bounds.midX, y: y, width: bounds.width, height: heights.answer)
        y += heights.answer + boardSpacing
        place(subviews[2], x: bounds.midX, y: y, width: side, height: side)
        y += side + controlsSpacing
        if pinsControls { y = max(y, bounds.maxY - heights.controls) }
        place(subviews[3], x: bounds.midX, y: y, width: bounds.width, height: heights.controls)
    }

    private func placeWide(in bounds: CGRect, _ subviews: Subviews) {
        let side = max(0, min(maxBoardSide, bounds.height, bounds.width - Self.columnGap - Self.minColumnWidth))
        let width = bounds.width - Self.columnGap - side
        let heights = heights(subviews, width: width)
        let text = heights.clue + answerSpacing + heights.answer
        let height = max(side, min(bounds.height, text + controlsSpacing + heights.controls))
        let top = bounds.midY - height / 2
        let midX = bounds.minX + width / 2

        place(subviews[2], x: bounds.maxX - side / 2, y: bounds.midY - side / 2, width: side, height: side)
        let controlsY = top + height - heights.controls
        place(subviews[3], x: midX, y: controlsY, width: width, height: heights.controls)
        let textY = top + max(0, controlsY - controlsSpacing - top - text) / 2
        place(subviews[0], x: midX, y: textY, width: width, height: heights.clue)
        place(subviews[1], x: midX, y: textY + heights.clue + answerSpacing, width: width, height: heights.answer)
    }

    private func heights(_ subviews: Subviews, width: CGFloat) -> (clue: CGFloat, answer: CGFloat, controls: CGFloat) {
        let proposal = ProposedViewSize(width: width, height: nil)
        return (subviews[0].sizeThatFits(proposal).height, subviews[1].sizeThatFits(proposal).height,
                subviews[3].sizeThatFits(proposal).height)
    }

    private func place(_ subview: LayoutSubview, x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat) {
        subview.place(at: CGPoint(x: x, y: y), anchor: .top, proposal: ProposedViewSize(width: width, height: height))
    }
}
