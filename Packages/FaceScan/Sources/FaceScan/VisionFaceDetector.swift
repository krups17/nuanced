import CoreGraphics
import CoreVideo
import os
import Vision

struct DetectedFace: Sendable {
    var landmarks: FaceLandmarks
    var faceCount: Int
    var rollDegrees: Double?
    var yawDegrees: Double?
    var pitchDegrees: Double?
}

/// Runs Vision on the already-upright sRGB bitmap, so Vision and our sampling share one coordinate space.
enum VisionFaceDetector {
    private static let logger = Logger(subsystem: "FaceScan", category: "Vision")

    /// Face and landmark failures throw. Person segmentation only feeds the hair estimate, so its
    /// failure is logged and leaves the mask `nil` (hair then isn't estimated) instead of failing the scan.
    static func detect(
        in bitmap: SRGBBitmap,
        wantsPersonMask: Bool,
        segmentPerson: (VNImageRequestHandler) throws -> GrayMask? = personMask(using:)
    ) throws -> (face: DetectedFace, personMask: GrayMask?) {
        guard let image = bitmap.makeCGImage() else { throw FaceScanError.unsupportedImage }
        let handler = VNImageRequestHandler(cgImage: image, orientation: .up, options: [:])

        // Revisions are pinned so results don't shift silently with OS updates. Rectangles revision 3
        // reports continuous roll/yaw/pitch; the landmarks request alone reports 0.
        let rectangles = VNDetectFaceRectanglesRequest()
        rectangles.revision = VNDetectFaceRectanglesRequestRevision3
        try perform([rectangles], on: handler)
        let faces = rectangles.results ?? []
        guard let main = faces.max(by: { area($0.boundingBox) < area($1.boundingBox) }) else {
            throw FaceScanError.noFaceFound
        }

        let landmarksRequest = VNDetectFaceLandmarksRequest()
        landmarksRequest.revision = VNDetectFaceLandmarksRequestRevision3
        landmarksRequest.constellation = .constellation76Points
        landmarksRequest.inputFaceObservations = [main]
        try perform([landmarksRequest], on: handler)
        guard let observation = landmarksRequest.results?.first,
              let landmarks = convert(observation.landmarks, width: bitmap.width, height: bitmap.height)
        else { throw FaceScanError.faceLandmarksUnavailable }

        var personMask: GrayMask?
        if wantsPersonMask {
            do {
                personMask = try segmentPerson(handler)
            } catch {
                logger.error("Person segmentation failed, so hair is not estimated: \(String(describing: error), privacy: .public)")
            }
        }

        let face = DetectedFace(
            landmarks: landmarks,
            faceCount: faces.count,
            rollDegrees: degrees(main.roll),
            yawDegrees: degrees(main.yaw),
            pitchDegrees: degrees(main.pitch)
        )
        return (face, personMask)
    }

    static func personMask(using handler: VNImageRequestHandler) throws -> GrayMask? {
        let segmentation = VNGeneratePersonSegmentationRequest()
        segmentation.qualityLevel = .accurate
        segmentation.outputPixelFormat = kCVPixelFormatType_OneComponent8
        try perform([segmentation], on: handler)
        return segmentation.results?.first.map { mask(from: $0.pixelBuffer) } ?? nil
    }

    private static func perform(_ requests: [VNRequest], on handler: VNImageRequestHandler) throws {
        do {
            try handler.perform(requests)
        } catch {
            throw FaceScanError.visionFailed(String(describing: error))
        }
    }

    private static func convert(_ landmarks: VNFaceLandmarks2D?, width: Int, height: Int) -> FaceLandmarks? {
        guard let landmarks else { return nil }
        let size = CGSize(width: width, height: height)
        // Vision points are bottom-left origin; flip once here so everything downstream is top-left.
        func points(_ region: VNFaceLandmarkRegion2D?) -> [Point2]? {
            guard let region, region.pointCount > 0 else { return nil }
            return region.pointsInImage(imageSize: size).map { Point2(Double($0.x), Double(height) - Double($0.y)) }
        }
        guard let leftPupil = points(landmarks.leftPupil)?.first,
              let rightPupil = points(landmarks.rightPupil)?.first,
              let leftEye = points(landmarks.leftEye), let rightEye = points(landmarks.rightEye),
              let leftBrow = points(landmarks.leftEyebrow), let rightBrow = points(landmarks.rightEyebrow),
              let nose = points(landmarks.nose),
              let outerLips = points(landmarks.outerLips), let innerLips = points(landmarks.innerLips),
              let contour = points(landmarks.faceContour)
        else { return nil }
        return FaceLandmarks(
            leftPupil: leftPupil, rightPupil: rightPupil, leftEye: leftEye, rightEye: rightEye,
            leftBrow: leftBrow, rightBrow: rightBrow, nose: nose,
            outerLips: outerLips, innerLips: innerLips, faceContour: contour
        )
    }

    private static func mask(from buffer: CVPixelBuffer) -> GrayMask? {
        guard CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_OneComponent8 else { return nil }
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let width = CVPixelBufferGetWidth(buffer), height = CVPixelBufferGetHeight(buffer)
        let rowBytes = CVPixelBufferGetBytesPerRow(buffer)
        let source = base.assumingMemoryBound(to: UInt8.self)
        var values = [UInt8](repeating: 0, count: width * height)
        for y in 0..<height {
            for x in 0..<width { values[y * width + x] = source[y * rowBytes + x] }
        }
        return GrayMask(width: width, height: height, values: values)
    }

    private static func area(_ rect: CGRect) -> CGFloat { rect.width * rect.height }

    private static func degrees(_ radians: NSNumber?) -> Double? {
        radians.map { $0.doubleValue * 180 / .pi }
    }
}
