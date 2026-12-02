import FaceScan
import Foundation

/// Turns measured face colours into a `PersonalColorProfile`. Pure and deterministic.
///
/// Everything is judged against `ToneProfileConfiguration.typicalSkin(atLightness:)` at the skin's own L*:
/// - **Hue reading** (`undertone.hueScore`, `hueLabel`) is the hue angle minus the typical hue, in units
///   of `undertoneUnitDegrees`: yellower than typical is positive, pinker negative. Hue doesn't change when
///   a* and b* scale together, so a more or less saturated photo, or more or less light, leaves it alone;
///   and a shift of so many degrees scores the same either way and at every L*.
/// - **Chroma** (soft ↔ vivid) is ln(C*/(L*+16) / typical), the photo's overall saturation.
/// - **Redness** (olive ↔ rosy) is ln(a*/(L*+16) / typical), a secondary reading for downstream use. It
///   moves with overall saturation as much as chroma does.
/// - **Family** (`undertone.family`) is what the user sees and what shades are chosen by. Less red turns
///   the hue yellower as well, so the hue alone would call olive skin warm and steer it to shades that are
///   too warm. Olive is the narrower call: the family is `.olive` only for a hue at least neutral-warm,
///   redness clearly below typical and colouring at least slightly soft. A hue at least neutral-warm with
///   redness below typical but colouring that isn't soft keeps its hue family (warm, say) "with a slight
///   olive lean". Otherwise the family is the hue reading's cool … warm. Neutral or cooler hues are never
///   olive, so a less saturated photo of neutral skin can't turn it olive; for a warm hue, though, a much
///   less saturated photo can move the family from warm to olive. In an even sample (hue ±12° from typical
///   in 1.5° steps, saturation ×0.74–1.35) a third of the warm-side and of the clearly warm hue readings
///   read olive, the same at light (L* 70–86) and deep (L* 22–38) skin, all from the less saturated rows.
///   At typical saturation a yellower hue never reads olive: it's neutral-warm from about +3°, warm from
///   +7°, with a slight olive lean from about +4–5° (rotating the hue yellower also lowers red).
/// - The summary's extra words only name a redness that `redness.label` agrees with: "golden" for warm
///   skin whose red is about typical (the warmth comes from more yellow), "rosy" only when red is above
///   typical, never olive together with rosy or golden.
///
/// Limits: hue is the least reliable reading when colour is faint, so a washed-out photo gets no stated
/// undertone; the typical hue changes with L* between 85 and 50, so exposure errors there shift the
/// undertone a little (see `typicalSkin(atLightness:)`); and the reference itself is uncalibrated.
public struct ToneProfiler: Sendable {
    public var configuration: ToneProfileConfiguration

    public init(configuration: ToneProfileConfiguration = ToneProfileConfiguration()) {
        self.configuration = configuration
    }

    /// - Throws: `ToneProfileError.skinNotMeasured` when the scan has no skin reading, and as
    ///   `profile(_: ToneProfileInput)` does.
    public func profile(_ scan: FaceScanResult) throws -> PersonalColorProfile {
        try profile(try ToneProfileInput(scan: scan))
    }

    /// - Throws: `ToneProfileError.invalidConfiguration` (see `ToneProfileConfiguration.validate()`) or
    ///   `.invalidInput` for a non-finite colour or an out-of-range coverage.
    public func profile(_ input: ToneProfileInput) throws -> PersonalColorProfile {
        let config = configuration
        try config.validate()
        try input.validate()
        let curve = try ReferenceCurve(config.referenceAnchors)

        let skin = input.skin
        let typical = curve.typicalSkin(atLightness: skin.l)
        let measured = Chromaticity(skin), reference = Chromaticity(typical)

        let depthScore = depthScore(skin.l)
        let level = PersonalColorProfile.DepthLevel.allCases[min(Int(depthScore), 9)]
        let depth = PersonalColorProfile.Depth(
            lightness: skin.l, score: depthScore, level: level, lighter: level.offset(by: -1), deeper: level.offset(by: 1)
        )

        let rednessScore = config.logRatio(measured.redness, to: reference.redness) / config.rednessUnit
        let redness = PersonalColorProfile.Redness(
            score: rednessScore,
            label: graded(rednessScore, [.olive, .slightlyOlive, .balanced, .slightlyRosy, .rosy]),
            rednessRatio: measured.redness / reference.redness
        )

        let saturationRatio = measured.saturation / reference.saturation
        let chromaScore = config.logRatio(measured.saturation, to: reference.saturation) / config.chromaUnit
        let chroma = PersonalColorProfile.Chroma(
            score: chromaScore,
            label: graded(chromaScore, [.muted, .slightlyMuted, .balanced, .slightlyClear, .clear]),
            saturationRatio: saturationRatio
        )

        let contrast = contrast(skin: skin, hair: input.hair, iris: input.iris)
        let (confidence, caveats) = assess(
            input, saturationRatio: saturationRatio, withinReference: curve.contains(skin.l), hasContrast: contrast != nil
        )

        let undertoneScore = hueDifference(skin.hueDegrees, typical.hueDegrees) / config.undertoneUnitDegrees
        let hueLabel: PersonalColorProfile.UndertoneLabel = graded(undertoneScore, [.cool, .neutralCool, .neutral, .neutralWarm, .warm])
        let isStated = confidence.color.level != .low && !caveats.contains(.washedOut)

        // Less red turns the hue yellower too, so without this olive skin would also read warm. Olive needs
        // that yellower hue, so a merely less saturated photo of neutral skin never reads olive.
        let oliveLean: PersonalColorProfile.OliveLean =
            !isStated || hueLabel < .neutralWarm || chromaScore >= config.slightScore ? .none
            : redness.label == .olive && chromaScore <= -config.slightScore ? .olive
            : redness.label <= .slightlyOlive ? .slight
            : .none
        let undertone = PersonalColorProfile.Undertone(
            family: oliveLean == .olive ? .olive : PersonalColorProfile.UndertoneFamily(hueLabel),
            hueScore: undertoneScore,
            hueLabel: hueLabel,
            isStated: isStated,
            yellownessRatio: measured.yellowness / reference.yellowness,
            hueDegrees: skin.hueDegrees,
            typicalHueDegrees: typical.hueDegrees
        )

        return PersonalColorProfile(
            skin: skin,
            typicalSkin: typical,
            depth: depth,
            undertone: undertone,
            redness: redness,
            oliveLean: oliveLean,
            chroma: chroma,
            contrast: contrast,
            lips: input.lips.map { lips(skin: skin, $0) },
            confidence: confidence,
            caveats: caveats,
            summary: summary(
                input: input, depth: depth, undertone: undertone, redness: redness, oliveLean: oliveLean, chroma: chroma,
                contrast: contrast, confidence: confidence, caveats: caveats
            )
        )
    }

    /// Piecewise linear through the scale's ends and boundaries, so step k covers scores k ..< k+1.
    private func depthScore(_ lightness: Double) -> Double {
        let config = configuration
        let points = [config.depthScaleLightest] + config.depthBoundaries + [config.depthScaleDeepest]
        for (k, (upper, lower)) in zip(points, points.dropFirst()).enumerated() where lightness > lower {
            return lightness >= upper ? Double(k) : Double(k) + (upper - lightness) / (upper - lower)
        }
        return Double(points.count - 1)
    }

    /// Picks from five labels ordered strongly negative ... strongly positive.
    private func graded<Label>(_ score: Double, _ labels: [Label]) -> Label {
        let c = configuration
        return score <= -c.clearScore ? labels[0]
            : score <= -c.slightScore ? labels[1]
            : score < c.slightScore ? labels[2]
            : score < c.clearScore ? labels[3]
            : labels[4]
    }

    private func contrast(skin: LabColor, hair: LabColor?, iris: LabColor?) -> PersonalColorProfile.Contrast? {
        let config = configuration
        let toHair = hair.map { lightnessRatio(skin, $0) }
        let toEyes = iris.map { lightnessRatio(skin, $0) }
        let parts = [toHair.map { ($0, config.contrastHairWeight) }, toEyes.map { ($0, config.contrastEyeWeight) }].compactMap { $0 }
        guard !parts.isEmpty else { return nil }
        let ratio = exp(parts.reduce(0) { $0 + log($1.0) * $1.1 } / parts.reduce(0) { $0 + $1.1 })
        return PersonalColorProfile.Contrast(
            ratio: ratio,
            level: ratio >= config.contrastHighRatio ? .high : ratio >= config.contrastMediumRatio ? .medium : .low,
            skinToHair: toHair,
            skinToEyes: toEyes
        )
    }

    private func lips(skin: LabColor, _ lips: LipColors) -> PersonalColorProfile.Lips {
        let config = configuration
        let depthRatio = Chromaticity.scale(skin.l) / Chromaticity.scale(lips.lower.l)
        let hueShift = hueDifference(lips.lower.hueDegrees, skin.hueDegrees)
        let depth: PersonalColorProfile.LipDepth =
            depthRatio >= config.lipMuchDeeperRatio ? .muchDeeper
            : depthRatio >= config.lipDeeperRatio ? .deeper
            : depthRatio >= config.lipSlightlyDeeperRatio ? .slightlyDeeper
            : depthRatio >= config.lipLighterRatio ? .similar
            : .lighter
        let color: PersonalColorProfile.LipColor =
            lips.lower.b < 0 ? .bluer
            : hueShift <= config.lipMuchRedderHueShift ? .muchRedder
            : hueShift <= config.lipRedderHueShift ? .redder
            : hueShift >= config.lipBrownerHueShift ? .browner
            : .similar
        return PersonalColorProfile.Lips(
            upper: lips.upper,
            lower: lips.lower,
            depthRatio: depthRatio,
            depth: depth,
            hueShift: hueShift,
            color: color,
            isTwoTone: lips.isTwoTone,
            twoToneNote: lips.isTwoTone
                ? "Your upper lip is naturally deeper and browner than your lower lip, so sheer lip colours show both tones; for one even colour, line and fill the upper lip or choose a more opaque formula."
                : nil
        )
    }

    private func assess(
        _ input: ToneProfileInput, saturationRatio: Double, withinReference: Bool, hasContrast: Bool
    ) -> (PersonalColorProfile.Confidence, [PersonalColorProfile.Caveat]) {
        let config = configuration
        var depth = 1.0, color = 1.0, contrast = 1.0
        // The model's own limits lower confidence but aren't the photo's fault.
        var modelColorFactor = 1.0
        var caveats: Set<PersonalColorProfile.Caveat> = []
        func apply(_ caveat: PersonalColorProfile.Caveat, _ factors: ConfidenceFactors) {
            caveats.insert(caveat)
            depth *= factors.depth
            color *= factors.color
            contrast *= factors.contrast
        }

        // A fixed order, so the products (and therefore the profile) are bit-identical on every run.
        for issue in QualityIssue.allCases where input.issues.contains(issue) {
            guard let caveat = PersonalColorProfile.Caveat(issue) else { continue }
            apply(caveat, config.issuePenalties[issue] ?? ConfidenceFactors(depth: 1, color: 1, contrast: 1))
        }
        // An ordinary photo whose lighting wasn't reported as checked is treated as unchecked.
        let lightingChecked = input.lightingChecked ?? (input.source == .calibrated)
        if !lightingChecked {
            apply(.lightingNotChecked, config.uncheckedLightingFactors)
        }
        if saturationRatio < config.minSaturationRatio {
            apply(.washedOut, ConfidenceFactors(depth: 1, color: config.washedOutFactor, contrast: 1))
        }
        if !withinReference {
            caveats.insert(.outsideReference)
            modelColorFactor *= config.outsideReferenceFactor
        }
        if let coverage = input.skinRegionCoverage, coverage < config.minSkinRegionCoverage {
            apply(.partialSkin, ConfidenceFactors(depth: config.partialSkinFactor, color: config.partialSkinFactor, contrast: 1))
        }
        if input.hair != nil, input.hairIsEstimated {
            apply(.hairEstimated, ConfidenceFactors(depth: 1, color: 1, contrast: config.estimatedHairFactor))
        }
        if (input.hair == nil) != (input.iris == nil) {
            contrast *= config.singleFeatureContrastFactor
        }
        if input.hair == nil { caveats.insert(.hairNotMeasured) }
        if input.iris == nil { caveats.insert(.eyesNotMeasured) }
        if input.lips == nil { caveats.insert(.lipsNotMeasured) }

        func rating(_ value: Double) -> PersonalColorProfile.Rating {
            PersonalColorProfile.Rating(
                value: value,
                level: value >= config.highConfidence ? .high : value >= config.mediumConfidence ? .medium : .low
            )
        }
        let confidence = PersonalColorProfile.Confidence(
            depth: rating(input.source == .photo ? min(depth, config.photoDepthConfidenceCap) : depth),
            color: rating(color * modelColorFactor),
            contrast: hasContrast ? rating(contrast) : nil,
            photoQuality: rating(min(depth, color))
        )
        return (confidence, PersonalColorProfile.Caveat.allCases.filter(caveats.contains))
    }

    private func summary(
        input: ToneProfileInput,
        depth: PersonalColorProfile.Depth,
        undertone: PersonalColorProfile.Undertone,
        redness: PersonalColorProfile.Redness,
        oliveLean: PersonalColorProfile.OliveLean,
        chroma: PersonalColorProfile.Chroma,
        contrast: PersonalColorProfile.Contrast?,
        confidence: PersonalColorProfile.Confidence,
        caveats: [PersonalColorProfile.Caveat]
    ) -> String {
        let name = depth.level.name
        var skin = name.prefix(1).uppercased() + name.dropFirst() + " skin"
        if input.source == .calibrated, confidence.depth.level == .low { skin += " (depth uncertain)" }

        let colorStated = undertone.isStated
        var parts: [String]
        if colorStated {
            // The words follow `family`, and only name a redness that `redness.label` agrees with: "golden"
            // is warmth from more yellow (red about typical), "rosy" needs red above typical, "olive" below.
            let rosy = redness.label > .balanced
            let family = switch undertone.family {
            case .olive: "an olive"
            case .warm where redness.label == .balanced: "a warm, golden"
            case .cool where rosy: "a cool, rosy"
            default: "a \(undertone.family.name)"
            }
            let lean = switch (oliveLean, redness.label) {
            case (.slight, _): " and a slight olive lean"
            case (_, .slightlyRosy) where undertone.family != .cool: " and a slight rosy lean"
            case (_, .rosy) where undertone.family != .cool: " and a rosy lean"
            default: ""
            }
            let colouring = switch chroma.label {
            case .muted: "soft, muted colouring"
            case .slightlyMuted: "slightly soft colouring"
            case .balanced: "moderate colouring"
            case .slightlyClear: "slightly vivid colouring"
            case .clear: "clear, vivid colouring"
            }
            parts = [skin + " with \(family) undertone" + lean, colouring]
        } else {
            let reason = caveats.lazy.compactMap(\.colorReason).first ?? "of the photo's quality"
            parts = [skin + "; undertone unclear because " + reason]
        }
        if let contrast {
            let with = switch (contrast.skinToHair, contrast.skinToEyes) {
            case (.some, .some): "your hair and eyes"
            case (.some, nil): "your hair"
            default: "your eyes"
            }
            parts.append("\(contrast.level.rawValue) contrast with \(with)")
        }
        var text = parts.joined(separator: "; ") + "."
        if input.source == .photo {
            text += colorStated
                ? " The depth and undertone are estimates from this photo; please confirm them."
                : " The depth is an estimate from this photo; please confirm it."
        }
        return text
    }
}
