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
        #expect(ScanFailure(FaceScanError.visionFailed("boom")) == (ScanFailure.isSimulator ? .needsDevice : .scanFailed))
        #expect(ScanFailure(SomeError()) == .scanFailed)
    }

    @Test(arguments: [ScanFailure.noFace, .featuresUnclear, .unreadablePhoto, .captureFailed, .scanFailed, .needsDevice])
    func failuresHaveWords(failure: ScanFailure) {
        #expect(!failure.title.isEmpty)
        #expect(!failure.message.isEmpty)
    }
}
