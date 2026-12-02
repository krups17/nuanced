import Foundation

// The shared catalogue, exactly as the app downloads it: rows of `catalogue_products` with their
// `catalogue_shades` embedded as `shades` (supabase/migrations/20261202000000_catalogue.sql, written by
// supabase/functions/refresh-catalogue). Every research claim may be unknown: nil for text and numbers,
// `.unknown` for enums.

/// Decodes a value this build doesn't know as `.unknown`, so a newer catalogue adding one (a finish, a flag…)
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

    /// Plain words for display, e.g. "liquid lipstick".
    public var label: String { NuanceKind.words(rawValue) }
}

public enum Confidence: String, UnknownCaseDecodable, Sendable, CaseIterable, Comparable {
    case high, medium, low, unknown

    /// One step lower, bottoming out at `.low`.
    public var lowered: Confidence {
        switch self {
        case .high: .medium
        case .medium, .low, .unknown: .low
        }
    }

    var rank: Int {
        switch self {
        case .high: 3
        case .medium: 2
        case .low: 1
        case .unknown: 0
        }
    }

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rank < rhs.rank }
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

/// What wearers or retailers report about a shade.
public enum ProductFlag: String, UnknownCaseDecodable, Sendable, CaseIterable {
    case runsWarm, runsCool, ashyRisk, whiteCast, sheerOnDeepLips, tooLight, tooDark, unknown
}

public enum Claim: String, UnknownCaseDecodable, Sendable {
    case shade, formula, wear, price, deepSkin, range, flags, unknown
}

/// How a product handles a nuance, according to the research.
public enum NuanceHandling: String, UnknownCaseDecodable, Sendable {
    case suited, workable, conflicts, noEvidence, unknown
}

public struct ShadeColor: Codable, Sendable, Equatable {
    public var hex: String?
    public var plainName: String?
    public var method: ShadeMethod
    public var confidence: Confidence

    public init(hex: String?, plainName: String?, method: ShadeMethod, confidence: Confidence) {
        self.hex = hex
        self.plainName = plainName
        self.method = method
        self.confidence = confidence
    }
}

public struct Formula: Codable, Sendable, Equatable {
    public var finish: Finish
    public var coverage: Coverage
    public var consistency: Consistency
    public var texture: String?
    public var settlesIntoLines: TriState
    public var emphasisesTexture: TriState
    public var hydration: Hydration

    public init(
        finish: Finish = .unknown, coverage: Coverage = .unknown, consistency: Consistency = .unknown,
        texture: String? = nil, settlesIntoLines: TriState = .unknown, emphasisesTexture: TriState = .unknown,
        hydration: Hydration = .unknown
    ) {
        self.finish = finish
        self.coverage = coverage
        self.consistency = consistency
        self.texture = texture
        self.settlesIntoLines = settlesIntoLines
        self.emphasisesTexture = emphasisesTexture
        self.hydration = hydration
    }
}

public struct Wear: Codable, Sendable, Equatable {
    public var wearTime: String?
    public var oxidation: Oxidation
    public var transfer: Transfer
    public var notes: String?

    public init(wearTime: String? = nil, oxidation: Oxidation = .unknown, transfer: Transfer = .unknown, notes: String? = nil) {
        self.wearTime = wearTime
        self.oxidation = oxidation
        self.transfer = transfer
        self.notes = notes
    }
}

public struct DeepSkin: Codable, Sendable, Equatable {
    public var evidence: DeepSkinEvidence
    public var summary: String?

    public init(evidence: DeepSkinEvidence, summary: String?) {
        self.evidence = evidence
        self.summary = summary
    }
}

/// What research found about the whole shade range, not just the shades in the catalogue.
public struct RangeInfo: Codable, Sendable, Equatable {
    public var shadeCount: Int?
    /// Shades for deep to ultra deep skin.
    public var deepShadeCount: Int?
    /// Whether the deep shades all lean the same way (all warm, all red…).
    public var deepShadesShareUndertone: TriState
    public var notes: String?

    public init(shadeCount: Int?, deepShadeCount: Int?, deepShadesShareUndertone: TriState, notes: String?) {
        self.shadeCount = shadeCount
        self.deepShadeCount = deepShadeCount
        self.deepShadesShareUndertone = deepShadesShareUndertone
        self.notes = notes
    }
}

public struct BuyLink: Codable, Sendable, Equatable {
    public var store: String
    public var url: String

    public init(store: String, url: String) {
        self.store = store
        self.url = url
    }
}

/// Price and places to buy in one market. Buy links only ever point at the server's allow-listed retailers
/// and brand sites, and can be empty.
public struct Offer: Codable, Sendable, Equatable {
    public var price: Double?
    public var currency: Currency
    public var buyLinks: [BuyLink]

    public init(price: Double?, currency: Currency, buyLinks: [BuyLink]) {
        self.price = price
        self.currency = currency
        self.buyLinks = buyLinks
    }
}

public struct CatalogueNuanceNote: Codable, Sendable, Equatable {
    public var kind: NuanceKind
    public var handling: NuanceHandling
    public var note: String
    public var sourceUrls: [String]

    public init(kind: NuanceKind, handling: NuanceHandling, note: String, sourceUrls: [String]) {
        self.kind = kind
        self.handling = handling
        self.note = note
        self.sourceUrls = sourceUrls
    }
}

public struct FlagNote: Codable, Sendable, Equatable {
    public var flag: ProductFlag
    public var note: String

    public init(flag: ProductFlag, note: String) {
        self.flag = flag
        self.note = note
    }
}

public struct Source: Codable, Sendable, Equatable {
    public var url: String
    public var title: String?
    public var supports: [Claim]

    public init(url: String, title: String?, supports: [Claim]) {
        self.url = url
        self.title = title
        self.supports = supports
    }
}

public struct CatalogueShade: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var productId: String
    public var shadeName: String
    public var shadeColor: ShadeColor
    public var flags: [FlagNote]
    /// The research cells that listed this shade; empty when stale.
    public var cells: [String]
    public var firstSeenAt: Date
    public var lastVerifiedAt: Date
    /// No research lists it any more. Kept in the database; the app's download leaves stale rows out.
    public var stale: Bool

    enum CodingKeys: String, CodingKey {
        case id, flags, cells, stale
        case productId = "product_id"
        case shadeName = "shade_name"
        case shadeColor = "shade_color"
        case firstSeenAt = "first_seen_at"
        case lastVerifiedAt = "last_verified_at"
    }

    public init(
        id: String, productId: String, shadeName: String, shadeColor: ShadeColor, flags: [FlagNote] = [],
        cells: [String] = [], firstSeenAt: Date, lastVerifiedAt: Date, stale: Bool = false
    ) {
        self.id = id
        self.productId = productId
        self.shadeName = shadeName
        self.shadeColor = shadeColor
        self.flags = flags
        self.cells = cells
        self.firstSeenAt = firstSeenAt
        self.lastVerifiedAt = lastVerifiedAt
        self.stale = stale
    }
}

public struct CatalogueProduct: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var brand: String
    public var productName: String
    public var category: MakeupCategory
    public var productType: ProductType
    public var formula: Formula
    public var wear: Wear
    public var deepSkin: DeepSkin
    public var rangeInfo: RangeInfo
    /// Keyed by market code ("CA", "US"); see `offer(in:)`.
    public var offers: [String: Offer]
    public var markets: [String]
    public var nuanceNotes: [CatalogueNuanceNote]
    public var sources: [Source]
    /// The research cells that listed this product, e.g. "base:CA:lips:deep:olive"; empty when stale.
    public var cells: [String]
    public var firstSeenAt: Date
    public var lastVerifiedAt: Date
    public var stale: Bool
    public var shades: [CatalogueShade]

    enum CodingKeys: String, CodingKey {
        case id, brand, category, formula, wear, offers, markets, sources, cells, stale, shades
        case productName = "product_name"
        case productType = "product_type"
        case deepSkin = "deep_skin"
        case rangeInfo = "range_info"
        case nuanceNotes = "nuance_notes"
        case firstSeenAt = "first_seen_at"
        case lastVerifiedAt = "last_verified_at"
    }

    public init(
        id: String, brand: String, productName: String, category: MakeupCategory, productType: ProductType,
        formula: Formula = Formula(), wear: Wear = Wear(), deepSkin: DeepSkin = DeepSkin(evidence: .noEvidence, summary: nil),
        rangeInfo: RangeInfo = RangeInfo(shadeCount: nil, deepShadeCount: nil, deepShadesShareUndertone: .unknown, notes: nil),
        offers: [String: Offer] = [:], nuanceNotes: [CatalogueNuanceNote] = [], sources: [Source] = [],
        cells: [String] = [], firstSeenAt: Date, lastVerifiedAt: Date, stale: Bool = false, shades: [CatalogueShade]
    ) {
        self.id = id
        self.brand = brand
        self.productName = productName
        self.category = category
        self.productType = productType
        self.formula = formula
        self.wear = wear
        self.deepSkin = deepSkin
        self.rangeInfo = rangeInfo
        self.offers = offers
        self.markets = offers.keys.sorted()
        self.nuanceNotes = nuanceNotes
        self.sources = sources
        self.cells = cells
        self.firstSeenAt = firstSeenAt
        self.lastVerifiedAt = lastVerifiedAt
        self.stale = stale
        self.shades = shades
    }

    public func offer(in market: Market) -> Offer? { offers[market.rawValue] }
}

public enum CatalogueJSON {
    /// Reads the timestamps PostgREST sends ("2026-12-01T10:00:00.123456+00:00") as well as the ones this
    /// package writes ("2026-12-01T10:00:00Z").
    public static func decoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { decoder in
            let c = try decoder.singleValueContainer()
            let text = try c.decode(String.self)
            guard let date = parseDate(text) else {
                throw DecodingError.dataCorruptedError(in: c, debugDescription: "not an ISO 8601 timestamp: \(text)")
            }
            return date
        }
        return d
    }

    public static func encoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.sortedKeys]
        return e
    }

    static func parseDate(_ text: String) -> Date? {
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        if let date = plain.date(from: text) { return date }
        // Postgres sends up to six fractional digits; the formatter reads milliseconds.
        guard let dot = text.firstIndex(of: "."),
            let zone = text[dot...].firstIndex(where: { $0 == "Z" || $0 == "+" || $0 == "-" })
        else { return nil }
        let digits = text[text.index(after: dot)..<zone]
        guard !digits.isEmpty, digits.allSatisfy(\.isASCII), digits.allSatisfy(\.isNumber) else { return nil }
        let millis = String(digits.prefix(3)).padding(toLength: 3, withPad: "0", startingAt: 0)
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: "\(text[..<dot]).\(millis)\(text[zone...])")
    }
}

/// A page of products where a row this build can't read (an unknown category, a missing field) is skipped
/// and counted instead of failing the whole page.
struct LossyProductPage: Decodable {
    var products: [CatalogueProduct] = []
    var skipped = 0
    var firstError: String?

    private struct Skip: Decodable {
        init(from decoder: any Decoder) throws {}
    }

    init(from decoder: any Decoder) throws {
        var c = try decoder.unkeyedContainer()
        while !c.isAtEnd {
            do {
                products.append(try c.decode(CatalogueProduct.self))
            } catch {
                _ = try c.decode(Skip.self)
                skipped += 1
                if firstError == nil { firstError = String(describing: error) }
            }
        }
    }
}

public enum RecsSamples {
    /// A small hand-written catalogue in the exact download format, for previews and tests. **Sample data**:
    /// the brands, shades, prices and pages are fictional.
    public static let catalogue: [CatalogueProduct] = {
        guard let url = Bundle.module.url(forResource: "sample-catalogue", withExtension: "json") else {
            fatalError("sample-catalogue.json is missing from the Recs bundle")
        }
        do {
            return try CatalogueJSON.decoder().decode([CatalogueProduct].self, from: Data(contentsOf: url))
        } catch {
            fatalError("sample-catalogue.json doesn't decode: \(error)")
        }
    }()
}
