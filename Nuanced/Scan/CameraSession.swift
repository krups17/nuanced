import AVFoundation
import CoreImage
import os

nonisolated enum CameraError: Error {
    case unavailable
    case configurationFailed
    /// The session neither started nor was interrupted; a runtime error says why.
    case startFailed
    case captureFailed
}

/// The front camera: a live preview, throttled frames for guidance, and full-quality photos.
///
/// Session work runs on `sessionQueue` and frames arrive on `frameQueue`; state shared with the
/// delegate callbacks sits behind `state`'s lock.
nonisolated final class CameraSession: NSObject, @unchecked Sendable {
    /// Changes the session reports by itself, on AVFoundation's queues.
    enum Event: Sendable {
        /// A call, Siri or another app took the camera. The session stops, and restarts on its own
        /// when the interruption ends.
        case interrupted
        case interruptionEnded
        /// A runtime error stopped the session for good.
        case failed
    }

    let captureSession = AVCaptureSession()

    private let sessionQueue = DispatchQueue(label: "\(AppInfo.subsystem).camera.session")
    private let frameQueue = DispatchQueue(label: "\(AppInfo.subsystem).camera.frames")
    private let photoOutput = AVCapturePhotoOutput()
    private let videoOutput = AVCaptureVideoDataOutput()
    private let ciContext = CIContext()
    private let logger = Logger(subsystem: AppInfo.subsystem, category: "camera")
    /// Only touched on `sessionQueue`.
    private var isConfigured = false
    /// Whether the session was last asked to run. Only touched on `sessionQueue`.
    private var shouldRun = false

    private struct State {
        var onFrame: (@Sendable (CGImage) -> Void)?
        var onEvent: (@Sendable (Event) -> Void)?
        var frameInFlight = false
        var lastFrameTime: TimeInterval = 0
        var photoContinuation: CheckedContinuation<Data, any Error>?
    }

    private let state = OSAllocatedUnfairLock(initialState: State())

    /// Guidance needs a few looks a second, not every frame.
    private static let frameInterval: TimeInterval = 0.4
    /// Long side of the frames handed to `onFrame`; enough for the face to be found and framed.
    private static let frameMaxPixelSize: CGFloat = 960

    static var frontCamera: AVCaptureDevice? {
        AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front)
    }

    override init() {
        super.init()
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(sessionWasInterrupted), name: AVCaptureSession.wasInterruptedNotification, object: captureSession)
        center.addObserver(self, selector: #selector(sessionInterruptionEnded), name: AVCaptureSession.interruptionEndedNotification, object: captureSession)
        center.addObserver(self, selector: #selector(sessionRuntimeError), name: AVCaptureSession.runtimeErrorNotification, object: captureSession)
    }

    /// `onEvent` is called on AVFoundation's queues for every `Event`.
    func observe(_ onEvent: @escaping @Sendable (Event) -> Void) {
        state.withLock { $0.onEvent = onEvent }
    }

    /// Starts the preview. `onFrame` gets an upright, downsized frame; call `frameHandled()` when
    /// done with it to receive the next one.
    /// - Returns: Whether the session is interrupted (a call in progress, say) and so not running yet.
    func start(onFrame: @escaping @Sendable (CGImage) -> Void) async throws -> Bool {
        state.withLock {
            $0.onFrame = onFrame
            $0.frameInFlight = false
        }
        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Bool, any Error>) in
            sessionQueue.async {
                do {
                    try self.configureIfNeeded()
                    self.shouldRun = true
                    if !self.captureSession.isRunning { self.captureSession.startRunning() }
                    // startRunning blocks until the session runs, is interrupted or has failed.
                    if self.captureSession.isInterrupted {
                        continuation.resume(returning: true)
                    } else if self.captureSession.isRunning {
                        continuation.resume(returning: false)
                    } else {
                        continuation.resume(throwing: CameraError.startFailed)
                    }
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    func stop() {
        stopFrames()
        sessionQueue.async {
            self.shouldRun = false
            if self.captureSession.isRunning { self.captureSession.stopRunning() }
        }
    }

    /// No more frames, but the session keeps running (a photo is still being taken).
    func stopFrames() {
        state.withLock { $0.onFrame = nil }
    }

    func frameHandled() {
        state.withLock { $0.frameInFlight = false }
    }

    /// The photo as file data (HEIC or JPEG) with its EXIF orientation, ready for `PhotoLoader`.
    func capturePhoto() async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            let accepted = state.withLock { state in
                guard state.photoContinuation == nil else { return false }
                state.photoContinuation = continuation
                return true
            }
            guard accepted else {
                continuation.resume(throwing: CameraError.captureFailed)
                return
            }
            sessionQueue.async {
                // During an interruption (a call, Siri) the session stops and its connection goes
                // inactive; capturePhoto would then raise an Objective-C exception and crash.
                guard self.captureSession.isRunning, !self.captureSession.isInterrupted,
                      let connection = self.photoOutput.connection(with: .video), connection.isActive, connection.isEnabled
                else {
                    self.logger.error("Shutter pressed while the camera wasn't running")
                    self.takePhotoContinuation()?.resume(throwing: CameraError.captureFailed)
                    return
                }
                let settings = AVCapturePhotoSettings()
                settings.photoQualityPrioritization = self.photoOutput.maxPhotoQualityPrioritization
                self.photoOutput.capturePhoto(with: settings, delegate: self)
            }
        }
    }

    private func configureIfNeeded() throws {
        guard !isConfigured else { return }
        guard let device = Self.frontCamera else { throw CameraError.unavailable }
        let input = try AVCaptureDeviceInput(device: device)

        captureSession.beginConfiguration()
        defer { captureSession.commitConfiguration() }
        captureSession.sessionPreset = .photo
        guard captureSession.canAddInput(input), captureSession.canAddOutput(photoOutput),
              captureSession.canAddOutput(videoOutput)
        else { throw CameraError.configurationFailed }
        captureSession.addInput(input)
        captureSession.addOutput(photoOutput)
        photoOutput.maxPhotoQualityPrioritization = .quality

        videoOutput.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        videoOutput.alwaysDiscardsLateVideoFrames = true
        videoOutput.setSampleBufferDelegate(self, queue: frameQueue)
        captureSession.addOutput(videoOutput)

        // The app is portrait-only, so a fixed 90° gives upright frames (physically rotated) and
        // upright photos (via their EXIF orientation).
        for connection in [photoOutput.connection(with: .video), videoOutput.connection(with: .video)] {
            if let connection, connection.isVideoRotationAngleSupported(90) {
                connection.videoRotationAngle = 90
            }
        }
        isConfigured = true
    }

    private func makeFrameImage(_ pixelBuffer: CVPixelBuffer) -> CGImage? {
        let image = CIImage(cvPixelBuffer: pixelBuffer)
        let scale = min(1, Self.frameMaxPixelSize / max(image.extent.width, image.extent.height))
        let scaled = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        return ciContext.createCGImage(scaled, from: scaled.extent.integral)
    }

    private func takePhotoContinuation() -> CheckedContinuation<Data, any Error>? {
        state.withLock { state in
            defer { state.photoContinuation = nil }
            return state.photoContinuation
        }
    }

    private func send(_ event: Event) {
        state.withLock { $0.onEvent }?(event)
    }

    @objc private func sessionWasInterrupted(_ notification: Notification) {
        let reason = notification.userInfo?[AVCaptureSessionInterruptionReasonKey] as? Int
        logger.info("Camera interrupted, reason \(reason.map(String.init) ?? "unknown", privacy: .public)")
        send(.interrupted)
    }

    @objc private func sessionInterruptionEnded(_ notification: Notification) {
        send(.interruptionEnded)
    }

    /// Apple's advice: after a media services reset, start the session again if it was meant to be
    /// running. Any other runtime error has stopped the camera.
    @objc private func sessionRuntimeError(_ notification: Notification) {
        let error = notification.userInfo?[AVCaptureSessionErrorKey] as? AVError
        logger.error("Camera runtime error: \(String(describing: error), privacy: .public)")
        if error?.code == .mediaServicesWereReset {
            sessionQueue.async {
                if self.shouldRun, !self.captureSession.isRunning { self.captureSession.startRunning() }
            }
        } else {
            send(.failed)
        }
    }
}

// AVFoundation calls these on its own queues, so the extensions must opt out of the app's
// default main-actor isolation the same way the class does.
nonisolated extension CameraSession: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        let now = ProcessInfo.processInfo.systemUptime
        let handler = state.withLock { state -> (@Sendable (CGImage) -> Void)? in
            guard let onFrame = state.onFrame, !state.frameInFlight,
                  now - state.lastFrameTime >= Self.frameInterval
            else { return nil }
            state.frameInFlight = true
            state.lastFrameTime = now
            return onFrame
        }
        guard let handler else { return }
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer), let image = makeFrameImage(pixelBuffer) else {
            frameHandled()
            return
        }
        handler(image)
    }
}

nonisolated extension CameraSession: AVCapturePhotoCaptureDelegate {
    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: (any Error)?) {
        guard let continuation = takePhotoContinuation() else { return }
        if let error {
            logger.error("Photo capture failed: \(String(describing: error), privacy: .public)")
            continuation.resume(throwing: CameraError.captureFailed)
        } else if let data = photo.fileDataRepresentation() {
            continuation.resume(returning: data)
        } else {
            logger.error("Captured photo had no file data")
            continuation.resume(throwing: CameraError.captureFailed)
        }
    }

    /// Called last for every capture, including ones that never reached processing.
    func photoOutput(_ output: AVCapturePhotoOutput, didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings, error: (any Error)?) {
        guard let continuation = takePhotoContinuation() else { return }
        logger.error("Photo capture ended without a photo: \(String(describing: error), privacy: .public)")
        continuation.resume(throwing: CameraError.captureFailed)
    }
}
