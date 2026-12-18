import Foundation

/// Turns finger positions into the tiles the finger passed. Touch events arrive up to a few tiles apart
/// on a fast swipe, so the straight line between two positions is walked in small steps: no tile is missed.
struct SwipeTrail {
    /// Tiles per side.
    let size: Int
    let tileSide: CGFloat
    let gap: CGFloat
    /// The last tile the finger properly entered.
    private(set) var tile: Int?
    private var point: CGPoint
    /// Tiles whose edge the finger touched since the last entered one.
    private var grazed: [Int] = []

    private var pitch: CGFloat { tileSide + gap }

    init(size: Int, tileSide: CGFloat, gap: CGFloat, start: CGPoint) {
        self.size = size
        self.tileSide = tileSide
        self.gap = gap
        point = start
        tile = nil
        tile = cell(at: start)
    }

    /// The tiles entered on the way to `target`, in order.
    mutating func move(to target: CGPoint) -> [Int] {
        let from = point
        point = target
        guard tileSide > 0 else { return [] }
        let distance = hypot(target.x - from.x, target.y - from.y)
        let steps = max(1, Int((distance / (tileSide / 10)).rounded(.up)))
        var entered: [Int] = []
        for step in 1...steps {
            let t = CGFloat(step) / CGFloat(steps)
            let sample = CGPoint(x: from.x + (target.x - from.x) * t, y: from.y + (target.y - from.y) * t)
            guard let cell = cell(at: sample), cell != tile else { continue }
            guard isInside(cell, sample) else {
                if grazed.last != cell { grazed.append(cell) }
                continue
            }
            // A cut corner: the finger went diagonally and only touched the edge of the tile in between.
            if let tile, let between = grazed.last(where: {
                GameEngine.areAdjacent(tile, $0, size: size) && GameEngine.areAdjacent($0, cell, size: size)
            }) {
                entered.append(between)
            }
            entered.append(cell)
            tile = cell
            grazed = []
        }
        return entered
    }

    /// The tile at `point`, counting half of the gap around it.
    private func cell(at point: CGPoint) -> Int? {
        guard pitch > 0 else { return nil }
        let column = Int(floor((point.x + gap / 2) / pitch))
        let row = Int(floor((point.y + gap / 2) / pitch))
        guard (0..<size).contains(column), (0..<size).contains(row) else { return nil }
        return row * size + column
    }

    /// Past the tile's outer 8 %, so a wobbly line doesn't pick up the tiles beside it.
    private func isInside(_ cell: Int, _ point: CGPoint) -> Bool {
        let reach = tileSide * 0.42
        return abs(point.x - CGFloat(cell % size) * pitch - tileSide / 2) <= reach
            && abs(point.y - CGFloat(cell / size) * pitch - tileSide / 2) <= reach
    }
}
