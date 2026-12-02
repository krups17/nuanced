import FaceScan

/// Every tunable number in one place. `Codable` so calibrated values can be saved and shipped; decoding
/// falls back to the default for any key that's missing, so adding a setting doesn't break saved files.
///
/// All defaults are **provisional**: set from colour-science reasoning, not validated against labelled
/// photos (there are none yet). Scores are divided by a unit, so on each axis 1.0 means "clearly".
/// `ToneProfiler` checks the configuration with `validate()` before using it.
public struct ToneProfileConfiguration: Codable, Sendable, Equatable {
    // MARK: Reference model

    /// Provisional. Typical facial skin at each L*, on the scale FaceScan reads from photos. Any order; at
    /// least one; no two at the same L*. See `typicalSkin(atLightness:)` for what these are based on and how
    /// far to trust them.
    public var referenceAnchors: [ReferenceAnchor] = [
        ReferenceAnchor(lightness: 85, hueDegrees: 45, saturation: 0.16),
        ReferenceAnchor(lightness: 75, hueDegrees: 50, saturation: 0.24),
        ReferenceAnchor(lightness: 65, hueDegrees: 54, saturation: 0.30),
        ReferenceAnchor(lightness: 50, hueDegrees: 57, saturation: 0.33),
        ReferenceAnchor(lightness: 35, hueDegrees: 57, saturation: 0.32),
        ReferenceAnchor(lightness: 20, hueDegrees: 57, saturation: 0.28),
    ]

    /// Provisional. Redness or saturation below this fraction of typical is treated as this fraction, so a
    /// photo with a strong cast gives a large score rather than infinity. Must be in 0 (exclusive) ... 1.
    public var componentFloor: Double = 0.05

    // MARK: Depth

    /// Provisional. The L* where each depth step ends and the next deeper one begins: nine values, highest
    /// first, between very fair | fair and extra deep | ultra deep. A reading exactly on a boundary takes the
    /// deeper step.
    ///
    /// Not equal widths. Photo readings bunch at the light end (FaceScan's fixtures described as fair to
    /// medium-deep all read between L* 69 and 82), so the steps there are 3–5 L* wide. Below L* 44 come very
    /// deep, extra deep (each 7.5 L* wide) and the open-ended ultra deep, whose score keeps moving down to
    /// `depthScaleDeepest`. The two steps in between (L* 44–71) are the widest and the least evidenced: the
    /// only fixture there, described as deep, reads 47.8. All of this is placement by eye against six photos
    /// and one person's descriptions of them.
    ///
    /// The narrow light-end steps cost stability: a few L* of exposure difference between two photos of the
    /// same person can move a light reading one or two steps, where it would move a deep reading at most one.
    /// That's another reason depth is offered for confirmation rather than asserted.
    public var depthBoundaries: [Double] = [86, 80.5, 77.5, 74.5, 71, 58, 44, 36.5, 29]
    /// Provisional. L* at which the continuous depth score is 0 (very fair end). Must be above the first boundary.
    public var depthScaleLightest: Double = 92
    /// Provisional. L* at which the depth score reaches 10, so it keeps moving through the open-ended ultra
    /// deep step. Must be below the last boundary.
    public var depthScaleDeepest: Double = 10

    // MARK: Undertone, redness, chroma

    /// Provisional. Hue shift from typical, in degrees, worth one undertone unit. Must be positive.
    public var undertoneUnitDegrees: Double = 7
    /// Provisional. Log ratio worth one redness unit: 0.25 is about 28% more red (rosy) or 22% less (olive)
    /// than typical at that L*. Must be positive.
    public var rednessUnit: Double = 0.25
    /// Provisional. Log ratio worth one chroma unit: 0.25 is about 28% more (or 22% less) saturated than
    /// typical. Must be positive.
    public var chromaUnit: Double = 0.25
    /// Provisional. A score of at least this size (either sign) reads "slight": neutral-warm, slightly olive,
    /// slightly muted. Below it: neutral, balanced, neither muted nor clear. Must be below `clearScore`.
    public var slightScore: Double = 0.4
    /// Provisional. A score of at least this size reads clearly warm or cool, olive or rosy, muted or clear.
    public var clearScore: Double = 1.0

    // MARK: Contrast

    /// Provisional. Contrast is the ratio of (L* + 16) between skin and a feature, lighter over darker.
    /// At or above this it reads medium. Must be at least 1.
    public var contrastMediumRatio: Double = 1.5
    /// Provisional. At or above this it reads high. Must be above `contrastMediumRatio`.
    public var contrastHighRatio: Double = 2.3
    /// Provisional. Hair counts for more than the eyes because it covers far more of what is seen.
    /// Both weights must be in 0 (exclusive) ... 10; only their ratio matters.
    public var contrastHairWeight: Double = 2
    public var contrastEyeWeight: Double = 1

    // MARK: Lips

    /// Provisional. (skin L* + 16) / (lower lip L* + 16) below this reads lighter than skin. The four lip
    /// depth ratios must be positive and increasing.
    public var lipLighterRatio: Double = 0.93
    /// Provisional. At or above this, slightly deeper than skin; below it (down to `lipLighterRatio`), about the same.
    public var lipSlightlyDeeperRatio: Double = 1.08
    /// Provisional. At or above this, deeper.
    public var lipDeeperRatio: Double = 1.2
    /// Provisional. At or above this, much deeper.
    public var lipMuchDeeperRatio: Double = 1.4
    /// Provisional. Lower-lip hue minus skin hue (degrees) at or below this reads redder than skin. The three
    /// lip hue shifts must be increasing: much redder < redder < browner.
    public var lipRedderHueShift: Double = -8
    /// Provisional. At or below this, much redder.
    public var lipMuchRedderHueShift: Double = -20
    /// Provisional. At or above this, browner than skin.
    public var lipBrownerHueShift: Double = 8

    // MARK: Confidence (every factor must be in 0...1)

    /// Provisional. How much each FaceScan quality issue scales each confidence (1 = no effect).
    /// Issues not listed here don't change confidence; the "not measurable" ones show up as missing readings.
    public var issuePenalties: [QualityIssue: ConfidenceFactors] = [
        .noColor: ConfidenceFactors(depth: 1, color: 0.4, contrast: 1),
        .colorCast: ConfidenceFactors(depth: 0.9, color: 0.35, contrast: 1),
        .unevenLighting: ConfidenceFactors(depth: 0.7, color: 0.75, contrast: 0.9),
        .underexposed: ConfidenceFactors(depth: 0.5, color: 0.75, contrast: 0.85),
        .clippedHighlights: ConfidenceFactors(depth: 0.75, color: 0.8, contrast: 0.9),
        .clippedShadows: ConfidenceFactors(depth: 0.8, color: 0.85, contrast: 0.9),
        .headTurned: ConfidenceFactors(depth: 0.85, color: 0.85, contrast: 0.9),
        .faceTooSmall: ConfidenceFactors(depth: 0.9, color: 0.8, contrast: 0.8),
        .multipleFaces: ConfidenceFactors(depth: 0.8, color: 0.8, contrast: 0.8),
    ]
    /// Provisional. Applied when a photo's lighting couldn't be checked for a colour cast or underexposure.
    /// Colour 0.5 leaves the undertone stated (medium) on its own, and any issue above (the mildest is 0.85)
    /// takes it below `mediumConfidence`, so it isn't stated.
    public var uncheckedLightingFactors = ConfidenceFactors(depth: 0.8, color: 0.5, contrast: 1)
    /// Provisional. Skin less saturated than this fraction of typical at its L* reads as a washed-out photo:
    /// undertone and redness aren't stated. Relative, so it means the same at every depth. Must be in
    /// 0 (exclusive) ... 1.
    public var minSaturationRatio: Double = 0.5
    /// Provisional. Colour confidence factor for a washed-out photo.
    public var washedOutFactor: Double = 0.4
    /// Provisional. Colour confidence factor when skin L* is beyond the reference anchors. A limit of the
    /// model, so it doesn't count against `photoQuality`.
    public var outsideReferenceFactor: Double = 0.8
    /// Provisional. Below this fraction of FaceScan's skin regions in the combined reading, the skin
    /// reading comes from only part of the face.
    public var minSkinRegionCoverage: Double = 0.75
    /// Provisional. Depth and colour confidence factor when skin coverage is below `minSkinRegionCoverage`.
    public var partialSkinFactor: Double = 0.8
    /// Provisional. Contrast confidence factor when the hair colour was estimated rather than masked.
    public var estimatedHairFactor: Double = 0.85
    /// Provisional. Contrast confidence factor when only one of hair and eyes was measured.
    public var singleFeatureContrastFactor: Double = 0.8
    /// Provisional. Depth confidence from an ordinary photo never exceeds this, because the depth scale
    /// isn't calibrated: keep it below `mediumConfidence` until it is.
    public var photoDepthConfidenceCap: Double = 0.4
    /// Provisional. Confidence at or above this is high. Must be at most 1 and above `mediumConfidence`.
    public var highConfidence: Double = 0.75
    /// Provisional. Confidence at or above this (and below `highConfidence`) is medium; below it, low.
    /// Must be at least 0.
    public var mediumConfidence: Double = 0.45

    public init() {}

    public init(from decoder: any Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func read<T: Decodable>(_ key: CodingKeys, into value: inout T) throws {
            if let decoded = try c.decodeIfPresent(T.self, forKey: key) { value = decoded }
        }
        try read(.referenceAnchors, into: &referenceAnchors)
        try read(.componentFloor, into: &componentFloor)
        try read(.depthBoundaries, into: &depthBoundaries)
        try read(.depthScaleLightest, into: &depthScaleLightest)
        try read(.depthScaleDeepest, into: &depthScaleDeepest)
        try read(.undertoneUnitDegrees, into: &undertoneUnitDegrees)
        try read(.rednessUnit, into: &rednessUnit)
        try read(.chromaUnit, into: &chromaUnit)
        try read(.slightScore, into: &slightScore)
        try read(.clearScore, into: &clearScore)
        try read(.contrastMediumRatio, into: &contrastMediumRatio)
        try read(.contrastHighRatio, into: &contrastHighRatio)
        try read(.contrastHairWeight, into: &contrastHairWeight)
        try read(.contrastEyeWeight, into: &contrastEyeWeight)
        try read(.lipLighterRatio, into: &lipLighterRatio)
        try read(.lipSlightlyDeeperRatio, into: &lipSlightlyDeeperRatio)
        try read(.lipDeeperRatio, into: &lipDeeperRatio)
        try read(.lipMuchDeeperRatio, into: &lipMuchDeeperRatio)
        try read(.lipRedderHueShift, into: &lipRedderHueShift)
        try read(.lipMuchRedderHueShift, into: &lipMuchRedderHueShift)
        try read(.lipBrownerHueShift, into: &lipBrownerHueShift)
        try read(.issuePenalties, into: &issuePenalties)
        try read(.uncheckedLightingFactors, into: &uncheckedLightingFactors)
        try read(.minSaturationRatio, into: &minSaturationRatio)
        try read(.washedOutFactor, into: &washedOutFactor)
        try read(.outsideReferenceFactor, into: &outsideReferenceFactor)
        try read(.minSkinRegionCoverage, into: &minSkinRegionCoverage)
        try read(.partialSkinFactor, into: &partialSkinFactor)
        try read(.estimatedHairFactor, into: &estimatedHairFactor)
        try read(.singleFeatureContrastFactor, into: &singleFeatureContrastFactor)
        try read(.photoDepthConfidenceCap, into: &photoDepthConfidenceCap)
        try read(.highConfidence, into: &highConfidence)
        try read(.mediumConfidence, into: &mediumConfidence)
    }

    /// Checks every value for range and order.
    /// - Throws: `ToneProfileError.invalidConfiguration` naming the first bad value.
    public func validate() throws {
        _ = try ReferenceCurve(referenceAnchors)
        func require(_ ok: Bool, _ what: String) throws {
            if !ok { throw ToneProfileError.invalidConfiguration(what) }
        }
        func isFraction(_ v: Double) -> Bool { v >= 0 && v <= 1 }
        func isIncreasing(_ values: [Double]) -> Bool {
            values.allSatisfy(\.isFinite) && zip(values, values.dropFirst()).allSatisfy { $0 < $1 }
        }

        try require(componentFloor > 0 && componentFloor <= 1, "componentFloor must be in 0 (exclusive) ... 1")

        try require(depthBoundaries.count == PersonalColorProfile.DepthLevel.allCases.count - 1,
                    "depthBoundaries must have \(PersonalColorProfile.DepthLevel.allCases.count - 1) values")
        try require(isIncreasing(([depthScaleLightest] + depthBoundaries + [depthScaleDeepest]).reversed()),
                    "depthScaleLightest, depthBoundaries and depthScaleDeepest must be finite and strictly decreasing")

        for (name, unit) in [("undertoneUnitDegrees", undertoneUnitDegrees), ("rednessUnit", rednessUnit), ("chromaUnit", chromaUnit)] {
            try require(unit.isFinite && unit > 0, "\(name) must be positive")
        }
        try require(slightScore > 0 && isIncreasing([slightScore, clearScore]), "slightScore must be positive and below clearScore")

        try require(contrastMediumRatio >= 1 && isIncreasing([contrastMediumRatio, contrastHighRatio]),
                    "contrast ratios must be at least 1 and increasing")
        try require([contrastHairWeight, contrastEyeWeight].allSatisfy { $0 > 0 && $0 <= 10 },
                    "contrast weights must be in 0 (exclusive) ... 10")

        try require(lipLighterRatio > 0 && isIncreasing([lipLighterRatio, lipSlightlyDeeperRatio, lipDeeperRatio, lipMuchDeeperRatio]),
                    "lip depth ratios must be positive and increasing")
        try require(isIncreasing([lipMuchRedderHueShift, lipRedderHueShift, lipBrownerHueShift]),
                    "lip hue shifts must be increasing: much redder, redder, browner")

        let factors = issuePenalties.values.flatMap { [$0.depth, $0.color, $0.contrast] }
            + [uncheckedLightingFactors.depth, uncheckedLightingFactors.color, uncheckedLightingFactors.contrast]
        try require(factors.allSatisfy(isFraction), "every confidence factor must be in 0...1")
        try require(minSaturationRatio > 0 && minSaturationRatio <= 1, "minSaturationRatio must be in 0 (exclusive) ... 1")
        let named: [(String, Double)] = [
            ("washedOutFactor", washedOutFactor),
            ("outsideReferenceFactor", outsideReferenceFactor), ("minSkinRegionCoverage", minSkinRegionCoverage),
            ("partialSkinFactor", partialSkinFactor), ("estimatedHairFactor", estimatedHairFactor),
            ("singleFeatureContrastFactor", singleFeatureContrastFactor), ("photoDepthConfidenceCap", photoDepthConfidenceCap),
        ]
        for (name, value) in named {
            try require(isFraction(value), "\(name) must be in 0...1")
        }
        try require(mediumConfidence >= 0 && highConfidence <= 1 && isIncreasing([mediumConfidence, highConfidence]),
                    "confidence levels must satisfy 0 <= mediumConfidence < highConfidence <= 1")
    }
}

/// Typical skin at one L*, in shading-invariant terms.
public struct ReferenceAnchor: Codable, Sendable, Equatable {
    public var lightness: Double
    /// CIELAB hue angle. Must be strictly between 0 and 90 (skin is always red-yellow).
    public var hueDegrees: Double
    /// C*/(L* + 16). Must be in 0 (exclusive) ... 1; skin reads around 0.15–0.4.
    public var saturation: Double

    public init(lightness: Double, hueDegrees: Double, saturation: Double) {
        self.lightness = lightness
        self.hueDegrees = hueDegrees
        self.saturation = saturation
    }
}

/// Multipliers applied to each confidence (1 = no effect).
public struct ConfidenceFactors: Codable, Sendable, Equatable {
    public var depth: Double
    /// Undertone, redness and chroma.
    public var color: Double
    public var contrast: Double

    public init(depth: Double, color: Double, contrast: Double) {
        self.depth = depth
        self.color = color
        self.contrast = contrast
    }
}
