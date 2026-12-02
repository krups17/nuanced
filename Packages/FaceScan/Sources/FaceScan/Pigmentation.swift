import Foundation

/// Skin under the eyes and around the mouth that reads deeper than the cheeks in this photo.
///
/// Only ever meant to be asked back as a question about the photo ("Is that true in the mirror
/// too?"), never stated. Shadows are the main risk, so a site counts only when every check passes
/// (see the pigmentation section of `FaceScanConfiguration` for what the checks still can't rule out),
/// and an area is reported only when all its sites count. `nil` on a `FaceScanResult` when there was
/// no skin reading. Fields added to these types later must be optional so stored results still decode.
public struct PigmentationReading: Codable, Sendable, Equatable {
    /// At most one per area, in `PigmentationArea` order.
    public var findings: [PigmentationFinding]
    /// Every other site that was looked at, with why it wasn't reported, in `RegionKind` order.
    public var notReported: [PigmentationSite]
    public var lighting: PigmentationLighting

    public init(findings: [PigmentationFinding], notReported: [PigmentationSite], lighting: PigmentationLighting) {
        self.findings = findings
        self.notReported = notReported
        self.lighting = lighting
    }
}

public struct PigmentationLighting: Codable, Sendable, Equatable {
    /// Brighter cheek over darker, in luminance; `nil` when the cheeks couldn't be compared.
    public var cheekLuminanceRatio: Double?
    /// Forehead over the brighter cheek; above 1 the forehead is brighter.
    public var foreheadToCheekLuminanceRatio: Double?
    /// Top third of a cheek over its bottom third, the larger of the two cheeks.
    public var cheekTopToBottomLuminanceRatio: Double?
    /// How this photo renders skin as it gets darker, from the darker cheek against the lighter one.
    public var cheekShadingSlope: PigmentationShadingSlope?
    /// The same from the darkest against the lightest quarter of the cheek pixels.
    public var cheekPixelShadingSlope: PigmentationShadingSlope?

    public init(
        cheekLuminanceRatio: Double?, foreheadToCheekLuminanceRatio: Double?, cheekTopToBottomLuminanceRatio: Double?,
        cheekShadingSlope: PigmentationShadingSlope?, cheekPixelShadingSlope: PigmentationShadingSlope?
    ) {
        self.cheekLuminanceRatio = cheekLuminanceRatio
        self.foreheadToCheekLuminanceRatio = foreheadToCheekLuminanceRatio
        self.cheekTopToBottomLuminanceRatio = cheekTopToBottomLuminanceRatio
        self.cheekShadingSlope = cheekShadingSlope
        self.cheekPixelShadingSlope = cheekPixelShadingSlope
    }
}

/// The colour shift of darker skin against lighter skin in one photo, per natural-log unit of their
/// luminance ratio: what a plain shadow looks like there.
public struct PigmentationShadingSlope: Codable, Sendable, Equatable {
    /// Change in a*/(L*+16).
    public var rednessPerLogRatio: Double
    /// Change in b*/(L*+16).
    public var yellownessPerLogRatio: Double
    /// The luminance ratio it was measured over.
    public var luminanceRatio: Double

    public init(rednessPerLogRatio: Double, yellownessPerLogRatio: Double, luminanceRatio: Double) {
        self.rednessPerLogRatio = rednessPerLogRatio
        self.yellownessPerLogRatio = yellownessPerLogRatio
        self.luminanceRatio = luminanceRatio
    }
}

public enum PigmentationArea: String, Codable, Sendable, CaseIterable {
    case underEyes, aroundMouth
}

/// Which way the colour leans beyond what shading explains. Not reported unless
/// `FaceScanConfiguration.pigmentationReportsLean` is on.
public enum PigmentationLean: String, Codable, Sendable, CaseIterable {
    case brown, red
}

public enum PigmentationConfidence: String, Codable, Sendable, CaseIterable {
    case moderate, high
}

public enum PigmentationWithheldReason: String, Codable, Sendable, CaseIterable {
    // Whole photo
    /// The photo has a quality issue that makes the comparison unreliable.
    case photoQuality
    /// The head is turned or tilted up or down too far, or Vision gave no pose.
    case headTurned
    /// Too few pixels across the face (`pigmentationMinInterPupilDistance`).
    case faceTooSmall
    /// The light couldn't be checked: a cheek or the forehead is missing, covered or dropped.
    case lightingNotVerified
    /// The cheeks are lit too differently.
    case unevenLight
    /// The light comes from above, which shades the eye sockets and the upper lip.
    case lightFromAbove
    /// A smile: it lifts the cheeks into the lower lids and folds the skin beside the mouth.
    case expression

    // Site
    /// No shape, or too few usable pixels.
    case regionTooSmall
    case clipped
    /// Something covers the site: lashes, glasses, hair, the lips' own colour, or a mixed patch.
    case obstructed
    /// The site is much less even than its reference cheek.
    case patchy
    /// Its reference cheek(s) are missing, dropped from the skin reading, or too grey to compare with.
    case referenceNotUsable
    /// Its reference cheek is uneven itself (sheen, a shadow edge).
    case referenceNotUniform
    case eyeNotMeasured
    case lipsNotMeasured
    case mouthOpen
    /// Something covers or deepens the chin, so the mouth can't be checked against it.
    case chinNotComparable
    /// Not deeper than the cheek by enough, or than the cheek's own variation explains. Includes lighter.
    case notDeeper
    /// Under the eye, only the half nearest the lid is deep enough (lid crease, lash shadow).
    case onlyNearTheLid
    /// Not deeper enough than the lower cheek beside the mouth (beard shadow, lower-face shading).
    case notDeeperThanLowerCheeks
    /// Its colour is what this photo makes of a cheek in less light.
    case withinShading
    /// With a little sheen taken off the cheek, it is no longer deeper or no longer a different colour.
    case withinSheen
    /// Not deeper than the skin on its other side (forehead or chin): part of a smooth gradient.
    case sitsInAGradient
    /// Greyer than the cheek: skin mixed with something neutral, such as hair.
    case greyerThanCheeks

    // Area
    /// The matching site on the other side doesn't count.
    case otherSideDiffers
    /// The two sides differ in depth too much to be the same thing.
    case sidesDisagree
    /// Not every site around the mouth counts.
    case notAroundTheMouth
}

public struct PigmentationFinding: Codable, Sendable, Equatable {
    public var area: PigmentationArea
    /// `nil` means "can't tell"; always `nil` unless `pigmentationReportsLean` is on.
    public var lean: PigmentationLean?
    public var confidence: PigmentationConfidence
    /// The smallest depth ratio among its sites. For tools only: it depends on the photo's tone curve
    /// and on skin depth, so it isn't a severity and shouldn't be shown or graded.
    public var depthRatio: Double
    /// In `RegionKind` order; none of them is withheld.
    public var sites: [PigmentationSite]

    public var regions: [RegionKind] { sites.map(\.region) }

    public init(
        area: PigmentationArea, lean: PigmentationLean?, confidence: PigmentationConfidence,
        depthRatio: Double, sites: [PigmentationSite]
    ) {
        self.area = area
        self.lean = lean
        self.confidence = confidence
        self.depthRatio = depthRatio
        self.sites = sites
    }
}

public struct PigmentationSite: Codable, Sendable, Equatable {
    public var region: RegionKind
    /// Median of the site's pixels after outlier removal (no shine removal).
    public var reading: ColorReading?
    /// The reference cheek colour, from its low-lightness unshone pixels.
    public var reference: ColorReading?
    /// `[.leftCheek]`, `[.rightCheek]` or both.
    public var referenceRegions: [RegionKind]
    public var difference: PigmentationDifference?
    /// `nil` unless `pigmentationReportsLean` is on and the lean is clear.
    public var lean: PigmentationLean?
    /// Pixels kept after outlier removal over all pixels in the site.
    public var keptFraction: Double?
    /// Pixels much less saturated than the re-lit reference (lashes, frames, hair).
    public var neutralFraction: Double?
    /// Mouth sites: pixels closer in colour to the lips than to the cheek.
    public var lipLikeFraction: Double?
    /// 90th over 10th percentile luminance of the site's pixels.
    public var luminanceSpread: Double?
    /// The same for the reference cheek(s).
    public var referenceLuminanceSpread: Double?
    /// 75th over 25th percentile luminance of the reference cheek(s).
    public var referenceUniformity: Double?
    /// Under-eyes: the depth ratio of the half of the band further from the lid.
    public var farHalfDepthRatio: Double?
    /// Mouth sites: luminance of the lower cheek(s) beside the mouth over the site's.
    public var lowerCheekDepthRatio: Double?
    /// How far the colour shift is from what this photo's shading predicts for its depth; the
    /// smallest over the shading-slope estimates.
    public var shadingResidual: Double?
    /// What that residual had to exceed: the larger of `pigmentationMinShadingResidual`, the spread
    /// between the slope estimates, and what 8-bit rounding could account for.
    public var shadingThreshold: Double?
    /// Neutral light (units of white) removed from the reference in the sheen check.
    public var sheenRemoved: Double?
    /// The depth ratio with that sheen removed.
    public var depthRatioWithoutSheen: Double?
    /// Every reason it wasn't reported; empty for a site in a finding.
    public var withheld: [PigmentationWithheldReason]

    public init(
        region: RegionKind, reading: ColorReading? = nil, reference: ColorReading? = nil,
        referenceRegions: [RegionKind] = [], difference: PigmentationDifference? = nil, lean: PigmentationLean? = nil,
        keptFraction: Double? = nil, neutralFraction: Double? = nil, lipLikeFraction: Double? = nil,
        luminanceSpread: Double? = nil, referenceLuminanceSpread: Double? = nil, referenceUniformity: Double? = nil,
        farHalfDepthRatio: Double? = nil, lowerCheekDepthRatio: Double? = nil, shadingResidual: Double? = nil,
        shadingThreshold: Double? = nil, sheenRemoved: Double? = nil, depthRatioWithoutSheen: Double? = nil,
        withheld: [PigmentationWithheldReason] = []
    ) {
        self.region = region
        self.reading = reading
        self.reference = reference
        self.referenceRegions = referenceRegions
        self.difference = difference
        self.lean = lean
        self.keptFraction = keptFraction
        self.neutralFraction = neutralFraction
        self.lipLikeFraction = lipLikeFraction
        self.luminanceSpread = luminanceSpread
        self.referenceLuminanceSpread = referenceLuminanceSpread
        self.referenceUniformity = referenceUniformity
        self.farHalfDepthRatio = farHalfDepthRatio
        self.lowerCheekDepthRatio = lowerCheekDepthRatio
        self.shadingResidual = shadingResidual
        self.shadingThreshold = shadingThreshold
        self.sheenRemoved = sheenRemoved
        self.depthRatioWithoutSheen = depthRatioWithoutSheen
        self.withheld = withheld
    }
}

/// A site against its reference, in measures that don't depend on skin depth.
public struct PigmentationDifference: Codable, Sendable, Equatable {
    /// Reference luminance over the site's. 20% less light is 1.25 at every depth, where ΔL* would
    /// be −6.5 at L* 75 and −3.3 at L* 30.
    public var depthRatio: Double
    /// Luminance of the skin on the site's other side (forehead or chin) over the site's.
    public var farDepthRatio: Double?
    /// Site minus re-lit reference in a*/(L*+16): both at the site's lightness, so a pure change in
    /// light gives 0 at any depth.
    public var rednessShift: Double
    /// The same in b*/(L*+16).
    public var yellownessShift: Double
    /// Site C*/(L*+16) over the re-lit reference's.
    public var saturationRatio: Double
    /// Site hue minus re-lit reference hue, degrees.
    public var hueShift: Double
    /// Reference L* minus site L*.
    public var lightness: Double
    public var deltaE: Double

    public var chromaShift: Double { (rednessShift * rednessShift + yellownessShift * yellownessShift).squareRoot() }
    /// Direction of the shift in degrees: 0 = redder, +90 = yellower, −90 = bluer.
    public var shiftAngle: Double { atan2(yellownessShift, rednessShift) * 180 / .pi }

    public init(
        depthRatio: Double, farDepthRatio: Double?, rednessShift: Double, yellownessShift: Double,
        saturationRatio: Double, hueShift: Double, lightness: Double, deltaE: Double
    ) {
        self.depthRatio = depthRatio
        self.farDepthRatio = farDepthRatio
        self.rednessShift = rednessShift
        self.yellownessShift = yellownessShift
        self.saturationRatio = saturationRatio
        self.hueShift = hueShift
        self.lightness = lightness
        self.deltaE = deltaE
    }

    /// - Parameters:
    ///   - site: The site's colour.
    ///   - reference: The reference colour.
    ///   - siteLightness: L* used for the site's luminance (default `site.l`).
    ///   - referenceLightness: L* used for the reference's luminance (default `reference.l`).
    ///   - farLightness: L* of the skin on the site's other side.
    /// `nil` when the site has no luminance, the re-lit reference is grey, or a value isn't finite.
    public init?(
        site: LabColor, reference: LabColor, siteLightness: Double? = nil,
        referenceLightness: Double? = nil, farLightness: Double? = nil
    ) {
        let siteY = ColorMath.luminance(fromLightness: siteLightness ?? site.l)
        guard siteY > 0, let comparison = FaceScanner.shadingComparison(site, against: reference) else { return nil }
        let relit = FaceScanner.relit(reference, toLightness: site.l)
        let far = farLightness.map { ColorMath.luminance(fromLightness: $0) / siteY }
        self.init(
            depthRatio: ColorMath.luminance(fromLightness: referenceLightness ?? reference.l) / siteY,
            farDepthRatio: far,
            rednessShift: (site.a - relit.a) / (site.l + 16),
            yellownessShift: (site.b - relit.b) / (site.l + 16),
            saturationRatio: comparison.saturationRatio,
            hueShift: comparison.hueDifference,
            lightness: reference.l - site.l,
            deltaE: site.distance(to: reference)
        )
        let values = [depthRatio, rednessShift, yellownessShift, saturationRatio, hueShift, lightness, deltaE]
        guard values.allSatisfy(\.isFinite), far?.isFinite ?? true else { return nil }
    }
}

// MARK: Measurement

extension FaceScanner {
    /// What `measurePigmentation` needs from `measure`.
    struct PigmentationContext {
        var layout: FaceLayout
        var skin: SkinReading?
        /// Pixels of `layout.skin`, in the same order.
        var skinPixels: [RegionPixels]
        var lips: LipReading?
        var eyes: EyeReading?
        var face: DetectedFace
        /// The finished issue list; read, never changed.
        var issues: [QualityIssue]
        var cheekLuminanceRatio: Double?
        /// Pixels in a shape, inside the supplied skin mask when `masked` (all of them without one).
        var collect: (RegionShape, _ masked: Bool) -> RegionPixels
        /// Whether a supplied glasses matte covers any pixel of the shape (`false` without one).
        var glassesCover: (RegionShape) -> Bool = { _ in false }
    }

    /// A reference patch of skin.
    struct PigmentationReference {
        /// Median of its unshone pixels between the 15th and 35th lightness percentile.
        var color: ColorReading
        /// Luminance of its `cheekLightnessPercentile` unshone lightness.
        var luminance: Double
        /// 75th over 25th percentile luminance of its pixels.
        var uniformity: Double?
        /// 90th over 10th percentile luminance of its pixels.
        var spread: Double?
        var regions: [RegionKind]
    }

    /// A darker and a lighter colour of the same skin in this photo.
    struct ShadingPair {
        var darker: LabColor
        var lighter: LabColor
    }

    /// Steps from no sheen to `pigmentationMaxReferenceSheen` in the sheen check.
    static let pigmentationSheenSteps = 24
    /// Lightness percentiles of a reference's unshone pixels that give its colour, around the one
    /// that gives its luminance, so sheen can't lift either.
    static let pigmentationReferenceBand = (from: 0.15, to: 0.35)
    /// Radius of the window, in pupil distances, that pixel lightness is averaged over before pixels
    /// are ranked by it. Ranking single pixels picks sensor noise along with shading, and the noise
    /// shows up as a colour shift (on deep skin most). Numerical, not a tuning threshold.
    static let pigmentationSmoothing = 1.0 / 50

    static func smoothingRadius(interPupilDistance: Double) -> Int {
        max(1, Int((interPupilDistance * pigmentationSmoothing).rounded()))
    }

    func measurePigmentation(_ context: PigmentationContext) -> PigmentationReading? {
        guard let skin = context.skin else { return nil }
        let config = configuration
        let layout = context.layout
        let pig = layout.pigmentation
        let radius = Self.smoothingRadius(interPupilDistance: layout.frame.unit)

        func skinPatch(_ kind: RegionKind) -> (region: SkinRegionReading, pixels: RegionPixels)? {
            guard let i = layout.skin.firstIndex(where: { $0.kind == kind }), i < context.skinPixels.count,
                  let region = skin.regions.first(where: { $0.region == kind }) else { return nil }
            return (region, context.skinPixels[i])
        }
        func luminance(of pixels: RegionPixels) -> Double? {
            reference(pixels: [pixels], regions: [], radius: radius)?.luminance
        }
        /// An included skin region's unshone luminance.
        func includedLuminance(_ kind: RegionKind) -> Double? {
            guard let patch = skinPatch(kind), patch.region.isIncluded else { return nil }
            return luminance(of: patch.pixels)
        }
        func cheekReference(_ kind: RegionKind) -> PigmentationReference? {
            guard let patch = skinPatch(kind), patch.region.isIncluded else { return nil }
            return reference(pixels: [patch.pixels], regions: [kind], radius: radius)
        }
        let leftCheek = cheekReference(.leftCheek)
        let rightCheek = cheekReference(.rightCheek)
        let bothCheeks: PigmentationReference? = {
            guard let l = skinPatch(.leftCheek), let r = skinPatch(.rightCheek), let leftCheek, let rightCheek,
                  var pooled = reference(pixels: [l.pixels, r.pixels], regions: [.leftCheek, .rightCheek], radius: radius)
            else { return nil }
            pooled.luminance = (leftCheek.luminance * rightCheek.luminance).squareRoot()
            pooled.uniformity = Self.maxOptional(leftCheek.uniformity, rightCheek.uniformity)
            pooled.spread = Self.minOptional(leftCheek.spread, rightCheek.spread)
            return pooled
        }()
        let foreheadY = includedLuminance(.forehead)
        let chinY = includedLuminance(.chin)

        // Light
        let cheekRatio = context.cheekLuminanceRatio.flatMap(Self.finite)
        let foreheadToCheek = foreheadY.flatMap { y in
            [leftCheek, rightCheek].compactMap { $0?.luminance }.max().flatMap { Self.finite(y / $0) }
        }
        let thirds = pig.cheekThirds.map { t -> Double? in
            guard let top = luminance(of: context.collect(t.top, true)),
                  let bottom = luminance(of: context.collect(t.bottom, true)) else { return nil }
            return Self.finite(top / bottom)
        }
        let topToBottom = thirds.count == 2 && thirds.allSatisfy({ $0 != nil }) ? thirds.compactMap { $0 }.max() : nil

        var cheekPair: ShadingPair?
        var pixelPair: ShadingPair?
        if let leftCheek, let rightCheek, let l = skinPatch(.leftCheek), let r = skinPatch(.rightCheek) {
            (cheekPair, pixelPair) = shadingPairs(left: leftCheek, right: rightCheek, pixels: [l.pixels, r.pixels], radius: radius)
        }
        let pairs = [cheekPair, pixelPair].compactMap { $0 }
        let lighting = PigmentationLighting(
            cheekLuminanceRatio: cheekRatio, foreheadToCheekLuminanceRatio: foreheadToCheek,
            cheekTopToBottomLuminanceRatio: topToBottom,
            cheekShadingSlope: cheekPair.flatMap { shadingSlope($0) }, cheekPixelShadingSlope: pixelPair.flatMap { shadingSlope($0) }
        )

        // Reasons that hold for every site
        var photo: [PigmentationWithheldReason] = []
        let blocking: Set<QualityIssue> = [.faceTooSmall, .headTurned, .unevenLighting, .clippedHighlights,
                                           .clippedShadows, .colorCast, .underexposed]
        if context.issues.contains(where: blocking.contains) { photo.append(.photoQuality) }
        let isFrontal = context.face.yawDegrees.map { abs($0) <= config.pigmentationMaxYawDegrees } == true
            && context.face.pitchDegrees.map { abs($0) <= config.pigmentationMaxPitchDegrees } == true
        if !isFrontal { photo.append(.headTurned) }
        if layout.frame.unit < config.pigmentationMinInterPupilDistance { photo.append(.faceTooSmall) }
        if cheekRatio == nil || leftCheek == nil || rightCheek == nil || foreheadY == nil || topToBottom == nil {
            photo.append(.lightingNotVerified)
        }
        if let cheekRatio, cheekRatio > config.pigmentationMaxCheekLuminanceRatio { photo.append(.unevenLight) }
        if (foreheadToCheek ?? 0) > config.pigmentationMaxForeheadToCheekLuminanceRatio
            || (topToBottom ?? 0) > config.pigmentationMaxCheekTopToBottomLuminanceRatio {
            photo.append(.lightFromAbove)
        }
        let isResting = pig.mouthWidth.map { $0 <= config.pigmentationMaxMouthWidth } == true
            && pig.cornerLift.map { $0 <= config.pigmentationMaxCornerLift } == true
        if !isResting { photo.append(.expression) }

        // Under-eyes
        let bridgeHasFrame = pig.noseBridge.map { bridgeLooksCovered($0, skin: skin.combined.lab, collect: context.collect) } ?? false
        let underEyes = [
            (pig.leftUnderEye, RegionKind.leftUnderEye, leftCheek, context.eyes?.left != nil, layout.skin.first { $0.kind == .leftCheek }),
            (pig.rightUnderEye, RegionKind.rightUnderEye, rightCheek, context.eyes?.right != nil, layout.skin.first { $0.kind == .rightCheek }),
        ].map { band, kind, cheek, eyeMeasured, cheekShape -> SiteEvaluation in
            var extra = photo
            if !eyeMeasured { extra.append(.eyeNotMeasured) }
            var site = evaluateSite(
                kind: kind, shape: band?.band, reference: cheek, floor: config.underEyeMinDepthRatio, farLuminance: foreheadY,
                pairs: pairs, reasons: extra, context: context
            )
            if let band, let cheek, site.luminance != nil {
                if let far = siteLuminance(context.collect(band.farHalf, true), radius: radius) {
                    site.site.farHalfDepthRatio = Self.finite(cheek.luminance / far)
                    if (site.site.farHalfDepthRatio ?? 0) < config.underEyeMinDepthRatio { site.add(.onlyNearTheLid) }
                } else {
                    site.add(.regionTooSmall)
                }
                let rowsDip = rowDips(band.rows, collect: context.collect)
                let glasses = context.glassesCover(band.band) || cheekShape.map(context.glassesCover) == true
                if bridgeHasFrame || rowsDip || glasses { site.add(.obstructed) }
            }
            return site
        }

        // Around the mouth
        let lowerCheekY = [pig.leftLowerCheek, pig.rightLowerCheek].map { shape in
            shape.flatMap { luminance(of: context.collect($0, true)) }
        }
        var mouthReasons = photo
        if context.lips == nil { mouthReasons.append(.lipsNotMeasured) }
        if (pig.lipOpening ?? .infinity) > config.pigmentationMaxLipOpening { mouthReasons.append(.mouthOpen) }
        if chinY == nil { mouthReasons.append(.chinNotComparable) }
        let mouth = [
            (pig.aboveLip, RegionKind.aboveLip, lowerCheekY.compactMap { $0 }.count == 2 ? lowerCheekY.compactMap { $0 } : []),
            (pig.leftMouthCorner, .leftMouthCorner, lowerCheekY[0].map { [$0] } ?? []),
            (pig.rightMouthCorner, .rightMouthCorner, lowerCheekY[1].map { [$0] } ?? []),
            (pig.belowLip, .belowLip, lowerCheekY.compactMap { $0 }.count == 2 ? lowerCheekY.compactMap { $0 } : []),
        ].map { shape, kind, controls -> SiteEvaluation in
            var site = evaluateSite(
                kind: kind, shape: shape, reference: bothCheeks, floor: config.aroundMouthMinDepthRatio, farLuminance: chinY,
                pairs: pairs, reasons: mouthReasons, context: context
            )
            guard let siteY = site.luminance else { return site }
            if controls.isEmpty {
                site.add(.referenceNotUsable)
            } else {
                site.site.lowerCheekDepthRatio = Self.finite(controls.map { $0 / siteY }.min() ?? 0)
                if (site.site.lowerCheekDepthRatio ?? 0) < config.pigmentationMinControlDepthRatio { site.add(.notDeeperThanLowerCheeks) }
            }
            if let d = site.site.difference, d.saturationRatio < config.aroundMouthMinSaturationRatio { site.add(.greyerThanCheeks) }
            if let lips = context.lips, let reference = bothCheeks {
                let fraction = Self.lipLikeFraction(site.colors, lips: [lips.upper.lab, lips.lower.lab], cheek: reference.color.lab)
                site.site.lipLikeFraction = fraction
                if fraction > config.pigmentationMaxLipLikeFraction { site.add(.obstructed) }
            }
            return site
        }

        // Areas
        let confidence: PigmentationConfidence =
            (cheekRatio ?? .infinity) <= config.pigmentationHighConfidenceMaxCheekRatio
                && (foreheadToCheek ?? 0) >= config.pigmentationHighConfidenceMinForeheadToCheekRatio ? .high : .moderate
        var findings: [PigmentationFinding] = []
        var sites: [SiteEvaluation] = []
        for (area, group, sides) in [
            (PigmentationArea.underEyes, underEyes, [0, 1]),
            (.aroundMouth, mouth, [1, 2]),
        ] {
            var group = group
            let counting = group.indices.filter { group[$0].site.withheld.isEmpty }
            if counting.count == group.count {
                let depths = sides.compactMap { group[$0].site.difference?.depthRatio }
                if depths.count == 2, (depths.max() ?? .infinity) / (depths.min() ?? 0) > config.pigmentationMaxSideDisagreement {
                    for i in group.indices { group[i].add(.sidesDisagree) }
                }
            } else if !counting.isEmpty {
                for i in counting { group[i].add(area == .underEyes ? .otherSideDiffers : .notAroundTheMouth) }
            }
            if group.allSatisfy({ $0.site.withheld.isEmpty }) {
                let leans = config.pigmentationReportsLean ? sides.map { group[$0].leanVector } : []
                let lean = config.pigmentationReportsLean ? Self.commonLean(leans, configuration: config) : nil
                if config.pigmentationReportsLean {
                    for i in group.indices { group[i].site.lean = group[i].leanVector?.lean }
                }
                findings.append(PigmentationFinding(
                    area: area, lean: lean, confidence: confidence,
                    depthRatio: group.compactMap { $0.site.difference?.depthRatio }.min() ?? 0,
                    sites: group.map(\.site)
                ))
            } else {
                sites += group
            }
        }
        return PigmentationReading(
            findings: findings,
            notReported: sites.map(\.site).sorted {
                (RegionKind.allCases.firstIndex(of: $0.region) ?? 0) < (RegionKind.allCases.firstIndex(of: $1.region) ?? 0)
            },
            lighting: lighting
        )
    }

    /// One site while it's being judged.
    struct SiteEvaluation {
        var site: PigmentationSite
        /// The site's pixels without clipped ones (no outlier or shine removal).
        var colors: [LabColor] = []
        /// Luminance of the site's 75th-percentile lightness.
        var luminance: Double?
        var leanVector: LeanVector?

        mutating func add(_ reason: PigmentationWithheldReason) {
            if !site.withheld.contains(reason) { site.withheld.append(reason) }
        }
    }

    /// The part of a site's colour shift that shading doesn't explain, and the lean it gives.
    struct LeanVector {
        var redness: Double
        var yellowness: Double
        var lean: PigmentationLean?
        var angle: Double { atan2(yellowness, redness) * 180 / .pi }
    }

    /// Everything that doesn't depend on which area the site belongs to.
    func evaluateSite(
        kind: RegionKind, shape: RegionShape?, reference: PigmentationReference?, floor: Double, farLuminance: Double?,
        pairs: [ShadingPair], reasons: [PigmentationWithheldReason], context: PigmentationContext
    ) -> SiteEvaluation {
        let config = configuration
        var result = SiteEvaluation(site: PigmentationSite(region: kind, referenceRegions: reference?.regions ?? []))
        for reason in reasons { result.add(reason) }
        guard let shape, !shape.isEmpty else {
            result.add(.regionTooSmall)
            return result
        }
        let pixels = context.collect(shape, true)
        let total = max(pixels.total, 1)
        if Double(pixels.clippedHighlights + pixels.clippedShadows) / Double(total) > config.maxClippedFraction { result.add(.clipped) }
        result.colors = pixels.colors
        let kept = RobustStatistics.inliers(pixels.colors, configuration: config)
        guard kept.count >= config.pigmentationMinSamples, let reading = RobustStatistics.reading(pixels.colors, configuration: config) else {
            result.add(.regionTooSmall)
            return result
        }
        result.site.reading = reading
        result.site.keptFraction = Double(kept.count) / Double(total)
        let radius = Self.smoothingRadius(interPupilDistance: context.layout.frame.unit)
        guard let siteY = siteLuminance(pixels, radius: radius) else {
            result.add(.regionTooSmall)
            return result
        }
        let siteL = ColorMath.lightness(fromLuminance: siteY)
        result.luminance = siteY
        let rawL = pixels.colors.map(\.l).sorted()
        result.site.luminanceSpread = Self.luminanceRatio(rawL, 0.9, 0.1)

        guard let reference else {
            result.add(.referenceNotUsable)
            return result
        }
        result.site.reference = reference.color
        result.site.referenceLuminanceSpread = reference.spread
        result.site.referenceUniformity = reference.uniformity
        guard let difference = PigmentationDifference(
            site: reading.lab, reference: reference.color.lab, siteLightness: siteL,
            referenceLightness: ColorMath.lightness(fromLuminance: reference.luminance),
            farLightness: farLuminance.map(ColorMath.lightness(fromLuminance:))
        ) else {
            result.add(.referenceNotUsable)
            return result
        }
        result.site.difference = difference
        let r = reference.color.lab

        // Covered or mixed
        let neutral = pixels.colors.filter {
            (Self.shadingComparison($0, against: r)?.saturationRatio ?? 0) <= config.pigmentationNeutralPixelMaxRelativeSaturation
        }
        result.site.neutralFraction = Double(neutral.count) / Double(max(pixels.colors.count, 1))
        if (result.site.keptFraction ?? 0) < config.pigmentationMinKeptFraction
            || (result.site.neutralFraction ?? 1) > config.pigmentationMaxNeutralFraction
            || difference.chromaShift > config.pigmentationMaxChromaShift {
            result.add(.obstructed)
        }
        if let spread = result.site.luminanceSpread {
            let allowed = log(reference.spread ?? 1) * config.pigmentationMaxSpreadToReference
            if spread > config.pigmentationSpreadAllowance, log(spread) > allowed { result.add(.patchy) }
        } else {
            result.add(.patchy)
        }
        if (reference.uniformity ?? .infinity) > config.pigmentationMaxReferenceUniformity { result.add(.referenceNotUniform) }

        // Deeper, and not just shading
        let depthFloor = max(floor, config.pigmentationMinDepthToReferenceUniformity * (reference.uniformity ?? .infinity))
        if !(difference.depthRatio >= depthFloor) { result.add(.notDeeper) }
        if let far = difference.farDepthRatio, far < config.pigmentationMinFarDepthRatio { result.add(.sitsInAGradient) }
        let shading = shadingCheck(difference, site: reading.lab, reference: r, pairs: pairs)
        result.site.shadingResidual = shading.flatMap { Self.finite($0.residual) }
        result.site.shadingThreshold = shading.flatMap {
            Self.finite(max(config.pigmentationMinShadingResidual, $0.disagreement, $0.resolution))
        }
        let isShading = shading?.isShading(config) ?? true
        if isShading { result.add(.withinShading) }

        if difference.depthRatio >= depthFloor, !isShading {
            let sheen = sheenCheck(site: reading.lab, siteLightness: siteL, reference: reference, pairs: pairs)
            result.site.sheenRemoved = sheen.removed
            result.site.depthRatioWithoutSheen = sheen.depthRatio
            if !sheen.stillCounts(floor: depthFloor, configuration: config) { result.add(.withinSheen) }
        }

        if config.pigmentationReportsLean, let primary = pairs.lazy.compactMap({ self.shadingSlope($0) }).first {
            result.leanVector = leanVector(
                site: reading.lab, siteLightness: siteL, reference: r,
                referenceLightness: ColorMath.lightness(fromLuminance: reference.luminance), slope: primary
            )
        }
        return result
    }

    /// The reference made from one or more skin patches' pixels, or `nil` with too few of them.
    /// Colour, luminance and uniformity use lightness averaged over `radius`; the spread uses single
    /// pixels, like the site's it is compared with.
    func reference(pixels: [RegionPixels], regions: [RegionKind], radius: Int) -> PigmentationReference? {
        let config = configuration
        let smoothed = pixels.map { $0.smoothed(radius: radius) }
        let kept = smoothed.flatMap {
            RobustStatistics.inliers(RobustStatistics.withoutShine($0, configuration: config), configuration: config)
        }.sorted { $0.l < $1.l }
        guard kept.count >= config.minRegionSamples else { return nil }
        let ls = kept.map(\.l)
        let band = Self.quantile(ls, Self.pigmentationReferenceBand.from)...Self.quantile(ls, Self.pigmentationReferenceBand.to)
        let low = kept.filter { band.contains($0.l) }
        let color = RobustStatistics.medianColor(low)
        guard let luminance = Self.positive(ColorMath.luminance(fromLightness: Self.quantile(ls, config.cheekLightnessPercentile))) else {
            return nil
        }
        return PigmentationReference(
            color: ColorReading(lab: color, hex: color.hex, sampleCount: low.count,
                                spread: RobustStatistics.median(low.map { $0.distance(to: color) })),
            luminance: luminance,
            uniformity: Self.luminanceRatio(smoothed.flatMap { $0.map(\.l) }.sorted(), 0.75, 0.25),
            spread: Self.luminanceRatio(pixels.flatMap { $0.colors.map(\.l) }.sorted(), 0.9, 0.1),
            regions: regions
        )
    }

    /// How this photo renders a shadow: the darker cheek against the lighter, and the darkest against
    /// the lightest quarter of both cheeks' unshone pixels (`nil` with too few of them).
    func shadingPairs(
        left: PigmentationReference, right: PigmentationReference, pixels: [RegionPixels], radius: Int
    ) -> (cheeks: ShadingPair, pixels: ShadingPair?) {
        let config = configuration
        let (darker, lighter) = left.luminance <= right.luminance ? (left, right) : (right, left)
        let pooled = pixels.flatMap {
            RobustStatistics.inliers(RobustStatistics.withoutShine($0.smoothed(radius: radius), configuration: config), configuration: config)
        }.sorted { $0.l < $1.l }
        let quarter = pooled.count / 4
        let pixelPair = quarter >= config.minRegionSamples
            ? ShadingPair(darker: RobustStatistics.medianColor(Array(pooled.prefix(quarter))),
                          lighter: RobustStatistics.medianColor(Array(pooled.suffix(quarter))))
            : nil
        return (ShadingPair(darker: darker.color.lab, lighter: lighter.color.lab), pixelPair)
    }

    /// Shift per natural-log unit of luminance ratio from `lighter` to `darker`, or `nil` when they
    /// are too close in luminance (or too grey) to give one.
    func shadingSlope(_ pair: ShadingPair) -> PigmentationShadingSlope? {
        let ratio = ColorMath.luminance(fromLightness: pair.lighter.l) / ColorMath.luminance(fromLightness: pair.darker.l)
        guard ratio.isFinite, ratio >= configuration.pigmentationMinSlopeLuminanceRatio,
              let d = PigmentationDifference(site: pair.darker, reference: pair.lighter)
        else { return nil }
        let k = log(ratio)
        return PigmentationShadingSlope(
            rednessPerLogRatio: d.rednessShift / k, yellownessPerLogRatio: d.yellownessShift / k, luminanceRatio: ratio
        )
    }

    /// A site compared with what this photo's shading predicts for a shadow of its depth.
    struct ShadingCheck {
        /// Distance of the site's colour shift from the nearest prediction.
        var residual: Double
        /// How far apart the predictions are.
        var disagreement: Double
        /// How far 8-bit rounding of the colours involved could move the residual.
        var resolution: Double

        func isShading(_ configuration: FaceScanConfiguration) -> Bool {
            !(residual > max(configuration.pigmentationMinShadingResidual, disagreement, resolution))
        }
    }

    /// `nil` with no shading-slope estimate.
    func shadingCheck(_ difference: PigmentationDifference, site: LabColor, reference: LabColor, pairs: [ShadingPair]) -> ShadingCheck? {
        let usable = pairs.compactMap { pair in shadingSlope(pair).map { (pair, $0) } }
        guard !usable.isEmpty, difference.depthRatio > 0 else { return nil }
        let k = log(difference.depthRatio)
        let expected = usable.map { ($0.1.rednessPerLogRatio * k, $0.1.yellownessPerLogRatio * k) }
        let residual = expected.map { hypot(difference.rednessShift - $0.0, difference.yellownessShift - $0.1) }.min() ?? 0
        var disagreement = 0.0
        for a in expected { for b in expected { disagreement = max(disagreement, hypot(a.0 - b.0, a.1 - b.1)) } }
        // A slope over a small luminance ratio magnifies rounding: on very deep skin half a code moves
        // a shift by a few hundredths, which over a 1.1 ratio is a large slope.
        let slopeResolution = usable.map { pair, slope in
            (Self.shiftResolution(pair.darker) + Self.shiftResolution(pair.lighter)) / log(slope.luminanceRatio)
        }.min() ?? 0
        let resolution = Self.shiftResolution(site) + Self.shiftResolution(reference) + slopeResolution * abs(k)
        return ShadingCheck(residual: residual, disagreement: disagreement, resolution: resolution)
    }

    /// The largest change in (a*/(L*+16), b*/(L*+16)), at equal luminance, from moving one sRGB
    /// channel of `color` by half an 8-bit code: how finely the photo can resolve its colour. A
    /// numerical guard that grows on very deep skin, not a tuning threshold.
    static func shiftResolution(_ color: LabColor) -> Double {
        let (r, g, b) = ColorMath.linearRGB(from: color)
        let codes = [r, g, b].map { ColorMath.encode(max(0, $0)) * 255 }
        var worst = 0.0
        for channel in 0..<3 {
            for step in [-0.5, 0.5] {
                var moved = codes
                moved[channel] = min(255, max(0, moved[channel] + step))
                let lin = moved.map { ColorMath.linearize($0 / 255) }
                let other = ColorMath.lab(linearRed: lin[0], green: lin[1], blue: lin[2])
                guard let d = PigmentationDifference(site: other, reference: color) else { continue }
                worst = max(worst, d.chromaShift)
            }
        }
        return worst
    }

    struct SheenCheck {
        var removed: Double?
        var depthRatio: Double?
        var shading: ShadingCheck?

        func stillCounts(floor: Double, configuration: FaceScanConfiguration) -> Bool {
            guard let depthRatio, let shading else { return false }
            return depthRatio >= floor && !shading.isShading(configuration)
        }
    }

    /// Removes the neutral light (up to `pigmentationMaxReferenceSheen`) from the reference, and from
    /// the cheek colours the shading slope comes from, that best explains the site's colour shift.
    func sheenCheck(site: LabColor, siteLightness: Double, reference: PigmentationReference, pairs: [ShadingPair]) -> SheenCheck {
        let cap = configuration.pigmentationMaxReferenceSheen
        var best = SheenCheck()
        for step in 0...Self.pigmentationSheenSteps {
            let amount = cap * Double(step) / Double(Self.pigmentationSheenSteps)
            let referenceY = reference.luminance - amount
            // More sheen than the reference (or a cheek colour) has light: no larger amount fits either.
            guard referenceY > 0, let color = Self.removingLight(amount, from: reference.color.lab),
                  let d = PigmentationDifference(site: site, reference: color, siteLightness: siteLightness,
                                                 referenceLightness: ColorMath.lightness(fromLuminance: referenceY))
            else { break }
            let shiftedPairs = pairs.compactMap { pair -> ShadingPair? in
                guard let darker = Self.removingLight(amount, from: pair.darker),
                      let lighter = Self.removingLight(amount, from: pair.lighter) else { return nil }
                return ShadingPair(darker: darker, lighter: lighter)
            }
            guard shiftedPairs.count == pairs.count,
                  let shading = shadingCheck(d, site: site, reference: color, pairs: shiftedPairs) else { break }
            if shading.residual < (best.shading?.residual ?? .infinity) {
                best = SheenCheck(removed: amount, depthRatio: Self.finite(d.depthRatio), shading: shading)
            }
        }
        return best
    }

    /// `color` with `amount` of white light (linear, all channels) taken away; `nil` when a channel
    /// would go below zero.
    static func removingLight(_ amount: Double, from color: LabColor) -> LabColor? {
        let (r, g, b) = ColorMath.linearRGB(from: color)
        guard min(r, g, b) - amount > 0 else { return nil }
        return ColorMath.lab(linearRed: r - amount, green: g - amount, blue: b - amount)
    }

    /// The shift beyond shading, measured as is and again with a flare floor removed from site and
    /// reference; its lean only when both give the same one.
    func leanVector(
        site: LabColor, siteLightness: Double, reference: LabColor, referenceLightness: Double, slope: PigmentationShadingSlope
    ) -> LeanVector? {
        let config = configuration
        func residual(_ s: LabColor, _ sl: Double, _ r: LabColor, _ rl: Double) -> LeanVector? {
            PigmentationDifference(site: s, reference: r, siteLightness: sl, referenceLightness: rl)
                .flatMap { Self.beyondShading($0, slope: slope, configuration: config) }
        }
        guard let measured = residual(site, siteLightness, reference, referenceLightness) else { return nil }
        let floor = config.pigmentationFlareFloor
        let siteY = ColorMath.luminance(fromLightness: siteLightness) - floor
        let referenceY = ColorMath.luminance(fromLightness: referenceLightness) - floor
        guard siteY > 0, referenceY > 0,
              let s = Self.removingLight(floor, from: site), let r = Self.removingLight(floor, from: reference),
              let withoutFlare = residual(s, ColorMath.lightness(fromLuminance: siteY), r, ColorMath.lightness(fromLuminance: referenceY)),
              withoutFlare.lean == measured.lean
        else { return LeanVector(redness: measured.redness, yellowness: measured.yellowness, lean: nil) }
        return measured
    }

    /// The site's shift minus what `slope` predicts for a shadow of its depth, with its lean.
    static func beyondShading(
        _ d: PigmentationDifference, slope: PigmentationShadingSlope, configuration: FaceScanConfiguration
    ) -> LeanVector? {
        guard d.depthRatio > 0 else { return nil }
        let k = log(d.depthRatio)
        var v = LeanVector(redness: d.rednessShift - slope.rednessPerLogRatio * k,
                           yellowness: d.yellownessShift - slope.yellownessPerLogRatio * k)
        v.lean = lean(v, configuration: configuration)
        return v
    }

    static func lean(_ v: LeanVector, configuration: FaceScanConfiguration) -> PigmentationLean? {
        guard hypot(v.redness, v.yellowness) >= configuration.pigmentationLeanMinResidual else { return nil }
        let angle = v.angle
        if abs(angle) <= configuration.pigmentationLeanRedMaxAngle { return .red }
        if angle >= configuration.pigmentationLeanBrownMinAngle, angle <= configuration.pigmentationLeanBrownMaxAngle { return .brown }
        return nil
    }

    /// Both sides' lean when they agree and point within `pigmentationLeanMaxSideAngle` of each other.
    static func commonLean(_ sides: [LeanVector?], configuration: FaceScanConfiguration) -> PigmentationLean? {
        let vectors = sides.compactMap { $0 }
        guard vectors.count == sides.count, let first = vectors.first?.lean,
              vectors.allSatisfy({ $0.lean == first }) else { return nil }
        let angles = vectors.map(\.angle)
        return (angles.max() ?? 0) - (angles.min() ?? 0) <= configuration.pigmentationLeanMaxSideAngle ? first : nil
    }

    /// Share of `colors` closer to either lip than to the cheek, all compared at the pixel's own
    /// luminance so shading doesn't count.
    static func lipLikeFraction(_ colors: [LabColor], lips: [LabColor], cheek: LabColor) -> Double {
        guard !colors.isEmpty else { return 0 }
        let lipLike = colors.filter { c in
            func distance(_ reference: LabColor) -> Double {
                let r = relit(reference, toLightness: c.l)
                return hypot(c.a - r.a, c.b - r.b)
            }
            let toCheek = distance(cheek)
            return lips.contains { distance($0) < toCheek }
        }
        return Double(lipLike.count) / Double(colors.count)
    }

    /// A glasses frame across the nose bridge: too much of the strip unlike skin.
    func bridgeLooksCovered(_ bridge: RegionShape, skin: LabColor, collect: (RegionShape, Bool) -> RegionPixels) -> Bool {
        let all = collect(bridge, false)
        guard all.total > 0 else { return false }
        let masked = collect(bridge, true)
        let outsideMask = 1 - Double(masked.total) / Double(all.total)
        let surface = RobustStatistics.withoutShine(all.colors, configuration: configuration)
        let unlike = surface.filter { Self.isDistinctFromSkin($0, skin: skin, configuration: configuration) }
        let fraction = surface.isEmpty ? 0 : Double(unlike.count) / Double(surface.count)
        return max(outsideMask, fraction) > configuration.pigmentationMaxBridgeNonSkinFraction
    }

    /// A strip of the band darker than both strips beside it (a thin frame rim).
    func rowDips(_ rows: [RegionShape], collect: (RegionShape, Bool) -> RegionPixels) -> Bool {
        let y = rows.map { row -> Double? in
            let colors = collect(row, true).colors
            return colors.isEmpty ? nil : ColorMath.luminance(fromLightness: RobustStatistics.median(colors.map(\.l)))
        }
        guard y.count >= 3 else { return false }
        return (1..<(y.count - 1)).contains { i in
            guard let here = y[i], let before = y[i - 1], let after = y[i + 1] else { return false }
            return here * configuration.pigmentationMaxRowDip < min(before, after)
        }
    }

    /// Luminance of a site's 75th-percentile lightness (averaged over `radius`) after outlier removal.
    func siteLuminance(_ pixels: RegionPixels, radius: Int) -> Double? {
        let kept = RobustStatistics.inliers(pixels.smoothed(radius: radius), configuration: configuration).map(\.l).sorted()
        guard kept.count >= configuration.minRegionSamples else { return nil }
        return Self.positive(ColorMath.luminance(fromLightness: Self.quantile(kept, 0.75)))
    }

    /// The value at fraction `p` of sorted values, using the same index rule as `unshoneLightness`.
    static func quantile(_ sorted: [Double], _ p: Double) -> Double {
        guard !sorted.isEmpty else { return 0 }
        return sorted[min(sorted.count - 1, max(0, Int(Double(sorted.count) * p)))]
    }

    /// Luminance at fraction `high` over luminance at fraction `low` of sorted lightness values.
    static func luminanceRatio(_ sortedLightness: [Double], _ high: Double, _ low: Double) -> Double? {
        guard !sortedLightness.isEmpty else { return nil }
        return finite(ColorMath.luminance(fromLightness: quantile(sortedLightness, high))
            / ColorMath.luminance(fromLightness: quantile(sortedLightness, low)))
    }

    static func finite(_ value: Double) -> Double? { value.isFinite ? value : nil }
    static func positive(_ value: Double) -> Double? { value.isFinite && value > 0 ? value : nil }
    static func maxOptional(_ a: Double?, _ b: Double?) -> Double? { [a, b].compactMap { $0 }.max() }
    static func minOptional(_ a: Double?, _ b: Double?) -> Double? { [a, b].compactMap { $0 }.min() }
}
