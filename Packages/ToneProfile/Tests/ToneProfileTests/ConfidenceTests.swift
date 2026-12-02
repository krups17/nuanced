import FaceScan
import Foundation
import Testing
import ToneProfile

struct ConfidenceTests {
    let profiler = ToneProfiler()
    var config: ToneProfileConfiguration { profiler.configuration }

    var warmSkin: LabColor { get throws { scaled(try config.typicalSkin(atLightness: 70), b: 1.35) } }
    let hair = LabColor(l: 12, a: 2, b: 3)
    let iris = LabColor(l: 15, a: 5, b: 6)

    func profile(
        _ skin: LabColor, hair: LabColor? = nil, iris: LabColor? = nil, lightingChecked: Bool? = true,
        issues: [QualityIssue] = [], source: ToneProfileInput.Source = .photo
    ) throws -> PersonalColorProfile {
        try profiler.profile(ToneProfileInput(
            skin: skin, iris: iris, hair: hair, lightingChecked: lightingChecked, issues: issues, source: source
        ))
    }

    @Test func colourCastLowersConfidenceAndSaysSo() throws {
        let clean = try profile(warmSkin, hair: hair, iris: iris)
        let cast = try profile(warmSkin, hair: hair, iris: iris, issues: [.colorCast])

        #expect(clean.confidence.color.level == .high && clean.undertone.isStated)
        #expect(clean.summary.contains("warm, golden undertone"), "\(clean.summary)")

        #expect(cast.confidence.color.value < clean.confidence.color.value)
        #expect(cast.confidence.color.level == .low && cast.confidence.photoQuality.level == .low)
        #expect(cast.caveats.contains(.colorCast) && !cast.undertone.isStated)
        #expect(cast.summary == "Medium-deep skin; undertone unclear because the photo has a colour cast; high contrast with "
            + "your hair and eyes. The depth is an estimate from this photo; please confirm it.")
    }

    @Test func depthFromAPhotoIsAnEstimate() throws {
        let photo = try profile(warmSkin, hair: hair, iris: iris)
        #expect(photo.confidence.depth.value <= config.photoDepthConfidenceCap)
        #expect(photo.confidence.depth.level == .low)
        #expect(photo.confidence.photoQuality.level == .high, "the cap isn't about photo quality")
        #expect(photo.summary.hasSuffix("The depth and undertone are estimates from this photo; please confirm them."))

        let calibrated = try profile(warmSkin, hair: hair, iris: iris, source: .calibrated)
        #expect(calibrated.confidence.depth.level == .high)
        #expect(!calibrated.summary.contains("estimate"))

        let darkUneven = try profile(warmSkin, issues: [.underexposed, .unevenLighting], source: .calibrated)
        #expect(darkUneven.summary.hasPrefix("Medium-deep skin (depth uncertain)"), "\(darkUneven.summary)")
    }

    @Test func unevenLightingLowersDepthAndColourConfidence() throws {
        let clean = try profile(warmSkin, source: .calibrated)
        let uneven = try profile(warmSkin, issues: [.unevenLighting], source: .calibrated)
        #expect(uneven.confidence.depth.value < clean.confidence.depth.value)
        #expect(uneven.confidence.color.value < clean.confidence.color.value)
        #expect(uneven.caveats.contains(.unevenLighting))
    }

    @Test func photoLightingIsUncheckedUnlessReportedChecked() throws {
        let checked = try profile(warmSkin, lightingChecked: true)
        let unreported = try profile(warmSkin, lightingChecked: nil)
        let unchecked = try profile(warmSkin, lightingChecked: false)
        #expect(!checked.caveats.contains(.lightingNotChecked) && checked.confidence.color.level == .high)
        #expect(unreported == unchecked)
        #expect(unchecked.caveats.contains(.lightingNotChecked))
        #expect(unchecked.confidence.color.level == .medium && unchecked.undertone.isStated)
        #expect(unchecked.confidence.photoQuality.value < checked.confidence.photoQuality.value)

        // Calibrated input has no photo lighting to check.
        let calibrated = try profile(warmSkin, lightingChecked: nil, source: .calibrated)
        #expect(!calibrated.caveats.contains(.lightingNotChecked) && calibrated.confidence.color.level == .high)
    }

    /// Unchecked lighting plus any one other reported issue: the undertone isn't stated.
    @Test(arguments: QualityIssue.allCases.filter { ToneProfileConfiguration().issuePenalties[$0] != nil })
    func uncheckedLightingAndAnyIssueLeaveTheUndertoneUnstated(issue: QualityIssue) throws {
        #expect(try profile(warmSkin, issues: [issue]).undertone.isStated == (issue != .colorCast && issue != .noColor))
        let both = try profile(warmSkin, lightingChecked: false, issues: [issue])
        #expect(both.confidence.color.level == .low && !both.undertone.isStated)
        #expect(both.summary.contains("undertone unclear"), "\(both.summary)")
    }

    @Test func missingHairAndEyesLeaveContrastAbsent() throws {
        let p = try profile(warmSkin)
        #expect(p.contrast == nil && p.confidence.contrast == nil)
        #expect(p.caveats.contains(.hairNotMeasured) && p.caveats.contains(.eyesNotMeasured))
        #expect(!p.summary.contains("contrast"), "\(p.summary)")
    }

    @Test func contrastUsesOnlyWhatWasMeasured() throws {
        let hairOnly = try profile(warmSkin, hair: hair)
        let eyesOnly = try profile(warmSkin, iris: iris)
        #expect(hairOnly.contrast?.skinToHair != nil && hairOnly.contrast?.skinToEyes == nil)
        #expect(eyesOnly.contrast?.skinToEyes != nil && eyesOnly.contrast?.skinToHair == nil)
        #expect(hairOnly.summary.contains("contrast with your hair."), "\(hairOnly.summary)")
        #expect(eyesOnly.summary.contains("contrast with your eyes."), "\(eyesOnly.summary)")

        let both = try profile(warmSkin, hair: hair, iris: iris)
        #expect(try #require(both.confidence.contrast).value > (try #require(eyesOnly.confidence.contrast)).value)
    }

    @Test func contrastIsTheSameInABrighterOrDarkerPhoto() throws {
        let skin = LabColor(l: 45, a: 12, b: 17), hair = LabColor(l: 15, a: 2, b: 4)
        let normal = try #require(try profile(skin, hair: hair).contrast)
        let darker = try #require(try profile(exposed(skin, by: 0.6), hair: exposed(hair, by: 0.6)).contrast)
        #expect(abs(normal.ratio - darker.ratio) < 1e-9)
    }

    @Test func contrastLevelsFollowHowFarApartSkinAndHairAre() throws {
        let light = LabColor(l: 80, a: 12, b: 13)
        #expect(try profile(light, hair: LabColor(l: 62, a: 4, b: 20)).contrast?.level == .low)
        #expect(try profile(light, hair: LabColor(l: 40, a: 6, b: 14)).contrast?.level == .medium)
        #expect(try profile(light, hair: LabColor(l: 6, a: 1, b: 1)).contrast?.level == .high)
    }

    /// Washed out is judged against typical saturation at the same L*, so it means the same at L* 22 as at
    /// L* 85; when it applies, undertone and redness aren't stated.
    @Test(arguments: [22.0, 40, 60, 85])
    func washedOutIsRelativeToLightness(lightness l: Double) throws {
        let typical = try config.typicalSkin(atLightness: l)
        let washedOut = try profile(scaled(typical, a: 0.4, b: 0.4))
        let soft = try profile(scaled(typical, a: 0.7, b: 0.7))
        #expect(washedOut.caveats.contains(.washedOut) && !soft.caveats.contains(.washedOut))
        #expect(washedOut.confidence.color.level == .low && !washedOut.undertone.isStated && washedOut.oliveLean == .none)
        #expect(washedOut.summary.contains("undertone unclear because the photo's colours look washed out"), "\(washedOut.summary)")
        for word in ["warm", "cool", "neutral", "olive", "rosy", "colouring"] {
            #expect(!washedOut.summary.contains(word), "\(washedOut.summary)")
        }
    }

    @Test func noColourIssueOnDirectInputIsTreatedAsWashedOut() throws {
        let p = try profile(warmSkin, issues: [.noColor])
        #expect(p.caveats.contains(.washedOut) && !p.undertone.isStated)
    }

    @Test func partialSkinIsFlagged() throws {
        let partial = try profiler.profile(ToneProfileInput(skin: warmSkin, skinRegionCoverage: 0.5, lightingChecked: true))
        #expect(partial.caveats.contains(.partialSkin))
        #expect(partial.confidence.photoQuality.value < 1 && partial.confidence.color.value < 1)
    }

    @Test func skinBeyondTheReferenceIsFlaggedWithoutBlamingThePhoto() throws {
        let p = try profile(skinColor(lightness: 12, hueDegrees: 55, saturation: 0.25))
        #expect(p.caveats.contains(.outsideReference))
        #expect(abs(p.confidence.color.value - config.outsideReferenceFactor) < 1e-12)
        #expect(p.confidence.photoQuality.value == 1)
        #expect(try !profile(warmSkin).caveats.contains(.outsideReference))
    }

    @Test func badInputIsRejectedNotCrashed() throws {
        for skin in [
            LabColor(l: .nan, a: 10, b: 15), LabColor(l: 50, a: .infinity, b: 15), LabColor(l: 50, a: 10, b: -.nan),
            LabColor(l: 120, a: 10, b: 15), LabColor(l: -5, a: 10, b: 15),
            LabColor(l: 50, a: 1e300, b: 15), LabColor(l: 50, a: 10, b: -200),
        ] {
            #expect(throws: ToneProfileError.self) { try profiler.profile(ToneProfileInput(skin: skin)) }
        }
        #expect(throws: ToneProfileError.self) {
            try profiler.profile(ToneProfileInput(skin: LabColor(l: 50, a: 10, b: 15), hair: LabColor(l: .nan, a: 0, b: 0)))
        }
        #expect(throws: ToneProfileError.self) {
            try profiler.profile(ToneProfileInput(skin: LabColor(l: 50, a: 10, b: 15), skinRegionCoverage: .nan))
        }
        #expect(throws: ToneProfileError.self) { try config.typicalSkin(atLightness: .nan) }
    }
}
