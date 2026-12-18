import CoreGraphics
import Testing
@testable import WordFinder

/// 5×5 board at full size: 60 pt tiles, 8 pt gap.
struct SwipeTrailTests {
    private func center(_ index: Int, dx: CGFloat = 0, dy: CGFloat = 0) -> CGPoint {
        CGPoint(x: CGFloat(index % 5) * 68 + 30 + dx, y: CGFloat(index / 5) * 68 + 30 + dy)
    }
    private func trail(from index: Int) -> SwipeTrail {
        SwipeTrail(size: 5, tileSide: 60, gap: 8, start: center(index))
    }

    @Test func aFastSwipeMissesNoTile() {
        var trail = trail(from: 0)
        #expect(trail.move(to: center(4)) == [1, 2, 3, 4])
        #expect(trail.move(to: center(24)) == [9, 14, 19, 24])
        #expect(trail.move(to: center(24, dx: 5)).isEmpty)
    }

    @Test func offCenterSwipesStillCount() {
        var trail = trail(from: 5)
        #expect(trail.move(to: center(9, dy: 24)) == [6, 7, 8, 9])
    }

    @Test func grazingANeighbourDoesNotAddIt() {
        var trail = trail(from: 0)
        _ = trail.move(to: center(0, dy: 32))
        #expect(trail.move(to: center(1, dy: 32)).isEmpty)
        #expect(trail.move(to: center(1)) == [1])
    }

    @Test func aCutCornerGoesThroughTheTileBetween() {
        var trail = trail(from: 0)
        _ = trail.move(to: center(0, dx: 36, dy: 25)) // edge of tile 1
        let entered = trail.move(to: center(6))
        #expect(entered == [1, 6])
    }

    @Test func leavingTheBoardAndComingBackWorks() {
        var trail = trail(from: 0)
        #expect(trail.move(to: CGPoint(x: 30, y: -80)).isEmpty)
        #expect(trail.move(to: center(0)).isEmpty)
        #expect(trail.move(to: center(1)) == [1])
    }
}
