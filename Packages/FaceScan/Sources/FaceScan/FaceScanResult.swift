import CoreGraphics

/// Everything measured from one photo. Coordinates are upright image pixels, top-left origin,
/// after the photo's EXIF orientation has been applied.
public struct FaceScanResult: Codable, Sendable, Equatable {
    public var imageWidth: Int
    public var imageHeight: Int
    public var face: FaceGeometry
    public var skin: SkinReading?
    public var lips: LipReading?
    public var eyes: EyeReading?
    /// `nil` when hair can't be told apart from skin or background, or there isn't enough of it.
    public var hair: HairReading?
    /// The whites of the eyes. Reported for white-balance and exposure checks; no correction is applied.
    public var eyeWhite: ColorReading?
    /// Reasons the photo may be unreliable; the app can ask for a retake when this is non-empty.
    public var issues: [QualityIssue]
    /// Where each reading was sampled.
    public var regions: [ScanRegion]
    /// Under-eyes and the skin around the mouth against the cheeks. `nil` when there was no skin
    /// reading, and in results stored before it existed.
    public var pigmentation: PigmentationReading?

    public init(
        imageWidth: Int, imageHeight: Int, face: FaceGeometry, skin: SkinReading?, lips: LipReading?,
        eyes: EyeReading?, hair: HairReading?, eyeWhite: ColorReading?, issues: [QualityIssue], regions: [ScanRegion],
        pigmentation: PigmentationReading? = nil
    ) {
        self.imageWidth = imageWidth
        self.imageHeight = imageHeight
        self.face = face
        self.skin = skin
        self.lips = lips
        self.eyes = eyes
        self.hair = hair
        self.eyeWhite = eyeWhite
        self.issues = issues
        self.regions = regions
        self.pigmentation = pigmentation
    }
}

/// A robust colour summary of one region.
public struct ColorReading: Codable, Sendable, Equatable {
    /// Per-channel median of the kept pixels.
    public var lab: LabColor
    /// `lab` as `#RRGGBB` sRGB.
    public var hex: String
    /// Pixels kept after dropping clipped pixels and outliers.
    public var sampleCount: Int
    /// Median ΔE*ab of kept pixels from `lab`. Larger means a less uniform region.
    public var spread: Double

    public init(lab: LabColor, hex: String, sampleCount: Int, spread: Double) {
        self.lab = lab
        self.hex = hex
        self.sampleCount = sampleCount
        self.spread = spread
    }
}

public struct FaceGeometry: Codable, Sendable, Equatable {
    /// Distance between the pupils in pixels; a proxy for how many pixels the face covers.
    public var interPupilDistance: Double
    /// Head pose from Vision, in degrees; `nil` when Vision doesn't report it.
    public var rollDegrees: Double?
    public var yawDegrees: Double?
    public var pitchDegrees: Double?

    public init(interPupilDistance: Double, rollDegrees: Double?, yawDegrees: Double?, pitchDegrees: Double?) {
        self.interPupilDistance = interPupilDistance
        self.rollDegrees = rollDegrees
        self.yawDegrees = yawDegrees
        self.pitchDegrees = pitchDegrees
    }
}

public struct SkinReading: Codable, Sendable, Equatable {
    /// Pooled pixels of every included region.
    public var combined: ColorReading
    public var regions: [SkinRegionReading]

    public init(combined: ColorReading, regions: [SkinRegionReading]) {
        self.combined = combined
        self.regions = regions
    }
}

public struct SkinRegionReading: Codable, Sendable, Equatable {
    public var region: RegionKind
    /// `nil` when too few usable pixels were found.
    public var reading: ColorReading?
    /// `false` when the region disagreed strongly with the others (fringe, beard, glasses) or had no reading.
    public var isIncluded: Bool

    public init(region: RegionKind, reading: ColorReading?, isIncluded: Bool) {
        self.region = region
        self.reading = reading
        self.isIncluded = isIncluded
    }
}

public struct LipReading: Codable, Sendable, Equatable {
    public var upper: ColorReading
    public var lower: ColorReading
    public var difference: LipDifference
    /// The upper lip is darker *and* browner than the lower, rather than just shadowed.
    public var isTwoTone: Bool

    public init(upper: ColorReading, lower: ColorReading, difference: LipDifference, isTwoTone: Bool) {
        self.upper = upper
        self.lower = lower
        self.difference = difference
        self.isTwoTone = isTwoTone
    }
}

public struct EyeReading: Codable, Sendable, Equatable {
    /// Pooled iris pixels from every measurable eye.
    public var iris: ColorReading
    /// Per eye, as seen in the image (viewer's left/right). `nil` when that eye wasn't measurable.
    public var left: ColorReading?
    public var right: ColorReading?

    public init(iris: ColorReading, left: ColorReading?, right: ColorReading?) {
        self.iris = iris
        self.left = left
        self.right = right
    }
}

public struct HairReading: Codable, Sendable, Equatable {
    public enum Source: String, Codable, Sendable {
        /// From the caller's hair mask.
        case suppliedMask
        /// From pixels around the top of the head that belong to the person but don't look like skin.
        /// A hat or head covering can't be told apart from hair this way.
        case estimate
    }

    public var color: ColorReading
    public var source: Source

    public init(color: ColorReading, source: Source) {
        self.color = color
        self.source = source
    }
}

public enum QualityIssue: String, Codable, Sendable, CaseIterable {
    /// The photo has no colour (black and white, or heavily desaturated), so no colour is reported:
    /// skin, lips, eyes and hair are all `nil`, and their not-measurable issues are listed too.
    case noColor
    case multipleFaces
    case faceTooSmall
    case headTurned
    /// The two cheeks are lit very differently.
    case unevenLighting
    case clippedHighlights
    case clippedShadows
    /// The light is tinted: the eye whites are, or the skin came out almost grey while the lips kept
    /// their colour (very pale skin under a cool light). In the second case skin isn't reported.
    case colorCast
    /// The eye whites are dark, so the whole photo is underexposed (judged without using skin lightness).
    case underexposed
    case skinNotMeasurable
    case eyesNotMeasurable
    case lipsNotMeasurable
}

/// Left and right are as seen in the image (viewer's side), because a front-camera photo may or may
/// not be mirrored.
public enum RegionKind: String, Codable, Sendable, CaseIterable {
    case leftCheek, rightCheek, forehead, chin
    case upperLip, lowerLip
    case leftIris, rightIris
    case leftEyeWhite, rightEyeWhite
    case hair
    /// Pigmentation sites (see `PigmentationReading`).
    case leftUnderEye, rightUnderEye
    case aboveLip, leftMouthCorner, rightMouthCorner, belowLip
    /// The lower cheek beside each mouth corner, outside the smile fold: a check that the skin around
    /// the mouth is deeper than the skin next to it, not just the whole lower face.
    case leftLowerCheek, rightLowerCheek
}

/// A sampled area as polygons in upright image pixels (top-left origin): inside `outline`, outside
/// every hole. Pixels may additionally be filtered by masks and outlier rejection.
public struct ScanRegion: Codable, Sendable, Equatable {
    public var kind: RegionKind
    public var outline: [CGPoint]
    public var holes: [[CGPoint]]

    public init(kind: RegionKind, outline: [CGPoint], holes: [[CGPoint]] = []) {
        self.kind = kind
        self.outline = outline
        self.holes = holes
    }
}
