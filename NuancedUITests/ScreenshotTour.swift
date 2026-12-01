import XCTest

/// Walks every screen, by tapping where it can, and saves screenshots for review. Off by default:
///
///     TEST_RUNNER_NUANCED_TOUR_DIR=<output folder> TEST_RUNNER_NUANCED_REPO=<repo root> \
///         xcodebuild test -scheme Nuanced -only-testing:NuancedUITests ...
///
/// Scanning can't run in the Simulator, so the results screens use FaceScan output measured on the
/// Mac, expected at `<repo>/.scratch/demo/portrait-N.json` (`facescan portrait-N.jpg --json`).
@MainActor
final class ScreenshotTour: XCTestCase {
    private var outputDirectory: URL!
    private var repo: URL!

    override func setUp() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard let output = environment["NUANCED_TOUR_DIR"], let repo = environment["NUANCED_REPO"] else {
            throw XCTSkip("Set TEST_RUNNER_NUANCED_TOUR_DIR and TEST_RUNNER_NUANCED_REPO to run the screenshot tour.")
        }
        outputDirectory = URL(filePath: output)
        self.repo = URL(filePath: repo)
        try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
        continueAfterFailure = false
    }

    /// Uses the Simulator's current appearance; for dark mode run `xcrun simctl ui <device> appearance
    /// dark` first (setting `XCUIDevice.appearance` here had no effect on Xcode 27.2).
    func testStandardText() throws {
        try tour(name: "standard", pickFromLibrary: true)
    }

    func testLargeText() throws {
        try tour(name: "large-text", arguments: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"])
    }

    private func tour(name: String, arguments: [String] = [], pickFromLibrary: Bool = false) throws {
        let app = XCUIApplication()
        app.launchArguments = arguments
        app.launch()
        let start = app.buttons["Get started"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        try saveScrolling(app, "\(name)-1-welcome")
        start.tap()
        XCTAssertTrue(app.staticTexts["Choose a photo of your face"].waitForExistence(timeout: 10))
        try saveScrolling(app, "\(name)-2-scan-no-camera")

        if pickFromLibrary {
            try pickFirstLibraryPhoto(app, screenshot: "\(name)-3-scan-picked-photo")
        }

        for (sample, label) in [("portrait-1", "deep"), ("portrait-6", "fair")] {
            let photo = repo.appending(path: "Packages/FaceScan/Tests/FaceScanTests/Fixtures/\(sample).jpg").path()
            let result = repo.appending(path: ".scratch/demo/\(sample).json").path()
            let app = XCUIApplication()
            app.launchArguments = arguments + ["-NuancedSamplePhoto", photo, "-NuancedSampleResult", result]
            app.launch()
            XCTAssertTrue(app.staticTexts["Your colours"].waitForExistence(timeout: 15), "results for \(sample)")
            try saveScrolling(app, "\(name)-4-results-\(label)")
        }
    }

    /// The real library path: "Choose a photo", then the first photo in the system picker.
    private func pickFirstLibraryPhoto(_ app: XCUIApplication, screenshot: String) throws {
        app.buttons["Choose a photo"].tap()
        // The picker's grid cells; its own identifier, since a plain label match also finds icons.
        let photo = app.images.matching(identifier: "PXGGridLayout-Info").firstMatch
        guard photo.waitForExistence(timeout: 15) else {
            try save("\(screenshot)-picker-not-found")
            XCTFail("Couldn't find a photo in the picker")
            return
        }
        try save("\(screenshot)-picker")
        photo.tap()
        // In the Simulator the scan stops with "needs an iPhone"; on a device it reaches results.
        let outcome = app.staticTexts["Scanning needs an iPhone"]
        let results = app.staticTexts["Your colours"]
        let deadline = Date().addingTimeInterval(15)
        while Date() < deadline, !outcome.exists, !results.exists {
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        }
        try save(screenshot)
        XCTAssertTrue(outcome.exists || results.exists, "no outcome after picking a photo")
    }

    /// Saves the screen, then scrolls and saves again until the content stops moving.
    private func saveScrolling(_ app: XCUIApplication, _ name: String) throws {
        var previous = XCUIScreen.main.screenshot().pngRepresentation
        try previous.write(to: outputDirectory.appending(path: "\(name).png"))
        for page in 2...8 {
            // A drag, not a swipe: it starts clear of the bottom button (a swipe there can register
            // as a tap) and stops without momentum, so pages overlap predictably.
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
            from.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)))
            RunLoop.current.run(until: Date().addingTimeInterval(0.6))
            let next = XCUIScreen.main.screenshot().pngRepresentation
            if next == previous { return }
            try next.write(to: outputDirectory.appending(path: "\(name)-\(page).png"))
            previous = next
        }
    }

    private func save(_ name: String) throws {
        try XCUIScreen.main.screenshot().pngRepresentation.write(to: outputDirectory.appending(path: "\(name).png"))
    }
}
