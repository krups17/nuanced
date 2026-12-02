import FaceScan
import Foundation

/// CIELAB in polar form: lightness, chroma and hue angle in degrees.
struct LCh: Equatable, Sendable {
    var l: Double
    var c: Double
    var h: Double

    init(l: Double, c: Double, h: Double) {
        self.l = l
        self.c = c
        self.h = normalizedHue(h)
    }

    init(_ lab: LabColor) {
        self.init(l: lab.l, c: lab.chroma, h: lab.hueDegrees)
    }

    var lab: LabColor {
        let r = h * .pi / 180
        return LabColor(l: l, a: c * cos(r), b: c * sin(r))
    }
}

func normalizedHue(_ h: Double) -> Double {
    let m = h.truncatingRemainder(dividingBy: 360)
    return m < 0 ? m + 360 : m
}

/// The angle between two hues, 0...180.
func hueDistance(_ a: Double, _ b: Double) -> Double {
    let d = abs(normalizedHue(a) - normalizedHue(b))
    return d > 180 ? 360 - d : d
}

/// `a` moved `t` (0...1) of the way to `b` along the shorter arc.
func interpolateHue(_ a: Double, _ b: Double, _ t: Double) -> Double {
    var d = normalizedHue(b) - normalizedHue(a)
    if d > 180 { d -= 360 }
    if d < -180 { d += 360 }
    return normalizedHue(a + d * t)
}

enum Gamut {
    /// Within sRGB, allowing for floating-point error at the edges.
    static func contains(_ lab: LabColor) -> Bool {
        let (r, g, b) = lab.sRGBComponents
        let tolerance = 1e-7
        return [r, g, b].allSatisfy { $0 >= -tolerance && $0 <= 1 + tolerance }
    }

    /// The highest chroma sRGB can show at this lightness and hue.
    static func maxChroma(l: Double, h: Double) -> Double {
        guard l > 0, l < 100 else { return 0 }
        var low = 0.0, high = 160.0
        for _ in 0..<32 {
            let mid = (low + high) / 2
            if contains(LCh(l: l, c: mid, h: h).lab) { low = mid } else { high = mid }
        }
        return low
    }

    /// The colour with its chroma reduced into sRGB; lightness and hue are kept.
    static func mapped(_ color: LCh) -> LCh {
        let l = min(max(color.l, 1), 99)
        let c = min(max(color.c, 0), maxChroma(l: l, h: color.h))
        return LCh(l: l, c: c, h: color.h)
    }
}

/// CIEDE2000 colour difference (Sharma, Wu & Dalal 2005). About 1 is a just-noticeable difference.
func deltaE2000(_ x: LabColor, _ y: LabColor) -> Double {
    func rad(_ d: Double) -> Double { d * .pi / 180 }
    let c1 = (x.a * x.a + x.b * x.b).squareRoot(), c2 = (y.a * y.a + y.b * y.b).squareRoot()
    let cBar7 = pow((c1 + c2) / 2, 7)
    let g = 0.5 * (1 - (cBar7 / (cBar7 + pow(25, 7))).squareRoot())
    let a1 = (1 + g) * x.a, a2 = (1 + g) * y.a
    let c1p = (a1 * a1 + x.b * x.b).squareRoot(), c2p = (a2 * a2 + y.b * y.b).squareRoot()
    func hue(_ b: Double, _ a: Double) -> Double {
        if a == 0 && b == 0 { return 0 }
        return normalizedHue(atan2(b, a) * 180 / .pi)
    }
    let h1 = hue(x.b, a1), h2 = hue(y.b, a2)

    let dL = y.l - x.l
    let dC = c2p - c1p
    var dh = 0.0
    if c1p * c2p != 0 {
        dh = h2 - h1
        if dh > 180 { dh -= 360 } else if dh < -180 { dh += 360 }
    }
    let dH = 2 * (c1p * c2p).squareRoot() * sin(rad(dh / 2))

    let lBar = (x.l + y.l) / 2
    let cBarP = (c1p + c2p) / 2
    let hBar: Double
    if c1p * c2p == 0 {
        hBar = h1 + h2
    } else if abs(h1 - h2) <= 180 {
        hBar = (h1 + h2) / 2
    } else {
        hBar = h1 + h2 < 360 ? (h1 + h2 + 360) / 2 : (h1 + h2 - 360) / 2
    }
    let t = 1 - 0.17 * cos(rad(hBar - 30)) + 0.24 * cos(rad(2 * hBar)) + 0.32 * cos(rad(3 * hBar + 6))
        - 0.20 * cos(rad(4 * hBar - 63))
    let dTheta = 30 * exp(-pow((hBar - 275) / 25, 2))
    let cBarP7 = pow(cBarP, 7)
    let rc = 2 * (cBarP7 / (cBarP7 + pow(25, 7))).squareRoot()
    let l50 = (lBar - 50) * (lBar - 50)
    let sl = 1 + 0.015 * l50 / (20 + l50).squareRoot()
    let sc = 1 + 0.045 * cBarP
    let sh = 1 + 0.015 * cBarP * t
    let rt = -sin(rad(2 * dTheta)) * rc
    let terms = pow(dL / sl, 2) + pow(dC / sc, 2) + pow(dH / sh, 2) + rt * (dC / sc) * (dH / sh)
    return max(terms, 0).squareRoot()
}
