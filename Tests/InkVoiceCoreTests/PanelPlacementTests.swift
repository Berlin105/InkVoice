import CoreGraphics
import Testing
@testable import InkVoiceCore

@Suite struct PanelPlacementTests {
    let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
    let size = CGSize(width: 410, height: 120)

    @Test func roomAboveKeepsPanelAboveTheCaret() {
        let caret = CGRect(x: 500, y: 400, width: 1, height: 18)
        #expect(PanelPlacement.side(anchor: caret, tallest: 266, screen: screen) == .above)
        let origin = PanelPlacement.origin(anchor: caret, side: .above, size: size, screen: screen)
        #expect(origin == CGPoint(x: 500, y: 426))
    }

    @Test func caretNearTheTopMovesPanelBelow() {
        let caret = CGRect(x: 500, y: 850, width: 1, height: 18)
        #expect(PanelPlacement.side(anchor: caret, tallest: 266, screen: screen) == .below)
        let origin = PanelPlacement.origin(anchor: caret, side: .below, size: size, screen: screen)
        #expect(origin == CGPoint(x: 500, y: 722))
    }

    @Test func tooLittleRoomEitherWayUsesTheLargerSide() {
        let short = CGRect(x: 0, y: 0, width: 1440, height: 400)
        let caret = CGRect(x: 100, y: 150, width: 1, height: 18)
        #expect(PanelPlacement.side(anchor: caret, tallest: 266, screen: short) == .above)
    }

    @Test func panelStaysInsideTheScreenHorizontally() {
        let right = CGRect(x: 1430, y: 400, width: 1, height: 18)
        #expect(PanelPlacement.origin(anchor: right, side: .above, size: size, screen: screen).x == 1030)
        let left = CGRect(x: -50, y: 400, width: 1, height: 18)
        #expect(PanelPlacement.origin(anchor: left, side: .above, size: size, screen: screen).x == 0)
    }

    @Test func growingBelowKeepsTheTopEdgeAtTheCaret() {
        let caret = CGRect(x: 500, y: 850, width: 1, height: 18)
        let small = PanelPlacement.origin(anchor: caret, side: .below, size: CGSize(width: 410, height: 80), screen: screen)
        let large = PanelPlacement.origin(anchor: caret, side: .below, size: CGSize(width: 410, height: 200), screen: screen)
        #expect(small.y + 80 == large.y + 200)
    }

    @Test func offsetScreensUseTheirOwnBounds() {
        let second = CGRect(x: 1440, y: -200, width: 1920, height: 1080)
        let caret = CGRect(x: 3300, y: 600, width: 1, height: 18)
        let origin = PanelPlacement.origin(anchor: caret, side: .above, size: size, screen: second)
        #expect(origin == CGPoint(x: 2950, y: 626))
    }
}
