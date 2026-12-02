import FaceScan
import Foundation
import Testing
import ToneProfile

struct ConfigurationTests {
    let skin = LabColor(l: 60, a: 14, b: 20)

    @Test func defaultsAreValid() throws {
        try ToneProfileConfiguration().validate()
    }

    @Test func roundTripsThroughJSON() throws {
        var config = ToneProfileConfiguration()
        config.referenceAnchors[2].hueDegrees = 55.5
        config.issuePenalties[.colorCast] = ConfidenceFactors(depth: 0.8, color: 0.3, contrast: 0.95)
        config.depthBoundaries[6] = 43
        let decoded = try JSONDecoder().decode(ToneProfileConfiguration.self, from: JSONEncoder().encode(config))
        #expect(decoded == config)
        #expect(try ToneProfiler(configuration: decoded).profile(ToneProfileInput(skin: skin))
            == ToneProfiler(configuration: config).profile(ToneProfileInput(skin: skin)))
    }

    static func encodedDefaults() throws -> [String: Any] {
        try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(ToneProfileConfiguration())) as? [String: Any])
    }

    static func decode(_ object: [String: Any]) throws -> ToneProfileConfiguration {
        try JSONDecoder().decode(ToneProfileConfiguration.self, from: JSONSerialization.data(withJSONObject: object))
    }

    @Test func missingKeysFallBackToDefaults() throws {
        #expect(try Self.decode([:]) == ToneProfileConfiguration())
        let all = try Self.encodedDefaults()
        for key in all.keys {
            var partial = all
            partial[key] = nil
            #expect(try Self.decode(partial) == ToneProfileConfiguration(), "without \(key)")
        }
    }

    /// Catches a setting left out of the custom decoder: changing any one key's value must change the result.
    @Test func everyKeyIsDecoded() throws {
        let all = try Self.encodedDefaults()
        #expect(all.count == Mirror(reflecting: ToneProfileConfiguration()).children.count)
        for (key, value) in all {
            guard let nudged = Self.nudgingFirstNumber(in: value) else {
                Issue.record("no number under \(key)")
                continue
            }
            var changed = all
            changed[key] = nudged
            #expect(try Self.decode(changed) != ToneProfileConfiguration(), "\(key) was ignored")
        }
    }

    /// `value` with its first number (depth first) increased by 0.01.
    static func nudgingFirstNumber(in value: Any) -> Any? {
        if let n = value as? NSNumber { return n.doubleValue + 0.01 }
        if var array = value as? [Any] {
            for i in array.indices {
                if let nudged = nudgingFirstNumber(in: array[i]) { array[i] = nudged; return array }
            }
        }
        if var object = value as? [String: Any] {
            for key in object.keys.sorted() {
                if let nudged = nudgingFirstNumber(in: object[key]!) { object[key] = nudged; return object }
            }
        }
        return nil
    }

    static let broken: [(String, @Sendable (inout ToneProfileConfiguration) -> Void)] = [
        ("no anchors", { $0.referenceAnchors = [] }),
        ("anchor hue 90", { $0.referenceAnchors[0].hueDegrees = 90 }),
        ("anchor saturation 0", { $0.referenceAnchors[0].saturation = 0 }),
        ("anchor saturation 2", { $0.referenceAnchors[0].saturation = 2 }),
        ("anchor lightness NaN", { $0.referenceAnchors[0].lightness = .nan }),
        ("two anchors at the same L*", { $0.referenceAnchors[1].lightness = $0.referenceAnchors[0].lightness }),
        ("component floor 0", { $0.componentFloor = 0 }),
        ("eight depth boundaries", { $0.depthBoundaries.removeLast() }),
        ("depth boundaries not decreasing", { $0.depthBoundaries.swapAt(6, 7) }),
        ("depth boundary NaN", { $0.depthBoundaries[3] = .nan }),
        ("scale top below first boundary", { $0.depthScaleLightest = 80 }),
        ("scale bottom above last boundary", { $0.depthScaleDeepest = 30 }),
        ("undertone unit 0", { $0.undertoneUnitDegrees = 0 }),
        ("redness unit negative", { $0.rednessUnit = -0.25 }),
        ("chroma unit NaN", { $0.chromaUnit = .nan }),
        ("slight above clear", { $0.slightScore = 1.5 }),
        ("slight 0", { $0.slightScore = 0 }),
        ("contrast medium below 1", { $0.contrastMediumRatio = 0.9 }),
        ("contrast high below medium", { $0.contrastHighRatio = 1.4 }),
        ("hair weight 0", { $0.contrastHairWeight = 0 }),
        ("eye weight NaN", { $0.contrastEyeWeight = .nan }),
        ("hair weight 1e300", { $0.contrastHairWeight = 1e300 }),
        ("lip ratios out of order", { $0.lipDeeperRatio = 1.5 }),
        ("lip lighter ratio 0", { $0.lipLighterRatio = 0 }),
        ("lip hue shifts out of order", { $0.lipMuchRedderHueShift = -5 }),
        ("issue penalty NaN", { $0.issuePenalties[.colorCast] = ConfidenceFactors(depth: .nan, color: 0.35, contrast: 1) }),
        ("issue penalty above 1", { $0.issuePenalties[.headTurned] = ConfidenceFactors(depth: 1, color: 1.2, contrast: 1) }),
        ("unchecked lighting negative", { $0.uncheckedLightingFactors.color = -0.1 }),
        ("minSaturationRatio 5", { $0.minSaturationRatio = 5 }),
        ("minSaturationRatio 0", { $0.minSaturationRatio = 0 }),
        ("washedOutFactor negative", { $0.washedOutFactor = -0.1 }),
        ("outsideReferenceFactor 2", { $0.outsideReferenceFactor = 2 }),
        ("minSkinRegionCoverage 1.5", { $0.minSkinRegionCoverage = 1.5 }),
        ("partialSkinFactor NaN", { $0.partialSkinFactor = .nan }),
        ("estimatedHairFactor 2", { $0.estimatedHairFactor = 2 }),
        ("singleFeatureContrastFactor negative", { $0.singleFeatureContrastFactor = -1 }),
        ("photoDepthConfidenceCap 2", { $0.photoDepthConfidenceCap = 2 }),
        ("highConfidence 1.5", { $0.highConfidence = 1.5 }),
        ("mediumConfidence -1", { $0.mediumConfidence = -1 }),
        ("medium above high", { $0.mediumConfidence = 0.8 }),
    ]

    @Test(arguments: broken.indices)
    func brokenConfigurationThrowsInsteadOfCrashing(index: Int) throws {
        let (name, breakIt) = Self.broken[index]
        var config = ToneProfileConfiguration()
        breakIt(&config)
        #expect(throws: ToneProfileError.self, "\(name)") { try config.validate() }
        #expect(throws: ToneProfileError.self, "\(name)") {
            try ToneProfiler(configuration: config).profile(ToneProfileInput(skin: skin))
        }
    }

    @Test func typicalSkinWithNoAnchorsThrows() {
        var config = ToneProfileConfiguration()
        config.referenceAnchors = []
        #expect(throws: ToneProfileError.invalidConfiguration("referenceAnchors is empty")) {
            try config.typicalSkin(atLightness: 50)
        }
    }
}
