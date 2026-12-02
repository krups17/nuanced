import FaceScan
import Foundation
@testable import Recs

/// Skin readings (CIELAB D65) for tests only.
enum Skin {
    // Named by the old ten-step labels the judge tests were written with; the judge never reads depth from L*.
    static let light = LabColor(l: 72, a: 11, b: 16)
    static let medium = LabColor(l: 58, a: 13, b: 21)
    static let extraDeep = LabColor(l: 38, a: 13, b: 19)
    static let ultraDeep = LabColor(l: 28, a: 10, b: 13)

    static let all: [(Depth, LabColor)] = [
        (.light, light), (.medium, medium), (.extraDeep, extraDeep), (.ultraDeep, ultraDeep),
    ]

    // On ToneProfile's current scale (deep is L* 44–58, extra deep 29–36.5, ultra deep below 29).
    static let lightNeutral = LabColor(l: 79, a: 10, b: 16)
    static let deepWarm = LabColor(l: 50, a: 11, b: 17)
    static let deepOlive = LabColor(l: 50, a: 5, b: 16)
    static let extraDeepNeutral = LabColor(l: 32, a: 9, b: 12)
    static let ultraDeepNeutral = LabColor(l: 25, a: 7.7, b: 9.2)
}

/// Lab from lightness, chroma and hue angle.
func lch(_ l: Double, _ c: Double, _ hDegrees: Double) -> LabColor {
    let h = hDegrees * .pi / 180
    return LabColor(l: l, a: c * cos(h), b: c * sin(h))
}

func profile(
    depth: Depth = .extraDeep, skin: LabColor = Skin.extraDeep, undertone: UndertoneFamily? = .neutral,
    confirmed: Bool = true, upperLip: LabColor? = nil, lowerLip: LabColor? = nil, nuances: [Nuance] = []
) -> MatchProfile {
    let lips = upperLip.flatMap { upper in lowerLip.map { MatchProfile.Lips(upper: upper, lower: $0) } }
    return MatchProfile(
        skin: skin, depth: depth, depthConfirmed: confirmed, undertone: undertone, lips: lips, nuances: nuances)
}

let testDate = Date(timeIntervalSince1970: 1_796_000_000)

func shade(
    _ name: String = "Shade", hex: String?, method: ShadeMethod? = nil, confidence: Confidence = .medium,
    flags: [ProductFlag] = [], product: String = "test-brand/test-product", stale: Bool = false
) -> CatalogueShade {
    CatalogueShade(
        id: "\(product)/\(name.lowercased().replacingOccurrences(of: " ", with: "-"))", productId: product,
        shadeName: name,
        shadeColor: ShadeColor(
            hex: hex, plainName: hex == nil ? nil : "a colour",
            method: method ?? (hex == nil ? .unknown : .estimatedFromShadeDescription), confidence: confidence),
        flags: flags.map { FlagNote(flag: $0, note: "From wearers.") }, firstSeenAt: testDate, lastVerifiedAt: testDate,
        stale: stale)
}

/// A product with every claim unknown except what the test sets, sold in Canada.
func product(
    _ type: ProductType, id: String = "test-brand/test-product", shades: [CatalogueShade]? = nil, hex: String? = nil,
    confidence: Confidence = .medium, finish: Finish = .unknown, coverage: Coverage = .unknown,
    consistency: Consistency = .unknown, settles: TriState = .unknown, emphasisesTexture: TriState = .unknown,
    hydration: Hydration = .unknown, nuanceNotes: [CatalogueNuanceNote] = [],
    deepSkin: DeepSkin = DeepSkin(evidence: .wearerReports, summary: "Shows up on deep skin."),
    range: RangeInfo = RangeInfo(shadeCount: nil, deepShadeCount: nil, deepShadesShareUndertone: .unknown, notes: nil),
    markets: [Market] = [.canada], stale: Bool = false
) -> CatalogueProduct {
    CatalogueProduct(
        id: id, brand: "Test Brand", productName: "Test \(type.rawValue)", category: type.category ?? .lips,
        productType: type,
        formula: Formula(
            finish: finish, coverage: coverage, consistency: consistency, settlesIntoLines: settles,
            emphasisesTexture: emphasisesTexture, hydration: hydration),
        deepSkin: deepSkin, rangeInfo: range,
        offers: Dictionary(uniqueKeysWithValues: markets.map {
            ($0.rawValue, Offer(price: 20, currency: $0.currency, buyLinks: []))
        }),
        nuanceNotes: nuanceNotes, firstSeenAt: testDate, lastVerifiedAt: testDate, stale: stale,
        shades: shades ?? [shade(hex: hex, confidence: confidence, product: id)])
}

func fixtureData(_ name: String) throws -> Data {
    guard let url = Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures") else {
        throw CocoaError(.fileNoSuchFile)
    }
    return try Data(contentsOf: url)
}

/// Words that frame a nuance as a flaw or read as a diagnosis; none may appear in user-facing text.
let bannedWording = [
    "problem", "flaw", "imperfection", "fix", "hide", "cover up", "conceal your", "diagnos", "disorder", "condition",
    "suffer", "treat", "cure", "dark circles", "bad skin",
]

func wordingViolations(_ texts: [String]) -> [String] {
    texts.filter { text in bannedWording.contains { text.lowercased().contains($0) } }
}

/// Every piece of text a result shows the person.
func userFacingText(_ result: MatchResult) -> [String] {
    var texts = result.notes + [result.yourNude?.note].compactMap(\.self)
    for r in result.recommendations {
        texts += r.reasons + r.nuanceFits.map(\.note) + [r.range?.summary, r.lipOpacity?.statement, r.lipOpacity?.warning]
            .compactMap(\.self)
    }
    return texts
}

/// A temporary directory, removed by the caller.
func temporaryDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appending(path: "recs-tests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}
