import FaceScan
import Testing
@testable import Nuanced

struct ScanFlowTests {
    private struct SomeError: Error {}

    @Test func startsReady() {
        let flow = ScanFlow<String>()
        guard case .ready = flow.phase else { Issue.record("expected ready"); return }
        #expect(!flow.isAnalysing)
        #expect(flow.failure == nil)
    }

    @Test func finishesTheCurrentAttempt() {
        var flow = ScanFlow<String>()
        let ticket = flow.begin()
        #expect(flow.isAnalysing)
        let accepted = flow.finish(ticket, with: "result")
        #expect(accepted)
        guard case .finished(let output) = flow.phase else { Issue.record("expected finished"); return }
        #expect(output == "result")
    }

    @Test func failsWithAReason() {
        var flow = ScanFlow<String>()
        let ticket = flow.begin()
        let accepted = flow.fail(ticket, .noFace)
        #expect(accepted)
        #expect(flow.failure == .noFace)
        #expect(!flow.isAnalysing)
    }

    @Test func aNewAttemptClearsTheLastFailure() {
        var flow = ScanFlow<String>()
        flow.fail(flow.begin(), .noFace)
        _ = flow.begin()
        #expect(flow.failure == nil)
        #expect(flow.isAnalysing)
    }

    @Test func ignoresAnAttemptAfterReset() {
        var flow = ScanFlow<String>()
        let stale = flow.begin()
        flow.reset()
        let finished = flow.finish(stale, with: "late")
        let failed = flow.fail(stale, .scanFailed)
        #expect(!finished)
        #expect(!failed)
        #expect(!flow.isCurrent(stale))
        guard case .ready = flow.phase else { Issue.record("expected ready"); return }
    }

    @Test func theNewestAttemptWins() {
        var flow = ScanFlow<String>()
        let first = flow.begin()
        let second = flow.begin()
        let firstAccepted = flow.finish(first, with: "first")
        #expect(!firstAccepted)
        #expect(flow.isAnalysing)
        let secondAccepted = flow.finish(second, with: "second")
        #expect(secondAccepted)
        guard case .finished(let output) = flow.phase else { Issue.record("expected finished"); return }
        #expect(output == "second")
    }

    @Test func anAttemptEndsOnlyOnce() {
        var flow = ScanFlow<String>()
        let ticket = flow.begin()
        flow.fail(ticket, .noFace)
        let accepted = flow.finish(ticket, with: "late")
        #expect(!accepted)
        #expect(flow.failure == .noFace)
    }

    @Test func cancelReturnsToReadyOnlyForTheCurrentAttempt() {
        var flow = ScanFlow<String>()
        let first = flow.begin()
        let second = flow.begin()
        flow.cancel(first)
        #expect(flow.isAnalysing)
        flow.cancel(second)
        guard case .ready = flow.phase else { Issue.record("expected ready"); return }
        let accepted = flow.finish(second, with: "late")
        #expect(!accepted)
    }

    @Test func mapsErrorsToFailures() {
        #expect(ScanFailure(FaceScanError.noFaceFound) == .noFace)
        #expect(ScanFailure(FaceScanError.faceLandmarksUnavailable) == .featuresUnclear)
        #expect(ScanFailure(FaceScanError.unsupportedImage) == .unreadablePhoto)
        #expect(ScanFailure(PhotoLoader.LoadError.unreadable) == .unreadablePhoto)
        #expect(ScanFailure(CameraError.captureFailed) == .captureFailed)
        #expect(ScanFailure(FaceScanError.visionFailed("boom")) == .scanFailed)
        #expect(ScanFailure(ScanFailure.needsDevice) == .needsDevice)
        #expect(ScanFailure(SomeError()) == .scanFailed)
    }

    /// A black-and-white photo never reaches the results: there's no colour to show.
    @Test func blackAndWhitePhotosStopAtTheScan() throws {
        let blackAndWhite = try Samples.result { $0["issues"] = ["noColor"] }
        #expect(ScanFailure(result: blackAndWhite) == .blackAndWhite)
        #expect(ScanFailure(result: try Samples.result()) == nil)
        #expect(ScanFailure.blackAndWhite.title == "This photo is black and white")
        #expect(ScanFailure.blackAndWhite.message.contains("full-colour photo with no filter"))
    }

    @Test(arguments: [ScanFailure.noFace, .featuresUnclear, .unreadablePhoto, .captureFailed, .scanFailed, .blackAndWhite, .needsDevice])
    func failuresHaveWords(failure: ScanFailure) {
        #expect(!failure.title.isEmpty)
        #expect(!failure.message.isEmpty)
        #expect(!failure.message.lowercased().contains("color"))
    }
}

struct CameraModelTests {
    /// The shutter marks the capture at once, before the scan screen pauses the camera. With no
    /// running session (here, the Simulator; on a phone, during a call) it fails as "The photo wasn't
    /// taken" instead of raising, and the shutter is usable again.
    @MainActor
    @Test func captureWithoutARunningSessionFailsCleanly() async {
        let camera = CameraModel()
        let photo = camera.capture()
        #expect(camera.isCapturing)
        await #expect(throws: CameraError.captureFailed) { try await photo.value }
        #expect(!camera.isCapturing)
        #expect(ScanFailure(CameraError.captureFailed) == .captureFailed)
    }
}
