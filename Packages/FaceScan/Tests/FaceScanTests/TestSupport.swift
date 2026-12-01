import CoreGraphics
import Foundation
import ImageIO
import Testing
@testable import FaceScan

// MARK: Fixtures

enum Fixtures {
    static let count = 6
    /// The clearly deepest and clearly lightest skin among the fixtures (see Fixtures/SOURCES.md).
    static let deepest = 1
    static let lightest = 6

    /// Fails the test (rather than skipping it) when a fixture is missing.
    static func image(_ number: Int, sourceLocation: SourceLocation = #_sourceLocation) throws -> CGImage {
        let url = try #require(
            Bundle.module.url(forResource: "portrait-\(number)", withExtension: "jpg", subdirectory: "Fixtures"),
            "Fixture portrait-\(number).jpg is missing from Tests/FaceScanTests/Fixtures",
            sourceLocation: sourceLocation
        )
        let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil), sourceLocation: sourceLocation)
        return try #require(CGImageSourceCreateImageAtIndex(source, 0, nil), sourceLocation: sourceLocation)
    }
}

// MARK: Noise

/// Seeded generator (SplitMix64) so noisy test data is identical on every run.
struct SeededNoise {
    private var state: UInt64
    init(seed: UInt64) { state = seed }

    mutating func uniform() -> Double {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        z ^= z >> 31
        return (Double(z >> 11) + 0.5) / Double(1 << 53)
    }

    mutating func gaussian() -> Double {
        (-2 * log(uniform())).squareRoot() * cos(2 * .pi * uniform())
    }

    /// `color` with independent per-channel sensor noise (σ in 8-bit codes), kept clear of clipping.
    mutating func noisy(_ color: RGB, sigma: Double) -> RGB {
        func n(_ v: UInt8) -> UInt8 { UInt8(min(249, max(5, (Double(v) + sigma * gaussian()).rounded()))) }
        return RGB(n(color.r), n(color.g), n(color.b))
    }
}

// MARK: Pixels

struct RGB: Equatable, CustomStringConvertible {
    var r: UInt8, g: UInt8, b: UInt8
    init(_ r: UInt8, _ g: UInt8, _ b: UInt8) { self.r = r; self.g = g; self.b = b }
    init(hex: String) {
        let v = UInt32(hex.dropFirst(), radix: 16)!
        self.init(UInt8(v >> 16 & 0xFF), UInt8(v >> 8 & 0xFF), UInt8(v & 0xFF))
    }
    var lab: LabColor { LabColor(sRGBRed: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255) }
    var description: String { "(\(r), \(g), \(b))" }

    /// The same surface under `factor` times the light (scaled in linear light).
    func lit(by factor: Double) -> RGB {
        func s(_ v: UInt8) -> UInt8 {
            UInt8((ColorMath.encode(min(1, ColorMath.linearize(Double(v) / 255) * factor)) * 255).rounded())
        }
        return RGB(s(r), s(g), s(b))
    }
}

/// Builds an RGBX sRGB CGImage from rows of pixels.
func makeImage(width: Int, height: Int, space: CGColorSpace = CGColorSpace(name: CGColorSpace.sRGB)!, pixel: (Int, Int) -> RGB) -> CGImage {
    var bytes = [UInt8](repeating: 255, count: width * height * 4)
    for y in 0..<height {
        for x in 0..<width {
            let p = pixel(x, y), i = (y * width + x) * 4
            bytes[i] = p.r; bytes[i + 1] = p.g; bytes[i + 2] = p.b
        }
    }
    let provider = CGDataProvider(data: Data(bytes) as CFData)!
    return CGImage(
        width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: space,
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
        provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
    )!
}

extension SRGBBitmap {
    func pixel(_ x: Int, _ y: Int) -> RGB { let p = rgb(x: x, y: y); return RGB(p.0, p.1, p.2) }

    /// Each pixel replaced by the grey of the same luminance, as a black-and-white filter would.
    var greyscale: SRGBBitmap {
        var out = bytes
        for i in stride(from: 0, to: out.count, by: 4) {
            let y = 0.2126 * ColorMath.linearTable[Int(out[i])] + 0.7152 * ColorMath.linearTable[Int(out[i + 1])]
                + 0.0722 * ColorMath.linearTable[Int(out[i + 2])]
            let v = UInt8((ColorMath.encode(y) * 255).rounded())
            out[i] = v; out[i + 1] = v; out[i + 2] = v
        }
        return SRGBBitmap(width: width, height: height, bytes: out)
    }

    /// Classic sepia toning on the 8-bit values.
    var sepia: SRGBBitmap {
        var out = bytes
        for i in stride(from: 0, to: out.count, by: 4) {
            let r = Double(out[i]), g = Double(out[i + 1]), b = Double(out[i + 2])
            func clamp(_ v: Double) -> UInt8 { UInt8(min(255, v).rounded()) }
            out[i] = clamp(0.393 * r + 0.769 * g + 0.189 * b)
            out[i + 1] = clamp(0.349 * r + 0.686 * g + 0.168 * b)
            out[i + 2] = clamp(0.272 * r + 0.534 * g + 0.131 * b)
        }
        return SRGBBitmap(width: width, height: height, bytes: out)
    }
}

/// Re-stores an upright bitmap the way a camera would for `orientation`, straight from the EXIF table
/// (independent of the library's CoreGraphics transforms; checked against ImageIO in OrientationTests).
func storedImage(fromUpright upright: SRGBBitmap, orientation: CGImagePropertyOrientation) -> CGImage {
    let uw = upright.width, uh = upright.height
    let swapped: Bool = switch orientation {
    case .leftMirrored, .right, .rightMirrored, .left: true
    default: false
    }
    let sw = swapped ? uh : uw, sh = swapped ? uw : uh
    return makeImage(width: sw, height: sh) { sc, sr in
        let (row, col): (Int, Int) = switch orientation {
        case .up: (sr, sc)
        case .upMirrored: (sr, uw - 1 - sc)
        case .down: (uh - 1 - sr, uw - 1 - sc)
        case .downMirrored: (uh - 1 - sr, sc)
        case .leftMirrored: (sc, sr)
        case .right: (sc, uw - 1 - sr)
        case .rightMirrored: (uh - 1 - sc, uw - 1 - sr)
        case .left: (uh - 1 - sc, sr)
        }
        return upright.pixel(col, row)
    }
}

// MARK: Synthetic faces

/// A painted face with hand-built landmarks, so sampling can be tested without Vision.
/// Zones are painted from analytic shapes in face units (1 = inter-pupil distance, x to the viewer's
/// right, y towards the mouth); the library's own geometry code is not used to paint.
struct SyntheticFace {
    var width = 420
    var height = 640
    var center = Point2(210, 300)
    var interPupilDistance = 120.0
    var rollDegrees = 0.0
    var eyeHalfHeight = 0.09

    var background = RGB(hex: "#3A6EA5")
    var skin = RGB(hex: "#B07A5C")
    var leftCheek: RGB?
    var rightCheek: RGB?
    var forehead: RGB?
    var chin: RGB?
    var upperLip = RGB(hex: "#8E4F45")
    var lowerLip = RGB(hex: "#C0706A")
    var sclera = RGB(hex: "#E9E5E0")
    var iris = RGB(hex: "#5A3A28")
    var pupil = RGB(hex: "#141414")
    var hair = RGB(hex: "#2B2220")
    /// Paints the hair zone as a fine mix of hair and skin, like stubble on a shaved scalp.
    var stubble = false
    /// Paints teeth over four fifths of the lower lip, as when its band lands on the teeth in a smile.
    var teethOverLowerLip = false
    static let tooth = RGB(hex: "#E2DCCB")
    /// Paints over the whole eye opening (sunglasses, glare).
    var eyeOverride: RGB?
    /// Swaps Vision-style left/right labels, which the layout must undo.
    var swapLabels = false

    static let irisRadius = 0.093

    func toImage(_ x: Double, _ y: Double) -> Point2 {
        let t = rollDegrees * .pi / 180
        return center + Point2(cos(t) * x - sin(t) * y, sin(t) * x + cos(t) * y) * interPupilDistance
    }

    func toFace(_ p: Point2) -> Point2 {
        let t = rollDegrees * .pi / 180
        let d = (p - center) / interPupilDistance
        return Point2(cos(t) * d.x + sin(t) * d.y, -sin(t) * d.x + cos(t) * d.y)
    }

    static func topLip(_ x: Double) -> Double { 1.0 - 0.12 * (1 - (x / 0.42) * (x / 0.42)) }
    static func bottomLip(_ x: Double) -> Double { 1.0 + 0.18 * (1 - (x / 0.42) * (x / 0.42)) }

    var landmarks: FaceLandmarks {
        func eye(_ cx: Double) -> [Point2] {
            stride(from: 180.0, to: -180.0, by: -60.0).map { d in
                let t = d * .pi / 180
                return toImage(cx + 0.22 * cos(t), eyeHalfHeight * sin(t))
            }
        }
        func brow(_ cx: Double) -> [Point2] { [toImage(cx - 0.25, -0.25), toImage(cx, -0.33), toImage(cx + 0.25, -0.27)] }
        let top = (0...7).map { i -> Point2 in let x = -0.42 + 0.84 * Double(i) / 7; return toImage(x, Self.topLip(x)) }
        let bottom = (1...6).map { j -> Point2 in let x = 0.42 - 0.84 * Double(j) / 7; return toImage(x, Self.bottomLip(x)) }
        let inner = [(-0.2, 0.985), (0, 0.98), (0.2, 0.985), (0.2, 1.015), (0, 1.02), (-0.2, 1.015)].map { toImage($0.0, $0.1) }
        let contour = (0...16).map { i -> Point2 in let a = Double(i) / 16 * .pi; return toImage(cos(a), 1.75 * sin(a)) }
        var lm = FaceLandmarks(
            leftPupil: toImage(-0.5, 0), rightPupil: toImage(0.5, 0),
            leftEye: eye(-0.5), rightEye: eye(0.5), leftBrow: brow(-0.5), rightBrow: brow(0.5),
            nose: [toImage(0, 0.1), toImage(-0.17, 0.55), toImage(0, 0.62), toImage(0.17, 0.55)],
            outerLips: top + bottom, innerLips: inner, faceContour: contour
        )
        if swapLabels {
            swap(&lm.leftPupil, &lm.rightPupil)
            swap(&lm.leftEye, &lm.rightEye)
            swap(&lm.leftBrow, &lm.rightBrow)
        }
        return lm
    }

    func isHead(_ f: Point2) -> Bool { (f.x / 1.1) * (f.x / 1.1) + (f.y / 1.9) * (f.y / 1.9) <= 1 }
    func isHair(_ f: Point2) -> Bool { isHead(f) && (f.y < -0.95 || (abs(f.x) > 0.8 && f.y < 0.1)) }

    func color(at f: Point2) -> RGB {
        guard isHead(f) else { return background }
        for side in [-0.5, 0.5] {
            let ex = (f.x - side) / 0.22, ey = f.y / eyeHalfHeight
            guard ex * ex + ey * ey <= 1 else { continue }
            if let eyeOverride { return eyeOverride }
            if (f - Point2(side + 0.03, -0.03)).length <= 0.012 { return RGB(255, 255, 255) }
            let d = (f - Point2(side, 0)).length
            return d <= 0.035 ? pupil : d <= Self.irisRadius ? iris : sclera
        }
        if abs(f.x) <= 0.42, f.y >= Self.topLip(f.x), f.y <= Self.bottomLip(f.x) {
            guard f.y >= 1.0 else { return upperLip }
            let cell = Int((f.x * 60).rounded(.down)) + Int((f.y * 60).rounded(.down)) * 7
            return teethOverLowerLip && !cell.isMultiple(of: 5) ? Self.tooth : lowerLip
        }
        if isHair(f) {
            guard stubble else { return hair }
            return (Int((f.x * 60).rounded(.down)) + Int((f.y * 60).rounded(.down))).isMultiple(of: 2) ? hair : skin
        }
        if f.y >= -0.95, f.y < -0.35 { return forehead ?? skin }
        if f.y >= 0.2, f.y <= 0.85, f.x < -0.3 { return leftCheek ?? skin }
        if f.y >= 0.2, f.y <= 0.85, f.x > 0.3 { return rightCheek ?? skin }
        if f.y > 1.25 { return chin ?? skin }
        return skin
    }

    var bitmap: SRGBBitmap {
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let c = color(at: toFace(Point2(Double(x) + 0.5, Double(y) + 0.5)))
                let i = (y * width + x) * 4
                bytes[i] = c.r; bytes[i + 1] = c.g; bytes[i + 2] = c.b
            }
        }
        return SRGBBitmap(width: width, height: height, bytes: bytes)
    }

    func mask(_ inside: (Point2) -> Bool) -> GrayMask {
        var values = [UInt8](repeating: 0, count: width * height)
        for y in 0..<height {
            for x in 0..<width where inside(toFace(Point2(Double(x) + 0.5, Double(y) + 0.5))) {
                values[y * width + x] = 255
            }
        }
        return GrayMask(width: width, height: height, values: values)
    }

    var personMask: GrayMask { mask(isHead) }

    func detected(faceCount: Int = 1, yaw: Double? = 0, pitch: Double? = 0) -> DetectedFace {
        DetectedFace(landmarks: landmarks, faceCount: faceCount, rollDegrees: rollDegrees, yawDegrees: yaw, pitchDegrees: pitch)
    }

    func measure(
        _ scanner: FaceScanner = FaceScanner(),
        face: DetectedFace? = nil,
        withPersonMask: Bool = true,
        hairMask: GrayMask? = nil,
        skinMask: GrayMask? = nil
    ) throws -> FaceScanResult {
        try scanner.measure(
            bitmap: bitmap, face: face ?? detected(),
            personMask: withPersonMask ? personMask : nil, hairMask: hairMask, skinMask: skinMask
        )
    }
}

extension FaceScanResult {
    func region(_ kind: RegionKind) -> ScanRegion? { regions.first { $0.kind == kind } }
    func skinRegion(_ kind: RegionKind) -> SkinRegionReading? { skin?.regions.first { $0.region == kind } }
}

extension ScanRegion {
    var centroid: CGPoint {
        let n = CGFloat(outline.count)
        return CGPoint(x: outline.map(\.x).reduce(0, +) / n, y: outline.map(\.y).reduce(0, +) / n)
    }
}

func expectClose(
    _ actual: LabColor?, _ expected: LabColor, within tolerance: Double = 0.5,
    _ comment: Comment? = nil, sourceLocation: SourceLocation = #_sourceLocation
) {
    guard let actual else {
        Issue.record("expected a reading near \(expected), got nil. \(comment.map { "\($0)" } ?? "")", sourceLocation: sourceLocation)
        return
    }
    #expect(actual.distance(to: expected) <= tolerance, "got \(actual), expected \(expected). \(comment.map { "\($0)" } ?? "")",
            sourceLocation: sourceLocation)
}
