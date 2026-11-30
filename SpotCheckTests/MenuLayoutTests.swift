import XCTest
@testable import SpotCheck

/// The drawer's width rule. A fixed 320pt panel filled a 320pt-wide screen
/// edge to edge, leaving no dimmed strip to tap closed, so the width now
/// follows the screen it's on.
final class MenuLayoutTests: XCTestCase {

    func testWideScreensGetTheCanvasWidth() {
        // iPhone 16 Pro / Pro Max: plenty of room, so the artboard's 320.
        XCTAssertEqual(MenuScreen.panelWidth(forContainerWidth: 402), 320)
        XCTAssertEqual(MenuScreen.panelWidth(forContainerWidth: 440), 320)
    }

    func testNarrowScreensKeepAStripToTapClosed() {
        // iPhone SE (1st gen) / 13 mini: the panel shrinks so the dimmed
        // backdrop stays visible and tappable beside it.
        XCTAssertEqual(MenuScreen.panelWidth(forContainerWidth: 320), 264)
        XCTAssertEqual(MenuScreen.panelWidth(forContainerWidth: 375), 319)
    }

    func testNeverCollapsesBelowAUsableWidth() {
        // A degenerate container (split view, zero-size first layout pass)
        // mustn't produce a zero or negative frame.
        XCTAssertEqual(MenuScreen.panelWidth(forContainerWidth: 0), 240)
    }
}
