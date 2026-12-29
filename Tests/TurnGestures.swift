import XCTest

final class TurnGestures: XCTestCase {
    @MainActor func testSwipeTapAndReverse() { exercise(ink: false) }
    @MainActor func testInkSwipeTapAndReverse() { exercise(ink: true) }

    @MainActor private func exercise(ink: Bool) {
        let app = XCUIApplication()
        app.launchEnvironment["INK_TURNS"] = ink ? "1" : "0"
        app.launchEnvironment["TURN_GESTURES"] = "1"
        app.launch()
        func point(_ x: CGFloat, _ y: CGFloat = 0.48) -> XCUICoordinate {
            app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
        }
        func expect(_ n: Int, timeout: TimeInterval = 5, file: StaticString = #filePath, line: UInt = #line) {
            let page = app.buttons["leaf-\(n)"].firstMatch
            XCTAssertTrue(page.waitForExistence(timeout: timeout), "Wrong relative page, expected \(n)", file: file, line: line)
            // Also check after the animation and any late gesture callbacks.
            Thread.sleep(forTimeInterval: 0.32)
            XCTAssertTrue(page.exists, "Moved again after settling", file: file, line: line)
        }
        func swipe(forward: Bool) {
            let start = point(forward ? 0.80 : 0.20)
            let end = point(forward ? 0.20 : 0.80)
            start.press(forDuration: 0.03, thenDragTo: end, withVelocity: .fast, thenHoldForDuration: 0)
        }
        continueAfterFailure = false
        expect(0, timeout: 35)
        swipe(forward: true)
        expect(1)
        swipe(forward: true)
        expect(2)
        swipe(forward: false)
        expect(1)
        swipe(forward: false)
        expect(0)
        point(0.85).tap()
        expect(1)
        point(0.04).tap()
        expect(0)
        // A vertical drag and a short horizontal tug must not commit.
        point(0.73, 0.65).press(forDuration: 0.03, thenDragTo: point(0.69, 0.33))
        expect(0)
        point(0.71).press(forDuration: 0.03, thenDragTo: point(0.63), withVelocity: .slow, thenHoldForDuration: 0.20)
        expect(0)
        point(0.16).tap()
        expect(-1)
        point(0.965).tap()
        expect(0)
    }
}
