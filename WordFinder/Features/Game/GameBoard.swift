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

/// The 5×5 grid (Game.dc.html: 332 pt, 60 pt tiles, gap 8) with the path line on top and one gesture
/// for tap and swipe:
/// - touching an unselected tile selects it at once; lifting on a selected tile without moving removes it;
/// - moving onto other tiles calls `onEnter` (the engine adds adjacent tiles, or backtracks).
struct GameBoard: View {
    let board: BoardSnapshot
    /// False while a solved board is held on screen; a touch then calls `onInactiveTouch`.
    var isInteractive = true
    /// Tiles drop in when the board appears (new word); false when the grid slides in (skip).
    var dropsIn = true
    var hintTrigger = 0
    var wrongTrigger = 0
    let onTap: (Int) -> Void
    let onEnter: (Int) -> Void
    var onInactiveTouch: () -> Void = {}

    static let size = GameEngine.gridSize
    static let maxWidth: CGFloat = 332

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
            let metrics = Metrics(width: proxy.size.width)
            ZStack(alignment: .topLeading) {
                ForEach(0..<min(board.letters.count, Self.size * Self.size), id: \.self) { index in
                    tile(index, metrics)
                }
                pathLine(metrics)
            }
            .frame(width: proxy.size.width, height: proxy.size.width, alignment: .topLeading)
            .contentShape(Rectangle())
            .gesture(dragGesture(metrics))
        }
        .aspectRatio(1, contentMode: .fit)
        .frame(maxWidth: Self.maxWidth)
    }

    private func tile(_ index: Int, _ metrics: Metrics) -> some View {
        let state = board.state(at: index)
        let order = board.path.firstIndex(of: index) ?? 0
        let letter = board.letters[index]
        return GameTile(
            letter: letter,
            state: state,
            waveDelay: Motion.waveDelay(index: order),
            dropDelay: dropsIn ? Motion.newWordDelay(index: index, size: Self.size) : nil,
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
        ZStack {
            PathLine(points: points, drawn: CGFloat(max(points.count - 1, 0)))
                .stroke(Ink.onEmber.opacity(0.35), style: Self.lineStyle)
                .wfAnimation(Motion.pathLine, value: points.count, reduced: .none)
            if let finger, let last = points.last, isInteractive, !board.isSolved {
                Path { path in
                    path.move(to: last)
                    path.addLine(to: finger)
                }
                .stroke(Ink.onEmber.opacity(0.35), style: Self.lineStyle)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private static let lineStyle = StrokeStyle(lineWidth: 10, lineCap: .round, lineJoin: .round)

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
        var gap: CGFloat { Ink.Space.tileGap * width / GameBoard.maxWidth }
        var side: CGFloat { (width - gap * CGFloat(GameBoard.size - 1)) / CGFloat(GameBoard.size) }
        var pitch: CGFloat { side + gap }

        func center(_ index: Int) -> CGPoint {
            CGPoint(x: CGFloat(index % GameBoard.size) * pitch + side / 2,
                    y: CGFloat(index / GameBoard.size) * pitch + side / 2)
        }

        /// Tile under `point`. `tight` only counts the inner circle of a tile, so a diagonal swipe
        /// doesn't clip the corners of its neighbours.
        func index(at point: CGPoint, tight: Bool) -> Int? {
            let column = Int(floor((point.x + gap / 2) / pitch))
            let row = Int(floor((point.y + gap / 2) / pitch))
            guard (0..<GameBoard.size).contains(column), (0..<GameBoard.size).contains(row) else { return nil }
            let index = row * GameBoard.size + column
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
