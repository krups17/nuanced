import FaceScan
import Foundation
@testable import Recs

/// Typical skin readings (CIELAB D65), for tests only, named by the level ToneProfile's 10-step scale
/// would give them.
enum Skin {
    static let light = LabColor(l: 72, a: 11, b: 16)
    static let medium = LabColor(l: 58, a: 13, b: 21)
    static let extraDeep = LabColor(l: 38, a: 13, b: 19)
    static let ultraDeep = LabColor(l: 28, a: 10, b: 13)

    static let all: [(Depth, LabColor)] = [
        (.light, light), (.medium, medium), (.extraDeep, extraDeep), (.ultraDeep, ultraDeep),
    ]
}

/// Lab from lightness, chroma and hue angle.
func lch(_ l: Double, _ c: Double, _ hDegrees: Double) -> LabColor {
    let h = hDegrees * .pi / 180
    return LabColor(l: l, a: c * cos(h), b: c * sin(h))
}

func request(
    depth: Depth = .extraDeep, skin: LabColor = Skin.extraDeep, undertone: Double? = 0.2,
    category: MakeupCategory = .foundationConcealer, upperLip: LabColor? = nil, lowerLip: LabColor? = nil,
    nuances: [Nuance] = []
) -> RecRequest {
    RecRequest(
        depth: depth, depthConfirmed: true, undertoneScore: undertone, rednessScore: 0, chromaScore: 0,
        skinLab: skin, upperLipLab: upperLip, lowerLipLab: lowerLip, nuances: nuances, market: .canada,
        category: category)
}

/// A product with every claim unknown except what the test sets.
func product(
    _ type: ProductType, hex: String? = nil, method: ShadeMethod? = nil, confidence: Confidence = .medium,
    finish: Finish = .unknown, coverage: Coverage = .unknown, consistency: Consistency = .unknown,
    settles: TriState = .unknown, emphasisesTexture: TriState = .unknown, hydration: Hydration = .unknown,
    flags: [ProductFlag] = [], verdict: Verdict = .great, nuanceNotes: [Product.NuanceNote] = []
) -> Product {
    Product(
        brand: "Test Brand", productName: "Test \(type.rawValue)", category: type.category ?? .lips, productType: type,
        shadeName: "Shade",
        shadeColor: .init(
            hex: hex, plainName: nil, method: method ?? (hex == nil ? .unknown : .estimatedFromShadeDescription),
            confidence: confidence),
        formula: .init(
            finish: finish, coverage: coverage, consistency: consistency, texture: nil, settlesIntoLines: settles,
            emphasisesTexture: emphasisesTexture, hydration: hydration),
        wear: .init(wearTime: nil, oxidation: .unknown, transfer: .unknown, notes: nil),
        price: .init(amount: nil, currency: .cad, market: .canada),
        whereToBuy: [.init(store: "Store", url: "https://www.example.com/p")],
        deepSkin: .init(evidence: .noEvidence, summary: nil), twoToneLips: nil, nuanceNotes: nuanceNotes,
        flags: flags.map { .init(flag: $0, note: "From research.") }, verdict: verdict, reasons: ["Reason."],
        sources: [])
}

func fixtureData(_ name: String) throws -> Data {
    guard let url = Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures") else {
        throw CocoaError(.fileNoSuchFile)
    }
    return try Data(contentsOf: url)
}

func sampleRequest() throws -> RecRequest {
    try RecsJSON.decoder().decode(RecRequest.self, from: fixtureData("sample-request"))
}

/// Words that frame a nuance as a flaw or read as a diagnosis; none may appear in user-facing text.
let bannedWording = [
    "problem", "flaw", "imperfection", "fix", "hide", "cover up", "conceal your", "diagnos", "disorder", "condition",
    "suffer", "treat", "cure", "dark circles", "bad skin",
]

func wordingViolations(_ texts: [String]) -> [String] {
    texts.filter { text in bannedWording.contains { text.lowercased().contains($0) } }
}
