import FaceScan
import Foundation
import ToneProfile

public enum PaletteDataError: Error, Equatable, Sendable {
    /// The season data is unusable; the message names the first problem.
    case invalid(String)
}

/// The season definitions, optional explicit palette colours and the decision parameters, loaded from one
/// data file: `Sources/Palette/Resources/seasons.json`, bundled with the package.
///
/// **The bundled values are provisional** (`status` says so): set from colour-analysis convention, where
/// each season is warm or cool, light or deep, soft or bright, to be replaced by the design spec's values.
/// None of it has been validated against people's own judgements.
public struct SeasonData: Codable, Sendable, Equatable {
    /// "provisional" until the values are settled.
    public var status: String
    /// Exactly one per season.
    public var seasons: [SeasonDefinition]
    public var decision: SeasonDecision

    public init(status: String, seasons: [SeasonDefinition], decision: SeasonDecision) {
        self.status = status
        self.seasons = seasons
        self.decision = decision
    }

    /// The data bundled with the package. A missing or invalid file is a packaging error, caught by the
    /// package's tests, so it stops the app rather than guessing.
    public static let bundled: SeasonData = {
        guard let url = Bundle.module.url(forResource: "seasons", withExtension: "json") else {
            fatalError("seasons.json is missing from the Palette bundle")
        }
        do {
            return try SeasonData(json: Data(contentsOf: url))
        } catch {
            fatalError("seasons.json is invalid: \(error)")
        }
    }()

    /// Decodes and validates.
    /// - Throws: `DecodingError`, or `PaletteDataError.invalid` (see `validate()`).
    public init(json: Data) throws {
        self = try JSONDecoder().decode(SeasonData.self, from: json)
        try validate()
    }

    /// Every season exactly once, axis values in −1...1, hexes valid, decision values in range.
    /// - Throws: `PaletteDataError.invalid` naming the first problem.
    public func validate() throws {
        func require(_ ok: Bool, _ what: String) throws {
            if !ok { throw PaletteDataError.invalid(what) }
        }
        try require(seasons.map(\.season).sorted { $0.rawValue < $1.rawValue }
                    == Season.allCases.sorted { $0.rawValue < $1.rawValue },
                    "seasons must list each of the twelve seasons exactly once")
        for s in seasons {
            for (axis, v) in [("temperature", s.temperature), ("value", s.value), ("chroma", s.chroma)] {
                try require(v.isFinite && (-1...1).contains(v), "\(s.season.rawValue) \(axis) must be in -1...1")
            }
            try require(!s.tagline.isEmpty, "\(s.season.rawValue) needs a tagline")
            if let colours = s.colours {
                try require(colours.referenceDepth.isFinite && (0...100).contains(colours.referenceDepth),
                            "\(s.season.rawValue) colours.referenceDepth must be in 0...100")
                let sections = [colours.neutrals, colours.mainColors, colours.accents, colours.avoid,
                                colours.lipFamilies, colours.blushFamilies]
                try require(sections.allSatisfy { !$0.isEmpty }, "\(s.season.rawValue) colours sections must not be empty")
                for swatch in sections.joined() {
                    try require(!swatch.name.isEmpty && swatch.lab != nil, "\(s.season.rawValue) colour \"\(swatch.name)\" needs a name and a #RRGGBB hex")
                }
            }
        }
        let d = decision
        try require([d.axisWeights.temperature, d.axisWeights.value, d.axisWeights.chroma].allSatisfy { $0.isFinite && $0 > 0 },
                    "axis weights must be positive")
        try require(d.undertoneVoteWeight > 0 && d.metalVoteWeight > 0, "vote weights must be positive")
        try require((0...1).contains(d.priorTieBreak), "priorTieBreak must be in 0...1")
        try require([d.valuePrior.low, d.valuePrior.medium, d.valuePrior.high].allSatisfy { (-1...1).contains($0) },
                    "valuePrior must be in -1...1")
        try require(d.faceOffBelowMargin >= 0 && d.faceOffBelowMargin <= 1, "faceOffBelowMargin must be in 0...1")
        try require(d.contradictionGap > 0, "contradictionGap must be positive")
        try require(d.lightValueCentre > d.deepValueCentre && (0...100).contains(d.lightValueCentre) && (0...100).contains(d.deepValueCentre),
                    "lightValueCentre must be above deepValueCentre, both in 0...100")
        try require((0...1).contains(d.depthPersonalisation), "depthPersonalisation must be in 0...1")
        try require((0...1).contains(d.photoOnlyConfidenceCap), "photoOnlyConfidenceCap must be in 0...1")
    }

    public func definition(_ season: Season) -> SeasonDefinition {
        guard let found = seasons.first(where: { $0.season == season }) else {
            preconditionFailure("validated season data lists every season")
        }
        return found
    }
}

/// One season as a point on three axes, each −1...1.
public struct SeasonDefinition: Codable, Sendable, Equatable {
    public var season: Season
    /// −1 cool ... +1 warm.
    public var temperature: Double
    /// −1 light ... +1 deep: which drapes harmonise relative to the person, not how deep their skin is.
    public var value: Double
    /// −1 soft ... +1 bright.
    public var chroma: Double
    /// How much light-and-deep contrast the palette carries.
    public var contrast: PersonalColorProfile.ContrastLevel
    /// One short line, e.g. "Warm, golden and earthy, like autumn leaves."
    public var tagline: String
    /// Explicit palette colours; when `nil`, they're computed from the axes in CIELAB/LCh.
    public var colours: SeasonColours?

    public init(
        season: Season, temperature: Double, value: Double, chroma: Double,
        contrast: PersonalColorProfile.ContrastLevel, tagline: String, colours: SeasonColours? = nil
    ) {
        self.season = season
        self.temperature = temperature
        self.value = value
        self.chroma = chroma
        self.contrast = contrast
        self.tagline = tagline
        self.colours = colours
    }
}

/// A season's palette given colour by colour. Personalised for the person's depth by moving each swatch's
/// L* by (their colour depth − `referenceDepth`) × `SeasonDecision.depthPersonalisation`, where colour
/// depth is the photo's (`PaletteConfiguration.colourDepthMidpoint` + (skin L* − midpoint) ×
/// `colourDepthFollow`).
public struct SeasonColours: Codable, Sendable, Equatable {
    public var referenceDepth: Double
    public var neutrals: [NamedSwatch]
    public var mainColors: [NamedSwatch]
    public var accents: [NamedSwatch]
    public var avoid: [NamedSwatch]
    public var lipFamilies: [NamedSwatch]
    public var blushFamilies: [NamedSwatch]

    public init(
        referenceDepth: Double, neutrals: [NamedSwatch], mainColors: [NamedSwatch], accents: [NamedSwatch],
        avoid: [NamedSwatch], lipFamilies: [NamedSwatch], blushFamilies: [NamedSwatch]
    ) {
        self.referenceDepth = referenceDepth
        self.neutrals = neutrals
        self.mainColors = mainColors
        self.accents = accents
        self.avoid = avoid
        self.lipFamilies = lipFamilies
        self.blushFamilies = blushFamilies
    }
}

public struct NamedSwatch: Codable, Sendable, Equatable {
    public var name: String
    /// `#RRGGBB`.
    public var hex: String

    public init(name: String, hex: String) {
        self.name = name
        self.hex = hex
    }

    var lab: LabColor? { LabColor(hex: hex) }
}

/// The decision parameters. Provisional; see `SeasonData`.
public struct SeasonDecision: Codable, Sendable, Equatable {
    /// How much each axis counts when measuring the distance to a season.
    public var axisWeights: AxisWeights
    /// The warm-or-cool round and the metals round both vote on temperature, in this proportion.
    public var undertoneVoteWeight: Double
    public var metalVoteWeight: Double
    /// Once an axis has a choice, the photo's reading only breaks ties: it counts this fraction.
    public var priorTieBreak: Double
    /// The photo's lean on the value axis, from contrast only, never from skin depth (which would send
    /// nearly every deep-skinned person to a deep season). The bundled low-contrast lean is 0: deep skin
    /// with deep hair reads as low contrast, which says nothing about lighter colours suiting.
    public var valuePrior: ContrastValues
    /// After the three comparisons, a face-off runs unless the best season beats the runner-up by this
    /// relative margin, (d₂ − d₁) / (d₂ + d₁).
    public var faceOffBelowMargin: Double
    /// A choice this far from the photo's reading on an axis is reported as a contradiction.
    public var contradictionGap: Double
    /// Palette centre L* for a value of −1 and +1, before personalising for the person's depth.
    public var lightValueCentre: Double
    public var deepValueCentre: Double
    /// How far the palette moves toward the person's own colour depth, 0...1.
    public var depthPersonalisation: Double
    public var photoOnlyConfidenceCap: Double
}

public struct AxisWeights: Codable, Sendable, Equatable {
    public var temperature: Double
    public var value: Double
    public var chroma: Double
}
