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
        filtered(red: factor, green: factor, blue: factor)
    }

    /// The surface seen through a coloured layer: each channel scaled in linear light.
    func filtered(red: Double, green: Double, blue: Double) -> RGB {
        func s(_ v: UInt8, _ factor: Double) -> UInt8 {
            UInt8((ColorMath.encode(min(1, ColorMath.linearize(Double(v) / 255) * factor)) * 255).rounded())
        }
        return RGB(s(r, red), s(g, green), s(b, blue))
    }

    /// The surface with `amount` of white light added (linear, all channels), as sheen or flare adds.
    func adding(light amount: Double) -> RGB {
        func s(_ v: UInt8) -> UInt8 {
            UInt8((ColorMath.encode(min(1, ColorMath.linearize(Double(v) / 255) + amount)) * 255).rounded())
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

    /// The same scene under tinted light: red and blue scaled in linear light (e.g. 0.8, 1.2 for a cool cast).
    func lit(red: Double, blue: Double) -> SRGBBitmap {
        var out = bytes
        func scaled(_ v: UInt8, _ factor: Double) -> UInt8 {
            UInt8((ColorMath.encode(min(1, ColorMath.linearTable[Int(v)] * factor)) * 255).rounded())
        }
        for i in stride(from: 0, to: out.count, by: 4) {
            out[i] = scaled(out[i], red)
            out[i + 2] = scaled(out[i + 2], blue)
        }
        return SRGBBitmap(width: width, height: height, bytes: out)
    }

    /// Every pixel with `amount` of white light added in linear light (lens flare, a raised black level).
    func addingLight(_ amount: Double) -> SRGBBitmap {
        mapped { $0.adding(light: amount) }
    }

    /// Every channel raised to `gamma` in gamma-encoded 0...1, as a contrastier (> 1) or flatter tone
    /// curve would.
    func withGamma(_ gamma: Double) -> SRGBBitmap {
        let table = (0...255).map { UInt8((pow(Double($0) / 255, gamma) * 255).rounded()) }
        var out = bytes
        for i in stride(from: 0, to: out.count, by: 4) {
            out[i] = table[Int(out[i])]; out[i + 1] = table[Int(out[i + 1])]; out[i + 2] = table[Int(out[i + 2])]
        }
        return SRGBBitmap(width: width, height: height, bytes: out)
    }

    /// The same scene with every pixel under `factor` times the light.
    func lit(by factor: Double) -> SRGBBitmap {
        mapped { $0.lit(by: factor) }
    }

    func mapped(_ transform: (RGB) -> RGB) -> SRGBBitmap {
        var out = bytes
        for i in stride(from: 0, to: out.count, by: 4) {
            let p = transform(RGB(out[i], out[i + 1], out[i + 2]))
            out[i] = p.r; out[i + 1] = p.g; out[i + 2] = p.b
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

    // Pigmentation zones. Each contains its layout band with a margin and stays clear of the cheek,
    // chin and lip patches. Viewer's left/right.
    var leftUnderEye: RGB?
    var rightUnderEye: RGB?
    var aboveLip: RGB?
    var mouthCorners: RGB?
    var belowLip: RGB?
    /// Beside the mouth corners, outside the corner zones (where the lower-cheek patches sit).
    var lowerCheeks: RGB?
    /// A bar across both under-eye zones between these heights (a frame rim).
    var underEyeBar: (color: RGB, from: Double, to: Double)?
    /// Every `every`th cell of both under-eye zones in this colour (lashes, in the style of `stubble`).
    var underEyeSpeckle: (color: RGB, every: Int)?
    /// A glasses frame's bridge across the nose between the eyes.
    var bridgeBar: RGB?
    /// Height of the inner lip opening at the middle of the mouth.
    var innerLipGap = 0.04

    // Light, as linear-light factors applied after painting; skipped when 1 so the bitmap is unchanged.
    /// Light falling from `lightTop` at face y −1.0 to `lightBottom` at 1.9 ...
    var lightTop = 1.0
    var lightBottom = 1.0
    /// ... and from `lightLeft` at face x −1.1 to `lightRight` at 1.1.
    var lightLeft = 1.0
    var lightRight = 1.0
    /// Each cheek turns away from the light: lit from 1 at its inner edge (|x| 0.44) down to this at
    /// its outer edge (0.76), below the under-eye zones. Real cheeks carry shading like this, and the
    /// pigmentation checks need it to learn what a shadow looks like in the photo.
    var cheekShading = 1.0
    /// A neutral tint (light-grey lens) over each eye and under-eye zone.
    var lensTint = 1.0
    /// White light (linear) added over the cheeks below the under-eye zones and over the forehead, as
    /// sheen. With `sheenRamp`, it rises from none on the inner 30% of each cheek to this at the
    /// outer edge, and on the forehead from none at the sides to this in the middle.
    var sheen = 0.0
    var sheenRamp = false
    /// Per-channel sensor noise (8-bit codes), seeded so every run is the same.
    var noiseSigma = 0.0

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
        let g = innerLipGap / 2
        let inner = [(-0.2, 1.005 - g), (0, 1 - g), (0.2, 1.005 - g), (0.2, 0.995 + g), (0, 1 + g), (-0.2, 0.995 + g)]
            .map { toImage($0.0, $0.1) }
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
        if let bridgeBar, abs(f.x) <= 0.3, abs(f.y) <= 0.025 { return bridgeBar }
        for side in [-0.5, 0.5] where abs(f.x - side) <= 0.26 && f.y > 0 && f.y <= 0.30 {
            if let bar = underEyeBar, f.y >= bar.from, f.y <= bar.to { return bar.color }
            if let speckle = underEyeSpeckle,
               (Int((f.x * 60).rounded(.down)) + Int((f.y * 60).rounded(.down)) * 7).isMultiple(of: speckle.every) {
                return speckle.color
            }
            if let c = side < 0 ? leftUnderEye : rightUnderEye { return c }
        }
        if let aboveLip, abs(f.x) <= 0.40, f.y >= 0.66, f.y < Self.topLip(f.x) { return aboveLip }
        if let mouthCorners, abs(f.x) > 0.40, abs(f.x) <= 0.645, f.y >= 0.90, f.y <= 1.20 { return mouthCorners }
        if let belowLip, abs(f.x) <= 0.40, f.y > Self.bottomLip(f.x), f.y <= 1.35 { return belowLip }
        if let lowerCheeks, abs(f.x) > 0.645, abs(f.x) <= 0.92, f.y >= 0.80, f.y <= 1.20 { return lowerCheeks }
        if f.y >= -0.95, f.y < -0.35 { return forehead ?? skin }
        if f.y >= 0.2, f.y <= 0.85, f.x < -0.3 { return leftCheek ?? skin }
        if f.y >= 0.2, f.y <= 0.85, f.x > 0.3 { return rightCheek ?? skin }
        if f.y > 1.25 { return chin ?? skin }
        return skin
    }

    /// Linear-light factor at a face point from the light options (1 when none is set).
    func light(at f: Point2) -> Double {
        var factor = 1.0
        if lightTop != 1 || lightBottom != 1 {
            factor *= lightTop + (lightBottom - lightTop) * min(1, max(0, (f.y + 1.0) / 2.9))
        }
        if lightLeft != 1 || lightRight != 1 {
            factor *= lightLeft + (lightRight - lightLeft) * min(1, max(0, (f.x + 1.1) / 2.2))
        }
        if cheekShading != 1, f.y >= 0.33, f.y <= 0.85, abs(f.x) > 0.3 {
            factor *= 1 - (1 - cheekShading) * min(1, max(0, (abs(f.x) - 0.44) / 0.32))
        }
        if lensTint != 1, [-0.5, 0.5].contains(where: { abs(f.x - $0) <= 0.26 && f.y >= -0.12 && f.y <= 0.30 }) {
            factor *= lensTint
        }
        return factor
    }

    /// Sheen (white light, linear) at a face point.
    func sheen(at f: Point2) -> Double {
        guard sheen > 0, isHead(f), !isHair(f) else { return 0 }
        if f.y >= 0.33, f.y <= 0.85, abs(f.x) > 0.3 {
            return sheenRamp ? sheen * min(1, max(0, (abs(f.x) - 0.536) / 0.224)) : sheen
        }
        if f.y >= -0.95, f.y < -0.35 {
            return sheenRamp ? sheen * min(1, max(0, 1 - abs(f.x) / 0.3)) : sheen
        }
        return 0
    }

    var bitmap: SRGBBitmap {
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        var noise = SeededNoise(seed: 17)
        for y in 0..<height {
            for x in 0..<width {
                let f = toFace(Point2(Double(x) + 0.5, Double(y) + 0.5))
                var c = color(at: f)
                let factor = light(at: f)
                if factor != 1 { c = c.lit(by: factor) }
                let added = sheen(at: f)
                if added > 0 { c = c.adding(light: added) }
                if noiseSigma > 0 { c = noise.noisy(c, sigma: noiseSigma) }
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
