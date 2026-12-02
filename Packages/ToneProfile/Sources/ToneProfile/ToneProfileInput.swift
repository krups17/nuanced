import FaceScan

public enum ToneProfileError: Error, Equatable, Sendable {
    /// The scan has no skin reading, so there is nothing to profile.
    case skinNotMeasured
    /// The photo has no colour (black and white, or heavily desaturated): ask for a colour photo.
    case noColor
    /// A colour has a NaN or infinite component, or a value is out of range.
    case invalidInput(String)
    /// See `ToneProfileConfiguration.validate()`.
    case invalidConfiguration(String)
}

/// The measured colours a profile is built from: either mapped from a `FaceScanResult` or given directly.
public struct ToneProfileInput: Codable, Sendable, Equatable {
    public enum Source: String, Codable, Sendable {
        /// An ordinary photo: depth is an estimate for the user to confirm, and its confidence is capped.
        case photo
        /// Colours measured against a known reference (a colour chart or an instrument).
        case calibrated
    }

    public var skin: LabColor
    public var lips: LipColors?
    public var iris: LabColor?
    public var hair: LabColor?
    /// The hair colour was estimated from around the head rather than taken from a hair mask.
    public var hairIsEstimated: Bool
    /// Fraction (0...1) of the skin regions that went into `skin`; `nil` when unknown.
    public var skinRegionCoverage: Double?
    /// Whether the photo's lighting could be checked for a colour cast and underexposure (FaceScan needs the
    /// eye whites for that). `nil` means not reported: treated as unchecked for a `.photo` and as checked
    /// for `.calibrated` input.
    public var lightingChecked: Bool?
    public var issues: [QualityIssue]
    public var source: Source

    public init(
        skin: LabColor,
        lips: LipColors? = nil,
        iris: LabColor? = nil,
        hair: LabColor? = nil,
        hairIsEstimated: Bool = false,
        skinRegionCoverage: Double? = nil,
        lightingChecked: Bool? = nil,
        issues: [QualityIssue] = [],
        source: Source = .photo
    ) {
        self.skin = skin
        self.lips = lips
        self.iris = iris
        self.hair = hair
        self.hairIsEstimated = hairIsEstimated
        self.skinRegionCoverage = skinRegionCoverage
        self.lightingChecked = lightingChecked
        self.issues = issues
        self.source = source
    }

    /// - Throws: `ToneProfileError.noColor` for a black-and-white photo, otherwise `.skinNotMeasured` when the
    ///   scan has no skin reading.
    public init(scan: FaceScanResult) throws {
        if scan.issues.contains(.noColor) { throw ToneProfileError.noColor }
        guard let skin = scan.skin else { throw ToneProfileError.skinNotMeasured }
        self.init(
            skin: skin.combined.lab,
            lips: scan.lips.map { LipColors(upper: $0.upper.lab, lower: $0.lower.lab, isTwoTone: $0.isTwoTone) },
            iris: scan.eyes?.iris.lab,
            hair: scan.hair?.color.lab,
            hairIsEstimated: scan.hair?.source == .estimate,
            skinRegionCoverage: skin.regions.isEmpty
                ? nil : Double(skin.regions.filter(\.isIncluded).count) / Double(skin.regions.count),
            // FaceScan only checks for a colour cast and underexposure when it has an eye-white reading.
            lightingChecked: scan.eyeWhite != nil,
            issues: scan.issues,
            source: .photo
        )
    }

    func validate() throws {
        let colors: [(String, LabColor?)] = [
            ("skin", skin), ("upper lip", lips?.upper), ("lower lip", lips?.lower), ("iris", iris), ("hair", hair),
        ]
        // ±128 is CIELAB's usual working range; real surface colours stay well inside it.
        for case let (name, color?) in colors
        where !((0...100).contains(color.l) && (-128...128).contains(color.a) && (-128...128).contains(color.b)) {
            throw ToneProfileError.invalidInput("\(name) colour must have L* in 0...100 and a*, b* in -128...128")
        }
        if let coverage = skinRegionCoverage, !(0...1).contains(coverage) {
            throw ToneProfileError.invalidInput("skinRegionCoverage must be in 0...1")
        }
    }
}

public struct LipColors: Codable, Sendable, Equatable {
    public var upper: LabColor
    public var lower: LabColor
    /// The upper lip is darker *and* browner than the lower, rather than just shadowed.
    public var isTwoTone: Bool

    /// - Parameter isTwoTone: `nil` applies FaceScan's own rule (`LipReading.isTwoTone`) with its default
    ///   configuration.
    public init(upper: LabColor, lower: LabColor, isTwoTone: Bool? = nil) {
        self.upper = upper
        self.lower = lower
        self.isTwoTone = isTwoTone ?? LipReading.isTwoTone(upper: upper, lower: lower)
    }
}
