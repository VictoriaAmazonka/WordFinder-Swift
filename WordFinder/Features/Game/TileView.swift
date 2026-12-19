import SwiftUI

/// One letter tile of the Game grid with its motion (Motion table): pop when selected, shrink when
/// removed, flip green in the correct-word wave, teal glow on a hint, flash on a wrong word, drop in
/// with a new word. Input is handled by `GameBoard`, so the tile itself has no gesture.
struct GameTile: View {
    let letter: String
    let state: LetterTileState
    /// Tile side; the corners of the flash and the glow scale with it, like the tile's own.
    var side: CGFloat = Ink.Size.tile
    /// Delay before the green flip starts, by the tile's place in the solved path.
    var waveDelay: Double = 0
    /// Drop-in delay for a new word, `nil` for no drop (skip slides the whole grid instead).
    var dropDelay: Double?
    /// Increments on every hint; the hinted tile glows.
    var hintTrigger: Int = 0
    /// Increments on every wrong word; selected tiles flash.
    var wrongTrigger: Int = 0

    @State private var pops = 0
    @State private var shrinks = 0
    @State private var glows = 0
    @State private var flashes = 0

    var body: some View {
        let radius = side * Ink.Radius.tile / Ink.Size.tile
        LetterTile(letter: letter, state: state, solvedDelay: waveDelay + Motion.flipInDuration)
            .flash(trigger: flashes, cornerRadius: radius)
            .glowPulse(trigger: glows, color: Ink.teal, cornerRadius: radius)
            .tilePop(trigger: pops)
            .tileShrink(trigger: shrinks)
            .flipWave(isOn: state == .solved, delay: waveDelay)
            .dropIn(delay: dropDelay ?? 0, enabled: dropDelay != nil)
            .onChange(of: Self.isSelected(state)) { _, selected in
                if selected {
                    pops += 1
                } else if state == .idle || state == .hint {
                    shrinks += 1
                }
            }
            .onChange(of: hintTrigger) {
                if state == .hint { glows += 1 }
            }
            .onChange(of: wrongTrigger) {
                if Self.isSelected(state) { flashes += 1 }
            }
    }

    static func isSelected(_ state: LetterTileState) -> Bool {
        state == .selected || state == .current
    }
}
