import CoreGraphics
import FaceScan
import Foundation
import Testing
@testable import Nuanced

/// The app's real load-and-scan path on a fixture portrait.
struct ScanIntegrationTests {
    private func fixture(_ name: String) throws -> Data {
        let url = URL(filePath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appending(path: "Packages/FaceScan/Tests/FaceScanTests/Fixtures/\(name)")
        return try Data(contentsOf: url)
    }

    #if targetEnvironment(simulator)
    /// Vision's face models can't run here, which must reach the user as "needs an iPhone", not as
    /// a generic error or a wrong result.
    @Test func scanningInTheSimulatorSaysItNeedsAnIPhone() async throws {
        let image = try await PhotoLoader.load(fixture("portrait-1.jpg"))
        do {
            let result = try await FaceScanner().scan(image)
            Issue.record("Scanned in the Simulator; if Vision now works here, drop ScanFailure.needsDevice. Skin: \(String(describing: result.skin?.combined.hex))")
        } catch {
            #expect(ScanFailure(error) == .needsDevice)
        }
    }
    #else
    @Test func scansAFixturePortrait() async throws {
        let image = try await PhotoLoader.load(fixture("portrait-1.jpg"))
        let result = try await FaceScanner().scan(image)
        #expect(result.imageWidth == image.width)
        #expect(result.imageHeight == image.height)
        #expect(result.skin != nil)
        #expect(result.lips != nil)
        #expect(!MeasuredAreas.outlines(for: result).isEmpty)
    }
    #endif
}
