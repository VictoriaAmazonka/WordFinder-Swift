import CoreGraphics
import Testing
@testable import WordFinder

struct GameLayoutTests {
    @Test func phonesAndNarrowWindowsKeepTheMockupSizes() {
        for size in [CGSize(width: 375, height: 647), CGSize(width: 440, height: 860), CGSize(width: 507, height: 1100)] {
            let layout = GameLayout(size: size)
            #expect(!layout.isRegular && !layout.isWide)
            #expect(layout.boardScale == 1 && layout.slotScale == 1 && layout.clueScale == 1)
            #expect(layout.contentWidth == 500)
        }
    }

    @Test func portraitIPadScalesInOneColumn() {
        let layout = GameLayout(size: CGSize(width: 834, height: 1166))
        #expect(layout.isRegular && !layout.isWide)
        #expect(layout.boardScale > 1)
    }

    @Test func landscapeIPadPutsTheBoardBesideTheClue() {
        #expect(GameLayout(size: CGSize(width: 1210, height: 790)).isWide)
        #expect(GameLayout(size: CGSize(width: 680, height: 476)).isWide) // small window
    }

    @Test func headersMoveOnlyWhenTheWindowButtonsReachThem() {
        #expect(WindowControls(windowWidth: 402, reach: 0).offset(maxWidth: 680, padding: 20) == 0)
        #expect(WindowControls(windowWidth: 600, reach: 80).offset(maxWidth: 680, padding: 20) == 60)
        #expect(WindowControls(windowWidth: 1200, reach: 80).offset(maxWidth: 680, padding: 20) == 0)
    }
}
