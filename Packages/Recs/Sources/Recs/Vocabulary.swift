import ToneProfile

// Words shared by the catalogue, the person's profile and the matcher.

/// ToneProfile's ten depth steps, very fair to ultra deep.
public typealias Depth = PersonalColorProfile.DepthLevel
/// ToneProfile's undertone families; olive is its own family, never "warm" as well.
public typealias UndertoneFamily = PersonalColorProfile.UndertoneFamily

public enum Market: String, Codable, Sendable, CaseIterable {
    case canada = "CA"
    case unitedStates = "US"

    public var currency: Currency {
        switch self {
        case .canada: .cad
        case .unitedStates: .usd
        }
    }
}

public enum Currency: String, UnknownCaseDecodable, Sendable {
    case cad = "CAD"
    case usd = "USD"
    case unknown
}

public enum MakeupCategory: String, Codable, Sendable, CaseIterable {
    case lips, foundationConcealer, blushBronzer, eyes
}

/// What kind of nuance a person has. Open-ended: kinds this version doesn't know (from a newer catalogue, or
/// added later) decode and re-encode unchanged instead of failing.
public struct NuanceKind: RawRepresentable, Codable, Hashable, Sendable, ExpressibleByStringLiteral {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public init(stringLiteral value: String) { self.rawValue = value }

    public static let fineLines: NuanceKind = "fineLines"
    public static let dryness: NuanceKind = "dryness"
    public static let visiblePores: NuanceKind = "visiblePores"
    public static let textureOrScarring: NuanceKind = "textureOrScarring"
    public static let underEyeDarkness: NuanceKind = "underEyeDarkness"
    public static let darkSpots: NuanceKind = "darkSpots"
    public static let unevenTone: NuanceKind = "unevenTone"
    public static let darknessAroundMouth: NuanceKind = "darknessAroundMouth"
    public static let twoToneLips: NuanceKind = "twoToneLips"
    /// Described in the person's own words in `Nuance.detail`. No catalogue research covers it.
    public static let other: NuanceKind = "other"

    public static let known: [NuanceKind] = [
        .fineLines, .dryness, .visiblePores, .textureOrScarring, .underEyeDarkness, .darkSpots, .unevenTone,
        .darknessAroundMouth, .twoToneLips, .other,
    ]

    public var isKnown: Bool { Self.known.contains(self) }

    /// Neutral, descriptive wording for display. A nuance is a feature to plan around, never a flaw.
    public var label: String {
        switch self {
        case .fineLines: "fine lines"
        case .dryness: "dryness"
        case .visiblePores: "visible pores"
        case .textureOrScarring: "skin texture or scarring"
        case .underEyeDarkness: "under-eye darkness"
        case .darkSpots: "dark spots"
        case .unevenTone: "uneven tone"
        case .darknessAroundMouth: "darkness around the mouth"
        case .twoToneLips: "two-tone lips"
        case .other: "something else"
        default: Self.words(rawValue)
        }
    }

    static func words(_ identifier: String) -> String {
        var out = ""
        for ch in identifier {
            if ch.isUppercase, !out.isEmpty { out.append(" ") }
            out.append(contentsOf: ch.lowercased())
        }
        return out
    }
}

/// Where on the face a nuance is. Open-ended, like `NuanceKind`.
public struct NuanceArea: RawRepresentable, Codable, Hashable, Sendable, ExpressibleByStringLiteral {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public init(stringLiteral value: String) { self.rawValue = value }

    public static let underEye: NuanceArea = "underEye"
    public static let cheeks: NuanceArea = "cheeks"
    public static let aroundMouth: NuanceArea = "aroundMouth"
    public static let lips: NuanceArea = "lips"
    public static let forehead: NuanceArea = "forehead"
    public static let overall: NuanceArea = "overall"

    public var label: String {
        switch self {
        case .underEye: "under the eyes"
        case .cheeks: "on the cheeks"
        case .aroundMouth: "around the mouth"
        case .lips: "on the lips"
        case .forehead: "on the forehead"
        case .overall: "all over"
        default: NuanceKind.words(rawValue)
        }
    }
}

public enum NuanceSeverity: String, Codable, Sendable, CaseIterable {
    case subtle, moderate, pronounced
}

public enum NuanceSource: String, Codable, Sendable {
    /// Detected from the face scan.
    case scan
    /// Told to the app by the person.
    case user
}

public struct Nuance: Codable, Hashable, Sendable {
    public var kind: NuanceKind
    public var area: NuanceArea?
    public var severity: NuanceSeverity?
    public var source: NuanceSource
    /// The person's own words; only for `.other`.
    public var detail: String?

    public init(
        kind: NuanceKind, area: NuanceArea? = nil, severity: NuanceSeverity? = nil, source: NuanceSource,
        detail: String? = nil
    ) {
        self.kind = kind
        self.area = area
        self.severity = severity
        self.source = source
        self.detail = detail
    }

    /// Whether this nuance applies to `area`: no area or "overall" applies everywhere.
    func applies(to areas: Set<NuanceArea>) -> Bool {
        guard let area, area != .overall else { return true }
        return areas.contains(area)
    }
}
