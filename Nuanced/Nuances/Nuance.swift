import Foundation

// Mirrors the nuance entry of the Recs package's `RecRequest` (Packages/Recs/Sources/Recs/RecRequest.swift)
// field for field and value for value, so these encode to the JSON the `recommend` function expects.
// Recs isn't a dependency yet; when it is, replace these with its types.

/// What kind of nuance. Open-ended like the Recs type: unknown values round-trip unchanged.
nonisolated struct NuanceKind: RawRepresentable, Codable, Hashable, Sendable, ExpressibleByStringLiteral {
    let rawValue: String
    init(rawValue: String) { self.rawValue = rawValue }
    init(stringLiteral value: String) { self.rawValue = value }

    static let fineLines: NuanceKind = "fineLines"
    static let dryness: NuanceKind = "dryness"
    static let visiblePores: NuanceKind = "visiblePores"
    static let textureOrScarring: NuanceKind = "textureOrScarring"
    static let underEyeDarkness: NuanceKind = "underEyeDarkness"
    static let darkSpots: NuanceKind = "darkSpots"
    static let unevenTone: NuanceKind = "unevenTone"
    static let darknessAroundMouth: NuanceKind = "darknessAroundMouth"
    static let twoToneLips: NuanceKind = "twoToneLips"
    /// Described in the person's own words in `Nuance.detail`.
    static let other: NuanceKind = "other"
}

/// Where on the face. Open-ended, like `NuanceKind`.
nonisolated struct NuanceArea: RawRepresentable, Codable, Hashable, Sendable, ExpressibleByStringLiteral {
    let rawValue: String
    init(rawValue: String) { self.rawValue = rawValue }
    init(stringLiteral value: String) { self.rawValue = value }

    static let underEye: NuanceArea = "underEye"
    static let cheeks: NuanceArea = "cheeks"
    static let aroundMouth: NuanceArea = "aroundMouth"
    static let lips: NuanceArea = "lips"
    static let forehead: NuanceArea = "forehead"
    static let overall: NuanceArea = "overall"
}

nonisolated enum NuanceSeverity: String, Codable, Sendable, CaseIterable {
    case subtle, moderate, pronounced
}

nonisolated enum NuanceSource: String, Codable, Sendable {
    /// Seen in the scan (and confirmed by the person).
    case scan
    /// Told to the app by the person.
    case user
}

nonisolated struct Nuance: Codable, Hashable, Sendable {
    /// The server accepts 1–80 characters of `detail`, and only on `.other`.
    static let maxDetailLength = 80

    var kind: NuanceKind
    var area: NuanceArea?
    var severity: NuanceSeverity?
    var source: NuanceSource
    var detail: String?

    init(kind: NuanceKind, area: NuanceArea? = nil, severity: NuanceSeverity? = nil, source: NuanceSource, detail: String? = nil) {
        self.kind = kind
        self.area = area
        self.severity = severity
        self.source = source
        // Kept only where the server allows it, trimmed and cut to length, so nothing built here is rejected.
        let trimmed = detail?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.detail = kind == .other ? trimmed.flatMap { $0.isEmpty ? nil : String($0.prefix(Self.maxDetailLength)) } : nil
    }

    /// Two entries say the same thing when kind, area and words match; where it came from doesn't matter.
    var identity: String {
        [kind.rawValue, area?.rawValue ?? "", detail ?? ""].joined(separator: "|")
    }
}
