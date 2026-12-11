import XCTest

/// The app as a user starts it. A target without a test has no executable
/// and fails `xcodebuild test`: this one keeps it running.
final class LaunchTests: XCTestCase {
    // Scenario: the app launches and stays in the foreground.
    @MainActor
    func testTheAppLaunches() {
        let app = XCUIApplication()
        app.launch()
        XCTAssertEqual(app.state, .runningForeground)
    }
}
