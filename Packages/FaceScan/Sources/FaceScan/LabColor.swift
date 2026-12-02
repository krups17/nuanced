import Foundation

/// A colour in CIELAB (D65 white point, 2° observer). Every reading is reported in this space.
public struct LabColor: Codable, Sendable, Hashable {
    /// Lightness, 0 (black) to 100 (white).
    public var l: Double
    /// Green (negative) to red (positive).
    public var a: Double
    /// Blue (negative) to yellow (positive).
    public var b: Double

    public init(l: Double, a: Double, b: Double) {
        self.l = l
        self.a = a
        self.b = b
    }

    /// Creates a colour from gamma-encoded sRGB components in 0...1.
    public init(sRGBRed red: Double, green: Double, blue: Double) {
        self = ColorMath.lab(
            linearRed: ColorMath.linearize(red),
            green: ColorMath.linearize(green),
            blue: ColorMath.linearize(blue)
        )
    }

    /// Parses `#RRGGBB` or `RRGGBB` (case-insensitive).
    public init?(hex: String) {
        guard let rgb = ColorMath.parseHex(hex) else { return nil }
        self.init(sRGBRed: Double(rgb.0) / 255, green: Double(rgb.1) / 255, blue: Double(rgb.2) / 255)
    }

    /// `#RRGGBB`, clamped into the sRGB gamut.
    public var hex: String {
        let (r, g, b) = sRGBComponents
        func byte(_ v: Double) -> Int { Int((min(max(v, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(r), byte(g), byte(b))
    }

    /// Gamma-encoded sRGB components. Values outside 0...1 mean the colour is out of gamut.
    public var sRGBComponents: (red: Double, green: Double, blue: Double) {
        let lin = ColorMath.linearRGB(from: self)
        return (ColorMath.encode(lin.0), ColorMath.encode(lin.1), ColorMath.encode(lin.2))
    }

    public var chroma: Double { (a * a + b * b).squareRoot() }

    /// Hue angle in degrees, 0..<360 (0 = red-ish +a*, 90 = yellow +b*).
    public var hueDegrees: Double {
        let h = atan2(b, a) * 180 / .pi
        return h < 0 ? h + 360 : h
    }

    /// CIE76 colour difference (ΔE*ab).
    public func distance(to other: LabColor) -> Double {
        let dl = l - other.l, da = a - other.a, db = b - other.b
        return (dl * dl + da * da + db * db).squareRoot()
    }

    /// This hue minus `other`'s, in degrees, wrapped to −180...180.
    func hueDifference(from other: LabColor) -> Double {
        var d = hueDegrees - other.hueDegrees
        if d > 180 { d -= 360 }
        if d <= -180 { d += 360 }
        return d
    }
}

/// sRGB (IEC 61966-2-1) ↔ linear ↔ XYZ (D65) ↔ CIELAB (D65).
enum ColorMath {
    // Rows of the sRGB→XYZ matrix; the white point is their sums so sRGB white maps to L*=100, a*=b*=0 exactly.
    private static let toXYZ: [[Double]] = [
        [0.4124564, 0.3575761, 0.1804375],
        [0.2126729, 0.7151522, 0.0721750],
        [0.0193339, 0.1191920, 0.9503041],
    ]
    private static let fromXYZ: [[Double]] = [
        [3.2404548360, -1.5371388501, -0.4985315469],
        [-0.9692663899, 1.8760109288, 0.0415560823],
        [0.0556434196, -0.2040258543, 1.0572251625],
    ]
    private static let white = (
        x: toXYZ[0][0] + toXYZ[0][1] + toXYZ[0][2],
        y: toXYZ[1][0] + toXYZ[1][1] + toXYZ[1][2],
        z: toXYZ[2][0] + toXYZ[2][1] + toXYZ[2][2]
    )
    private static let epsilon = 216.0 / 24389.0
    private static let kappa = 24389.0 / 27.0

    /// Linear-light value for each 8-bit sRGB code.
    static let linearTable: [Double] = (0...255).map { linearize(Double($0) / 255) }

    static func linearize(_ v: Double) -> Double {
        v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
    }

    static func encode(_ v: Double) -> Double {
        v <= 0.0031308 ? v * 12.92 : 1.055 * pow(v, 1 / 2.4) - 0.055
    }

    static func lab(r8: UInt8, g8: UInt8, b8: UInt8) -> LabColor {
        lab(linearRed: linearTable[Int(r8)], green: linearTable[Int(g8)], blue: linearTable[Int(b8)])
    }

    static func lab(linearRed r: Double, green g: Double, blue b: Double) -> LabColor {
        let x = toXYZ[0][0] * r + toXYZ[0][1] * g + toXYZ[0][2] * b
        let y = toXYZ[1][0] * r + toXYZ[1][1] * g + toXYZ[1][2] * b
        let z = toXYZ[2][0] * r + toXYZ[2][1] * g + toXYZ[2][2] * b
        let fx = f(x / white.x), fy = f(y / white.y), fz = f(z / white.z)
        return LabColor(l: 116 * fy - 16, a: 500 * (fx - fy), b: 200 * (fy - fz))
    }

    static func linearRGB(from lab: LabColor) -> (Double, Double, Double) {
        let fy = (lab.l + 16) / 116
        let fx = fy + lab.a / 500
        let fz = fy - lab.b / 200
        let x = fInverse(fx) * white.x
        let y = fInverse(fy) * white.y
        let z = fInverse(fz) * white.z
        return (
            fromXYZ[0][0] * x + fromXYZ[0][1] * y + fromXYZ[0][2] * z,
            fromXYZ[1][0] * x + fromXYZ[1][1] * y + fromXYZ[1][2] * z,
            fromXYZ[2][0] * x + fromXYZ[2][1] * y + fromXYZ[2][2] * z
        )
    }

    /// Relative luminance Y (0...1) for a given L*.
    static func luminance(fromLightness l: Double) -> Double {
        fInverse((l + 16) / 116)
    }

    /// L* for a relative luminance Y; the inverse of `luminance(fromLightness:)`.
    static func lightness(fromLuminance y: Double) -> Double {
        116 * f(y) - 16
    }

    static func parseHex(_ string: String) -> (UInt8, UInt8, UInt8)? {
        var s = Substring(string)
        if s.hasPrefix("#") { s = s.dropFirst() }
        guard s.count == 6, s.allSatisfy(\.isHexDigit), let v = UInt32(s, radix: 16) else { return nil }
        return (UInt8((v >> 16) & 0xFF), UInt8((v >> 8) & 0xFF), UInt8(v & 0xFF))
    }

    private static func f(_ t: Double) -> Double {
        t > epsilon ? cbrt(t) : (kappa * t + 16) / 116
    }

    private static func fInverse(_ t: Double) -> Double {
        let t3 = t * t * t
        return t3 > epsilon ? t3 : (116 * t - 16) / kappa
    }
}
