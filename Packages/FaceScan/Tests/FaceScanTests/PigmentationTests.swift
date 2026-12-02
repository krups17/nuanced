import Foundation
import Testing
@testable import FaceScan

/// The pigmentation measures on their own, without faces.
@Suite struct PigmentationTests {
    static let skinDepths = SyntheticFaceTests.skinDepths
    let scanner = FaceScanner()

    /// Painted layers (linear-light factors per channel) and the colour-only verdict they should give.
    static let layers: [(name: String, red: Double, green: Double, blue: Double)] = [
        ("brown noticeable", 0.54, 0.43, 0.32),
        ("brown marked", 0.42, 0.33, 0.25),
        ("violet noticeable", 0.50, 0.44, 0.60),
        ("red noticeable", 0.59, 0.40, 0.44),
    ]

    @Test func identicalColoursGiveRatioOneAndNoShift() throws {
        let c = LabColor(l: 55, a: 14, b: 18)
        let d = try #require(PigmentationDifference(site: c, reference: c))
        #expect(abs(d.depthRatio - 1) < 1e-9)
        #expect(d.chromaShift < 1e-9 && abs(d.saturationRatio - 1) < 1e-9 && d.deltaE == 0)
        #expect(d.farDepthRatio == nil)
    }

    /// A pure change in light moves nothing but the depth ratio, at every depth. 8-bit rounding alone
    /// reaches about 0.03 on the deepest skin in the least light.
    @Test(arguments: skinDepths, [0.9, 0.7, 0.5, 0.4, 0.31, 0.25])
    func lessLightIsOnlyDeeper(skin: RGB, light: Double) throws {
        let d = try #require(PigmentationDifference(site: skin.lit(by: light).lab, reference: skin.lab))
        #expect(d.chromaShift < 0.035, "skin \(skin) at \(light): \(d)")
        #expect(abs(d.depthRatio - 1 / light) / (1 / light) < 0.06, "skin \(skin) at \(light): \(d.depthRatio)")
        let flat = PigmentationShadingSlope(rednessPerLogRatio: 0, yellownessPerLogRatio: 0, luminanceRatio: 1.2)
        #expect(FaceScanner.beyondShading(d, slope: flat, configuration: .init())?.lean == nil)
    }

    @Test func depthIsARatioNotALightnessDifference() throws {
        let deep = RGB(hex: "#3B2219"), fair = RGB(hex: "#F2D6C9")
        let d1 = try #require(PigmentationDifference(site: deep.lit(by: 0.8).lab, reference: deep.lab))
        let d2 = try #require(PigmentationDifference(site: fair.lit(by: 0.8).lab, reference: fair.lab))
        #expect(abs(d1.depthRatio - 1.25) < 0.04 && abs(d2.depthRatio - 1.25) < 0.02, "\(d1.depthRatio) \(d2.depthRatio)")
        #expect(abs(d1.lightness - 2.1) < 0.4 && abs(d2.lightness - 7.4) < 0.4, "ΔL* \(d1.lightness) \(d2.lightness)")
    }

    /// The same painted layer reads nearly the same depth (within 9%: the red layer spans 2.03 to 2.20)
    /// and a similar shift on every skin depth.
    @Test(arguments: layers.indices)
    func aLayerReadsAlikeAtEveryDepth(index: Int) throws {
        let layer = Self.layers[index]
        let differences = try Self.skinDepths.map { skin in
            try #require(PigmentationDifference(
                site: skin.filtered(red: layer.red, green: layer.green, blue: layer.blue).lab, reference: skin.lab
            ))
        }
        let depths = differences.map(\.depthRatio), shifts = differences.map(\.chromaShift)
        #expect((depths.max()! - depths.min()!) / depths.min()! < 0.09, "\(layer.name): \(depths)")
        #expect(shifts.allSatisfy { $0 > FaceScanConfiguration().pigmentationMinShadingResidual }, "\(layer.name): \(shifts)")
        #expect(shifts.max()! / shifts.min()! < 1.8, "\(layer.name): \(shifts)")
    }

    /// Lean is measured beyond the shading baseline; with a flat baseline it is the shift's direction.
    @Test(arguments: skinDepths)
    func leanFollowsTheLayersColour(skin: RGB) throws {
        let flat = PigmentationShadingSlope(rednessPerLogRatio: 0, yellownessPerLogRatio: 0, luminanceRatio: 1.2)
        func lean(_ r: Double, _ g: Double, _ b: Double) throws -> PigmentationLean? {
            let d = try #require(PigmentationDifference(site: skin.filtered(red: r, green: g, blue: b).lab, reference: skin.lab))
            return FaceScanner.beyondShading(d, slope: flat, configuration: .init())?.lean
        }
        #expect(try lean(0.42, 0.33, 0.25) == .brown, "skin \(skin)")
        #expect(try lean(0.50, 0.44, 0.60) == nil, "blue-violet is never reported; skin \(skin)")
    }

    /// Skin mixed with something neutral (stubble, hair shadow) has no lean.
    @Test(arguments: skinDepths, [0.15, 0.3])
    func neutralAdmixtureHasNoLean(skin: RGB, share: Double) throws {
        let grey = RGB(hex: "#3A3A3A")
        func lin(_ c: RGB) -> [Double] { [c.r, c.g, c.b].map { ColorMath.linearTable[Int($0)] } }
        let s = lin(skin), g = lin(grey)
        let mixed = ColorMath.lab(linearRed: s[0] * (1 - share) + g[0] * share, green: s[1] * (1 - share) + g[1] * share,
                                  blue: s[2] * (1 - share) + g[2] * share)
        let d = try #require(PigmentationDifference(site: mixed, reference: skin.lab))
        let flat = PigmentationShadingSlope(rednessPerLogRatio: 0, yellownessPerLogRatio: 0, luminanceRatio: 1.2)
        #expect(FaceScanner.beyondShading(d, slope: flat, configuration: .init())?.lean == nil, "skin \(skin): \(d.shiftAngle)°")
    }

    @Test func leanSectorsLeaveGapsBetweenThem() {
        let config = FaceScanConfiguration()
        func lean(_ degrees: Double, size: Double = 0.1) -> PigmentationLean? {
            let t = degrees * .pi / 180
            return FaceScanner.lean(FaceScanner.LeanVector(redness: size * cos(t), yellowness: size * sin(t)), configuration: config)
        }
        #expect(lean(0) == .red && lean(14) == .red && lean(-14) == .red)
        #expect(lean(20) == nil && lean(-20) == nil, "15° gap after red")
        #expect(lean(31) == .brown && lean(104) == .brown)
        #expect(lean(110) == nil && lean(-60) == nil && lean(180) == nil)
        #expect(lean(60, size: 0.079) == nil, "too small a shift beyond shading")
    }

    @Test func sidesMustAgreeOnTheLean() {
        let config = FaceScanConfiguration()
        func v(_ degrees: Double) -> FaceScanner.LeanVector {
            let t = degrees * .pi / 180
            var v = FaceScanner.LeanVector(redness: 0.1 * cos(t), yellowness: 0.1 * sin(t))
            v.lean = FaceScanner.lean(v, configuration: config)
            return v
        }
        #expect(FaceScanner.commonLean([v(50), v(70)], configuration: config) == .brown)
        #expect(FaceScanner.commonLean([v(35), v(100)], configuration: config) == nil, "same sector, 65° apart")
        #expect(FaceScanner.commonLean([v(5), v(50)], configuration: config) == nil)
        #expect(FaceScanner.commonLean([v(50), nil], configuration: config) == nil)
    }

    @Test func differenceFailsWithoutLuminanceOrWithAGreyReference() {
        #expect(PigmentationDifference(site: LabColor(l: 0, a: 0, b: 0), reference: LabColor(l: 50, a: 10, b: 10)) == nil)
        #expect(PigmentationDifference(site: LabColor(l: 30, a: 5, b: 5), reference: LabColor(l: 60, a: 0, b: 0)) == nil)
        #expect(PigmentationDifference(site: LabColor(l: 30, a: 5, b: 5), reference: LabColor(l: 60, a: 10, b: 10),
                                       siteLightness: 0) == nil)
    }

    @Test func slopeNeedsEnoughLuminanceRatio() throws {
        let skin = RGB(hex: "#B07A5C")
        #expect(scanner.shadingSlope(FaceScanner.ShadingPair(darker: skin.lit(by: 0.95).lab, lighter: skin.lab)) == nil)
        let slope = try #require(scanner.shadingSlope(FaceScanner.ShadingPair(darker: skin.lit(by: 0.7).lab, lighter: skin.lab)))
        #expect(abs(slope.rednessPerLogRatio) < 0.05 && abs(slope.yellownessPerLogRatio) < 0.05, "\(slope)")
        #expect(abs(slope.luminanceRatio - 1 / 0.7) < 0.03)
    }

    /// A photo that renders darker skin browner predicts a browner shadow, so a site that is just
    /// that much browner is within shading.
    @Test func residualIsMeasuredFromThePhotosOwnShading() throws {
        let lighter = LabColor(l: 60, a: 14, b: 18)
        let darker = LabColor(l: 50, a: 14, b: 19.5)   // browner than a pure shadow would be
        let pair = FaceScanner.ShadingPair(darker: darker, lighter: lighter)
        let slope = try #require(scanner.shadingSlope(pair))
        let site = try #require(PigmentationDifference(site: darker, reference: lighter))
        let check = try #require(scanner.shadingCheck(site, site: darker, reference: lighter, pairs: [pair]))
        #expect(check.residual < 1e-9 && check.disagreement == 0, "\(slope)")
        #expect(check.isShading(FaceScanConfiguration()))
        let other = FaceScanner.ShadingPair(darker: FaceScanner.relit(lighter, toLightness: 50), lighter: lighter)
        let both = try #require(scanner.shadingCheck(site, site: darker, reference: lighter, pairs: [pair, other]))
        #expect(both.residual < 1e-9)
        #expect(abs(both.disagreement - site.chromaShift) < 1e-6, "the flat estimate predicts no shift at all")
        #expect(scanner.shadingCheck(site, site: darker, reference: lighter, pairs: []) == nil)
    }

    /// Half an 8-bit code moves the colour of very deep skin much more than that of fair skin, so a
    /// shading slope measured over a small luminance ratio can't be trusted there.
    @Test func roundingLimitsWhatDeepSkinCanShow() throws {
        let deep = RGB(hex: "#3B2219").lab, fair = RGB(hex: "#F2D6C9").lab
        let deepResolution = FaceScanner.shiftResolution(deep), fairResolution = FaceScanner.shiftResolution(fair)
        #expect(deepResolution > 3 * fairResolution, "\(deepResolution) vs \(fairResolution)")
        #expect(deepResolution > 0.005 && deepResolution < 0.05)
        // A slope from a 1.12 ratio on the deepest skin, rounded to whole codes: a pure shadow at a third
        // of the light must not pass the colour test because of the rounding.
        let skin = RGB(hex: "#3B2219")
        let pair = FaceScanner.ShadingPair(darker: skin.lit(by: 1 / 1.12).lab, lighter: skin.lab)
        let shadow = skin.lit(by: 0.33).lab
        let d = try #require(PigmentationDifference(site: shadow, reference: skin.lab))
        let check = try #require(scanner.shadingCheck(d, site: shadow, reference: skin.lab, pairs: [pair]))
        #expect(check.isShading(FaceScanConfiguration()), "residual \(check.residual), resolution \(check.resolution)")
    }

    @Test(arguments: skinDepths)
    func removingLightUndoesAddingIt(skin: RGB) throws {
        let sheened = skin.adding(light: 0.01)
        let back = try #require(FaceScanner.removingLight(0.01, from: sheened.lab))
        #expect(back.distance(to: skin.lab) < 1.5, "8-bit rounding only; \(back) vs \(skin.lab)")
        #expect(FaceScanner.removingLight(1, from: skin.lab) == nil)
    }

    @Test func lipColouredPixelsAreCounted() {
        let cheek = RGB(hex: "#B07A5C").lab, lip = RGB(hex: "#C0706A").lab
        let skinPixels = (0..<80).map { i in RGB(hex: "#B07A5C").lit(by: 0.5 + Double(i) / 200).lab }
        let lipPixels = (0..<20).map { i in RGB(hex: "#C0706A").lit(by: 0.4 + Double(i) / 50).lab }
        #expect(FaceScanner.lipLikeFraction(skinPixels, lips: [lip], cheek: cheek) == 0)
        #expect(abs(FaceScanner.lipLikeFraction(skinPixels + lipPixels, lips: [lip], cheek: cheek) - 0.2) < 1e-9)
    }

    @Test func quantilesAndRatios() {
        let values = (0..<100).map(Double.init)
        #expect(FaceScanner.quantile(values, 0.25) == 25 && FaceScanner.quantile(values, 1) == 99)
        #expect(FaceScanner.quantile([], 0.5) == 0)
        #expect(FaceScanner.luminanceRatio([], 0.9, 0.1) == nil)
        #expect(FaceScanner.luminanceRatio([0, 0, 50], 0.9, 0.1) == nil, "black at the low end gives no finite ratio")
        #expect(abs(ColorMath.lightness(fromLuminance: ColorMath.luminance(fromLightness: 37.5)) - 37.5) < 1e-9)
        #expect(abs(ColorMath.lightness(fromLuminance: ColorMath.luminance(fromLightness: 4)) - 4) < 1e-9)
    }
}
