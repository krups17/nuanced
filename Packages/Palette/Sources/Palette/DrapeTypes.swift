import FaceScan

/// One colour held up to the face, or one colour in the person's palette. Always named in words with its
/// hex, never shown by swatch alone.
public struct DrapeColor: Codable, Sendable, Equatable, Identifiable {
    /// Stable across profiles for the same role, e.g. "undertone.warm", "metal.gold", "main.teal".
    public let id: String
    /// A plain colour name, e.g. "dusty rose".
    public let name: String
    public let lab: LabColor
    /// `#RRGGBB`; `lab` is this hex's exact colour.
    public let hex: String
    /// What the colour stands for: its temperature (warm, cool, neutral, olive) for opener, undertone,
    /// metal and palette colours; soft/medium/bright in the chroma round; light/medium/deep in the depth
    /// round; lowContrast/medium/highContrast in the contrast round.
    public let family: DrapeFamily

    public init(id: String, name: String, lab: LabColor, hex: String, family: DrapeFamily) {
        self.id = id
        self.name = name
        self.lab = lab
        self.hex = hex
        self.family = family
    }
}

public enum DrapeFamily: String, Codable, Sendable, CaseIterable {
    case warm, cool, neutral, olive
    case soft, bright
    case light, deep
    case lowContrast, highContrast
    /// The middle option of the chroma, depth or contrast round.
    case medium
}

/// The photo's guess at how a colour will look, for the person to check with their own eyes.
public enum DrapeFit: String, Codable, Sendable, CaseIterable {
    case flattering, fine, unflattering
}

public enum DrapeDimension: String, Codable, Sendable, CaseIterable {
    /// The opener: one colour expected to fight the person's colouring, then ones expected to suit it.
    case overall
    case undertone, chroma, depth, contrast, metal
    /// The final face-off between the two closest seasons.
    case faceOff
}

public struct DrapeOption: Codable, Sendable, Equatable {
    public let color: DrapeColor
    public let predictedFit: DrapeFit
    /// One plain sentence, about the colour, never about the person's looks.
    public let why: String

    public init(color: DrapeColor, predictedFit: DrapeFit, why: String) {
        self.color = color
        self.predictedFit = predictedFit
        self.why = why
    }
}

public struct DrapeRound: Codable, Sendable, Equatable {
    /// "opener", "undertone", "chroma", "depth", "contrast" or "metals".
    public let id: String
    /// e.g. "Warm or cool?"
    public let question: String
    /// What this round reveals, in one sentence.
    public let teaches: String
    /// Two to four, in the order to show them. When the round has a prediction the expected best comes
    /// last; a round with no `.flattering` option has no prediction (the photo couldn't support one) and
    /// shows its options in a fixed, neutral order.
    public let options: [DrapeOption]
    public let dimension: DrapeDimension

    public init(id: String, question: String, teaches: String, options: [DrapeOption], dimension: DrapeDimension) {
        self.id = id
        self.question = question
        self.teaches = teaches
        self.options = options
        self.dimension = dimension
    }
}

public struct DrapingPlan: Codable, Sendable, Equatable {
    /// The first impression: one colour expected to fight the person's colouring, shown first, then two or
    /// three expected to suit it.
    public let opener: DrapeRound
    /// Undertone, chroma (soft or bright), depth (lighter or deeper) and contrast, in that order.
    public let rounds: [DrapeRound]
    /// Gold, silver, rose gold and bronze, the same four at every depth.
    public let metals: DrapeRound
    /// The palette before any choices: the photo's prediction, or `nil` when the photo gives no estimate
    /// (see `DrapingPlanner.predictedSeason`).
    public let palette: PersonalPalette?

    public init(opener: DrapeRound, rounds: [DrapeRound], metals: DrapeRound, palette: PersonalPalette?) {
        self.opener = opener
        self.rounds = rounds
        self.metals = metals
        self.palette = palette
    }

    /// The opener, the four rounds and the metals, in the order they're shown.
    public var allRounds: [DrapeRound] { [opener] + rounds + [metals] }
}

public struct PersonalPalette: Codable, Sendable, Equatable {
    /// The season this palette is, personalised for the person's depth.
    public let season: Season
    /// The season in a short line, e.g. "Warm, golden and earthy, like autumn leaves."
    public let tagline: String
    /// One warm sentence.
    public let headline: String
    /// Wardrobe basics: deepest, earthy, middle and lightest neutrals, plus one coloured neutral. (When the
    /// season data gives its own colours, these lists are exactly those.)
    public let neutrals: [DrapeColor]
    /// Eight colours across the hue circle at the season's temperature, value and chroma, moved toward the
    /// person's depth.
    public let mainColors: [DrapeColor]
    /// A rich jewel tone, a bright and a light accent.
    public let accents: [DrapeColor]
    /// Colours expected to fight this palette: opposite temperature and chroma, the first also a
    /// mismatched depth.
    public let avoid: [DrapeColor]
    public let bestMetal: DrapeColor
    /// Why that metal, in one sentence, with the finish that suits.
    public let metalNote: String
    /// Lip colour families, from an everyday nude to a deep shade.
    public let lipFamilies: [DrapeColor]
    public let blushFamilies: [DrapeColor]

    public init(
        season: Season, tagline: String, headline: String, neutrals: [DrapeColor], mainColors: [DrapeColor],
        accents: [DrapeColor], avoid: [DrapeColor], bestMetal: DrapeColor, metalNote: String,
        lipFamilies: [DrapeColor], blushFamilies: [DrapeColor]
    ) {
        self.season = season
        self.tagline = tagline
        self.headline = headline
        self.neutrals = neutrals
        self.mainColors = mainColors
        self.accents = accents
        self.avoid = avoid
        self.bestMetal = bestMetal
        self.metalNote = metalNote
        self.lipFamilies = lipFamilies
        self.blushFamilies = blushFamilies
    }
}

/// What the person said looked best on them in one round, or that they skipped it.
public struct DrapeChoice: Codable, Sendable, Equatable, Hashable {
    public let roundID: String
    /// A colour id from the round, or `DrapeChoice.skippedColorID`.
    public let chosenColorID: String

    public init(roundID: String, chosenColorID: String) {
        self.roundID = roundID
        self.chosenColorID = chosenColorID
    }

    /// Marks a round as skipped. No colour id uses it.
    public static let skippedColorID = "skip"

    /// The person skipped this round. It counts as answered, so `nextRound` moves on, and it says
    /// nothing about their colouring: it adds nothing to the season, the face-off or the basis. Like a
    /// pick, a later choice for the same round replaces it.
    public static func skipped(roundID: String) -> DrapeChoice {
        DrapeChoice(roundID: roundID, chosenColorID: skippedColorID)
    }

    public var isSkipped: Bool { chosenColorID == Self.skippedColorID }
}

/// How the person's own choices compare with the photo's predictions.
public struct DrapeAgreement: Codable, Sendable, Equatable {
    /// One per round with a pick (not a skip), in plan order.
    public let rounds: [DrapeRoundAgreement]
    /// What the choices imply, one plain sentence each, e.g. "You chose the cooler options each time: you
    /// may be cooler than the photo suggested." Empty when the choices matched the predictions.
    public let implications: [String]
    public let summary: String
    /// Choices whose round or colour isn't in the plan; they were not used.
    public let ignoredChoices: [DrapeChoice]

    public init(rounds: [DrapeRoundAgreement], implications: [String], summary: String, ignoredChoices: [DrapeChoice]) {
        self.rounds = rounds
        self.implications = implications
        self.summary = summary
        self.ignoredChoices = ignoredChoices
    }

    public var confirmedCount: Int { rounds.filter { $0.verdict == .confirmed }.count }
    public var contradictedCount: Int { rounds.filter { $0.verdict == .contradicted }.count }
}

public struct DrapeRoundAgreement: Codable, Sendable, Equatable {
    public let roundID: String
    public let dimension: DrapeDimension
    public let chosenColorID: String
    /// What the photo predicted for the chosen colour.
    public let predictedFit: DrapeFit
    public let verdict: DrapeVerdict
    /// One plain sentence.
    public let note: String

    public init(
        roundID: String, dimension: DrapeDimension, chosenColorID: String, predictedFit: DrapeFit,
        verdict: DrapeVerdict, note: String
    ) {
        self.roundID = roundID
        self.dimension = dimension
        self.chosenColorID = chosenColorID
        self.predictedFit = predictedFit
        self.verdict = verdict
        self.note = note
    }
}

public enum DrapeVerdict: String, Codable, Sendable, CaseIterable {
    /// The person chose a colour the photo expected to flatter them.
    case confirmed
    /// They chose one the photo expected to be fine but not the best.
    case leaned
    /// They chose one the photo expected to fight their colouring.
    case contradicted
    /// The photo made no prediction for this round, so the choice alone decides it.
    case open
}
