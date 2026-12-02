import CoreGraphics
import FaceScan
import Foundation
import os

enum Route: Hashable {
    case scan
    case results
    // After the results: depth confirm, draping, the nuance steps and the portrait.
    case profile
    case draping
    case noticed
    case touch
    case ownWords
    case portrait
    /// From the profile home.
    case recommendations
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
    /// What the person tells us after the results, for the latest scan.
    private(set) var journey: JourneyModel?

    // The saved profile (see AppModel+Profile.swift).
    var profile: PersonalProfile?
    var avatar: CGImage?
    /// A rescan's depth that differs from the one they confirmed; asked about before saving.
    var pendingDepth: DepthConfirmation?
    @ObservationIgnored var pendingProfile: PersonalProfile?
    @ObservationIgnored var pendingPhoto: Data?
    /// The scan last saved into the profile in this session: the only photo they can switch to as their
    /// avatar. An unsaved scan (maybe of someone else) never can be.
    @ObservationIgnored var avatarSource: ScanOutcome?
    /// Set right after a save, for the profile's "saved" moment.
    var justSaved = false
    var storeError: String?
    @ObservationIgnored let store: ProfileStore?

    @ObservationIgnored private let scanner = FaceScanner()
    @ObservationIgnored private let logger = Logger(subsystem: AppInfo.subsystem, category: "scan")

    init(store: ProfileStore? = try? ProfileStore.standard()) {
        self.store = store
        loadProfile()
    }

    func begin() {
        flow.reset()
        path = [.scan]
    }

    /// Back to the scan screen from the results or anywhere in the journey.
    func scanAgain() {
        flow.reset()
        path = [.scan]
    }

    func startJourney() {
        guard let latestOutcome else { return }
        if journey?.outcome.image !== latestOutcome.image {
            journey = JourneyModel(outcome: latestOutcome, continuing: profile)
        }
        path.append(.profile)
    }

    func go(to route: Route) {
        path.append(route)
    }

    /// After the quick depth confirm: draping, which needs the colour profile; without one (a black-and-
    /// white photo, skin not measured) straight on to "what we noticed".
    func continueAfterDepth() {
        go(to: journey?.profile == nil ? .noticed : .draping)
    }

    /// Keeps draping's result with this journey and moves on to "what we noticed". Someone who already
    /// has a profile gets their new season saved now; a new person's is saved with the profile at the end.
    func finishDraping(_ analysis: ColourAnalysisRecord) {
        journey?.colourAnalysis = analysis
        if profile != nil { saveColourAnalysis(analysis) }
        go(to: .noticed)
    }

    func finishJourney() {
        flow.reset()
        path = []
    }

    /// Forgets this session's scan and answers, back to the start.
    func resetSession() {
        avatarSource = nil
        leaveJourney()
    }

    /// "Not now" on the portrait: this scan and its answers are dropped unsaved, back to the start. A
    /// season draping already saved into their profile stays (see `finishDraping`).
    func leaveJourney() {
        journey = nil
        latestOutcome = nil
        finishJourney()
    }

    /// What leaving without saving loses, for the "Not now" confirmation.
    var leaveJourneyMessage: String {
        if let season = journey?.colourAnalysis, profile?.colourAnalysis == season {
            return "Your new season is already in your profile. Your other answers from this scan won't be kept."
        }
        return "Your answers from this scan won't be kept."
    }

    /// Stops waiting for a photo that's slow to arrive (an iCloud original); whatever it brings is ignored.
    func cancelScan() {
        flow.reset()
        preview = nil
    }

    /// Loads, orients and measures a photo from any source (library, camera or a debug file).
    /// - Parameter measure: Replaces the scanner; only debug launches pass it.
    func scan(
        _ loadData: @escaping @Sendable () async throws -> Data,
        measure: (@Sendable (CGImage) async throws -> FaceScanResult)? = nil
    ) {
        let ticket = flow.begin()
        preview = nil
        let measure = measure ?? { [scanner] image in try await Measuring.scan(image, with: scanner) }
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
                if let failure = ScanFailure(result: result) {
                    flow.fail(ticket, failure)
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
