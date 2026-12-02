import FaceScan
import Foundation

// What the draping screens need, in the app's own terms. `DrapingAdapter.swift` builds these from
// the Palette package; `DrapingSamples.swift` has hand-written ones for previews, tests and screenshots.

/// One fabric colour. It is always shown with its name and hex, never by colour alone.
nonisolated struct DrapeSwatch: Codable, Hashable, Sendable, Identifiable {
    let id: String
    /// Plain words, e.g. "terracotta". Shown sentence-cased.
    let name: String
    /// `#RRGGBB`.
    let hex: String
    let lab: LabColor
    /// What the colour stands for in its round, e.g. "warm", "soft" or "deep".
    let family: String
}

/// The photo's guess about one drape. Only a suggestion: their own choice is what's saved.
nonisolated enum DrapeGuess: String, Codable, Sendable {
    case flattering, fine, unflattering
}

nonisolated struct DrapeCloth: Codable, Hashable, Sendable, Identifiable {
    let swatch: DrapeSwatch
    let guess: DrapeGuess
    /// About the colour, never the person, e.g. "See how this one fights your warmth?".
    let why: String

    var id: String { swatch.id }
}

nonisolated enum DrapingDimension: String, Codable, Sendable {
    /// The opener.
    case overall
    case undertone, chroma, depth, contrast, metal
    /// The last round, usually: the two closest seasons side by side.
    case faceOff

    /// The season axis a pick in this step sets, if any: the metals vote on warm or cool too.
    var axis: SeasonAxis? {
        switch self {
        case .undertone, .metal: .warmCool
        case .depth: .lightDeep
        case .chroma: .softBright
        case .overall, .contrast, .faceOff: nil
        }
    }
}

/// The three things a season is made of. Their picks set some; the photo fills in the rest.
nonisolated enum SeasonAxis: String, Codable, Sendable, CaseIterable {
    case warmCool, lightDeep, softBright
}

/// One stack of drapes and the question asked about it.
nonisolated struct DrapeStep: Codable, Hashable, Sendable, Identifiable {
    let id: String
    let question: String
    /// What this step helps them see, in one line.
    let teaches: String
    /// In the order to show them, top first.
    let cloths: [DrapeCloth]
    let dimension: DrapingDimension

    var isMetal: Bool { dimension == .metal }

    /// How their pick compares with the photo's guess. Only ever shown after they've chosen.
    func feedback(for clothID: String) -> GuessFeedback? {
        guard let chosen = cloths.first(where: { $0.id == clothID }) else { return nil }
        guard cloths.contains(where: { $0.guess == .flattering }) else { return .open }
        switch chosen.guess {
        case .flattering: return .agreed
        case .fine: return .leaned
        case .unflattering: return .differed
        }
    }

    /// The opener's stack, top first: one clashing drape, then the ones predicted to suit, then the
    /// rest. Built from the guesses so the order never depends on how the plan listed them.
    var openerStack: [DrapeCloth] {
        let clash = cloths.first { $0.guess == .unflattering }
        let rest = cloths.filter { $0.id != clash?.id }
        let suits = rest.filter { $0.guess == .flattering }
        let others = rest.filter { $0.guess != .flattering }
        return (clash.map { [$0] } ?? []) + suits + others
    }
}

/// Their pick against the photo's guess.
nonisolated enum GuessFeedback: String, Codable, Sendable {
    /// They picked the one the photo expected to suit them best.
    case agreed
    /// They picked one the photo thought fine, not best.
    case leaned
    /// They picked one the photo expected to clash.
    case differed
    /// The photo had no guess for this step.
    case open
}

/// The twelve seasonal palettes.
nonisolated enum DrapingSeason: String, Codable, Sendable, CaseIterable {
    case lightSpring, warmSpring, brightSpring
    case lightSummer, coolSummer, softSummer
    case softAutumn, warmAutumn, deepAutumn
    case deepWinter, coolWinter, brightWinter

    enum Family: String, Codable, Sendable {
        case spring, summer, autumn, winter
    }

    var family: Family {
        switch self {
        case .lightSpring, .warmSpring, .brightSpring: .spring
        case .lightSummer, .coolSummer, .softSummer: .summer
        case .softAutumn, .warmAutumn, .deepAutumn: .autumn
        case .deepWinter, .coolWinter, .brightWinter: .winter
        }
    }

    /// e.g. "Soft Autumn".
    var name: String {
        let words = rawValue.reduce(into: "") { text, character in
            text += character.isUppercase ? " \(character)" : String(character)
        }
        return words.prefix(1).uppercased() + words.dropFirst()
    }
}

/// Which season, and what it rests on.
nonisolated struct SeasonResult: Codable, Equatable, Sendable {
    enum Basis: String, Codable, Sendable {
        /// Their picks set warm or cool, light or deep, and soft or bright.
        case yourChoices
        /// They skipped the rounds, so it's the photo's estimate.
        case photoEstimate
        /// Their picks set some of the three; the photo filled in the rest.
        case both
    }

    let season: DrapingSeason
    /// The next closest season, only when it's close; `nil` otherwise.
    let runnerUp: DrapingSeason?
    /// 0...1.
    let confidence: Double
    let reasons: [String]
    let basis: Basis
}

/// Their palette. Every list holds named colours with hexes.
nonisolated struct DrapedPalette: Codable, Equatable, Sendable {
    let season: DrapingSeason
    /// One line about them, e.g. "Warm, muted and golden, like late afternoon light."
    let tagline: String
    let headline: String
    let neutrals: [DrapeSwatch]
    let mainColors: [DrapeSwatch]
    let accents: [DrapeSwatch]
    /// A short list to skip.
    let avoid: [DrapeSwatch]
    let bestMetal: DrapeSwatch
    let metalNote: String
    let lipFamilies: [DrapeSwatch]
    let blushFamilies: [DrapeSwatch]

    /// Their own metal pick leads, whatever the season suggests.
    func leading(metal: DrapeSwatch?) -> DrapedPalette {
        guard let metal, metal.id != bestMetal.id else { return self }
        return DrapedPalette(
            season: season, tagline: tagline, headline: headline, neutrals: neutrals, mainColors: mainColors,
            accents: accents, avoid: avoid, bestMetal: metal, metalNote: "\(metal.name.prefix(1).uppercased() + metal.name.dropFirst()) is your pick, so it leads.",
            lipFamilies: lipFamilies, blushFamilies: blushFamilies
        )
    }
}

/// The drape they picked in one round (or the metal step), or a round they skipped.
nonisolated struct DrapingChoice: Codable, Hashable, Sendable {
    let roundID: String
    let chosenColorID: String

    /// The planner's marker for a skipped round: it moves on, and the skip counts for nothing.
    static let skippedColorID = "skip"

    static func skipped(roundID: String) -> DrapingChoice {
        DrapingChoice(roundID: roundID, chosenColorID: skippedColorID)
    }

    var isSkipped: Bool { chosenColorID == Self.skippedColorID }
}

/// What the draping hands back: their season, its palette and every pick. Only made when there's a
/// season to name.
nonisolated struct DrapingResult: Codable, Equatable, Sendable {
    let verdict: SeasonResult
    let palette: DrapedPalette
    let choices: [DrapingChoice]
}

/// Everything the draping shows and decides. Rounds are adaptive, like an analyst's: after each pick
/// the next one is asked for, until the season is decided.
nonisolated struct DrapingScript: Sendable {
    /// The "shock" moment: a clashing drape first, then ones predicted to suit them.
    let opener: DrapeStep
    /// The next round after the opener for the picks so far; `nil` once the season is decided. A
    /// planner may ask about metal itself, at any point.
    let nextRound: @Sendable ([DrapingChoice]) -> DrapeStep?
    /// Gold or silver, after the rounds, unless a round already asked about metal.
    let metals: DrapeStep?
    /// The photo's own guess, shown only after their picks are in; `nil` when the photo can't make one.
    let predicted: SeasonResult?
    /// The season for their picks. Their picks win over the photo. `nil` when there's no honest result:
    /// nothing picked and no estimate from the photo, or the picks sit exactly between two seasons.
    let verdict: @Sendable ([DrapingChoice]) -> SeasonResult?
    /// The palette of the season their picks decide, with their metal pick leading; `nil` exactly when
    /// `verdict` is.
    let palette: @Sendable ([DrapingChoice]) -> DrapedPalette?

    /// What follows the steps shown so far: the planner's next round, then the metals (unless a round
    /// already asked about metal), then `nil` for the reveal.
    ///
    /// Every round shown without a pick goes to the planner as skipped (`DrapingChoice.skipped`), so it
    /// moves on and the skip counts for nothing: no stand-in pick steers the next rounds or the face-off.
    func upcoming(after choices: [DrapingChoice], shown: [DrapeStep]) -> DrapeStep? {
        let picked = Dictionary(choices.map { ($0.roundID, $0) }, uniquingKeysWith: { first, _ in first })
        let asked = shown.dropFirst().map { picked[$0.id] ?? .skipped(roundID: $0.id) }
        if let round = nextRound(asked), !shown.contains(where: { $0.id == round.id || round.isMetal && $0.isMetal }) {
            return round
        }
        if let metals, !shown.contains(where: \.isMetal) { return metals }
        return nil
    }
}
