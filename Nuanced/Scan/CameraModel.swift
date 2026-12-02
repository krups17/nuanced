import Accessibility
import AVFoundation
import FaceScan
import os

/// Camera permission, the live session and the guidance shown over the preview.
@Observable
final class CameraModel {
    enum Status: Equatable {
        case checking
        case live
        /// The user said no; they can change it in Settings.
        case denied
        /// Screen Time or a device profile blocks the camera; Settings can't change it.
        case restricted
        /// No front camera (the Simulator).
        case unavailable
        case failed
    }

    private(set) var status: Status
    private(set) var guidance: LiveGuidance = .findFace
    private(set) var isCapturing = false
    /// A call, Siri or another app has the camera. The session comes back by itself; until then the
    /// shutter waits.
    private(set) var isInterrupted = false

    /// The preview's size, which places the oval within each frame.
    @ObservationIgnored var viewSize: CGSize = .zero
    @ObservationIgnored let session = CameraSession()
    @ObservationIgnored private let scanner = FaceScanner()
    @ObservationIgnored private var previousFace: CGRect?
    /// Whether the camera view is on screen.
    @ObservationIgnored private var wantsRunning = false
    /// Counts stops, so a frame scanned before one can't change the guidance after it.
    @ObservationIgnored private var run = 0
    @ObservationIgnored private var pendingAnnouncement: Task<Void, Never>?
    @ObservationIgnored private var lastFrameErrorLog: ContinuousClock.Instant?
    @ObservationIgnored private let logger = Logger(subsystem: AppInfo.subsystem, category: "camera")

    /// Guidance can change every frame: VoiceOver hears it once it has held this long, and the log
    /// gets at most one failing frame per interval.
    private static let announcementDelay: Duration = .seconds(1.5)
    private static let frameErrorLogInterval: Duration = .seconds(10)

    init() {
        if CameraSession.frontCamera == nil {
            status = .unavailable
        } else {
            switch AVCaptureDevice.authorizationStatus(for: .video) {
            case .denied: status = .denied
            case .restricted: status = .restricted
            default: status = .checking
            }
        }
        session.observe { [weak self] event in
            Task { @MainActor in self?.handle(event) }
        }
    }

    func start() async {
        guard status != .unavailable, status != .denied, status != .restricted else { return }
        wantsRunning = true
        if AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined {
            guard await AVCaptureDevice.requestAccess(for: .video) else {
                status = .denied
                return
            }
        }
        do {
            let interrupted = try await session.start { [weak self] frame in
                Task { @MainActor in await self?.analyse(frame) }
            }
            status = .live
            if !wantsRunning {
                // The screen went away while the session was starting.
                stopSessionIfIdle()
            } else if interrupted {
                handle(.interrupted)
            }
        } catch {
            logger.error("Camera didn't start: \(String(describing: error), privacy: .public)")
            status = .failed
        }
    }

    func stop() {
        wantsRunning = false
        run += 1
        session.stopFrames()
        stopSessionIfIdle()
        previousFace = nil
        isInterrupted = false
        guidance = .findFace
        pendingAnnouncement?.cancel()
        pendingAnnouncement = nil
    }

    /// Takes a photo. It starts at once, before the scan screen pauses the camera for "Measuring
    /// your colours…", and the session only stops after the photo is in.
    func capture() -> Task<Data, any Error> {
        isCapturing = true
        return Task {
            defer {
                isCapturing = false
                stopSessionIfIdle()
            }
            return try await session.capturePhoto()
        }
    }

    /// Nothing needs the camera: its view is gone and no photo is being taken.
    private func stopSessionIfIdle() {
        if !wantsRunning, !isCapturing { session.stop() }
    }

    private func handle(_ event: CameraSession.Event) {
        switch event {
        case .interrupted:
            guard wantsRunning else { return }
            isInterrupted = true
            previousFace = nil
            show(.paused)
        case .interruptionEnded:
            isInterrupted = false
            if guidance == .paused { show(.findFace) }
        case .failed:
            stop()
            status = .failed
        }
    }

    private func analyse(_ frame: CGImage) async {
        let run = run
        // A frame that arrives after the camera stopped (a photo being measured, the picker open)
        // isn't scanned: the real photo's scan would wait behind it. The next start lets frames in.
        guard wantsRunning else { return }
        defer { if run == self.run { session.frameHandled() } }
        let result: FaceScanResult?
        do {
            result = try await scanner.scan(frame)
        } catch FaceScanError.noFaceFound, FaceScanError.faceLandmarksUnavailable {
            result = nil
        } catch {
            let now = ContinuousClock.now
            if lastFrameErrorLog.map({ now - $0 >= Self.frameErrorLogInterval }) ?? true {
                lastFrameErrorLog = now
                logger.error("Live frame scan failed: \(String(describing: error), privacy: .public)")
            }
            result = nil
        }
        guard run == self.run, !isInterrupted else { return }
        let frameSize = CGSize(width: frame.width, height: frame.height)
        let guide = GuideGeometry.frameRect(for: GuideGeometry.oval(in: viewSize), viewSize: viewSize, frameSize: frameSize)
        let (next, face) = LiveGuidance.evaluate(result, guide: guide, previousFace: previousFace)
        previousFace = face
        show(next)
    }

    /// VoiceOver hears guidance once it has held for `announcementDelay`, and only while the camera
    /// view is on screen.
    private func show(_ next: LiveGuidance) {
        guard next != guidance else { return }
        guidance = next
        pendingAnnouncement?.cancel()
        pendingAnnouncement = Task { [weak self] in
            do {
                try await Task.sleep(for: Self.announcementDelay)
            } catch {
                return  // Cancelled: newer guidance replaced this one, or the camera stopped.
            }
            guard let self, self.wantsRunning, self.guidance == next else { return }
            AccessibilityNotification.Announcement(next.text).post()
        }
    }
}
