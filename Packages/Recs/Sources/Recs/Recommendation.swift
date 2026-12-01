import Foundation

// Mirror of the Edge Function's response (supabase/functions/recommend/types.ts). Every claim from the
// model may be unknown; unknown is nil for text and numbers and `.unknown` for enums.

/// Decodes a value this build doesn't know as `.unknown`, so a newer server adding one (a finish, a flag…)
/// can't break older app builds. Re-encoding such a value writes "unknown".
public protocol UnknownCaseDecodable: RawRepresentable, Codable where RawValue == String {
    static var unknown: Self { get }
}

extension UnknownCaseDecodable {
    public init(from decoder: any Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = Self(rawValue: raw) ?? .unknown
    }
}

public enum ProductType: String, UnknownCaseDecodable, Sendable, CaseIterable {
    case lipstick, liquidLipstick, lipGloss, lipTint, lipBalm, lipLiner
    case foundation, skinTint, concealer, colorCorrector, powder
    case blush, bronzer
    case eyeshadow, eyeliner, mascara, brow
    case unknown

    /// Nil for a type this build doesn't know.
    public var category: MakeupCategory? {
        switch self {
        case .lipstick, .liquidLipstick, .lipGloss, .lipTint, .lipBalm, .lipLiner: .lips
        case .foundation, .skinTint, .concealer, .colorCorrector, .powder: .foundationConcealer
        case .blush, .bronzer: .blushBronzer
        case .eyeshadow, .eyeliner, .mascara, .brow: .eyes
        case .unknown: nil
        }
    }
}

public enum Verdict: String, UnknownCaseDecodable, Sendable, CaseIterable {
    case great, good, caution, skip, unknown
}

public enum Confidence: String, UnknownCaseDecodable, Sendable, CaseIterable {
    case high, medium, low, unknown

    /// One step lower, bottoming out at `.low`.
    public var lowered: Confidence {
        switch self {
        case .high: .medium
        case .medium, .low, .unknown: .low
        }
    }
}

public enum ShadeMethod: String, UnknownCaseDecodable, Sendable {
    /// A page states the shade's hex.
    case publishedHex
    case estimatedFromShadeDescription
    case estimatedFromReviews
    case unknown
}

public enum Finish: String, UnknownCaseDecodable, Sendable {
    case matte, satin, natural, radiant, dewy, glossy, shimmer, metallic, unknown
}

public enum Coverage: String, UnknownCaseDecodable, Sendable {
    case sheer, light, medium, full, buildable, unknown
}

public enum Consistency: String, UnknownCaseDecodable, Sendable {
    case thin, medium, thick, unknown
}

public enum TriState: String, UnknownCaseDecodable, Sendable {
    case yes, no, unknown
}

public enum Hydration: String, UnknownCaseDecodable, Sendable {
    case hydrating, neutral, drying, unknown
}

public enum Oxidation: String, UnknownCaseDecodable, Sendable {
    case doesNotOxidize = "none"
    case slight, noticeable, unknown
}

public enum Transfer: String, UnknownCaseDecodable, Sendable {
    case low, medium, high, unknown
}

public enum DeepSkinEvidence: String, UnknownCaseDecodable, Sendable {
    case wearerReports, brandClaim
    case noEvidence = "none"
    case unknown
}

public enum ProductFlag: String, UnknownCaseDecodable, Sendable, CaseIterable {
    case runsWarm, runsCool, ashyRisk, whiteCast, sheerOnDeepLips, tooLight, tooDark, unknown
}

public enum Claim: String, UnknownCaseDecodable, Sendable {
    case shade, formula, wear, price, deepSkin, flags, unknown
}

public enum NuanceHandling: String, UnknownCaseDecodable, Sendable {
    case suited, workable, conflicts, noEvidence, unknown
}

public struct Product: Codable, Sendable, Equatable, Identifiable {
    public struct ShadeColor: Codable, Sendable, Equatable {
        public var hex: String?
        public var plainName: String?
        public var method: ShadeMethod
        public var confidence: Confidence
    }

    public struct Formula: Codable, Sendable, Equatable {
        public var finish: Finish
        public var coverage: Coverage
        public var consistency: Consistency
        public var texture: String?
        public var settlesIntoLines: TriState
        public var emphasisesTexture: TriState
        public var hydration: Hydration
    }

    public struct Wear: Codable, Sendable, Equatable {
        public var wearTime: String?
        public var oxidation: Oxidation
        public var transfer: Transfer
        public var notes: String?
    }

    public struct Price: Codable, Sendable, Equatable {
        public var amount: Double?
        public var currency: Currency
        public var market: Market
    }

    public struct Store: Codable, Sendable, Equatable {
        public var store: String
        public var url: String
    }

    public struct DeepSkin: Codable, Sendable, Equatable {
        public var evidence: DeepSkinEvidence
        public var summary: String?
    }

    public struct TwoToneLips: Codable, Sendable, Equatable {
        public var upperLip: String
        public var lowerLip: String
    }

    /// How the product handles one nuance; `ref` matches `RecResponse.Meta.nuances[].ref`.
    public struct NuanceNote: Codable, Sendable, Equatable {
        public var ref: String
        public var handling: NuanceHandling
        public var note: String
        public var sourceUrls: [String]
    }

    public struct FlagNote: Codable, Sendable, Equatable {
        public var flag: ProductFlag
        public var note: String
    }

    public struct Source: Codable, Sendable, Equatable {
        public var url: String
        public var title: String?
        public var supports: [Claim]
    }

    public var brand: String
    public var productName: String
    public var category: MakeupCategory
    public var productType: ProductType
    public var shadeName: String?
    public var shadeColor: ShadeColor
    public var formula: Formula
    public var wear: Wear
    public var price: Price
    public var whereToBuy: [Store]
    public var deepSkin: DeepSkin
    public var twoToneLips: TwoToneLips?
    public var nuanceNotes: [NuanceNote]
    public var flags: [FlagNote]
    public var verdict: Verdict
    public var reasons: [String]
    public var sources: [Source]

    public var id: String { [brand, productName, shadeName ?? ""].joined(separator: "|") }
}

/// A nuance as the server considered it for one request, with the ref product notes point at.
public struct ConsideredNuance: Codable, Sendable, Equatable {
    public var ref: String
    public var kind: NuanceKind
    public var area: NuanceArea?
    public var severity: NuanceSeverity?
    public var detail: String?
}

public struct SkippedNuance: Codable, Sendable, Equatable {
    public var kind: NuanceKind
    public var area: NuanceArea?
    /// Plain-language reason it doesn't change the pick for this category.
    public var reason: String
}

/// How many products the server rejected and why, as short reason codes ("unsourced_claim",
/// "url_not_from_search"…). The rejected text itself never reaches the app.
public struct DroppedSummary: Codable, Sendable, Equatable {
    public var count: Int
    public var reasons: [String]
}

public struct RecResponse: Codable, Sendable, Equatable {
    public struct Meta: Codable, Sendable, Equatable {
        public var cached: Bool
        public var model: String
        public var promptVersion: String
        public var category: MakeupCategory
        public var market: Market
        public var generatedAt: Date
        public var expiresAt: Date
        public var searches: Int
        public var nuances: [ConsideredNuance]
        public var nuancesNotApplicable: [SkippedNuance]
        public var dropped: DroppedSummary
    }

    public var products: [Product]
    public var notes: String?
    public var meta: Meta

    /// The considered nuance a product note refers to.
    public func nuance(for note: Product.NuanceNote) -> ConsideredNuance? {
        meta.nuances.first { $0.ref == note.ref }
    }
}

public enum RecsJSON {
    /// Dates are ISO 8601 without fractional seconds, which is what the server sends.
    public static func decoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }

    public static func encoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.sortedKeys]
        return e
    }
}
