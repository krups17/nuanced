import FaceScan
import Foundation
import Testing
import ToneProfile

struct ScanMappingTests {
    let profiler = ToneProfiler()

    static func reading(_ lab: LabColor) -> ColorReading {
        ColorReading(lab: lab, hex: lab.hex, sampleCount: 500, spread: 3)
    }

    /// A scan shaped like FaceScan's: eye whites are measured exactly when the irises are.
    static func scan(
        skin: LabColor?,
        includedSkinRegions: Int = 4,
        lips: (upper: LabColor, lower: LabColor, isTwoTone: Bool)? = nil,
        iris: LabColor? = nil,
        hair: (LabColor, HairReading.Source)? = nil,
        issues: [QualityIssue] = []
    ) -> FaceScanResult {
        let regions: [RegionKind] = [.leftCheek, .rightCheek, .forehead, .chin]
        return FaceScanResult(
            imageWidth: 800, imageHeight: 1000,
            face: FaceGeometry(interPupilDistance: 180, rollDegrees: 0, yawDegrees: 0, pitchDegrees: 0),
            skin: skin.map { skin in
                SkinReading(combined: reading(skin), regions: regions.enumerated().map { i, region in
                    SkinRegionReading(region: region, reading: reading(skin), isIncluded: i < includedSkinRegions)
                })
            },
            lips: lips.map {
                LipReading(
                    upper: reading($0.upper), lower: reading($0.lower),
                    difference: LipDifference(upper: $0.upper, lower: $0.lower), isTwoTone: $0.isTwoTone
                )
            },
            eyes: iris.map { EyeReading(iris: reading($0), left: nil, right: nil) },
            hair: hair.map { HairReading(color: reading($0.0), source: $0.1) },
            eyeWhite: iris.map { _ in reading(LabColor(l: 78, a: 1, b: 4)) },
            issues: issues + (iris == nil ? [.eyesNotMeasurable] : []),
            regions: []
        )
    }

    @Test func scanWithoutSkinThrows() {
        let scan = Self.scan(skin: nil, issues: [.skinNotMeasurable])
        #expect(throws: ToneProfileError.skinNotMeasured) { try profiler.profile(scan) }
    }

    @Test func scanReadingsAllReachTheProfile() throws {
        let skin = LabColor(l: 47.8, a: 14.2, b: 19.8)
        let upper = LabColor(l: 32.9, a: 13.6, b: 12.8), lower = LabColor(l: 45, a: 19.1, b: 10.6)
        let iris = LabColor(l: 10, a: 4, b: 4), hair = LabColor(l: 8, a: 1, b: 2)
        let scan = Self.scan(
            skin: skin, includedSkinRegions: 2, lips: (upper, lower, true), iris: iris,
            hair: (hair, .estimate), issues: [.unevenLighting]
        )

        let input = try ToneProfileInput(scan: scan)
        #expect(input == ToneProfileInput(
            skin: skin, lips: LipColors(upper: upper, lower: lower, isTwoTone: true), iris: iris, hair: hair,
            hairIsEstimated: true, skinRegionCoverage: 0.5, lightingChecked: true, issues: [.unevenLighting],
            source: .photo
        ))

        let p = try profiler.profile(scan)
        #expect(p == (try profiler.profile(input)))
        #expect(p.lips?.isTwoTone == true)
        #expect(p.contrast?.skinToHair != nil && p.contrast?.skinToEyes != nil)
        #expect(p.caveats == [.unevenLighting, .partialSkin, .hairEstimated])
    }

    @Test func scanWithoutEyeWhitesSaysTheLightingWasNotChecked() throws {
        let p = try profiler.profile(Self.scan(skin: LabColor(l: 60, a: 15, b: 21), hair: (LabColor(l: 10, a: 1, b: 2), .suppliedMask)))
        #expect(p.caveats.contains(.lightingNotChecked) && p.caveats.contains(.eyesNotMeasured))
        #expect(p.confidence.color.value < 1)
    }

    @Test func twoToneComesFromTheScanNotRecomputed() throws {
        // A pair FaceScan's default rule would call two-tone, reported as not two-tone (e.g. under a
        // different FaceScan configuration): the scan's flag wins.
        let upper = LabColor(l: 32.9, a: 13.6, b: 12.8), lower = LabColor(l: 45, a: 19.1, b: 10.6)
        let scan = Self.scan(skin: LabColor(l: 47.8, a: 14.2, b: 19.8), lips: (upper, lower, false))
        #expect(try profiler.profile(scan).lips?.isTwoTone == false)
    }

    @Test func maskedHairIsNotFlaggedAsEstimated() throws {
        let scan = Self.scan(skin: LabColor(l: 70, a: 15, b: 19), hair: (LabColor(l: 30, a: 5, b: 10), .suppliedMask))
        #expect(try !profiler.profile(scan).caveats.contains(.hairEstimated))
    }

    @Test func profileIsDeterministicAndRoundTripsThroughJSON() throws {
        let scan = Self.scan(
            skin: LabColor(l: 62, a: 13, b: 21), lips: (LabColor(l: 45, a: 20, b: 15), LabColor(l: 52, a: 25, b: 14), false),
            iris: LabColor(l: 12, a: 4, b: 5), hair: (LabColor(l: 9, a: 1, b: 2), .estimate), issues: [.colorCast]
        )
        let p = try profiler.profile(scan)
        #expect(try profiler.profile(scan) == p)
        let decoded = try JSONDecoder().decode(PersonalColorProfile.self, from: JSONEncoder().encode(p))
        #expect(decoded == p)
    }

    @Test func profilesSavedWithTheEarlierUndertoneKeysStillLoad() throws {
        let p = try profiler.profile(ToneProfileInput(skin: LabColor(l: 60, a: 14, b: 20), lightingChecked: true))
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(p)) as? [String: Any])
        var undertone = try #require(json["undertone"] as? [String: Any])
        #expect(undertone["hueScore"] != nil && undertone["score"] == nil)
        undertone["score"] = undertone.removeValue(forKey: "hueScore")
        undertone["label"] = undertone.removeValue(forKey: "hueLabel")
        json["undertone"] = undertone
        let decoded = try JSONDecoder().decode(PersonalColorProfile.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(decoded == p)
    }

    @Test func summaryReadsLikeThis() throws {
        // At L* 49, red down more than yellow: a slightly yellower hue, less red than typical, soft colouring.
        let skin = scaled(try profiler.configuration.typicalSkin(atLightness: 49), a: 0.7, b: 0.8)
        let p = try profiler.profile(ToneProfileInput(skin: skin, hair: LabColor(l: 10, a: 1, b: 2), lightingChecked: true))
        #expect(p.undertone.hueLabel == .neutralWarm && p.undertone.family == .olive)
        #expect(p.summary == "Deep skin with an olive undertone; soft, muted colouring; high contrast with your hair. "
            + "The depth and undertone are estimates from this photo; please confirm them.")
    }

    @Test func blackAndWhiteScanAsksForAColourPhoto() {
        // FaceScan reports no skin colour for these, alongside the issue.
        let scan = Self.scan(skin: nil, issues: [.noColor, .skinNotMeasurable])
        #expect(throws: ToneProfileError.noColor) { try profiler.profile(scan) }
    }
}
