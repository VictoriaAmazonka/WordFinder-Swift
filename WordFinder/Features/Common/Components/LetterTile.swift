import SwiftUI

/// Visual state of a letter tile (Game mockup).
enum LetterTileState: Sendable, Equatable {
    /// `surfaceRaised` with a 3 pt bottom inner shadow, `text` letter.
    case idle
    /// Ember fill, on-ember letter.
    case selected
    /// Last selected tile: `emberSoft` fill, scaled 1.06.
    case current
    /// Hint target: `tealBackground` fill, teal letter, 2 pt dashed teal outline.
    case hint
    /// Solved word: `success` fill, on-success letter.
    case solved
    /// Not tappable: idle look at 40 % opacity.
    case disabled
}

/// A square letter tile, sized by its parent (width drives size; aspect ratio 1).
/// Radius 16 and letter Unbounded 22/700 at 60 pt; both scale with the tile size.
/// Purely visual: wrap it in a Button or gesture, and set accessibility on the caller.
struct LetterTile: View {
    let letter: String
    var state: LetterTileState = .idle
    /// Delay before the tile turns green (in the correct-word wave: the moment its flip is edge-on).
    var solvedDelay: Double = 0

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            let shape = RoundedRectangle(cornerRadius: side * Ink.Radius.tile / Ink.Size.tile, style: .continuous)
            ZStack {
                shape.fill(fill)
                if state == .idle || state == .disabled {
                    // CSS `box-shadow: inset 0 -3px 0 #16212F`
                    Ink.tileShadow
                        .frame(height: 3)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                        .clipShape(shape)
                }
                if state == .hint {
                    shape.strokeBorder(Ink.teal, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                }
                Text(letter)
                    .font(.unbounded(side * TypeStyle.tileLetter.size / Ink.Size.tile, weight: .bold, relativeTo: nil))
                    .foregroundStyle(foreground)
                    .minimumScaleFactor(0.5)
            }
            .frame(width: side, height: side)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
        .opacity(state == .disabled ? 0.4 : 1)
        .wfScale(state == .current ? Motion.tileCurrentScale : 1)
        .wfAnimation(state == .solved ? Motion.flipColor.delay(solvedDelay) : Motion.tilePop, value: state)
    }

    private var fill: Color {
        switch state {
        case .idle, .disabled: Ink.surfaceRaised
        case .selected: Ink.ember
        case .current: Ink.emberSoft
        case .hint: Ink.tealBackground
        case .solved: Ink.success
        }
    }

    private var foreground: Color {
        switch state {
        case .idle, .disabled: Ink.text
        case .selected, .current: Ink.onEmber
        case .hint: Ink.teal
        case .solved: Ink.onSuccess
        }
    }
}

/// One answer slot above the grid: 34×44, radius 10, Unbounded 19/700, all multiplied by `scale`.
struct AnswerSlot: View {
    enum SlotState: Sendable, Equatable {
        /// 2 pt `track` outline, no letter.
        case empty
        /// `text` fill, dark letter.
        case filled
        /// `success` fill, on-success letter.
        case solved
    }

    var letter: String = ""
    var state: SlotState = .empty
    var scale: CGFloat = 1

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Ink.Radius.slot * scale, style: .continuous)
        Text(letter)
            .textStyle(.slotLetter.scaled(by: scale))
            .foregroundStyle(state == .solved ? Ink.onSuccess : Ink.textOnLight)
            .frame(width: Ink.Size.slotWidth * scale, height: Ink.Size.slotHeight * scale)
            .background {
                switch state {
                case .empty: shape.strokeBorder(Ink.track, lineWidth: 2)
                case .filled: shape.fill(Ink.text)
                case .solved: shape.fill(Ink.success)
                }
            }
    }
}
