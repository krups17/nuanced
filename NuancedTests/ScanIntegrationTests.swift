import CoreGraphics
import FaceScan
import Foundation
import Testing
@testable import Nuanced

/// The app's real load-and-measure path on a fixture portrait.
struct ScanIntegrationTests {
    private func fixture(_ name: String) throws -> Data {
        let url = URL(filePath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appending(path: "Packages/FaceScan/Tests/FaceScanTests/Fixtures/\(name)")
        return try Data(contentsOf: url)
    }

    #if targetEnvironment(simulator)
    /// Vision's face models can't run here, so measuring stops up front with "needs an iPhone" rather
    /// than returning a wrong result.
    @Test func measuringInTheSimulatorSaysItNeedsAnIPhone() async throws {
        let image = try await PhotoLoader.load(fixture("portrait-1.jpg"))
        await #expect(throws: ScanFailure.needsDevice) {
            try await Measuring.scan(image, with: FaceScanner())
        }
    }
    #else
    @Test func measuresAFixturePortrait() async throws {
        let image = try await PhotoLoader.load(fixture("portrait-1.jpg"))
        let result = try await Measuring.scan(image, with: FaceScanner())
        #expect(result.imageWidth == image.width)
        #expect(result.imageHeight == image.height)
        #expect(result.skin != nil)
        #expect(result.lips != nil)
        #expect(!MeasuredAreas.outlines(for: result).isEmpty)
    }
    #endif

    /// Through `AppModel.scan`: a black-and-white photo is a failure on the scan screen, with its retry
    /// actions, and never opens the results.
    @MainActor
    @Test func aBlackAndWhitePhotoStaysOnTheScanScreen() async throws {
        let blackAndWhite = try Samples.result { json in
            for key in ["skin", "lips", "eyes", "hair"] { json[key] = nil }
            json["issues"] = ["noColor", "skinNotMeasurable", "lipsNotMeasurable", "eyesNotMeasurable"]
        }
        let model = try await scanned(returning: blackAndWhite)
        #expect(model.flow.failure == .blackAndWhite)
        #expect(model.path == [.scan])
        #expect(model.latestOutcome == nil)
    }

    /// Very pale skin under tinted light: skin is left out, the rest is shown, and the skin's reason
    /// is the light.
    @MainActor
    @Test func tintedLightWithoutSkinStillOpensTheResults() async throws {
        let tinted = try Samples.result { json in
            json["skin"] = nil
            json["issues"] = ["colorCast", "skinNotMeasurable"]
        }
        let model = try await scanned(returning: tinted)
        #expect(model.flow.failure == nil)
        #expect(model.path == [.scan, .results])
        let issues = try #require(model.latestOutcome).result.issues
        #expect(UnmeasuredReason.skin(issues: issues).contains("tinted"))
    }

    /// Runs the fixture photo through `AppModel.scan` with `result` in place of the scanner.
    @MainActor
    private func scanned(returning result: FaceScanResult) async throws -> AppModel {
        let photo = try fixture("portrait-1.jpg")
        let model = AppModel(store: nil)
        model.begin()
        model.scan({ photo }, measure: { _ in result })
        var waited = 0
        while model.flow.isAnalysing, waited < 500 {
            try await Task.sleep(for: .milliseconds(10))
            waited += 1
        }
        #expect(!model.flow.isAnalysing)
        return model
    }
}
