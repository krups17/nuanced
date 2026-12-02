import Foundation

/// The result of draping as the profile keeps it: their season (one of twelve), their palette and metal,
/// and the choices that led there.
///
/// The draping's types (`DrapingResult` in Nuanced/Draping, built on `Packages/Palette`) are still
/// settling, so this keeps two things: what the profile shows, in plain fields, and the draping's own
/// values encoded whole (`verdictJSON`, `paletteJSON`, `choicesJSON`), so nothing is lost and they can be
/// decoded again once those types are stable. Every field but the date and season name is optional.
nonisolated struct ColourAnalysisRecord: Codable, Equatable, Sendable {
    var date: Date
    /// For the headline, e.g. "Soft Autumn".
    var seasonName: String
    /// `Season`'s raw value, e.g. "softAutumn".
    var season: String?
    /// The close second, if draping found one, e.g. "Warm Autumn".
    var runnerUpName: String?
    /// "Gold", "Silver" or "Rose gold".
    var metalName: String?
    /// What the season rests on. `nil` only for an older record whose draping values don't say.
    var basis: Basis?
    /// Their palette as shown, every colour named.
    var palette: [PaletteSwatch] = []
    var verdictJSON: Data?
    var paletteJSON: Data?
    var choicesJSON: Data?

    /// Whose eyes decided the season, as the draping reported it.
    nonisolated enum Basis: String, Codable, Sendable {
        /// Their own picks set warm or cool, light or deep, and soft or bright.
        case yourChoices
        /// Their picks set some of those; the photo filled in the rest.
        case both
        /// They skipped the rounds: the photo's estimate.
        case photoEstimate
    }

    init(
        date: Date, seasonName: String, season: String? = nil, runnerUpName: String? = nil, metalName: String? = nil,
        basis: Basis? = nil, palette: [PaletteSwatch] = [], verdictJSON: Data? = nil, paletteJSON: Data? = nil,
        choicesJSON: Data? = nil
    ) {
        self.date = date
        self.seasonName = seasonName
        self.season = season
        self.runnerUpName = runnerUpName
        self.metalName = metalName
        self.basis = basis
        self.palette = palette
        self.verdictJSON = verdictJSON
        self.paletteJSON = paletteJSON
        self.choicesJSON = choicesJSON
    }

    enum CodingKeys: String, CodingKey {
        case date, seasonName, season, runnerUpName, metalName, basis, palette, verdictJSON, paletteJSON, choicesJSON
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        date = try c.decode(Date.self, forKey: .date)
        seasonName = try c.decode(String.self, forKey: .seasonName)
        season = try? c.decode(String.self, forKey: .season)
        runnerUpName = try? c.decode(String.self, forKey: .runnerUpName)
        metalName = try? c.decode(String.self, forKey: .metalName)
        // One unreadable colour drops that colour, not the palette.
        palette = ((try? c.decode([Tolerant<PaletteSwatch>].self, forKey: .palette)) ?? []).compactMap(\.value)
        verdictJSON = try? c.decode(Data.self, forKey: .verdictJSON)
        paletteJSON = try? c.decode(Data.self, forKey: .paletteJSON)
        choicesJSON = try? c.decode(Data.self, forKey: .choicesJSON)
        // Records saved before the basis had its own field still carry it inside the draping's verdict.
        basis = (try? c.decode(Basis.self, forKey: .basis)) ?? verdictJSON.flatMap(Self.basis(inVerdict:))
    }

    private static func basis(inVerdict data: Data) -> Basis? {
        struct Verdict: Decodable { let basis: Basis }
        return try? JSONDecoder().decode(Verdict.self, from: data).basis
    }

    /// The season card's line on where the season came from; `date` is already formatted. A photo's
    /// estimate is never shown as if it came from their drapes.
    func sourceLine(dated date: String) -> String {
        switch basis {
        case .photoEstimate: "An estimate from my photo, \(date). Drape to confirm it."
        case .both: "From my drapes and my photo, \(date)"
        case .yourChoices, nil: "From my drapes, \(date)"
        }
    }
}

extension ColourAnalysisRecord {
    /// From what the draping hands back. The draping's own values are kept whole as well.
    nonisolated init(_ result: DrapingResult, date: Date = .now) {
        let palette = result.palette
        func swatches(_ list: [DrapeSwatch], _ role: PaletteSwatch.Role) -> [PaletteSwatch] {
            list.map { PaletteSwatch(name: $0.name, hex: $0.hex, role: role) }
        }
        let basis: Basis = switch result.verdict.basis {
        case .yourChoices: .yourChoices
        case .both: .both
        case .photoEstimate: .photoEstimate
        }
        let encoder = JSONEncoder()
        self.init(
            date: date,
            seasonName: result.verdict.season.name,
            season: result.verdict.season.rawValue,
            runnerUpName: result.verdict.runnerUp?.name,
            metalName: palette.bestMetal.name.prefix(1).uppercased() + palette.bestMetal.name.dropFirst(),
            basis: basis,
            palette: swatches(palette.mainColors, .main) + swatches(palette.neutrals, .neutral)
                + swatches(palette.accents, .accent) + swatches(palette.lipFamilies, .lip)
                + swatches(palette.blushFamilies, .blush) + swatches([palette.bestMetal], .metal)
                + swatches(palette.avoid, .avoid),
            verdictJSON: try? encoder.encode(result.verdict),
            paletteJSON: try? encoder.encode(result.palette),
            choicesJSON: try? encoder.encode(result.choices)
        )
    }
}

/// One palette colour, always with a name.
nonisolated struct PaletteSwatch: Codable, Equatable, Sendable {
    nonisolated enum Role: String, Codable, Sendable {
        case neutral, main, accent, avoid, metal, lip, blush
    }

    var name: String
    /// `#RRGGBB`.
    var hex: String
    var role: Role
}

/// Decodes to `nil` instead of failing, for lists where one bad entry shouldn't lose the rest.
nonisolated private struct Tolerant<Value: Decodable>: Decodable {
    let value: Value?

    init(from decoder: any Decoder) throws {
        value = try? Value(from: decoder)
    }
}
