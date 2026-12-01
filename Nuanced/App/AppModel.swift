import CoreGraphics
import FaceScan
import Foundation
import os

enum Route: Hashable {
    case scan
    case results
}

/// One finished scan: the upright photo that was measured, and what was measured.
nonisolated struct ScanOutcome: Sendable {
    let image: CGImage
    let result: FaceScanResult
}

/// Navigation and the scan in progress.
@Observable
final class AppModel {
    var path: [Route] = []
    private(set) var flow = ScanFlow<ScanOutcome>()
    /// The photo being measured, shown while the scan runs.
    private(set) var preview: CGImage?
    /// Kept after a reset so the results screen still has content while it animates away.
    private(set) var latestOutcome: ScanOutcome?

    @ObservationIgnored private let scanner = FaceScanner()
    @ObservationIgnored private let logger = Logger(subsystem: AppInfo.subsystem, category: "scan")

    func begin() {
        flow.reset()
        path = [.scan]
    }

    func scanAgain() {
        flow.reset()
        if path.last == .results { path.removeLast() }
    }

    /// Loads, orients and measures a photo from any source (library, camera or a debug file).
    /// - Parameter measure: Replaces the scanner; only debug launches pass it.
    func scan(
        _ loadData: @escaping @Sendable () async throws -> Data,
        measure: (@Sendable (CGImage) async throws -> FaceScanResult)? = nil
    ) {
        let ticket = flow.begin()
        preview = nil
        let measure = measure ?? { [scanner] image in try await scanner.scan(image) }
        Task {
            do {
                let image = try await PhotoLoader.load(try await loadData())
                guard flow.isCurrent(ticket) else { return }
                preview = image
                let result = try await measure(image)
                // Leaving the scan screen mid-scan abandons the attempt.
                guard path.last == .scan else {
                    flow.cancel(ticket)
                    return
                }
                let outcome = ScanOutcome(image: image, result: result)
                if flow.finish(ticket, with: outcome) {
                    latestOutcome = outcome
                    path.append(.results)
                }
            } catch is CancellationError {
                flow.cancel(ticket)
            } catch {
                logger.error("Scan failed: \(String(describing: error), privacy: .public)")
                flow.fail(ticket, ScanFailure(error))
            }
        }
    }
}
