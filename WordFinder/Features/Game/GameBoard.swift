import SwiftUI

/// What the grid shows: a value, so the view can keep drawing a finished word's board (green wave,
/// slide out) after the engine has already moved on.
struct BoardSnapshot: Equatable {
    /// `GameEngine.wordSerial` of the word; board identity for transitions.
    var serial: Int
    /// Row-major letters.
    var letters: [String]
    /// Selected tiles in answer order.
    var path: [Int]
    /// The letter a hint just selected: drawn teal for a moment before it turns ember.
    var hinted: Int?
    /// The whole path is drawn green (correct word).
    var isSolved = false

    func state(at index: Int) -> LetterTileState {
        if let order = path.firstIndex(of: index) {
            if isSolved { return .solved }
            if index == hinted { return .hint }
            return order == path.count - 1 ? .current : .selected
        }
        return .idle
    }
}

/// The letter grid with the path line on top and one gesture for tap and swipe. 5×5 is the mockup
/// (Game.dc.html: 332 pt, 60 pt tiles, gap 8); 4×4 uses 72 pt tiles (312 pt) and 6×6 uses 52 pt tiles
/// with a 6 pt gap (342 pt, the full focused-screen width), so every tile stays above the 44 pt touch target.
///
/// - touching an unselected tile selects it at once; lifting on a selected tile without moving removes it
///   (and the letters after it);
/// - moving onto other tiles calls `onEnter` (the engine adds neighbours, or backtracks). A swipe only counts
///   from the end of the path: one that starts elsewhere waits until the finger reaches the last letter.
struct GameBoard: View {
    let board: BoardSnapshot
    /// Tiles per side (4, 5 or 6; 3 in "How to play").
    var size: Int = GameEngine.defaultGridSize
    /// False while a solved board is held on screen; a touch then calls `onInactiveTouch`.
    var isInteractive = true
    /// Largest board, as a multiple of `maxWidth(for:)` (iPad: `GameLayout.boardScale`).
    var maxScale: CGFloat = 1
    /// Tiles drop in when the board appears (new word); false when the grid slides in (skip).
    var dropsIn = true
    var hintTrigger = 0
    var wrongTrigger = 0
    let onTap: (Int) -> Void
    let onEnter: (Int) -> Void
    var onInactiveTouch: () -> Void = {}

    /// Tile side and gap at full size for a board with `size` tiles per side.
    static func layout(for size: Int) -> (tile: CGFloat, gap: CGFloat) {
        switch size {
        case ...3: (88, 10) // "How to play"
        case 4: (72, Ink.Space.tileGap)
        case 5: (Ink.Size.tile, Ink.Space.tileGap)
        default: (52, 6)
        }
    }

    /// Full width of a board with `size` tiles per side (332 pt for 5×5).
    static func maxWidth(for size: Int) -> CGFloat {
        let layout = layout(for: size)
        return layout.tile * CGFloat(size) + layout.gap * CGFloat(size - 1)
    }

    private struct Drag {
        /// Identifies the touch: a cancelled gesture never ends, so the next one must not reuse its state.
        var origin: CGPoint
        var trail: SwipeTrail
        var start: Int?
        var startWasSelected = false
        /// The finger is drawing from the end of the path.
        var isAttached = false
        var moved = false
        var isDead = false
    }

    @State private var drag: Drag?
    @State private var finger: CGPoint?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            let metrics = Metrics(width: proxy.size.width, size: size)
            ZStack(alignment: .topLeading) {
                ForEach(0..<min(board.letters.count, size * size), id: \.self) { index in
                    tile(index, metrics)
                }
                pathLine(metrics)
            }
            .frame(width: proxy.size.width, height: proxy.size.width, alignment: .topLeading)
            .contentShape(Rectangle())
            .gesture(dragGesture(metrics))
        }
        .aspectRatio(1, contentMode: .fit)
        .frame(maxWidth: Self.maxWidth(for: size) * maxScale)
    }

    private func tile(_ index: Int, _ metrics: Metrics) -> some View {
        let state = board.state(at: index)
        let order = board.path.firstIndex(of: index) ?? 0
        let letter = board.letters[index]
        return GameTile(
            letter: letter,
            state: state,
            side: metrics.side,
            waveDelay: Motion.waveDelay(index: order, count: board.path.count),
            dropDelay: dropsIn ? Motion.newWordDelay(index: index, size: size) : nil,
            hintTrigger: hintTrigger,
            wrongTrigger: wrongTrigger)
            .frame(width: metrics.side, height: metrics.side)
            .position(metrics.center(index))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(state == .hint ? L10n.gameLetterHint(letter) : L10n.gameLetter(letter))
            .accessibilityAddTraits(GameTile.isSelected(state) ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { onTap(index) }
    }

    // MARK: Path line

    @ViewBuilder
    private func pathLine(_ metrics: Metrics) -> some View {
        let points = board.path.map(metrics.center)
        let lineStyle = Self.lineStyle(tileSide: metrics.side)
        ZStack {
            PathLine(points: points, drawn: CGFloat(max(points.count - 1, 0)))
                .stroke(Ink.onEmber.opacity(0.35), style: lineStyle)
                .wfAnimation(Motion.pathLine, value: points.count, reduced: .none)
            if let finger, let last = points.last, isInteractive, !board.isSolved {
                Path { path in
                    path.move(to: last)
                    path.addLine(to: finger)
                }
                .stroke(Ink.onEmber.opacity(0.35), style: lineStyle)
            }
        }
        // A solved word is all green: the line fades out.
        .opacity(board.isSolved ? 0 : 1)
        .wfAnimation(Motion.fade, value: board.isSolved)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// 10 pt on a 60 pt tile, scaled with the tile.
    private static func lineStyle(tileSide: CGFloat) -> StrokeStyle {
        StrokeStyle(lineWidth: 10 * tileSide / Ink.Size.tile, lineCap: .round, lineJoin: .round)
    }

    // MARK: Gesture

    private func dragGesture(_ metrics: Metrics) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { value in
                if drag?.origin != value.startLocation { begin(value, metrics) }
                follow(value)
            }
            .onEnded { value in
                // The last stretch of a fast swipe may only arrive with the end of the touch.
                if drag?.origin != value.startLocation { begin(value, metrics) }
                follow(value)
                if let current = drag, !current.isDead, !current.moved, current.startWasSelected,
                   let start = current.start, isInteractive {
                    onTap(start)
                }
                drag = nil
                finger = nil
            }
    }

    private func begin(_ value: DragGesture.Value, _ metrics: Metrics) {
        finger = nil
        let trail = SwipeTrail(size: size, tileSide: metrics.side, gap: metrics.gap, start: value.startLocation)
        var new = Drag(origin: value.startLocation, trail: trail, start: trail.tile)
        guard isInteractive else {
            new.isDead = true
            drag = new
            onInactiveTouch()
            return
        }
        if let start = new.start {
            new.startWasSelected = board.path.contains(start)
            new.isAttached = board.path.last.map {
                $0 == start || (!new.startWasSelected && GameEngine.areAdjacent($0, start, size: size))
            } ?? true
            if !new.startWasSelected { onTap(start) }
        }
        drag = new
    }

    private func follow(_ value: DragGesture.Value) {
        guard var current = drag, !current.isDead else { return }
        guard isInteractive else {
            // The word was solved mid-swipe: ignore the rest of this swipe.
            current.isDead = true
            drag = current
            finger = nil
            return
        }
        for index in current.trail.move(to: value.location) {
            current.moved = true
            if current.isAttached {
                onEnter(index)
            } else {
                // Nothing was added yet in this swipe, so `board` is up to date.
                current.isAttached = index == board.path.last
            }
        }
        if current.isAttached,
           current.moved || hypot(value.translation.width, value.translation.height) > 12 {
            finger = value.location
        }
        drag = current
    }

    /// Tile geometry for a board `width` points wide.
    private struct Metrics {
        let width: CGFloat
        let size: Int
        var gap: CGFloat { GameBoard.layout(for: size).gap * width / GameBoard.maxWidth(for: size) }
        var side: CGFloat { (width - gap * CGFloat(size - 1)) / CGFloat(size) }
        var pitch: CGFloat { side + gap }

        func center(_ index: Int) -> CGPoint {
            CGPoint(x: CGFloat(index % size) * pitch + side / 2,
                    y: CGFloat(index / size) * pitch + side / 2)
        }
    }
}

/// Polyline through the selected tiles. `drawn` counts segments (fractional while animating), so a
/// newly added segment draws itself from the previous tile.
nonisolated struct PathLine: Shape {
    var points: [CGPoint]
    var drawn: CGFloat

    var animatableData: CGFloat {
        get { drawn }
        set { drawn = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard let first = points.first, points.count > 1 else { return path }
        path.move(to: first)
        let segments = min(drawn, CGFloat(points.count - 1))
        let whole = Int(segments)
        for index in 0..<whole {
            path.addLine(to: points[index + 1])
        }
        let fraction = segments - CGFloat(whole)
        if fraction > 0, whole + 1 < points.count {
            let from = points[whole], to = points[whole + 1]
            path.addLine(to: CGPoint(x: from.x + (to.x - from.x) * fraction, y: from.y + (to.y - from.y) * fraction))
        }
        return path
    }
}
