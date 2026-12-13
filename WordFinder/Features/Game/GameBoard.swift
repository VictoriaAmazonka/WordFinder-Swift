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
    var hinted: Int?
    /// The whole path is drawn green (correct word).
    var isSolved = false

    func state(at index: Int) -> LetterTileState {
        if let order = path.firstIndex(of: index) {
            if isSolved { return .solved }
            return order == path.count - 1 ? .current : .selected
        }
        return index == hinted ? .hint : .idle
    }
}

/// The letter grid with the path line on top and one gesture for tap and swipe. 5×5 is the mockup
/// (Game.dc.html: 332 pt, 60 pt tiles, gap 8); 4×4 uses 72 pt tiles (312 pt) and 6×6 uses 52 pt tiles
/// with a 6 pt gap (342 pt, the full focused-screen width), so every tile stays above the 44 pt touch target.
///
/// - touching an unselected tile selects it at once; lifting on a selected tile without moving removes it;
/// - moving onto other tiles calls `onEnter` (the engine adds adjacent tiles, or backtracks).
struct GameBoard: View {
    let board: BoardSnapshot
    /// Tiles per side (4, 5 or 6).
    var size: Int = GameEngine.defaultGridSize
    /// False while a solved board is held on screen; a touch then calls `onInactiveTouch`.
    var isInteractive = true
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
        case ...4: (72, Ink.Space.tileGap)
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
        var start: Int?
        var startWasSelected = false
        var last: Int?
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
        .frame(maxWidth: Self.maxWidth(for: size))
    }

    private func tile(_ index: Int, _ metrics: Metrics) -> some View {
        let state = board.state(at: index)
        let order = board.path.firstIndex(of: index) ?? 0
        let letter = board.letters[index]
        return GameTile(
            letter: letter,
            state: state,
            waveDelay: Motion.waveDelay(index: order),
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
                if drag == nil {
                    guard isInteractive else {
                        drag = Drag(isDead: true)
                        onInactiveTouch()
                        return
                    }
                    let start = metrics.index(at: value.startLocation, tight: false)
                    let wasSelected = start.map { board.path.contains($0) } ?? false
                    drag = Drag(start: start, startWasSelected: wasSelected, last: start)
                    if let start, !wasSelected { onTap(start) }
                }
                guard var current = drag, !current.isDead else { return }
                guard isInteractive else {
                    // The word was solved mid-swipe: ignore the rest of this swipe.
                    current.isDead = true
                    drag = current
                    finger = nil
                    return
                }
                if let index = metrics.index(at: value.location, tight: true), index != current.last {
                    current.last = index
                    current.moved = true
                    onEnter(index)
                }
                if current.moved || hypot(value.translation.width, value.translation.height) > 12 {
                    finger = value.location
                }
                drag = current
            }
            .onEnded { _ in
                if let current = drag, !current.isDead, !current.moved, current.startWasSelected,
                   let start = current.start, isInteractive {
                    onTap(start)
                }
                drag = nil
                finger = nil
            }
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

        /// Tile under `point`. `tight` only counts the inner circle of a tile, so a diagonal swipe
        /// doesn't clip the corners of its neighbours.
        func index(at point: CGPoint, tight: Bool) -> Int? {
            let column = Int(floor((point.x + gap / 2) / pitch))
            let row = Int(floor((point.y + gap / 2) / pitch))
            guard (0..<size).contains(column), (0..<size).contains(row) else { return nil }
            let index = row * size + column
            if tight {
                let c = center(index)
                guard hypot(point.x - c.x, point.y - c.y) <= side * 0.42 else { return nil }
            }
            return index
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
