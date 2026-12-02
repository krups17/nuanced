import CoreGraphics
import FaceScan

/// What to tell the user while the camera is live. Framing is judged here from where the face sits
/// in the oval; lighting comes only from the engine's own quality issues.
nonisolated enum LiveGuidance: Equatable, Sendable {
    case findFace
    case oneFace
    case moveCloser
    case moveBack
    case centre
    case faceCamera
    case holdStill
    case light(QualityIssue)
    case ready
    /// A call, Siri or another app has taken the camera; it comes back by itself afterwards.
    case paused

    var text: String {
        switch self {
        case .findFace: "Fit your face in the oval"
        case .oneFace: "Make sure only you are in the frame"
        case .moveCloser: "Move a little closer"
        case .moveBack: "Move back a little"
        case .centre: "Centre your face in the oval"
        case .faceCamera: "Look straight at the screen"
        case .holdStill: "Hold still"
        case .light(.underexposed): "Find a brighter spot"
        case .light(.unevenLighting): "Turn so the light falls evenly on your face"
        case .light(.clippedHighlights): "Move out of harsh, direct light"
        case .light(.clippedShadows): "Face the light so it reaches your whole face"
        case .light(.colorCast): "Daylight gives the truest colours"
        case .light: "Face the light"
        case .ready: "Looks good. Take the photo."
        case .paused: "The camera is paused"
        }
    }

    var symbol: String {
        switch self {
        case .findFace: "face.dashed"
        case .oneFace: "person.2"
        case .moveCloser: "arrow.up.left.and.arrow.down.right"
        case .moveBack: "arrow.down.right.and.arrow.up.left"
        case .centre: "viewfinder"
        case .faceCamera: "face.smiling"
        case .holdStill: "hand.raised"
        case .light: "sun.max"
        case .ready: "checkmark.circle"
        case .paused: "pause.circle"
        }
    }

    var isReady: Bool { self == .ready }

    /// Lighting issues worth acting on live, most useful first. Size and "not measurable" issues are
    /// left out: they depend on the preview frame's resolution, not the photo that will be taken.
    static let lightingIssues: [QualityIssue] = [.underexposed, .unevenLighting, .clippedHighlights, .clippedShadows, .colorCast]

    /// - Parameters:
    ///   - result: The scan of the latest preview frame; `nil` when no face was found.
    ///   - guide: The on-screen oval, in the frame's pixel coordinates.
    ///   - previousFace: The face box from the frame before, to tell whether the face is moving.
    /// - Returns: The guidance and this frame's face box (pass it back as `previousFace` next time).
    static func evaluate(_ result: FaceScanResult?, guide: CGRect, previousFace: CGRect?) -> (LiveGuidance, CGRect?) {
        guard let result, let face = faceBox(result), guide.width > 0 else { return (.findFace, nil) }
        if result.issues.contains(.multipleFaces) { return (.oneFace, face) }

        let size = face.width / guide.width
        if size < 0.45 { return (.moveCloser, face) }
        if size > 0.95 { return (.moveBack, face) }
        let centreZone = guide.insetBy(dx: guide.width * 0.15, dy: guide.height * 0.15)
        if !centreZone.contains(CGPoint(x: face.midX, y: face.midY)) { return (.centre, face) }
        if result.issues.contains(.headTurned) { return (.faceCamera, face) }
        if let previousFace, hypot(face.midX - previousFace.midX, face.midY - previousFace.midY) > guide.width * 0.06 {
            return (.holdStill, face)
        }
        if let issue = lightingIssues.first(where: result.issues.contains) { return (.light(issue), face) }
        return (.ready, face)
    }

    /// Cheeks to chin to forehead: the inner face, which keeps a steady size whatever the hairstyle.
    static func faceBox(_ result: FaceScanResult) -> CGRect? {
        let kinds: Set<RegionKind> = [.leftCheek, .rightCheek, .forehead, .chin, .upperLip, .lowerLip]
        let points = result.regions.filter { kinds.contains($0.kind) }.flatMap(\.outline)
        guard let first = points.first else { return nil }
        return points.dropFirst().reduce(CGRect(origin: first, size: .zero)) { $0.union(CGRect(origin: $1, size: .zero)) }
    }
}

/// The face oval on the camera screen. One definition serves both the drawing and the analysis.
nonisolated enum GuideGeometry {
    static func oval(in viewSize: CGSize) -> CGRect {
        let width = viewSize.width * 0.68
        let height = width * 1.32
        return CGRect(x: (viewSize.width - width) / 2, y: viewSize.height * 0.42 - height / 2, width: width, height: height)
    }

    /// Maps a rect on an aspect-filled preview back into the frame's pixels. The front preview is
    /// mirrored and the frames aren't, which doesn't matter here: the oval is centred horizontally.
    static func frameRect(for viewRect: CGRect, viewSize: CGSize, frameSize: CGSize) -> CGRect {
        guard viewSize.width > 0, viewSize.height > 0, frameSize.width > 0, frameSize.height > 0 else { return .zero }
        let scale = max(viewSize.width / frameSize.width, viewSize.height / frameSize.height)
        let offsetX = (frameSize.width * scale - viewSize.width) / 2
        let offsetY = (frameSize.height * scale - viewSize.height) / 2
        return CGRect(
            x: (viewRect.minX + offsetX) / scale,
            y: (viewRect.minY + offsetY) / scale,
            width: viewRect.width / scale,
            height: viewRect.height / scale
        )
    }
}
