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
        try tour(name: "large-text", arguments: Self.largeText)
    }

    /// Results → profile → what we noticed → touch your face → own words → portrait, by tapping.
    func testJourneyStandardText() throws {
        try journey(name: "standard")
    }

    func testJourneyLargeText() throws {
        try journey(name: "large-text", arguments: Self.largeText)
    }

    private static let largeText = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"]
    /// Starts without a saved profile.
    private static let newPerson = ["-NuancedResetProfile", "YES"]

    /// The journey saved into a new profile, then the profile home: customising, editing, opening again
    /// after a relaunch, a rescan that asks about depth (deep), and deleting everything (fair).
    private func journey(name: String, arguments: [String] = []) throws {
        for (sample, label) in [("portrait-1", "deep"), ("portrait-6", "fair")] {
            let app = launchSample(sample, arguments: arguments + Self.newPerson)
            try walkJourney(app, name: name, label: label)
            try saveNewProfile(app, name: name, label: label, keepPhoto: label == "deep")
            try visitProfileHome(app, name: name, label: label)

            // Opening again lands on the saved profile, headed by the season from their drapes.
            app.terminate()
            app.launchArguments = arguments
            app.launch()
            XCTAssertTrue(app.staticTexts["Alex"].waitForExistence(timeout: 10), "profile home after relaunch")
            let season = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'My season: '")).firstMatch
            XCTAssertTrue(season.waitForExistence(timeout: 5), "season headline after relaunch")
            pause(1.5)
            try saveScrolling(app, "\(name)-14-relaunch-\(label)")

            if label == "deep" {
                try rescanAskingAboutDepth(sample: sample, name: name, arguments: arguments)
            } else {
                try deleteProfile(app, name: name)
            }
        }
    }

    private func walkJourney(_ app: XCUIApplication, name: String, label: String) throws {
        app.buttons["Continue to your profile"].tap()

        XCTAssertTrue(app.staticTexts["Here's what we see"].waitForExistence(timeout: 10), "profile for \(label)")
        try saveScrolling(app, "\(name)-5-profile-\(label)")
        app.buttons["That's me"].firstMatch.tap()

        try drape(app, screenshots: "\(name)-5b-draping-\(label)", pick: true)
        XCTAssertTrue(app.navigationBars["What we noticed"].waitForExistence(timeout: 10))
        var page = 1
        while app.buttons["That's me"].waitForExistence(timeout: 2) {
            pause(0.8)
            try save("\(name)-6-noticed-\(label)-\(page)")
            app.buttons["That's me"].tap()
            page += 1
        }
        pause(0.8)
        try save("\(name)-6-noticed-\(label)-\(page)")
        app.buttons["Next"].tap()

        XCTAssertTrue(app.staticTexts["Touch your face to tell us more"].waitForExistence(timeout: 10))
        pause(1)
        try save("\(name)-7-touch-\(label)")
        app.buttons["Under-eyes"].tap()
        XCTAssertTrue(app.navigationBars["Under your eyes"].waitForExistence(timeout: 10))
        app.buttons["Deeper tone here"].tap()
        pause(0.8)
        try save("\(name)-8-touch-card-\(label)")
        app.buttons["Done"].tap()
        pause(0.8)
        try save("\(name)-8-touch-answered-\(label)")
        app.buttons["Next"].tap()

        XCTAssertTrue(app.staticTexts["What does makeup never get right for you?"].waitForExistence(timeout: 10))
        app.buttons["Blush disappears"].tap()
        let words = app.descendants(matching: .any)["What makeup never gets right for you"]
        words.tap()
        words.typeText("Shades that look right in the tube go ashy on me.")
        app.buttons["Done"].firstMatch.tap()
        pause(0.8)
        try saveScrolling(app, "\(name)-9-own-words-\(label)")
        app.buttons["See your portrait"].tap()

        XCTAssertTrue(app.staticTexts["Your colours, in detail"].waitForExistence(timeout: 10))
        pause(1.5)
        try saveScrolling(app, "\(name)-10-portrait-\(label)")
    }

    /// Draping by its own controls: a pick on every step ("This one", then "Next"), or "Skip" through,
    /// then saving the reveal.
    private func drape(_ app: XCUIApplication, screenshots: String?, pick: Bool) throws {
        XCTAssertTrue(app.buttons["Skip"].waitForExistence(timeout: 10), "draping")
        let reveal = app.buttons["Save to my profile"]
        var shot = 1
        func snap() throws {
            guard let screenshots, shot <= 6 else { return }
            try save("\(screenshots)-\(shot)")
            shot += 1
        }
        // The opener flips a few drapes by itself before handing over.
        pause(2)
        try snap()
        if app.buttons["Continue"].waitForExistence(timeout: 15) {
            try snap()
            app.buttons["Continue"].tap()
        }
        for _ in 1...30 where !reveal.exists {
            if pick, app.buttons["This one"].waitForExistence(timeout: 3) {
                app.buttons["This one"].tap()
                pause(1)
                try snap()
                app.buttons["Next"].tap()
            } else {
                app.buttons["Skip"].tap()
            }
            pause(1.5)
        }
        if app.buttons["Show all"].waitForExistence(timeout: 3) { app.buttons["Show all"].tap() }
        XCTAssertTrue(reveal.waitForExistence(timeout: 15), "season reveal")
        pause(1)
        if let screenshots { try saveScrolling(app, "\(screenshots)-reveal") }
        reveal.tap()
    }

    /// The portrait's save step for a new person: a nickname and, if chosen, the photo.
    private func saveNewProfile(_ app: XCUIApplication, name: String, label: String, keepPhoto: Bool) throws {
        let nickname = app.textFields["A nickname (optional)"]
        XCTAssertTrue(nickname.waitForExistence(timeout: 5))
        nickname.tap()
        nickname.typeText("Alex\n")
        if keepPhoto {
            let toggle = app.switches.firstMatch
            toggle.tap()
            if toggle.value as? String != "1" { toggle.switches.firstMatch.tap() }
            XCTAssertEqual(toggle.value as? String, "1", "keep photo switched on")
        }
        pause(0.5)
        try save("\(name)-11-portrait-save-\(label)")
        app.buttons["Save my profile"].tap()
        XCTAssertTrue(app.staticTexts["What my photo measured"].waitForExistence(timeout: 10), "profile home after saving")
        pause(0.4)
        try save("\(name)-12-home-saved-\(label)")
        pause(2)
        try saveScrolling(app, "\(name)-12-home-\(label)")
    }

    private func visitProfileHome(_ app: XCUIApplication, name: String, label: String) throws {
        app.buttons["Make it mine"].tap()
        XCTAssertTrue(app.navigationBars["Make it mine"].waitForExistence(timeout: 10))
        pause(0.8)
        try save("\(name)-13-customise-\(label)")
        app.buttons["Lilac"].tap()
        app.buttons["Heart"].tap()
        pause(0.5)
        try saveScrolling(app, "\(name)-13-customise-chosen-\(label)")
        app.navigationBars["Make it mine"].buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts["What my photo measured"].waitForExistence(timeout: 10))
        pause(1)
        try save("\(name)-13-customised-\(label)")

        app.buttons["Add or change"].tap()
        XCTAssertTrue(app.navigationBars["My nuances"].waitForExistence(timeout: 10))
        pause(0.8)
        try saveScrolling(app, "\(name)-13-edit-nuances-\(label)")
        app.navigationBars["My nuances"].buttons["Cancel"].tap()
        XCTAssertTrue(app.staticTexts["What my photo measured"].waitForExistence(timeout: 10))

        // Recommendations, from the profile home, on the sample catalogue.
        let open = app.buttons["See my recommendations"]
        scrollUntilHittable(app, open)
        open.tap()
        XCTAssertTrue(app.navigationBars["My recommendations"].waitForExistence(timeout: 10), "recommendations")
        let banner = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Sample products'")).firstMatch
        XCTAssertTrue(banner.waitForExistence(timeout: 10), "sample banner")
        pause(1.5)
        try saveScrolling(app, "\(name)-13-recommendations-\(label)")
        app.navigationBars["My recommendations"].buttons.firstMatch.tap()
        XCTAssertTrue(app.staticTexts["What my photo measured"].waitForExistence(timeout: 10))
    }

    /// Scanning again and choosing a different depth: saving asks which depth to keep.
    private func rescanAskingAboutDepth(sample: String, name: String, arguments: [String]) throws {
        let app = launchSample(sample, arguments: arguments)
        app.buttons["Continue to your profile"].tap()
        let deeper = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'A step deeper'")).firstMatch
        XCTAssertTrue(deeper.waitForExistence(timeout: 10))
        deeper.tap()
        try drape(app, screenshots: nil, pick: false)
        XCTAssertTrue(app.navigationBars["What we noticed"].waitForExistence(timeout: 10))
        while app.buttons["That's me"].waitForExistence(timeout: 2) { app.buttons["That's me"].tap() }
        app.buttons["Next"].tap()
        XCTAssertTrue(app.staticTexts["Touch your face to tell us more"].waitForExistence(timeout: 10))
        app.buttons["Skip for now"].tap()
        XCTAssertTrue(app.buttons["See your portrait"].waitForExistence(timeout: 10))
        app.buttons["See your portrait"].tap()
        XCTAssertTrue(app.buttons["Update my profile"].waitForExistence(timeout: 10))
        pause(1.5)
        try saveScrolling(app, "\(name)-15-rescan-portrait-deep")
        app.buttons["Update my profile"].tap()
        let use = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Use '")).firstMatch
        XCTAssertTrue(use.waitForExistence(timeout: 5), "depth question")
        try save("\(name)-15-rescan-depth-question-deep")
        use.tap()
        XCTAssertTrue(app.staticTexts["What my photo measured"].waitForExistence(timeout: 10))
        // The new depth replaced the confirmed one.
        let depth = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Very deep skin'")).firstMatch
        XCTAssertTrue(depth.waitForExistence(timeout: 5), "new depth on the profile")
        pause(2)
        try saveScrolling(app, "\(name)-15-rescan-home-deep")
    }

    private func deleteProfile(_ app: XCUIApplication, name: String) throws {
        app.buttons["Delete my profile and photo"].tap()
        let confirm = app.buttons["Delete everything"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        try save("\(name)-16-delete-question")
        confirm.tap()
        XCTAssertTrue(app.buttons["Get started"].waitForExistence(timeout: 10), "welcome after deleting")
        try save("\(name)-16-deleted")
    }

    private func launchSample(_ sample: String, arguments: [String]) -> XCUIApplication {
        let photo = repo.appending(path: "Packages/FaceScan/Tests/FaceScanTests/Fixtures/\(sample).jpg").path(percentEncoded: false)
        let result = repo.appending(path: ".scratch/demo/\(sample).json").path(percentEncoded: false)
        let app = XCUIApplication()
        app.launchArguments = arguments + ["-NuancedSamplePhoto", photo, "-NuancedSampleResult", result]
        app.launch()
        XCTAssertTrue(app.staticTexts["Your colours"].waitForExistence(timeout: 15), "results for \(sample)")
        return app
    }

    private func pause(_ seconds: TimeInterval) {
        RunLoop.current.run(until: Date().addingTimeInterval(seconds))
    }

    private func tour(name: String, arguments: [String] = [], pickFromLibrary: Bool = false) throws {
        let app = XCUIApplication()
        app.launchArguments = arguments + Self.newPerson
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
            let app = launchSample(sample, arguments: arguments)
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

    /// Drags the content up until `element` can be tapped clear of the bottom button.
    private func scrollUntilHittable(_ app: XCUIApplication, _ element: XCUIElement) {
        for _ in 0..<8 where !(element.isHittable && element.frame.maxY < app.frame.height * 0.8) {
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
            from.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)))
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        }
    }

    private func save(_ name: String) throws {
        try XCUIScreen.main.screenshot().pngRepresentation.write(to: outputDirectory.appending(path: "\(name).png"))
    }
}
