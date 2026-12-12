import SwiftUI

/// One letter tile. Port of `CharButtonView`.
struct TileFace: View {
    let letter: String
    var isChecked = false
    var isFixed = false
    var size: CGFloat = 48

    private var color: Color {
        if isFixed { return .wfAccentStrong }
        if isChecked { return .wfAccent }
        return .wfPrimary
    }

    var body: some View {
        Text(letter)
            .font(.system(size: size * 0.46, weight: .medium))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(color, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
            .animation(.easeOut(duration: 0.12), value: color)
    }
}

struct TileButton: View {
    let tile: Tile
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            TileFace(letter: tile.letter, isChecked: tile.isChecked, isFixed: tile.isFixed)
        }
        .buttonStyle(TilePressStyle())
        .accessibilityLabel(tile.letter)
        .accessibilityAddTraits(tile.isChecked ? .isSelected : [])
    }
}

private struct TilePressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
    }
}
