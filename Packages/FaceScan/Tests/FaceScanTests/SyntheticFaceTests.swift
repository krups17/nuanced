import CoreGraphics
import Foundation
import Testing
@testable import FaceScan

/// The measurement pipeline on painted faces with hand-built landmarks (no Vision).
@Suite struct SyntheticFaceTests {
    /// Zone colours close enough to the skin that no region is dropped, far enough apart (ΔE > 1.5)
    /// to tell which zone a region actually sampled.
    static func subtlyZoned() -> SyntheticFace {
        var face = SyntheticFace()
        face.leftCheek = RGB(hex: "#B67A5C")
        face.rightCheek = RGB(hex: "#AA7A5C")
        face.forehead = RGB(hex: "#B0805C")
        face.chin = RGB(hex: "#B0745C")
        return face
    }

    @Test func readingsComeFromTheRightZones() throws {
        let face = Self.subtlyZoned()
        let result = try face.measure()
        expectClose(result.skinRegion(.leftCheek)?.reading?.lab, face.leftCheek!.lab)
        expectClose(result.skinRegion(.rightCheek)?.reading?.lab, face.rightCheek!.lab)
        expectClose(result.skinRegion(.forehead)?.reading?.lab, face.forehead!.lab)
        expectClose(result.skinRegion(.chin)?.reading?.lab, face.chin!.lab)
        #expect(result.skin?.regions.allSatisfy(\.isIncluded) == true)
        expectClose(result.lips?.upper.lab, face.upperLip.lab)
        expectClose(result.lips?.lower.lab, face.lowerLip.lab)
        expectClose(result.eyes?.left?.lab, face.iris.lab, "iris ring must skip the pupil and the catchlight")
        expectClose(result.eyes?.right?.lab, face.iris.lab)
        expectClose(result.eyes?.iris.lab, face.iris.lab)
        expectClose(result.eyeWhite?.lab, face.sclera.lab)
        expectClose(result.hair?.color.lab, face.hair.lab)
        #expect(result.hair?.source == .estimate)
        #expect(result.issues == [])
        #expect(abs(result.face.interPupilDistance - face.interPupilDistance) < 1e-9)
    }

    @Test func swappedLeftRightLabelsGiveTheSameResult() throws {
        var swapped = Self.subtlyZoned()
        swapped.swapLabels = true
        #expect(try swapped.measure() == Self.subtlyZoned().measure())
    }

    @Test func sameInputSameOutput() throws {
        let face = Self.subtlyZoned()
        #expect(try face.measure() == face.measure())
    }

    @Test(arguments: [25.0, -25.0])
    func tiltedLipsSplitAlongTheMouth(roll: Double) throws {
        var face = SyntheticFace()
        face.rollDegrees = roll
        face.upperLip = RGB(hex: "#7A4A3A")
        face.lowerLip = RGB(hex: "#C87C80")
        let result = try face.measure()
        expectClose(result.lips?.upper.lab, face.upperLip.lab)
        expectClose(result.lips?.lower.lab, face.lowerLip.lab)
        #expect(result.lips?.isTwoTone == true)
        // The tilt is large enough that splitting by image row would have mixed the lips.
        let upper = try #require(result.region(.upperLip)), lower = try #require(result.region(.lowerLip))
        #expect(upper.outline.map(\.y).max()! > lower.outline.map(\.y).min()!)
        expectClose(result.skinRegion(.leftCheek)?.reading?.lab, face.skin.lab)
        expectClose(result.eyes?.iris.lab, face.iris.lab)
    }

    @Test func shadowedUpperLipIsNotTwoTone() throws {
        var face = SyntheticFace()
        face.rollDegrees = 12
        face.lowerLip = RGB(hex: "#C0706A")
        face.upperLip = face.lowerLip.lit(by: 0.55)
        let lips = try #require(try face.measure().lips)
        #expect(lips.difference.lightness > 5)
        #expect(!lips.isTwoTone)
    }

    /// A tall, narrow image with the face off-centre and every zone a very different colour: swapping
    /// x and y, or flipping either, would sample the wrong zones or leave the image.
    @Test func nonSquareOffCentreLayout() throws {
        var face = SyntheticFace()
        face.width = 300
        face.height = 700
        face.center = Point2(125, 430)
        face.interPupilDistance = 95
        face.leftCheek = RGB(hex: "#C05040")
        face.rightCheek = RGB(hex: "#50A060")
        face.forehead = RGB(hex: "#5060C0")
        face.chin = RGB(hex: "#D0C040")
        let result = try face.measure()
        expectClose(result.skinRegion(.leftCheek)?.reading?.lab, face.leftCheek!.lab)
        expectClose(result.skinRegion(.rightCheek)?.reading?.lab, face.rightCheek!.lab)
        expectClose(result.skinRegion(.forehead)?.reading?.lab, face.forehead!.lab)
        expectClose(result.skinRegion(.chin)?.reading?.lab, face.chin!.lab)
        let left = try #require(result.region(.leftCheek)), right = try #require(result.region(.rightCheek))
        let forehead = try #require(result.region(.forehead)), chin = try #require(result.region(.chin))
        #expect(left.centroid.x < face.center.x && face.center.x < right.centroid.x)
        #expect(forehead.centroid.y < face.center.y && face.center.y < chin.centroid.y)
        #expect(abs(left.centroid.y - right.centroid.y) < 1)
        #expect(result.imageWidth == 300 && result.imageHeight == 700)
    }

    @Test func regionsAreClippedToTheImage() throws {
        var face = SyntheticFace()
        face.center = Point2(210, 150)   // hair band runs off the top edge
        let result = try face.measure()
        #expect(result.region(.hair) != nil)
        for region in result.regions {
            for p in region.outline + region.holes.flatMap({ $0 }) {
                #expect(p.x >= 0 && p.y >= 0 && p.x <= CGFloat(face.width) && p.y <= CGFloat(face.height),
                        "\(region.kind) point \(p) is outside the image")
            }
        }
    }

    @Test func fringeAndBeardAreDroppedFromTheCombinedSkin() throws {
        var face = SyntheticFace()
        face.forehead = RGB(hex: "#2B2220")
        face.chin = RGB(hex: "#4A3F38")
        let skin = try #require(try face.measure().skin)
        #expect(skin.regions.first { $0.region == .forehead }?.isIncluded == false)
        #expect(skin.regions.first { $0.region == .chin }?.isIncluded == false)
        #expect(skin.regions.filter(\.isIncluded).count == 2)
        expectClose(skin.combined.lab, face.skin.lab)
    }

    @Test func ordinaryShadingDoesNotDropARegion() throws {
        var face = SyntheticFace()
        face.rightCheek = face.skin.lit(by: 0.7)
        face.chin = face.skin.lit(by: 0.75)
        let result = try face.measure()
        #expect(result.skin?.regions.allSatisfy(\.isIncluded) == true)
        #expect(!result.issues.contains(.unevenLighting))
    }

    // MARK: Lighting checks must not depend on skin depth

    static let skinDepths = [RGB(hex: "#3B2219"), RGB(hex: "#6E4630"), RGB(hex: "#B07A5C"), RGB(hex: "#F2D6C9")]

    @Test(arguments: skinDepths)
    func evenlyLitFaceHasNoIssuesAtAnyDepth(skin: RGB) throws {
        var face = SyntheticFace()
        face.skin = skin
        let result = try face.measure()
        #expect(result.issues == [], "skin \(skin)")
        expectClose(result.skin?.combined.lab, skin.lab)
    }

    @Test(arguments: skinDepths)
    func unevenLightingIsJudgedByRatioAtAnyDepth(skin: RGB) throws {
        var face = SyntheticFace()
        face.skin = skin
        face.leftCheek = skin.lit(by: 0.45)
        #expect(try face.measure().issues.contains(.unevenLighting), "skin \(skin)")
        face.leftCheek = skin.lit(by: 0.8)
        #expect(!(try face.measure().issues.contains(.unevenLighting)), "skin \(skin)")
    }

    /// Strong side light can push the shaded cheek out of the skin reading; it must still be compared.
    @Test(arguments: skinDepths, [0.18, 0.12])
    func stronglySideLitFaceIsReported(skin: RGB, light: Double) throws {
        var face = SyntheticFace()
        face.skin = skin
        face.leftCheek = skin.lit(by: light)
        #expect(try face.measure().issues.contains(.unevenLighting), "skin \(skin), cheek lit at \(light)")
    }

    @Test func brownObstructionOverACheekIsNotUnevenLighting() throws {
        var face = SyntheticFace()
        face.skin = RGB(hex: LabColor(l: 60, a: 15, b: 18).hex)
        face.leftCheek = RGB(hex: LabColor(l: 36, a: 24, b: 26).hex)
        let result = try face.measure()
        #expect(result.skinRegion(.leftCheek)?.isIncluded == false)
        #expect(!result.issues.contains(.unevenLighting))
    }

    /// The lip check doesn't depend on the skin: a dark, greyish lip is kept on the deepest skin too.
    @Test(arguments: skinDepths)
    func darkGreyishLipsAreMeasuredOnAnySkin(skin: RGB) throws {
        var face = SyntheticFace()
        face.skin = skin
        face.upperLip = RGB(48, 37, 36)
        face.lowerLip = RGB(48, 37, 36)
        let result = try face.measure()
        expectClose(result.lips?.upper.lab, face.upperLip.lab, "skin \(skin)")
        #expect(!result.issues.contains(.lipsNotMeasurable))
    }

    @Test func paleLipsOnRuddySkinAreMeasured() throws {
        var face = SyntheticFace()
        face.skin = RGB(hex: LabColor(l: 50, a: 25, b: 25).hex)
        face.upperLip = RGB(hex: LabColor(l: 62, a: 7, b: 8).hex)
        face.lowerLip = face.upperLip
        expectClose(try face.measure().lips?.lower.lab, face.lowerLip.lab)
    }

    @Test func lipsAreMeasuredWithoutASkinReading() throws {
        let face = SyntheticFace()
        let result = try face.measure(skinMask: face.mask { _ in false })
        #expect(result.skin == nil && result.issues.contains(.skinNotMeasurable))
        expectClose(result.lips?.lower.lab, face.lowerLip.lab)
    }

    @Test(arguments: skinDepths)
    func teethFillingTheLowerLipBandAreNotReportedAsLip(skin: RGB) throws {
        var face = SyntheticFace()
        face.skin = skin
        face.teethOverLowerLip = true
        let result = try face.measure()
        #expect(result.lips == nil, "skin \(skin): \(String(describing: result.lips?.lower.lab))")
        #expect(result.issues.contains(.lipsNotMeasurable))
        face.teethOverLowerLip = false
        expectClose(try face.measure().lips?.lower.lab, face.lowerLip.lab)
    }

    @Test(arguments: skinDepths)
    func hairOverACheekIsNotUnevenLighting(skin: RGB) throws {
        var face = SyntheticFace()
        face.skin = skin
        face.leftCheek = RGB(hex: "#2B2220")
        let result = try face.measure()
        #expect(result.skinRegion(.leftCheek)?.isIncluded == false)
        #expect(!result.issues.contains(.unevenLighting), "skin \(skin)")
    }

    @Test func eyeWhitesRevealColorCastAndUnderexposure() throws {
        var face = SyntheticFace()
        face.sclera = RGB(hex: "#EBD69E")
        #expect(try face.measure().issues == [.colorCast])
        face.sclera = RGB(hex: "#5E5B57")
        face.iris = RGB(hex: "#2E1E16")
        #expect(try face.measure().issues == [.underexposed])
    }

    @Test func clippedSkinIsReported() throws {
        var face = SyntheticFace()
        face.leftCheek = RGB(255, 255, 255)
        var result = try face.measure()
        #expect(result.issues.contains(.clippedHighlights))
        #expect(result.skinRegion(.leftCheek)?.reading == nil)
        #expect(result.skinRegion(.leftCheek)?.isIncluded == false)
        face.leftCheek = RGB(2, 1, 0)
        result = try face.measure()
        #expect(result.issues.contains(.clippedShadows))
    }

    // MARK: Eyes

    @Test func closedEyesAreNotMeasured() throws {
        var face = SyntheticFace()
        face.eyeHalfHeight = 0.02
        let result = try face.measure()
        #expect(result.eyes == nil && result.eyeWhite == nil)
        #expect(result.issues.contains(.eyesNotMeasurable))
    }

    @Test(arguments: [RGB(hex: "#1C1C1E"), RGB(255, 255, 255)])
    func sunglassesAndGlareAreNotMeasured(over: RGB) throws {
        var face = SyntheticFace()
        face.eyeOverride = over
        let result = try face.measure()
        #expect(result.eyes == nil)
        #expect(result.issues.contains(.eyesNotMeasurable))
    }

    // MARK: Lips

    @Test func coveredLipsAreNotMeasured() throws {
        var face = SyntheticFace()
        face.upperLip = RGB(255, 255, 255)
        face.lowerLip = RGB(255, 255, 255)
        let result = try face.measure()
        #expect(result.lips == nil)
        #expect(result.issues.contains(.lipsNotMeasurable))
    }

    // MARK: Hair

    @Test func baldOrShadedScalpGivesNoHair() throws {
        var face = SyntheticFace()
        face.hair = face.skin
        #expect(try face.measure().hair == nil)
        face.hair = face.skin.lit(by: 0.4)
        #expect(try face.measure().hair == nil, "skin in shadow is not hair")
    }

    /// A bald scalp facing away from the light, from one to almost three stops darker than the face.
    @Test(arguments: hairSkins, [0.4, 0.25, 0.15])
    func shadedBaldScalpGivesNoHairOnAnySkin(skin: String, light: Double) throws {
        var face = SyntheticFace()
        face.skin = RGB(hex: skin)
        face.hair = face.skin.lit(by: light)
        let hair = try face.measure().hair
        #expect(hair == nil, "skin \(skin) scalp at \(light): \(String(describing: hair?.color.lab))")
    }

    @Test func stubbleOnAShavedScalpGivesNoHair() throws {
        var face = SyntheticFace()
        face.hair = RGB(hex: "#141110")
        face.stubble = true
        #expect(try face.measure().hair == nil)
        face.stubble = false
        expectClose(try face.measure().hair?.color.lab, face.hair.lab)
    }

    static let hairSkins = ["#3B2219", "#4A2C20", "#5A3A2C", "#6E4630", "#B07A5C", "#E8C2AE"]
    static let hairColors = ["black": "#141110", "dark brown": "#2B2220", "brown": "#3B2A20",
                              "blonde": "#C8A56A", "grey": "#9E9C99", "auburn": "#8A3B22"]
    /// Skin/hair pairs that give no reading. Each hair here is, chromatically, that skin's own colour in
    /// less light (within 20° of its hue and not clearly more neutral), so it can't be told from a
    /// shaded scalp. That includes brown and dark-brown hair on fair skin and auburn on every skin.
    static let hairNotFound: Set<String> = [
        "#5A3A2C brown", "#B07A5C brown", "#E8C2AE brown", "#E8C2AE dark brown",
        "#3B2219 auburn", "#4A2C20 auburn", "#5A3A2C auburn", "#6E4630 auburn", "#B07A5C auburn", "#E8C2AE auburn",
    ]

    @Test(arguments: hairSkins, hairColors.keys.sorted())
    func hairFoundOrNotAcrossSkinDepths(skin: String, hair: String) throws {
        var face = SyntheticFace()
        face.skin = RGB(hex: skin)
        face.hair = RGB(hex: Self.hairColors[hair]!)
        let found = try face.measure().hair
        if Self.hairNotFound.contains("\(skin) \(hair)") {
            #expect(found == nil, "\(hair) hair on \(skin) skin")
        } else {
            expectClose(found?.color.lab, face.hair.lab, "\(hair) hair on \(skin) skin")
        }
    }

    @Test func noPersonMaskMeansNoHairGuess() throws {
        #expect(try SyntheticFace().measure(withPersonMask: false).hair == nil)
    }

    @Test func suppliedHairMaskIsPreferred() throws {
        var face = SyntheticFace()
        face.hair = face.skin.lit(by: 0.6)   // the heuristic alone would say "no hair"
        let result = try face.measure(withPersonMask: false, hairMask: face.mask(face.isHair))
        #expect(result.hair?.source == .suppliedMask)
        expectClose(result.hair?.color.lab, face.hair.lab)
        let empty = try face.measure(hairMask: face.mask { _ in false })
        #expect(empty.hair == nil)
    }

    @Test func suppliedSkinMaskLimitsSkinSampling() throws {
        var face = SyntheticFace()
        face.forehead = RGB(hex: "#B07A5C")
        let skinMask = face.mask { $0.y > -0.3 }   // forehead not skin according to the mask
        let result = try face.measure(skinMask: skinMask)
        #expect(result.skinRegion(.forehead)?.reading == nil)
        #expect(result.skinRegion(.leftCheek)?.reading != nil)
    }

    // MARK: Photos without colour

    @Test(arguments: skinDepths)
    func blackAndWhitePhotoReportsNoColor(skin: RGB) throws {
        var face = SyntheticFace()
        face.skin = skin
        let result = try FaceScanner().measure(
            bitmap: face.bitmap.greyscale, face: face.detected(), personMask: face.personMask, hairMask: nil, skinMask: nil
        )
        #expect(result.skin == nil && result.lips == nil && result.eyes == nil && result.eyeWhite == nil && result.hair == nil,
                "skin \(skin)")
        #expect(result.issues.contains(.noColor) && result.issues.contains(.skinNotMeasurable), "skin \(skin): \(result.issues)")
    }

    /// Very pale skin under a cool light (linear red ×0.8, blue ×1.2) comes out almost grey, but the
    /// lips keep their colour: the photo isn't black and white, the light is tinted.
    @Test(arguments: [
        (RGB(hex: "#F2D6C9"), nil as RGB?),
        (RGB(hex: LabColor(l: 75, a: 7, b: 10).hex), nil),
        (RGB(hex: LabColor(l: 75, a: 7, b: 10).hex), RGB(hex: LabColor(l: 62, a: 7, b: 8).hex)),
    ])
    func paleSkinUnderACoolCastIsALightingProblem(skin: RGB, lips: RGB?) throws {
        var face = SyntheticFace()
        face.skin = skin
        if let lips { face.upperLip = lips; face.lowerLip = lips }
        let bitmap = face.bitmap.lit(red: 0.8, blue: 1.2)
        let castSkin = bitmap.pixel(Int(face.toImage(-0.6, 0.5).x), Int(face.toImage(-0.6, 0.5).y)).lab
        #expect(RobustStatistics.saturation(castSkin) < FaceScanConfiguration().minSkinSaturation,
                "the cast must push this skin under the floor for the test to mean anything")
        let result = try FaceScanner().measure(
            bitmap: bitmap, face: face.detected(), personMask: face.personMask, hairMask: nil, skinMask: nil
        )
        #expect(!result.issues.contains(.noColor), "\(result.issues)")
        #expect(result.issues.contains(.colorCast) && result.issues.contains(.skinNotMeasurable), "\(result.issues)")
        #expect(result.skin == nil)
        #expect(result.eyes != nil && result.eyeWhite != nil)
    }

    @Test func blackAndWhitePhotoWithAnEmptySkinMaskStillReportsNoColor() throws {
        let face = SyntheticFace()
        let result = try FaceScanner().measure(
            bitmap: face.bitmap.greyscale, face: face.detected(), personMask: nil,
            hairMask: face.mask(face.isHair), skinMask: face.mask { _ in false }
        )
        #expect(result.issues.contains(.noColor), "\(result.issues)")
        #expect(result.hair == nil && result.eyes == nil && result.eyeWhite == nil && result.lips == nil)
    }

    @Test(arguments: [
        // skin, lips, expected
        (LabColor(l: 60, a: 0, b: 0) as LabColor?, [LabColor(l: 50, a: 0, b: 0)], FaceScanner.ColorEvidence.absent),
        (LabColor(l: 80, a: 1, b: 1), [LabColor(l: 60, a: 20, b: 10)], .greySkinUnderTintedLight),
        (LabColor(l: 60, a: 15, b: 18), [LabColor(l: 50, a: 0, b: 0)], .present),
        (nil, [LabColor(l: 50, a: 0, b: 0)], .absent),
        (nil, [LabColor(l: 50, a: 20, b: 10)], .present),
        (LabColor(l: 60, a: 0, b: 0), [], .absent),
        (LabColor(l: 60, a: 15, b: 18), [], .present),
        (nil, [], .present),
        (LabColor(l: 60, a: 0, b: 0), [LabColor(l: 50, a: 0, b: 0), LabColor(l: 55, a: 18, b: 8)], .greySkinUnderTintedLight),
    ])
    func colorEvidenceDecisions(skin: LabColor?, lips: [LabColor], expected: FaceScanner.ColorEvidence) {
        #expect(FaceScanner.colorEvidence(skin: skin, lips: lips, configuration: .init()) == expected)
    }

    @Test(arguments: [LabColor(l: 18, a: 4, b: 5), LabColor(l: 12, a: 2.5, b: 2.5)])
    func lowChromaVeryDeepSkinIsStillMeasured(skin: LabColor) throws {
        var face = SyntheticFace()
        face.skin = RGB(hex: skin.hex)
        let result = try face.measure()
        #expect(result.skin != nil, "C*/(L*+16) \(RobustStatistics.saturation(face.skin.lab))")
        #expect(!result.issues.contains(.noColor))
    }

    @Test func greySkinCanNotBeComparedForShadow() {
        #expect(FaceScanner.shadingComparison(LabColor(l: 30, a: 4, b: 3), against: LabColor(l: 60, a: 0, b: 0)) == nil)
        #expect(!FaceScanner.isDistinctFromSkin(LabColor(l: 20, a: 0, b: 0), skin: LabColor(l: 60, a: 0, b: 0), configuration: .init()))
        #expect(!FaceScanner.couldBeInShadow(LabColor(l: 20, a: 0, b: 0), of: LabColor(l: 60, a: 0, b: 0), configuration: .init()))
    }

    @Test func issuesFromBeforeNoColorStillDecode() throws {
        let old = try JSONDecoder().decode([QualityIssue].self, from: Data(#"["multipleFaces","lipsNotMeasurable","colorCast"]"#.utf8))
        #expect(old == [.multipleFaces, .lipsNotMeasurable, .colorCast])
        #expect(String(decoding: try JSONEncoder().encode([QualityIssue.noColor]), as: UTF8.self) == #"["noColor"]"#)
    }

    // MARK: Face-level issues

    @Test func faceCountPoseAndSize() throws {
        let face = SyntheticFace()
        #expect(try face.measure(face: face.detected(faceCount: 2)).issues == [.multipleFaces])
        #expect(try face.measure(face: face.detected(yaw: 30)).issues == [.headTurned])
        #expect(try face.measure(face: face.detected(pitch: -25)).issues == [.headTurned])
        #expect(try face.measure(face: face.detected(yaw: nil, pitch: nil)).issues == [])
        var small = SyntheticFace()
        small.interPupilDistance = 60
        #expect(try small.measure().issues.contains(.faceTooSmall))
    }

    @Test func coincidentPupilsAreRejected() throws {
        let face = SyntheticFace()
        var detected = face.detected()
        detected.landmarks.rightPupil = detected.landmarks.leftPupil
        #expect(throws: FaceScanError.faceLandmarksUnavailable) { try face.measure(face: detected) }
    }
}
