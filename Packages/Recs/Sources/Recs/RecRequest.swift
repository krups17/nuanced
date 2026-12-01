import FaceScan
import Foundation

// The request the app sends to the `recommend` Edge Function. The same JSON shape is validated by
// supabase/functions/recommend/request.ts; keep the two in step.

/// Ten equal steps in skin L*, so the deep end has as many names as the fair end (ToneProfile's levels).
public enum Depth: String, Codable, Sendable, CaseIterable {
    case veryFair, fair, light, lightMedium, medium, mediumDeep, deep, veryDeep, extraDeep, ultraDeep

    public var name: String {
        switch self {
        case .veryFair: "very fair"
        case .lightMedium: "light-medium"
        case .mediumDeep: "medium-deep"
        case .veryDeep: "very deep"
        case .extraDeep: "extra deep"
        case .ultraDeep: "ultra deep"
        case .fair, .light, .medium, .deep: rawValue
        }
    }
}

public enum ContrastLevel: String, Codable, Sendable, CaseIterable {
    case low, medium, high
}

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

/// Only ever in responses, so unknown values decode as `.unknown` (see `UnknownCaseDecodable`). Market and
/// category stay strict: the server only echoes the values the app sent.
public enum Currency: String, UnknownCaseDecodable, Sendable {
    case cad = "CAD"
    case usd = "USD"
    case unknown
}

public enum MakeupCategory: String, Codable, Sendable, CaseIterable {
    case lips, foundationConcealer, blushBronzer, eyes
}

public enum Budget: String, Codable, Sendable, CaseIterable {
    case drugstore, midRange, prestige
}

/// What kind of nuance a person has. Open-ended: kinds this version doesn't know (sent by a newer
/// server, or added later) decode and re-encode unchanged instead of failing.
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
    /// Described in the person's own words in `Nuance.detail`.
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
    /// The person's own words; only for `.other` (the server rejects it on other kinds). 1–80 characters.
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

/// See the README section "Mapping a ToneProfile" for how each field should be filled. The three scores
/// are relative to typical skin at the same depth: 0 is typical, ±1 is clearly so, and stronger readings
/// may go past 1 (the server accepts up to ±5). Each is nil when the photo couldn't support it (a colour
/// cast, a washed-out photo); then nothing is claimed about it.
public struct RecRequest: Codable, Sendable, Equatable {
    public var depth: Depth
    /// False while `depth` is the scan's estimate; true once the person has confirmed it.
    public var depthConfirmed: Bool
    /// Negative cool, positive warm.
    public var undertoneScore: Double?
    /// Negative olive, positive rosy (ToneProfile's redness, same sign).
    public var rednessScore: Double?
    /// Negative muted, positive clear.
    public var chromaScore: Double?
    /// Skin against hair and eyes; nil when neither was measured.
    public var contrast: ContrastLevel?
    public var skinLab: LabColor
    public var upperLipLab: LabColor?
    public var lowerLipLab: LabColor?
    public var nuances: [Nuance]
    public var market: Market
    public var category: MakeupCategory
    public var budget: Budget?

    public init(
        depth: Depth, depthConfirmed: Bool, undertoneScore: Double?, rednessScore: Double?, chromaScore: Double?,
        contrast: ContrastLevel? = nil, skinLab: LabColor, upperLipLab: LabColor? = nil,
        lowerLipLab: LabColor? = nil, nuances: [Nuance] = [], market: Market, category: MakeupCategory,
        budget: Budget? = nil
    ) {
        self.depth = depth
        self.depthConfirmed = depthConfirmed
        self.undertoneScore = undertoneScore
        self.rednessScore = rednessScore
        self.chromaScore = chromaScore
        self.contrast = contrast
        self.skinLab = skinLab
        self.upperLipLab = upperLipLab
        self.lowerLipLab = lowerLipLab
        self.nuances = nuances
        self.market = market
        self.category = category
        self.budget = budget
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        depth = try c.decode(Depth.self, forKey: .depth)
        depthConfirmed = try c.decode(Bool.self, forKey: .depthConfirmed)
        undertoneScore = try c.decodeIfPresent(Double.self, forKey: .undertoneScore)
        rednessScore = try c.decodeIfPresent(Double.self, forKey: .rednessScore)
        chromaScore = try c.decodeIfPresent(Double.self, forKey: .chromaScore)
        contrast = try c.decodeIfPresent(ContrastLevel.self, forKey: .contrast)
        skinLab = try c.decode(LabColor.self, forKey: .skinLab)
        upperLipLab = try c.decodeIfPresent(LabColor.self, forKey: .upperLipLab)
        lowerLipLab = try c.decodeIfPresent(LabColor.self, forKey: .lowerLipLab)
        nuances = try c.decodeIfPresent([Nuance].self, forKey: .nuances) ?? []
        market = try c.decode(Market.self, forKey: .market)
        category = try c.decode(MakeupCategory.self, forKey: .category)
        budget = try c.decodeIfPresent(Budget.self, forKey: .budget)
    }

    public var hasTwoToneLips: Bool { nuances.contains { $0.kind == .twoToneLips } }
}
