import CoreGraphics
import Foundation
import Testing
@testable import FaceScan

extension SyntheticFace {
    /// Big enough for the pigmentation checks (170 px between the pupils), with cheeks that turn away
    /// from the light a little, as real cheeks do, so the photo's own shading can be measured.
    static func forPigmentation(_ skin: RGB = RGB(hex: "#B07A5C")) -> SyntheticFace {
        var face = SyntheticFace()
        face.width = 560
        face.height = 860
        face.center = Point2(280, 400)
        face.interPupilDistance = 170
        face.skin = skin
        face.cheekShading = 0.8
        return face
    }

    mutating func paintUnderEyes(_ layer: Layer) {
        leftUnderEye = skin.filtered(red: layer.red, green: layer.green, blue: layer.blue)
        rightUnderEye = leftUnderEye
    }

    mutating func paintAroundMouth(_ layer: Layer, above: Bool = true, corners: Bool = true, below: Bool = true) {
        let color = skin.filtered(red: layer.red, green: layer.green, blue: layer.blue)
        if above { aboveLip = color }
        if corners { mouthCorners = color }
        if below { belowLip = color }
    }
}

/// A coloured layer over skin, as linear-light factors per channel.
struct Layer: Sendable, CustomTestStringConvertible {
    var name: String
    var red: Double, green: Double, blue: Double
    var testDescription: String { name }

    static let brownMarked = Layer(name: "brown", red: 0.42, green: 0.33, blue: 0.25)
    static let brownNoticeable = Layer(name: "brown, noticeable", red: 0.54, green: 0.43, blue: 0.32)
    static let violetMarked = Layer(name: "violet", red: 0.40, green: 0.35, blue: 0.48)
    static let redMarked = Layer(name: "red", red: 0.47, green: 0.32, blue: 0.35)
    static let mouthMarked = Layer(name: "mouth", red: 0.40, green: 0.32, blue: 0.24)
    static func shadow(_ light: Double) -> Layer { Layer(name: "shadow \(light)", red: light, green: light, blue: light) }
}

/// Pigmentation on painted faces with hand-built landmarks (no Vision).
@Suite struct SyntheticPigmentationTests {
    static let skinDepths = SyntheticFaceTests.skinDepths
    /// Where a strong brown layer is reported. On the two deeper skins a little cheek sheen (under 1% of
    /// white) explains the same colour, so it is withheld (`withinSheen`, a documented under-report).
    static let lighterSkins = [RGB(hex: "#B07A5C"), RGB(hex: "#F2D6C9")]
    static let deeperSkins = [RGB(hex: "#3B2219"), RGB(hex: "#6E4630")]

    func pigmentation(_ face: SyntheticFace, _ scanner: FaceScanner = FaceScanner(),
                      sourceLocation: SourceLocation = #_sourceLocation) throws -> PigmentationReading {
        try #require(try face.measure(scanner).pigmentation, sourceLocation: sourceLocation)
    }

    func reasons(_ p: PigmentationReading, _ kind: RegionKind) -> [PigmentationWithheldReason] {
        p.notReported.first { $0.region == kind }?.withheld ?? []
    }

    func describe(_ p: PigmentationReading) -> String {
        "findings \(p.findings.map { "\($0.area) \($0.confidence) \($0.depthRatio)" }); "
            + p.notReported.map { "\($0.region): \(String(format: "%.2f", $0.difference?.depthRatio ?? -1)) \($0.withheld.map(\.rawValue))" }
            .joined(separator: "; ")
    }

    static let underEyes: [RegionKind] = [.leftUnderEye, .rightUnderEye]
    static let mouth: [RegionKind] = [.aboveLip, .leftMouthCorner, .rightMouthCorner, .belowLip]

    // MARK: Nothing to report

    @Test(arguments: skinDepths)
    func uniformFaceReportsNothing(skin: RGB) throws {
        let face = SyntheticFace.forPigmentation(skin)
        let result = try face.measure()
        #expect(result.issues == [], "skin \(skin): \(result.issues)")
        let p = try #require(result.pigmentation)
        #expect(p.findings.isEmpty, "skin \(skin): \(describe(p))")
        #expect(p.notReported.map(\.region) == Self.underEyes + Self.mouth)
        for site in p.notReported {
            #expect(site.withheld.contains(.notDeeper), "skin \(skin): \(site.region) \(site.withheld)")
            #expect(site.reading != nil && site.difference != nil, "every site is measured: \(site.region)")
        }
        #expect(p.lighting.cheekPixelShadingSlope != nil, "the cheeks' own shading gives a baseline")
    }

    @Test(arguments: skinDepths, [0.6, 0.45, 0.3])
    func shadowedUnderEyesAreWithinShading(skin: RGB, light: Double) throws {
        var face = SyntheticFace.forPigmentation(skin)
        face.paintUnderEyes(.shadow(light))
        let p = try pigmentation(face)
        #expect(p.findings.isEmpty, "skin \(skin) at \(light): \(describe(p))")
        for kind in Self.underEyes {
            #expect(reasons(p, kind).contains(.withinShading), "skin \(skin) at \(light): \(describe(p))")
        }
    }

    /// The colour test alone, with the sheen check off, must already reject plain shadows at every
    /// depth, with or without sensor noise.
    @Test(arguments: skinDepths, [0.0, 2.0])
    func plainShadowsFailTheColourTestWithoutTheSheenCheck(skin: RGB, noise: Double) throws {
        var config = FaceScanConfiguration()
        config.pigmentationMaxReferenceSheen = 0
        for light in [0.45, 0.33, 0.25] {
            var face = SyntheticFace.forPigmentation(skin)
            face.paintUnderEyes(.shadow(light))
            face.paintAroundMouth(.shadow(light))
            face.noiseSigma = noise
            let p = try pigmentation(face, FaceScanner(configuration: config))
            #expect(p.findings.isEmpty, "skin \(skin) at \(light), noise \(noise): \(describe(p))")
        }
    }

    @Test(arguments: skinDepths)
    func lighterUnderEyesAreNotDeeper(skin: RGB) throws {
        var face = SyntheticFace.forPigmentation(skin)
        face.paintUnderEyes(Layer(name: "lighter", red: 1.05, green: 1.04, blue: 1.03))   // no clipping on fair skin
        let p = try pigmentation(face)
        #expect(p.findings.isEmpty)
        for kind in Self.underEyes { #expect(reasons(p, kind).contains(.notDeeper), "\(describe(p))") }
    }

    @Test func noFlatLightBaselineMeansNothingCounts() throws {
        var face = SyntheticFace.forPigmentation()
        face.cheekShading = 1
        face.paintUnderEyes(.brownMarked)
        let p = try pigmentation(face)
        #expect(p.findings.isEmpty, "\(describe(p))")
        #expect(p.lighting.cheekShadingSlope == nil && p.lighting.cheekPixelShadingSlope == nil)
        for kind in Self.underEyes { #expect(reasons(p, kind).contains(.withinShading)) }
    }

    // MARK: Under-eyes reported

    @Test(arguments: lighterSkins)
    func brownUnderEyesAreReported(skin: RGB) throws {
        var face = SyntheticFace.forPigmentation(skin)
        face.paintUnderEyes(.brownMarked)
        let p = try pigmentation(face)
        let finding = try #require(p.findings.first, "skin \(skin): \(describe(p))")
        #expect(p.findings.count == 1)
        #expect(finding.area == .underEyes && finding.confidence == .high && finding.lean == nil)
        #expect(finding.regions == Self.underEyes)
        #expect(finding.sites.allSatisfy { $0.withheld.isEmpty })
        #expect(finding.depthRatio >= FaceScanConfiguration().underEyeMinDepthRatio)
        for site in finding.sites {
            expectClose(site.reading?.lab, face.leftUnderEye!.lab, within: 1, "\(site.region)")
            #expect(site.referenceRegions == [site.region == .leftUnderEye ? .leftCheek : .rightCheek])
        }
        #expect(!p.notReported.contains { Self.underEyes.contains($0.region) })
    }

    /// One photo can't tell a brown layer from shadow plus a little sheen on deep skin, so these are
    /// withheld; with the sheen check switched off the very same paint is reported, so it is the sheen
    /// policy, not the measure, that differs by depth.
    @Test(arguments: deeperSkins)
    func brownUnderEyesOnDeepSkinAreWithheldAsPossibleSheen(skin: RGB) throws {
        var face = SyntheticFace.forPigmentation(skin)
        face.paintUnderEyes(.brownMarked)
        let p = try pigmentation(face)
        #expect(p.findings.isEmpty, "skin \(skin): \(describe(p))")
        for kind in Self.underEyes {
            #expect(reasons(p, kind) == [.withinSheen], "skin \(skin): \(describe(p))")
        }
        var noSheenCheck = FaceScanConfiguration()
        noSheenCheck.pigmentationMaxReferenceSheen = 0
        let unchecked = try pigmentation(face, FaceScanner(configuration: noSheenCheck))
        #expect(unchecked.findings.map(\.area) == [.underEyes], "skin \(skin): \(describe(unchecked))")
    }

    @Test(arguments: lighterSkins, [Layer.violetMarked, .redMarked])
    func otherColouredUnderEyesAreReportedWithoutALean(skin: RGB, layer: Layer) throws {
        var face = SyntheticFace.forPigmentation(skin)
        face.paintUnderEyes(layer)
        let p = try pigmentation(face)
        #expect(p.findings.map(\.area) == [.underEyes], "skin \(skin): \(describe(p))")
        #expect(p.findings.first?.lean == nil, "lean is off by default")
    }

    @Test(arguments: lighterSkins, [(Layer.brownMarked, PigmentationLean?.some(.brown)), (.redMarked, .red), (.violetMarked, nil)])
    func leanWhenSwitchedOn(skin: RGB, expected: (layer: Layer, lean: PigmentationLean?)) throws {
        var face = SyntheticFace.forPigmentation(skin)
        face.paintUnderEyes(expected.layer)
        var config = FaceScanConfiguration()
        config.pigmentationReportsLean = true
        let p = try pigmentation(face, FaceScanner(configuration: config))
        let finding = try #require(p.findings.first, "skin \(skin): \(describe(p))")
        #expect(finding.lean == expected.lean, "skin \(skin), \(expected.layer.name)")
        #expect(finding.sites.allSatisfy { $0.lean == expected.lean })
    }

    @Test func aWeakerLayerIsNotReported() throws {
        var face = SyntheticFace.forPigmentation()
        face.paintUnderEyes(.brownNoticeable)
        let p = try pigmentation(face)
        #expect(p.findings.isEmpty, "\(describe(p))")
        for kind in Self.underEyes { #expect(reasons(p, kind).contains(.notDeeper)) }
    }

    @Test func depthFloorIsTheConfiguredOne() throws {
        var face = SyntheticFace.forPigmentation()
        face.paintUnderEyes(.brownMarked)
        let depth = try #require(try pigmentation(face).findings.first?.depthRatio)
        var config = FaceScanConfiguration()
        config.underEyeMinDepthRatio = depth + 0.05
        #expect(try pigmentation(face, FaceScanner(configuration: config)).findings.isEmpty)
        config.underEyeMinDepthRatio = depth - 0.05
        #expect(try pigmentation(face, FaceScanner(configuration: config)).findings.count == 1)
    }

    // MARK: Under-eyes withheld

    @Test(arguments: lighterSkins)
    func oneSidedResultsAreNeverReported(skin: RGB) throws {
        var face = SyntheticFace.forPigmentation(skin)
        face.paintUnderEyes(.brownMarked)
        face.rightUnderEye = skin.lit(by: 0.45)
        let p = try pigmentation(face)
        #expect(p.findings.isEmpty)
        #expect(reasons(p, .leftUnderEye) == [.otherSideDiffers], "\(describe(p))")
        face.rightUnderEye = skin
        #expect(try pigmentation(face).findings.isEmpty)
    }

    @Test func sidesThatDisagreeInDepthAreWithheld() throws {
        var face = SyntheticFace.forPigmentation()
        face.paintUnderEyes(.brownMarked)
        face.rightUnderEye = face.skin.filtered(red: 0.30, green: 0.23, blue: 0.17)
        let p = try pigmentation(face)
        #expect(p.findings.isEmpty, "\(describe(p))")
        for kind in Self.underEyes { #expect(reasons(p, kind).contains(.sidesDisagree), "\(describe(p))") }
    }

    @Test(arguments: skinDepths)
    func oneSideOfTheFaceInShadowIsAPhotoProblem(skin: RGB) throws {
        var face = SyntheticFace.forPigmentation(skin)
        face.leftCheek = skin.lit(by: 0.6)
        face.leftUnderEye = skin.lit(by: 0.6)
        face.mouthCorners = skin.lit(by: 0.6)
        let result = try face.measure()
        let p = try #require(result.pigmentation)
        #expect(result.issues.contains(.unevenLighting))
        #expect(p.findings.isEmpty)
        #expect(p.notReported.allSatisfy { $0.withheld.contains(.photoQuality) && $0.withheld.contains(.unevenLight) })
    }

    @Test func sideLightWithinTheLimitStillReportsAtModerateConfidence() throws {
        var flat = SyntheticFace.forPigmentation()
        flat.paintUnderEyes(.brownMarked)
        let even = try #require(try pigmentation(flat).findings.first)
        var lit = flat
        lit.lightRight = 0.7
        let p = try pigmentation(lit)
        let finding = try #require(p.findings.first, "\(describe(p))")
        #expect(finding.confidence == .moderate)
        for (a, b) in zip(finding.sites, even.sites) {
            let da = try #require(a.difference?.depthRatio), db = try #require(b.difference?.depthRatio)
            #expect(abs(da - db) / db < 0.05, "\(a.region): \(da) vs \(db)")
        }
        lit.lightRight = 0.45
        let harsh = try pigmentation(lit)
        #expect(harsh.findings.isEmpty)
        #expect(harsh.notReported.allSatisfy { $0.withheld.contains(.unevenLight) })
    }

    @Test(arguments: [(1.0, 0.6), (0.6, 1.0)])
    func lightFromAboveOrBelowAloneReportsNothing(light: (top: Double, bottom: Double)) throws {
        var face = SyntheticFace.forPigmentation()
        face.lightTop = light.top
        face.lightBottom = light.bottom
        #expect(try pigmentation(face).findings.isEmpty)
    }

    @Test func strongLightFromAboveIsCaught() throws {
        var face = SyntheticFace.forPigmentation()
        face.paintUnderEyes(.brownMarked)
        face.lightBottom = 0.25
        let p = try pigmentation(face)
        #expect(p.findings.isEmpty)
        for kind in Self.underEyes { #expect(reasons(p, kind).contains(.lightFromAbove), "\(describe(p))") }
    }

    /// Deeper than the cheek but no deeper than the forehead: part of a gradient, not a patch.
    @Test func underEyesNoDeeperThanTheForeheadAreWithheld() throws {
        var face = SyntheticFace.forPigmentation()
        face.paintUnderEyes(.brownMarked)
        face.forehead = face.skin.lit(by: 0.4)
        let p = try pigmentation(face)
        #expect(p.findings.isEmpty, "\(describe(p))")
        for kind in Self.underEyes {
            let r = reasons(p, kind)
            #expect(r.contains(.sitsInAGradient) || r.contains(.lightingNotVerified), "\(describe(p))")
        }
    }

    @Test func coveredForeheadMeansTheLightCanNotBeChecked() throws {
        var face = SyntheticFace.forPigmentation()
        face.paintUnderEyes(.brownMarked)
        face.forehead = face.hair
        let p = try pigmentation(face)
        #expect(p.findings.isEmpty)
        for kind in Self.underEyes { #expect(reasons(p, kind).contains(.lightingNotVerified), "\(describe(p))") }
    }

    @Test(arguments: [RGB(hex: "#1C1C1E"), RGB(255, 255, 255)])
    func unmeasurableEyesWithholdTheUnderEyes(over: RGB) throws {
        var face = SyntheticFace.forPigmentation()
        face.paintUnderEyes(.brownMarked)
        face.eyeOverride = over
        let p = try pigmentation(face)
        #expect(p.findings.isEmpty)
        for kind in Self.underEyes { #expect(reasons(p, kind).contains(.eyeNotMeasured)) }
    }

    @Test func barsAndLashesCoverTheBand() throws {
        var face = SyntheticFace.forPigmentation()
        face.paintUnderEyes(.brownMarked)
        face.underEyeBar = (RGB(hex: "#141414"), 0.19, 0.23)
        var p = try pigmentation(face)
        #expect(p.findings.isEmpty)
        for kind in Self.underEyes { #expect(reasons(p, kind).contains(.obstructed), "bar: \(describe(p))") }
        face.underEyeBar = nil
        face.underEyeSpeckle = (RGB(hex: "#141414"), 4)
        p = try pigmentation(face)
        #expect(p.findings.isEmpty)
        for kind in Self.underEyes { #expect(reasons(p, kind).contains(.obstructed), "speckle: \(describe(p))") }
        face.underEyeSpeckle = (RGB(hex: "#141414"), 20)
        p = try pigmentation(face)
        #expect(p.findings.map(\.area) == [.underEyes], "a few stray lashes: \(describe(p))")
    }

    // MARK: Glasses

    /// A tortoiseshell rim over 55% of each band, and a light grey lens over eyes and bands on top of
    /// ordinary under-eye shading.
    @Test(arguments: skinDepths)
    func glassesReportNothing(skin: RGB) throws {
        var face = SyntheticFace.forPigmentation(skin)
        face.underEyeBar = (RGB(hex: "#6B4A2E"), 0.17, 0.236)
        #expect(try pigmentation(face).findings.isEmpty)
        face.underEyeBar = nil
        face.paintUnderEyes(.shadow(1 / 1.4))
        face.lensTint = 0.7
        let p = try pigmentation(face)
        #expect(p.findings.isEmpty, "skin \(skin): \(describe(p))")
    }

    @Test func aFrameAcrossTheNoseBridgeWithholdsTheUnderEyes() throws {
        var face = SyntheticFace.forPigmentation()
        face.paintUnderEyes(.brownMarked)
        face.bridgeBar = RGB(hex: "#2A2522")
        let p = try pigmentation(face)
        #expect(p.findings.isEmpty)
        for kind in Self.underEyes { #expect(reasons(p, kind).contains(.obstructed), "\(describe(p))") }
    }

    @Test func aGlassesMatteOverTheBandWithholdsTheUnderEyes() throws {
        var face = SyntheticFace.forPigmentation()
        face.paintUnderEyes(.brownMarked)
        let lenses = face.mask { f in [-0.5, 0.5].contains { (f - Point2($0, 0.05)).length <= 0.3 } }
        let result = try FaceScanner().measure(
            bitmap: face.bitmap, face: face.detected(), personMask: face.personMask, hairMask: nil, skinMask: nil,
            glassesMask: lenses
        )
        let p = try #require(result.pigmentation)
        #expect(p.findings.isEmpty)
        for kind in Self.underEyes { #expect(reasons(p, kind).contains(.obstructed), "\(describe(p))") }
        let clear = try FaceScanner().measure(
            bitmap: face.bitmap, face: face.detected(), personMask: face.personMask, hairMask: nil, skinMask: nil,
            glassesMask: face.mask { _ in false }
        )
        #expect(clear.pigmentation?.findings.count == 1)
    }

    // MARK: Sheen, flare and noise must not create findings on deep skin

    /// An even neutral sheen on the cheeks (C1) over ordinary 1.3 under-eye shading.
    @Test(arguments: skinDepths, [0.005, 0.01])
    func evenCheekSheenOverOrdinaryShadingReportsNothing(skin: RGB, sheen: Double) throws {
        var face = SyntheticFace.forPigmentation(skin)
        face.paintUnderEyes(.shadow(1 / 1.3))
        face.sheen = sheen
        let p = try pigmentation(face)
        #expect(p.findings.isEmpty, "skin \(skin), sheen \(sheen): \(describe(p))")
    }

    /// Sheen on cheeks and forehead (a ramp up to 0.02 of white, or even 0.006 or 0.012) with plain
    /// shadows under the eyes: no finding at any depth.
    @Test(arguments: skinDepths, [(0.02, true), (0.006, false), (0.012, false)])
    func cheekAndForeheadSheenWithShadowedUnderEyesReportsNothing(skin: RGB, sheen: (amount: Double, ramp: Bool)) throws {
        for light in [0.8, 0.65, 0.5] {
            var face = SyntheticFace.forPigmentation(skin)
            face.paintUnderEyes(.shadow(light))
            face.sheen = sheen.amount
            face.sheenRamp = sheen.ramp
            let p = try pigmentation(face)
            #expect(p.findings.isEmpty, "skin \(skin), sheen \(sheen), under-eyes at \(light): \(describe(p))")
        }
    }

    /// Lens flare or a raised black level hides more of a layer on deep skin. It may hide a finding,
    /// but it must never create one or change a lean into a different one.
    @Test(arguments: skinDepths, [0.005, 0.01])
    func flareNeverCreatesAFindingOrFlipsTheLean(skin: RGB, floor: Double) throws {
        var config = FaceScanConfiguration()
        config.pigmentationReportsLean = true
        let scanner = FaceScanner(configuration: config)
        for layer in [Layer.brownMarked, .redMarked] {
            var face = SyntheticFace.forPigmentation(skin)
            face.paintUnderEyes(layer)
            let clean = try #require(try face.measure(scanner).pigmentation)
            let flared = try #require(try scanner.measure(
                bitmap: face.bitmap.addingLight(floor), face: face.detected(), personMask: face.personMask,
                hairMask: nil, skinMask: nil
            ).pigmentation)
            for finding in flared.findings {
                let before = try #require(clean.findings.first { $0.area == finding.area },
                                          "flare created \(finding.area) on \(skin) with \(layer.name)")
                if let lean = finding.lean, let earlier = before.lean { #expect(lean == earlier) }
            }
        }
    }

    @Test(arguments: skinDepths)
    func sensorNoiseIsNotPatchiness(skin: RGB) throws {
        for layer in [nil, Layer.brownMarked] {
            var face = SyntheticFace.forPigmentation(skin)
            if let layer { face.paintUnderEyes(layer) }
            face.noiseSigma = 4
            let p = try pigmentation(face)
            for site in p.notReported {
                #expect(!site.withheld.contains(.patchy), "skin \(skin): \(site.region) \(site.withheld)")
            }
        }
    }

    // MARK: Around the mouth

    @Test(arguments: lighterSkins)
    func darkerSkinAllAroundTheMouthIsReported(skin: RGB) throws {
        var face = SyntheticFace.forPigmentation(skin)
        face.paintAroundMouth(.mouthMarked)
        let p = try pigmentation(face)
        let finding = try #require(p.findings.first, "skin \(skin): \(describe(p))")
        #expect(p.findings.count == 1 && finding.area == .aroundMouth)
        #expect(finding.regions == Self.mouth)
        #expect(finding.sites.allSatisfy { $0.referenceRegions == [.leftCheek, .rightCheek] })
        #expect(finding.sites.allSatisfy { ($0.lowerCheekDepthRatio ?? 0) >= 1.3 })
    }

    @Test(arguments: [(true, false, true), (true, true, false), (false, true, true), (false, true, false)])
    func everySiteAroundTheMouthMustCount(sites: (above: Bool, corners: Bool, below: Bool)) throws {
        var face = SyntheticFace.forPigmentation()
        face.paintAroundMouth(.mouthMarked, above: sites.above, corners: sites.corners, below: sites.below)
        let p = try pigmentation(face)
        #expect(p.findings.isEmpty, "\(sites): \(describe(p))")
        let painted = (sites.above ? [RegionKind.aboveLip] : []) + (sites.corners ? [.leftMouthCorner, .rightMouthCorner] : [])
            + (sites.below ? [.belowLip] : [])
        for kind in painted { #expect(reasons(p, kind) == [.notAroundTheMouth], "\(kind): \(describe(p))") }
    }

    @Test(arguments: skinDepths)
    func aShadowAroundTheMouthReportsNothing(skin: RGB) throws {
        var face = SyntheticFace.forPigmentation(skin)
        face.paintAroundMouth(.shadow(0.4))
        #expect(try pigmentation(face).findings.isEmpty)
    }

    @Test func aDeeperChinMeansNoComparison() throws {
        var face = SyntheticFace.forPigmentation()
        face.paintAroundMouth(.mouthMarked)
        face.chin = face.skin.lit(by: 0.35)
        var p = try pigmentation(face)
        #expect(p.findings.isEmpty, "\(describe(p))")
        for kind in Self.mouth {
            let r = reasons(p, kind)
            #expect(r.contains(.sitsInAGradient) || r.contains(.chinNotComparable), "\(describe(p))")
        }
        face.chin = RGB(hex: "#4A3F38")   // a beard
        p = try pigmentation(face)
        #expect(p.findings.isEmpty)
        for kind in Self.mouth { #expect(reasons(p, kind).contains(.chinNotComparable)) }
    }

    /// Known under-report: when the deepening carries on over the chin, nothing is said.
    @Test func deeperRingAndChinTogetherReportNothing() throws {
        var face = SyntheticFace.forPigmentation()
        face.paintAroundMouth(.mouthMarked)
        face.chin = face.aboveLip
        #expect(try pigmentation(face).findings.isEmpty)
    }

    @Test func lowerFaceShadingOrBeardShadowIsNotAroundTheMouth() throws {
        var face = SyntheticFace.forPigmentation()
        face.paintAroundMouth(.mouthMarked)
        face.lowerCheeks = face.aboveLip
        let p = try pigmentation(face)
        #expect(p.findings.isEmpty)
        for kind in Self.mouth { #expect(reasons(p, kind).contains(.notDeeperThanLowerCheeks), "\(describe(p))") }
    }

    @Test func anOpenMouthWithholdsTheMouth() throws {
        var face = SyntheticFace.forPigmentation()
        face.paintAroundMouth(.mouthMarked)
        face.innerLipGap = 0.12
        let p = try pigmentation(face)
        #expect(p.findings.isEmpty)
        for kind in Self.mouth { #expect(reasons(p, kind).contains(.mouthOpen)) }
    }

    @Test(arguments: [RGB(hex: "#2B2220"), RGB(hex: "#4A3F38")])
    func moustacheAndBeardColoursReportNothing(hair: RGB) throws {
        var face = SyntheticFace.forPigmentation()
        face.aboveLip = hair
        face.mouthCorners = hair
        face.belowLip = hair
        #expect(try pigmentation(face).findings.isEmpty)
    }

    /// A smile: wider mouth, or corners lifted above the lip opening.
    @Test(arguments: [(1.25, 0.0), (1.0, -0.06)])
    func aSmileWithholdsBothAreas(smile: (widthScale: Double, cornerLift: Double)) throws {
        var face = SyntheticFace.forPigmentation()
        face.paintUnderEyes(.brownMarked)
        var detected = face.detected()
        let centre = face.toImage(0, 1.0)
        detected.landmarks.outerLips = detected.landmarks.outerLips.map { p in
            let f = face.toFace(p)
            let lifted = Point2(f.x * smile.widthScale, f.y + smile.cornerLift * (f.x / 0.42) * (f.x / 0.42))
            return face.toImage(lifted.x, lifted.y) + (centre - face.toImage(0, 1.0))
        }
        let p = try #require(try face.measure(face: detected).pigmentation)
        #expect(p.findings.isEmpty)
        #expect(p.notReported.allSatisfy { $0.withheld.contains(.expression) }, "\(describe(p))")
    }

    @Test func fullLowerLipBleedingIntoTheBandIsObstructed() throws {
        var face = SyntheticFace.forPigmentation()
        face.paintAroundMouth(.mouthMarked)
        let lip = face.lowerLip
        let painted = face
        face.belowLip = nil
        let bitmap = SyntheticFace.paint(painted) { f in
            abs(f.x) <= 0.40 && f.y > SyntheticFace.bottomLip(f.x) && f.y <= SyntheticFace.bottomLip(f.x) + 0.12 ? lip : nil
        }
        let result = try FaceScanner().measure(
            bitmap: bitmap, face: face.detected(), personMask: face.personMask, hairMask: nil, skinMask: nil
        )
        let p = try #require(result.pigmentation)
        #expect(p.findings.isEmpty)
        let below = try #require(p.notReported.first { $0.region == .belowLip })
        #expect(below.withheld.contains(.obstructed), "\(below.withheld) lip-like \(String(describing: below.lipLikeFraction))")
        #expect((below.lipLikeFraction ?? 0) > FaceScanConfiguration().pigmentationMaxLipLikeFraction)
    }

    // MARK: Whole photo

    @Test func blackAndWhitePhotoHasNoPigmentationReading() throws {
        var face = SyntheticFace.forPigmentation()
        face.paintUnderEyes(.brownMarked)
        let result = try FaceScanner().measure(
            bitmap: face.bitmap.greyscale, face: face.detected(), personMask: face.personMask, hairMask: nil, skinMask: nil
        )
        #expect(result.pigmentation == nil)
    }

    @Test(arguments: [(12.0 as Double?, 0.0 as Double?), (0, 13), (nil, 0), (0, nil)])
    func turnedOrUnknownPoseReportsNothing(pose: (yaw: Double?, pitch: Double?)) throws {
        var face = SyntheticFace.forPigmentation()
        face.paintUnderEyes(.brownMarked)
        let p = try #require(try face.measure(face: face.detected(yaw: pose.yaw, pitch: pose.pitch)).pigmentation)
        #expect(p.findings.isEmpty)
        #expect(p.notReported.allSatisfy { $0.withheld.contains(.headTurned) })
    }

    @Test(arguments: [60.0, 150.0])
    func smallFacesReportNothing(interPupilDistance: Double) throws {
        var face = SyntheticFace.forPigmentation()
        face.paintUnderEyes(.brownMarked)
        face.interPupilDistance = interPupilDistance
        let p = try #require(try face.measure().pigmentation)
        #expect(p.findings.isEmpty)
        #expect(p.notReported.allSatisfy { $0.withheld.contains(.faceTooSmall) })
    }

    @Test(arguments: [25.0, -25.0])
    func tiltedHeadGivesTheSameFinding(roll: Double) throws {
        var face = SyntheticFace.forPigmentation()
        face.paintUnderEyes(.brownMarked)
        face.rollDegrees = roll
        let p = try pigmentation(face)
        #expect(p.findings.map(\.area) == [.underEyes], "roll \(roll): \(describe(p))")
    }

    @Test func dimmerPhotoGivesTheSameFinding() throws {
        var face = SyntheticFace.forPigmentation()
        face.paintUnderEyes(.brownMarked)
        let bright = try pigmentation(face)
        let dim = try #require(try FaceScanner().measure(
            bitmap: face.bitmap.lit(by: 0.8), face: face.detected(), personMask: face.personMask, hairMask: nil, skinMask: nil
        ).pigmentation)
        #expect(dim.findings.map(\.area) == bright.findings.map(\.area) && !dim.findings.isEmpty, "\(describe(dim))")
    }

    @Test func swappedLabelsGiveTheSameReading() throws {
        var face = SyntheticFace.forPigmentation()
        face.paintUnderEyes(.brownMarked)
        face.paintAroundMouth(.mouthMarked)
        var swapped = face
        swapped.swapLabels = true
        #expect(try face.measure().pigmentation == swapped.measure().pigmentation)
    }

    @Test func pigmentationNeverAddsAnIssue() throws {
        var face = SyntheticFace.forPigmentation()
        face.paintUnderEyes(.brownMarked)
        face.paintAroundMouth(.mouthMarked)
        let result = try face.measure()
        #expect(result.issues == [])
        #expect(result.pigmentation?.findings.count == 2)
        #expect(result.pigmentation?.findings.map(\.area) == [.underEyes, .aroundMouth])
        for finding in result.pigmentation?.findings ?? [] {
            for kind in finding.regions { #expect(result.region(kind) != nil, "\(kind) has an outline") }
        }
    }
}

extension SyntheticFace {
    /// The face's bitmap with `override` painted over it where it returns a colour (no lighting applied).
    static func paint(_ face: SyntheticFace, override: (Point2) -> RGB?) -> SRGBBitmap {
        var bytes = face.bitmap.bytes
        for y in 0..<face.height {
            for x in 0..<face.width {
                guard let c = override(face.toFace(Point2(Double(x) + 0.5, Double(y) + 0.5))) else { continue }
                let i = (y * face.width + x) * 4
                bytes[i] = c.r; bytes[i + 1] = c.g; bytes[i + 2] = c.b
            }
        }
        return SRGBBitmap(width: face.width, height: face.height, bytes: bytes)
    }
}
