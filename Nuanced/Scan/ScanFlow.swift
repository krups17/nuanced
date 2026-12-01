import FaceScan

/// The scan's state, independent of where the photo came from.
///
/// Each attempt gets a ticket. Finishing or failing with an old ticket is ignored, so a slow scan
/// can't overwrite a newer one or reappear after the user has gone back.
nonisolated struct ScanFlow<Output> {
    enum Phase {
        case ready
        case analysing
        case finished(Output)
        case failed(ScanFailure)
    }

    struct Ticket: Equatable, Sendable {
        fileprivate let number: Int
    }

    private(set) var phase: Phase = .ready
    private var current = 0

    var isAnalysing: Bool {
        if case .analysing = phase { true } else { false }
    }

    var failure: ScanFailure? {
        if case .failed(let failure) = phase { failure } else { nil }
    }

    mutating func begin() -> Ticket {
        current += 1
        phase = .analysing
        return Ticket(number: current)
    }

    /// - Returns: Whether the output was accepted.
    @discardableResult
    mutating func finish(_ ticket: Ticket, with output: Output) -> Bool {
        guard isCurrent(ticket) else { return false }
        phase = .finished(output)
        return true
    }

    @discardableResult
    mutating func fail(_ ticket: Ticket, _ failure: ScanFailure) -> Bool {
        guard isCurrent(ticket) else { return false }
        phase = .failed(failure)
        return true
    }

    /// The user backed out of this attempt (for example, closed the photo picker mid-load).
    mutating func cancel(_ ticket: Ticket) {
        guard isCurrent(ticket) else { return }
        phase = .ready
    }

    /// Back to the start; any attempt still running is ignored when it ends.
    mutating func reset() {
        current += 1
        phase = .ready
    }

    /// Whether this attempt is still the one in progress.
    func isCurrent(_ ticket: Ticket) -> Bool {
        guard ticket.number == current, case .analysing = phase else { return false }
        return true
    }
}

/// Why an attempt produced no result, in words for the user.
nonisolated enum ScanFailure: Equatable, Sendable {
    case noFace
    case featuresUnclear
    case unreadablePhoto
    case captureFailed
    case scanFailed
    /// Vision's face models don't run in the iOS 27.2 Simulator: the GPU has no inference context
    /// and the CPU landmarks come back collapsed, so scanning only works on an iPhone.
    case needsDevice

    init(_ error: any Error) {
        switch error {
        case FaceScanError.noFaceFound: self = .noFace
        case FaceScanError.faceLandmarksUnavailable: self = .featuresUnclear
        case FaceScanError.unsupportedImage, is PhotoLoader.LoadError: self = .unreadablePhoto
        case is CameraError: self = .captureFailed
        case FaceScanError.visionFailed: self = Self.isSimulator ? .needsDevice : .scanFailed
        default: self = .scanFailed
        }
    }

    static var isSimulator: Bool {
        #if targetEnvironment(simulator)
        true
        #else
        false
        #endif
    }

    var title: String {
        switch self {
        case .noFace: "No face found"
        case .featuresUnclear: "Your features weren't clear enough"
        case .unreadablePhoto: "That photo couldn't be opened"
        case .captureFailed: "The photo wasn't taken"
        case .scanFailed: "Something went wrong"
        case .needsDevice: "Scanning needs an iPhone"
        }
    }

    var message: String {
        switch self {
        case .noFace: "Try a photo where your whole face is visible and facing the camera."
        case .featuresUnclear: "Try a sharper photo, taken straight on, with nothing covering your eyes or mouth."
        case .unreadablePhoto: "Try a different photo."
        case .captureFailed: "Please try again, or choose a photo instead."
        case .scanFailed: "Please try again with the same or a different photo."
        case .needsDevice: "The iOS Simulator can't run the face-detection model. Run the app on an iPhone to scan a photo."
        }
    }
}
