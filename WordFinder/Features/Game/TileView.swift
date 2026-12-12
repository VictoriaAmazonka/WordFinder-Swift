import SwiftUI

/// One tappable letter tile in the Game grid (Game mockup: 60 pt, radius 16, Unbounded 22/700).
/// The tile is sized by the grid; the visual comes from the design-system `LetterTile`.
struct TileButton: View {
    let tile: Tile
    let state: LetterTileState
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            LetterTile(letter: tile.letter, state: state)
        }
        .buttonStyle(TilePressStyle())
        .accessibilityLabel(L10n.gameLetter(tile.letter))
        .accessibilityAddTraits(tile.isChecked ? .isSelected : [])
    }
}

/// Quick press feedback; the next tap is never blocked by it.
private struct TilePressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .wfScale(configuration.isPressed ? 0.94 : 1)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
    }
}
