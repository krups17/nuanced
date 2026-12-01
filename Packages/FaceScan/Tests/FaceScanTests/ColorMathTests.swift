import Testing
@testable import FaceScan

@Suite struct ColorMathTests {
    @Test(arguments: [
        ((1.0, 0.0, 0.0), LabColor(l: 53.24, a: 80.09, b: 67.20)),
        ((0.0, 1.0, 0.0), LabColor(l: 87.73, a: -86.18, b: 83.18)),
        ((0.0, 0.0, 1.0), LabColor(l: 32.30, a: 79.19, b: -107.86)),
        ((1.0, 1.0, 1.0), LabColor(l: 100, a: 0, b: 0)),
        ((0.0, 0.0, 0.0), LabColor(l: 0, a: 0, b: 0)),
    ])
    func referenceValues(rgb: (Double, Double, Double), expected: LabColor) {
        let lab = LabColor(sRGBRed: rgb.0, green: rgb.1, blue: rgb.2)
        #expect(abs(lab.l - expected.l) < 0.01)
        #expect(abs(lab.a - expected.a) < 0.01)
        #expect(abs(lab.b - expected.b) < 0.01)
    }

    @Test func whiteIsExactlyNeutral() {
        let white = LabColor(sRGBRed: 1, green: 1, blue: 1)
        #expect(abs(white.l - 100) < 1e-9 && abs(white.a) < 1e-9 && abs(white.b) < 1e-9)
    }

    @Test func eightBitPathMatchesContinuousPath() {
        for v in stride(from: 0, through: 255, by: 17) {
            let byte = UInt8(v)
            let viaTable = ColorMath.lab(r8: byte, g8: 255 - byte, b8: byte / 2)
            let direct = LabColor(sRGBRed: Double(v) / 255, green: Double(255 - v) / 255, blue: Double(v / 2) / 255)
            #expect(viaTable.distance(to: direct) < 1e-9)
        }
    }

    @Test func labToSRGBRoundTrip() {
        for r in stride(from: 0.0, through: 1.0, by: 0.125) {
            for g in stride(from: 0.0, through: 1.0, by: 0.125) {
                for b in stride(from: 0.0, through: 1.0, by: 0.125) {
                    let back = LabColor(sRGBRed: r, green: g, blue: b).sRGBComponents
                    #expect(abs(back.red - r) < 1e-6 && abs(back.green - g) < 1e-6 && abs(back.blue - b) < 1e-6,
                            "round trip of (\(r), \(g), \(b)) gave \(back)")
                }
            }
        }
    }

    @Test func hexRoundTripIsExact() {
        for hex in ["#000000", "#FFFFFF", "#FF0000", "#00FF00", "#0000FF", "#8D6149", "#E4BEB3", "#3A2A22", "#7F7F80"] {
            #expect(LabColor(hex: hex)?.hex == hex)
        }
    }

    @Test func hexParsing() {
        #expect(LabColor(hex: "ff0000") == LabColor(hex: "#FF0000"))
        #expect(LabColor(hex: "#abcdef")?.hex == "#ABCDEF")
        for bad in ["", "#", "#FFF", "#FF00001", "GG0000", "#FF 000", " #FF0000", "#FF00０0"] {
            #expect(LabColor(hex: bad) == nil, "\"\(bad)\" should not parse")
        }
    }

    @Test func outOfGamutHexIsClamped() {
        #expect(LabColor(l: 50, a: 120, b: 0).hex.count == 7)
        #expect(LabColor(l: 150, a: 0, b: 0).hex == "#FFFFFF")
        #expect(LabColor(l: -10, a: 0, b: 0).hex == "#000000")
    }

    @Test func luminanceInvertsLightness() {
        for y in [0.001, 0.005, 0.0089, 0.05, 0.18, 0.5, 1.0] {
            let l = LabColor(sRGBRed: ColorMath.encode(y), green: ColorMath.encode(y), blue: ColorMath.encode(y)).l
            #expect(abs(ColorMath.luminance(fromLightness: l) - y) < 1e-9)
        }
    }

    @Test func hueAndChroma() {
        let c = LabColor(l: 50, a: 0, b: 10)
        #expect(abs(c.hueDegrees - 90) < 1e-9)
        #expect(abs(c.chroma - 10) < 1e-9)
        #expect(abs(LabColor(l: 50, a: 10, b: -0.001).hueDegrees - 360) < 0.01)
        #expect(abs(LabColor(l: 50, a: 10, b: 1).hueDifference(from: LabColor(l: 50, a: 10, b: -1)) - 11.42) < 0.01)
    }

    @Test func shadingLeavesSaturationAndHueUnchanged() {
        let surface = RGB(hex: "#C0706A")
        let shaded = surface.lit(by: 0.5)
        #expect(abs(RobustStatistics.saturation(surface.lab) - RobustStatistics.saturation(shaded.lab)) < 0.01)
        #expect(abs(surface.lab.hueDifference(from: shaded.lab)) < 1.5)
    }
}
