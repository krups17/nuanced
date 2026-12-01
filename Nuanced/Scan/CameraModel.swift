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
        /// The user said no, or the device restricts the camera.
        case denied
        /// No front camera (the Simulator).
        case unavailable
        case failed
    }

    private(set) var status: Status
    private(set) var guidance: LiveGuidance = .findFace
    private(set) var isCapturing = false

    /// The preview's size, which places the oval within each frame.
    @ObservationIgnored var viewSize: CGSize = .zero
    @ObservationIgnored let session = CameraSession()
    @ObservationIgnored private let scanner = FaceScanner()
    @ObservationIgnored private var previousFace: CGRect?
    @ObservationIgnored private var wantsRunning = false
    @ObservationIgnored private let logger = Logger(subsystem: AppInfo.subsystem, category: "camera")

    init() {
        if CameraSession.frontCamera == nil {
            status = .unavailable
        } else {
            switch AVCaptureDevice.authorizationStatus(for: .video) {
            case .denied, .restricted: status = .denied
            default: status = .checking
            }
        }
    }

    func start() async {
        guard status != .unavailable, status != .denied else { return }
        wantsRunning = true
        if AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined {
            guard await AVCaptureDevice.requestAccess(for: .video) else {
                status = .denied
                return
            }
        }
        do {
            try await session.start { [weak self] frame in
                Task { @MainActor in await self?.analyse(frame) }
            }
            // The screen may have gone away while the session was starting.
            if !wantsRunning { session.stop() }
            status = .live
        } catch {
            logger.error("Camera didn't start: \(String(describing: error), privacy: .public)")
            status = .failed
        }
    }

    func stop() {
        wantsRunning = false
        session.stop()
        previousFace = nil
        guidance = .findFace
    }

    func capture() async throws -> Data {
        isCapturing = true
        defer { isCapturing = false }
        return try await session.capturePhoto()
    }

    private func analyse(_ frame: CGImage) async {
        defer { session.frameHandled() }
        let result: FaceScanResult?
        do {
            result = try await scanner.scan(frame)
        } catch FaceScanError.noFaceFound, FaceScanError.faceLandmarksUnavailable {
            result = nil
        } catch {
            logger.error("Live frame scan failed: \(String(describing: error), privacy: .public)")
            result = nil
        }
        guard wantsRunning else { return }
        let frameSize = CGSize(width: frame.width, height: frame.height)
        let guide = GuideGeometry.frameRect(for: GuideGeometry.oval(in: viewSize), viewSize: viewSize, frameSize: frameSize)
        let (next, face) = LiveGuidance.evaluate(result, guide: guide, previousFace: previousFace)
        previousFace = face
        if next != guidance {
            guidance = next
            AccessibilityNotification.Announcement(next.text).post()
        }
    }
}
