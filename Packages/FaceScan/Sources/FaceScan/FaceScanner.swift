import CoreGraphics
import Foundation
import ImageIO

public enum FaceScanError: Error, Equatable, Sendable {
    case noFaceFound
    /// A face was found but Vision didn't return the eye, brow, nose, lip and contour landmarks.
    case faceLandmarksUnavailable
    /// The image (or a mask) couldn't be drawn into an sRGB bitmap.
    case unsupportedImage
    case visionFailed(String)
}

/// Optional mattes from the camera (e.g. AVSemanticSegmentationMatte). When given, they replace the
/// built-in estimates. Grayscale, white = present, any resolution, stored in the same raw layout as the
/// photo: they are oriented with the photo's EXIF orientation and stretched to its size.
public struct FaceScanMasks: Sendable {
    public var hair: CGImage?
    public var skin: CGImage?
    /// Glasses (e.g. AVSemanticSegmentationMatte.glasses). Where it covers an under-eye band or its
    /// cheek, the under-eyes aren't compared.
    public var glasses: CGImage?

    public init(hair: CGImage? = nil, skin: CGImage? = nil, glasses: CGImage? = nil) {
        self.hair = hair
        self.skin = skin
        self.glasses = glasses
    }
}

/// Measures skin, lip, eye and hair colour from a single face photo.
///
/// From Swift concurrency, use the `async` `scan`. The synchronous one blocks its thread inside Vision,
/// whose blocking `perform` waits on work that itself needs Swift's cooperative threads, so as many
/// concurrent synchronous scans as there are CPU cores, all inside tasks, deadlock (seen on macOS 27.2;
/// 16 concurrent scans on GCD threads were fine). Neither holds shared state. Both process the image
/// at full resolution; downscale very large photos (e.g. 48 MP) first.
public struct FaceScanner: Sendable {
    public var configuration: FaceScanConfiguration

    /// Runs async scans off Swift's cooperative thread pool (see the type's note), one at a time so
    /// concurrent callers don't each hold a full-size bitmap at once.
    private static let queue = DispatchQueue(label: "FaceScan.scan", qos: .userInitiated)

    public init(configuration: FaceScanConfiguration = FaceScanConfiguration()) {
        self.configuration = configuration
    }

    /// The synchronous `scan`, run on a private serial dispatch queue. Safe to call concurrently from
    /// tasks; concurrent calls run one after another.
    public func scan(
        _ image: CGImage,
        orientation: CGImagePropertyOrientation = .up,
        masks: FaceScanMasks = FaceScanMasks()
    ) async throws -> FaceScanResult {
        try await withCheckedThrowingContinuation { continuation in
            Self.queue.async {
                continuation.resume(with: Result { try self.scan(image, orientation: orientation, masks: masks) })
            }
        }
    }

    /// - Parameters:
    ///   - image: The photo as stored (not yet rotated).
    ///   - orientation: Its EXIF orientation.
    /// - Throws: `FaceScanError.noFaceFound` when there is no face.
    public func scan(
        _ image: CGImage,
        orientation: CGImagePropertyOrientation = .up,
        masks: FaceScanMasks = FaceScanMasks()
    ) throws -> FaceScanResult {
        let bitmap = try SRGBBitmap(image, orientation: orientation)
        let hairMask = try masks.hair.map { try GrayMask($0, orientation: orientation) }
        let skinMask = try masks.skin.map { try GrayMask($0, orientation: orientation) }
        let glassesMask = try masks.glasses.map { try GrayMask($0, orientation: orientation) }
        let detection = try VisionFaceDetector.detect(in: bitmap, wantsPersonMask: hairMask == nil)
        return try measure(
            bitmap: bitmap, face: detection.face,
            personMask: detection.personMask, hairMask: hairMask, skinMask: skinMask, glassesMask: glassesMask
        )
    }

    /// Everything after face detection. Separate so it can be tested with hand-built landmarks.
    func measure(
        bitmap: SRGBBitmap,
        face: DetectedFace,
        personMask: GrayMask?,
        hairMask: GrayMask?,
        skinMask: GrayMask?,
        glassesMask: GrayMask? = nil
    ) throws -> FaceScanResult {
        guard let layout = RegionLayout.make(face.landmarks, imageWidth: bitmap.width, imageHeight: bitmap.height) else {
            throw FaceScanError.faceLandmarksUnavailable
        }
        let config = configuration
        var issues: [QualityIssue] = []
        func within(_ mask: GrayMask?) -> (Int, Int) -> Bool {
            guard let mask else { return { _, _ in true } }
            return { x, y in
                mask.value(imageX: x, imageY: y, imageWidth: bitmap.width, imageHeight: bitmap.height) >= config.maskThreshold
            }
        }
        func collect(_ shape: RegionShape, mask: GrayMask? = nil) -> RegionPixels {
            Sampler.collect(shape, in: bitmap, configuration: config, include: within(mask))
        }

        if face.faceCount > 1 { issues.append(.multipleFaces) }
        if layout.frame.unit < config.minInterPupilDistance { issues.append(.faceTooSmall) }
        if abs(face.yawDegrees ?? 0) > config.maxYawDegrees || abs(face.pitchDegrees ?? 0) > config.maxPitchDegrees {
            issues.append(.headTurned)
        }

        // Skin and lips, read before deciding whether the photo has colour at all.
        let skinPixels = layout.skin.map { collect($0, mask: skinMask) }
        var skin = measureSkin(layout.skin, pixels: skinPixels)
        let upperPixels = layout.upperLip.map { collect($0) } ?? RegionPixels()
        let lowerPixels = layout.lowerLip.map { collect($0) } ?? RegionPixels()
        // Shine is removed from both lips alike so a glossy lower lip doesn't skew the comparison.
        let upperReading = RobustStatistics.reading(RobustStatistics.withoutShine(upperPixels.colors, configuration: config), configuration: config)
        let lowerReading = RobustStatistics.reading(RobustStatistics.withoutShine(lowerPixels.colors, configuration: config), configuration: config)

        let color = Self.colorEvidence(
            skin: skin?.combined.lab, lips: [upperReading, lowerReading].compactMap { $0?.lab }, configuration: config
        )
        let hasNoColor = color == .absent
        if hasNoColor { issues.append(.noColor) }
        if color == .greySkinUnderTintedLight { issues.append(.colorCast) }
        if color != .present { skin = nil }
        if skin == nil { issues.append(.skinNotMeasurable) }

        // Lips
        var lips: LipReading?
        if !hasNoColor, let upper = upperReading, let lower = lowerReading,
           Self.looksLikeLip(upper.lab, configuration: config),
           Self.looksLikeLip(lower.lab, configuration: config) {
            lips = LipReading(
                upper: upper, lower: lower,
                difference: LipDifference(upper: upper.lab, lower: lower.lab),
                isTwoTone: LipReading.isTwoTone(upper: upper.lab, lower: lower.lab, configuration: config)
            )
        } else {
            issues.append(.lipsNotMeasurable)
        }

        // Eyes
        let (eyes, eyeWhite) = hasNoColor ? (nil, nil) : measureEyes(layout.eyes, collect: { collect($0) })
        if eyes == nil { issues.append(.eyesNotMeasurable) }

        // Lighting, judged only from clipping, left/right ratios and the eye whites.
        let measured = skinPixels + [upperPixels, lowerPixels]
        let total = max(1, measured.reduce(0) { $0 + $1.total })
        if Double(measured.reduce(0) { $0 + $1.clippedHighlights }) / Double(total) > config.maxClippedFraction {
            issues.append(.clippedHighlights)
        }
        if Double(measured.reduce(0) { $0 + $1.clippedShadows }) / Double(total) > config.maxClippedFraction {
            issues.append(.clippedShadows)
        }
        let cheekRatio = skin.flatMap { cheekLuminanceRatio(skin: $0, shapes: layout.skin, pixels: skinPixels) }
        if let cheekRatio, cheekRatio > config.maxCheekLuminanceRatio {
            issues.append(.unevenLighting)
        }
        if let eyeWhite {
            if eyeWhite.lab.chroma > config.maxEyeWhiteChroma { issues.append(.colorCast) }
            if eyeWhite.lab.l < config.minEyeWhiteLightness { issues.append(.underexposed) }
        }

        // Pigmentation reads the finished issue list and never adds to it.
        let pigmentation = measurePigmentation(PigmentationContext(
            layout: layout, skin: skin, skinPixels: skinPixels, lips: lips, eyes: eyes, face: face, issues: issues,
            cheekLuminanceRatio: cheekRatio,
            collect: { shape, masked in collect(shape, mask: masked ? skinMask : nil) },
            glassesCover: { shape in
                guard let glassesMask else { return false }
                return Sampler.collect(shape, in: bitmap, configuration: config, include: within(glassesMask)).total > 0
            }
        ))

        // Hair
        let hairPixels: RegionPixels?
        if let hairMask {
            hairPixels = collect(layout.hair, mask: hairMask)
        } else if let personMask {
            hairPixels = collect(layout.hair, mask: personMask)
        } else {
            hairPixels = nil
        }
        let hair = hasNoColor ? nil : measureHair(skin: skin?.combined.lab, pixels: hairPixels, fromSuppliedMask: hairMask != nil)

        return FaceScanResult(
            imageWidth: bitmap.width,
            imageHeight: bitmap.height,
            face: FaceGeometry(
                interPupilDistance: layout.frame.unit,
                rollDegrees: face.rollDegrees, yawDegrees: face.yawDegrees, pitchDegrees: face.pitchDegrees
            ),
            skin: skin,
            lips: lips,
            eyes: eyes,
            hair: hair,
            eyeWhite: eyeWhite,
            issues: QualityIssue.allCases.filter(issues.contains),
            regions: layout.allShapes.filter { !$0.isEmpty }.map {
                ScanRegion(kind: $0.kind, outline: $0.outline.map(\.cgPoint), holes: $0.holes.map { $0.map(\.cgPoint) })
            },
            pigmentation: pigmentation
        )
    }

    enum ColorEvidence: Equatable {
        /// Skin (or, failing that, lips) has colour: measure normally.
        case present
        /// Black and white or heavily desaturated: no colour reading would mean anything.
        case absent
        /// Skin is nearly grey but the lips still have colour: very pale skin under a cool or
        /// otherwise tinted light, so the light is the problem, not the photo.
        case greySkinUnderTintedLight
    }

    /// A black-and-white photo has grey skin *and* grey lips. Very pale skin under a cool cast can come
    /// out almost grey too, but its lips keep their colour, so the lips decide when they were read;
    /// without them the skin alone does. Both use `minSkinSaturation` on C*/(L*+16).
    static func colorEvidence(skin: LabColor?, lips: [LabColor], configuration: FaceScanConfiguration) -> ColorEvidence {
        let isGrey = { (c: LabColor) in RobustStatistics.saturation(c) < configuration.minSkinSaturation }
        let skinIsGrey = skin.map(isGrey)
        guard !lips.isEmpty else { return skinIsGrey == true ? .absent : .present }
        if lips.allSatisfy(isGrey) {
            // Grey lips with unmeasured skin (e.g. an empty skin mask) still mean no colour.
            return skinIsGrey == false ? .present : .absent
        }
        return skinIsGrey == true ? .greySkinUnderTintedLight : .present
    }

    /// Teeth, which can fill a lip band in a wide smile, are close to neutral: a*/(L*+16) of about
    /// −0.01 to 0.03 under neutral light. Lips of every depth are redder than that, so the check uses
    /// the lip alone; comparing with the skin would demand redder lips from deeper skin.
    static func looksLikeLip(_ color: LabColor, configuration: FaceScanConfiguration) -> Bool {
        color.a / (color.l + 16) >= configuration.lipMinRedness
    }

    /// Brighter-to-darker ratio of the cheeks' luminance, or `nil` when they can't be compared.
    ///
    /// Each cheek's lightness is a low percentile of its pixels after shine and outlier removal, not
    /// the median: a soft sheen too faint to filter only ever adds light, and it raises a median far
    /// more on deep skin than on light skin. A cheek dropped from the skin reading still counts when
    /// it looks like the other cheek in shadow (strong side light), but not when something covers it.
    func cheekLuminanceRatio(skin: SkinReading, shapes: [RegionShape], pixels: [RegionPixels]) -> Double? {
        func cheek(_ kind: RegionKind) -> (reading: SkinRegionReading, colors: [LabColor])? {
            guard let i = shapes.firstIndex(where: { $0.kind == kind }),
                  let reading = skin.regions.first(where: { $0.region == kind }) else { return nil }
            return (reading, pixels[i].colors)
        }
        guard let left = cheek(.leftCheek), let right = cheek(.rightCheek),
              let l = left.reading.reading?.lab, let r = right.reading.reading?.lab
        else { return nil }
        let (lighter, darker) = l.l >= r.l ? (l, r) : (r, l)
        guard (left.reading.isIncluded && right.reading.isIncluded)
                || Self.couldBeInShadow(darker, of: lighter, configuration: configuration),
              let lightnessL = unshoneLightness(left.colors), let lightnessR = unshoneLightness(right.colors)
        else { return nil }
        let yl = ColorMath.luminance(fromLightness: lightnessL), yr = ColorMath.luminance(fromLightness: lightnessR)
        guard min(yl, yr) > 0 else { return .infinity }
        return max(yl, yr) / min(yl, yr)
    }

    /// A region's L* at `cheekLightnessPercentile` after shine and outlier removal: its unshone
    /// surface, which a faint sheen (only ever added light) can't lift the way it lifts a median.
    func unshoneLightness(_ colors: [LabColor]) -> Double? {
        let kept = RobustStatistics.inliers(RobustStatistics.withoutShine(colors, configuration: configuration),
                                            configuration: configuration).map(\.l).sorted()
        guard !kept.isEmpty else { return nil }
        return kept[min(kept.count - 1, Int(Double(kept.count) * configuration.cheekLightnessPercentile))]
    }

    /// Whether `darker` looks like `lighter` under less light (see `shadingComparison`). `false` when
    /// that can't be judged, so a dropped cheek isn't compared on a guess.
    static func couldBeInShadow(_ darker: LabColor, of lighter: LabColor, configuration: FaceScanConfiguration) -> Bool {
        guard let c = shadingComparison(darker, against: lighter) else { return false }
        return abs(c.saturationRatio - 1) <= configuration.shadowMaxSaturationChange
            && abs(c.hueDifference) <= configuration.shadowMaxHueDifference
    }

    /// Below this C*/(L*+16) a re-lit reference has no usable hue or saturation to compare against
    /// (a grey reference gives float noise around 1e-17). A numerical guard, not a tuning threshold.
    static let minComparableSaturation = 1e-3

    /// `color` compared with `reference` re-lit to the same luminance: the ratio of their C*/(L*+16)
    /// and their hue difference. Both are 1 and 0 when `color` is just `reference` in more or less
    /// light. Re-lighting in linear light keeps this exact for very dark colours too, where Lab's own
    /// shading invariance (above L* ≈ 8) no longer holds. `nil` when the re-lit reference is grey.
    static func shadingComparison(_ color: LabColor, against reference: LabColor) -> (saturationRatio: Double, hueDifference: Double)? {
        let relitReference = relit(reference, toLightness: color.l)
        let expected = RobustStatistics.saturation(relitReference)
        guard expected >= minComparableSaturation else { return nil }
        return (RobustStatistics.saturation(color) / expected, color.hueDifference(from: relitReference))
    }

    /// `reference` under more or less light, scaled in linear light so its luminance gives `lightness`.
    static func relit(_ reference: LabColor, toLightness lightness: Double) -> LabColor {
        let scale = ColorMath.luminance(fromLightness: lightness) / max(ColorMath.luminance(fromLightness: reference.l), 1e-9)
        let (r, g, b) = ColorMath.linearRGB(from: reference)
        return ColorMath.lab(linearRed: r * scale, green: g * scale, blue: b * scale)
    }

    /// Drops regions that disagree with the most typical one (the region closest to all others), so a
    /// fringe over the forehead or a beard on the chin can't drag the combined reading.
    func measureSkin(_ shapes: [RegionShape], pixels: [RegionPixels]) -> SkinReading? {
        let config = configuration
        let inliers = pixels.map {
            RobustStatistics.inliers(RobustStatistics.withoutShine($0.colors, configuration: config), configuration: config)
        }
        let readings = inliers.map { RobustStatistics.reading($0, configuration: config) }
        let measured = readings.indices.filter { readings[$0] != nil }
        guard let typical = measured.min(by: { i, j in
            let di = measured.reduce(0.0) { $0 + Self.skinDisagreement(readings[i]!.lab, readings[$1]!.lab) }
            let dj = measured.reduce(0.0) { $0 + Self.skinDisagreement(readings[j]!.lab, readings[$1]!.lab) }
            return di < dj
        }) else { return nil }
        let included = measured.filter {
            Self.skinDisagreement(readings[$0]!.lab, readings[typical]!.lab) <= config.skinRegionDisagreementLimit
        }
        guard let combined = RobustStatistics.reading(included.flatMap { inliers[$0] }, configuration: config) else {
            return nil
        }
        return SkinReading(
            combined: combined,
            regions: shapes.indices.map {
                SkinRegionReading(region: shapes[$0].kind, reading: readings[$0], isIncluded: included.contains($0))
            }
        )
    }

    func measureEyes(_ eyes: [EyeLayout], collect: (RegionShape) -> RegionPixels) -> (EyeReading?, ColorReading?) {
        let config = configuration
        var irisReadings: [ColorReading?] = []
        var irisPool: [LabColor] = []
        var whitePool: [LabColor] = []
        for eye in eyes {
            var reading: ColorReading?
            defer { irisReadings.append(reading) }
            guard eye.openness >= config.minEyeOpenness else { continue }
            let opening = collect(RegionShape(kind: eye.white.kind, outline: eye.opening))
            guard opening.total > 0,
                  Double(opening.clippedHighlights) / Double(opening.total) <= config.maxEyeGlareFraction
            else { continue }
            let irisInliers = RobustStatistics.inliers(collect(eye.iris).colors, configuration: config)
            let whiteInliers = RobustStatistics.inliers(
                RobustStatistics.eyeWhiteCandidates(collect(eye.white).colors), configuration: config
            )
            // Without a lighter eye white around it, the "iris" may be a lens, a shadow or a closed lid.
            guard let iris = RobustStatistics.reading(irisInliers, configuration: config),
                  let white = RobustStatistics.reading(whiteInliers, configuration: config),
                  white.lab.l - iris.lab.l >= config.minIrisToEyeWhiteContrast
            else { continue }
            reading = iris
            irisPool += irisInliers
            whitePool += whiteInliers
        }
        let eyeWhite = RobustStatistics.reading(whitePool, configuration: config)
        guard let iris = RobustStatistics.reading(irisPool, configuration: config) else { return (nil, eyeWhite) }
        return (EyeReading(iris: iris, left: irisReadings.first ?? nil, right: irisReadings.dropFirst().first ?? nil), eyeWhite)
    }

    /// With a supplied hair mask, its pixels are the hair. Otherwise hair is the person's pixels in the
    /// band over the head that skin in shadow couldn't look like, and only when they cover most of the
    /// band: a bald, shaved or thinning scalp gives `nil`, never a guess. Without either mask there is
    /// no reading.
    func measureHair(skin: LabColor?, pixels: RegionPixels?, fromSuppliedMask: Bool) -> HairReading? {
        let config = configuration
        guard let pixels, pixels.total > 0 else { return nil }
        if fromSuppliedMask {
            return RobustStatistics.reading(pixels.colors, configuration: config).map { HairReading(color: $0, source: .suppliedMask) }
        }
        guard let skin else { return nil }
        let nonSkin = pixels.colors.filter { Self.isDistinctFromSkin($0, skin: skin, configuration: config) }
        guard Double(nonSkin.count) / Double(pixels.total) >= config.hairMinCoverage,
              let reading = RobustStatistics.reading(nonSkin, configuration: config),
              Self.isDistinctFromSkin(reading.lab, skin: skin, configuration: config)
        else { return nil }
        return HairReading(color: reading, source: .estimate)
    }

    /// Compared with the skin re-lit to the pixel's own luminance, so how much darker or lighter the
    /// pixel is never counts: skin in shadow keeps its hue and gets no more neutral (bounce light off
    /// skin often makes it more saturated), so only a clearly more neutral pixel or a clearly different
    /// hue marks it as not skin. These per-pixel limits are looser than `couldBeInShadow`'s, which
    /// compares whole-region medians, because single pixels are noisy, most of all in deep shadow.
    /// See the hair section of `FaceScanConfiguration` for what this can't separate. `false` when the
    /// skin is too grey to compare with, so nothing is called hair on a guess.
    static func isDistinctFromSkin(_ color: LabColor, skin: LabColor, configuration: FaceScanConfiguration) -> Bool {
        guard let c = shadingComparison(color, against: skin) else { return false }
        return c.saturationRatio <= configuration.hairMaxRelativeSaturation
            || abs(c.hueDifference) >= configuration.hairMinHueDifference
    }

    /// ΔE*ab with lightness counted at half weight (as CMC l:c = 2:1 does), so the ordinary shading across
    /// a face doesn't drop a region, while hair, stubble or lenses, which also change chroma, still do.
    static func skinDisagreement(_ x: LabColor, _ y: LabColor) -> Double {
        let dl = (x.l - y.l) / 2, da = x.a - y.a, db = x.b - y.b
        return (dl * dl + da * da + db * db).squareRoot()
    }
}
