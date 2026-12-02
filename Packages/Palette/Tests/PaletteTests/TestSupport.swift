import FaceScan
import Foundation
import Testing
import ToneProfile
@testable import Palette

typealias Family = PersonalColorProfile.UndertoneFamily

/// Profiles made by ToneProfile itself from synthetic skin colours, so the planner sees real profiles.
enum Fixtures {
    static let profiler = ToneProfiler()

    /// Skin L* at four depths: fair, medium, deep and ultra deep in ToneProfile's steps.
    static let depths: [(name: String, lightness: Double, level: PersonalColorProfile.DepthLevel)] = [
        ("fair", 83, .fair), ("medium", 73, .medium), ("deep", 50, .deep), ("ultra deep", 22, .ultraDeep),
    ]

    static let families = Family.allCases

    struct Case: CustomStringConvertible, Sendable {
        var family: Family
        var depthName: String
        var lightness: Double
        var description: String { "\(family.rawValue) at \(depthName)" }
    }

    static var matrix: [Case] {
        families.flatMap { family in depths.map { Case(family: family, depthName: $0.name, lightness: $0.lightness) } }
    }

    static func rotated(_ color: LabColor, by degrees: Double) -> LabColor {
        let r = degrees * .pi / 180
        return LabColor(l: color.l, a: color.a * cos(r) - color.b * sin(r), b: color.a * sin(r) + color.b * cos(r))
    }

    /// - Parameters:
    ///   - saturation: scales a* and b* (not for olive, which has its own recipe).
    ///   - hair: hair L*, for contrast; `nil` leaves contrast unmeasured.
    static func skin(_ family: Family, lightness l: Double, saturation k: Double = 1) throws -> LabColor {
        let typical = try profiler.configuration.typicalSkin(atLightness: l)
        let shift: Double = switch family {
        case .cool: -10
        case .neutralCool: -4.5
        case .neutral: 0
        case .neutralWarm: 4.5
        case .warm: 10
        case .olive: 0
        }
        if family == .olive {
            // ToneProfile's own olive recipe: less red with soft colouring.
            return LabColor(l: l, a: typical.a * 0.75 * 0.85, b: typical.b * 0.85)
        }
        let c = rotated(typical, by: shift)
        return LabColor(l: c.l, a: c.a * k, b: c.b * k)
    }

    static func profile(
        _ family: Family, lightness l: Double, saturation k: Double = 1, hair: Double? = 20
    ) throws -> PersonalColorProfile {
        let input = ToneProfileInput(
            skin: try skin(family, lightness: l, saturation: k),
            hair: hair.map { LabColor(l: $0, a: 2, b: 3) },
            lightingChecked: true
        )
        let p = try profiler.profile(input)
        try #require(p.undertone.isStated && p.undertone.family == family, "\(family) at L* \(l) read \(p.undertone.family)")
        return p
    }

    /// A washed-out photo: the undertone isn't stated.
    static func unstated(lightness l: Double, hair: Double? = 20) throws -> PersonalColorProfile {
        let typical = try profiler.configuration.typicalSkin(atLightness: l)
        let p = try profiler.profile(ToneProfileInput(
            skin: LabColor(l: l, a: typical.a * 0.4, b: typical.b * 0.4), hair: hair.map { LabColor(l: $0, a: 2, b: 3) }, lightingChecked: true
        ))
        try #require(!p.undertone.isStated)
        return p
    }
}

extension DrapingPlan {
    /// Every user-facing string in the plan.
    var allText: [String] {
        allRounds.flatMap { round in [round.question, round.teaches] + round.options.flatMap { [$0.why, $0.color.name] } }
            + (palette?.allText ?? [])
    }
}

extension PersonalPalette {
    var allColours: [DrapeColor] {
        neutrals + mainColors + accents + avoid + lipFamilies + blushFamilies + [bestMetal]
    }

    var allText: [String] {
        [headline, tagline, metalNote, season.name] + allColours.map(\.name)
    }
}

extension SeasonVerdict {
    var allText: [String] { reasons + [season.name] }
}

extension DrapeRound {
    var allText: [String] { [question, teaches] + options.flatMap { [$0.why, $0.color.name] } }
}

/// Runs an adaptive session the way the app does: the caller shows the opener, then asks `nextRound`
/// until it returns `nil`, picking one option each time or skipping the round.
struct Session {
    let planner: DrapingPlanner
    let profile: PersonalColorProfile
    var confirmedDepth: PersonalColorProfile.DepthLevel? = nil
    var choices: [DrapeChoice] = []
    var shown: [DrapeRound] = []

    init(_ planner: DrapingPlanner = DrapingPlanner(), profile: PersonalColorProfile, confirmedDepth: PersonalColorProfile.DepthLevel? = nil) {
        self.planner = planner
        self.profile = profile
        self.confirmedDepth = confirmedDepth
    }

    /// Picks until the planner stops; at most `limit` rounds. When `pick` returns `nil` the round is skipped.
    mutating func run(limit: Int = 8, pick: (DrapeRound) -> DrapeOption?) -> SeasonVerdict? {
        while shown.count < limit, let round = planner.nextRound(for: profile, confirmedDepth: confirmedDepth, choices: choices) {
            shown.append(round)
            choices.append(pick(round).map { DrapeChoice(roundID: round.id, chosenColorID: $0.color.id) } ?? .skipped(roundID: round.id))
        }
        return planner.verdict(for: profile, confirmedDepth: confirmedDepth, choices: choices)
    }
}

/// Picks, in every round, what a person whose eyes favour `season` would pick: the temperature, value
/// and chroma nearest the season's, and the season's own colour in the face-off.
struct SeasonPicker {
    let target: SeasonDefinition
    let decision: SeasonDecision
    private var undertone: DrapeFamily = .neutral

    init(_ season: Season, data: SeasonData = .bundled) {
        target = data.definition(season)
        decision = data.decision
    }

    /// Halfway between two options, the more decided one (a season that leans bright picks bright).
    private func nearest(_ value: Double, _ options: [(DrapeFamily, Double)]) -> DrapeFamily {
        options.min { a, b in
            let da = abs(a.1 - value), db = abs(b.1 - value)
            return abs(da - db) > 1e-9 ? da < db : abs(a.1) > abs(b.1)
        }!.0
    }

    mutating func pick(_ round: DrapeRound) -> DrapeOption {
        func option(_ family: DrapeFamily) -> DrapeOption { round.options.first { $0.color.family == family }! }
        switch round.id {
        case "metals":
            // The metal and warm-or-cool choices vote together on temperature: pick the pair whose
            // weighted vote is nearest the season's temperature.
            var best: (DrapeOption, DrapeFamily, Double)?
            for metal in round.options {
                let tm = Metal(rawValue: String(metal.color.id.dropFirst("metal.".count)))!.temperature
                for u: DrapeFamily in [.cool, .neutral, .warm] {
                    let t = (decision.undertoneVoteWeight * Traits.temperature(of: u)! + decision.metalVoteWeight * tm)
                        / (decision.undertoneVoteWeight + decision.metalVoteWeight)
                    let d = abs(t - target.temperature)
                    if best == nil || d < best!.2 - 1e-9 { best = (metal, u, d) }
                }
            }
            undertone = best!.1
            return best!.0
        case "undertone":
            return option(undertone)
        case "depth":
            return option(nearest(target.value, [(.light, -1), (.medium, 0), (.deep, 1)]))
        case "chroma":
            return option(nearest(target.chroma, [(.soft, -1), (.medium, 0), (.bright, 1)]))
        case "faceoff":
            return round.options.first { $0.color.id.hasPrefix("faceoff.\(target.season.rawValue).") } ?? round.options[0]
        default:
            return round.options[0]
        }
    }
}

enum Banned {
    /// Words that must never describe the person.
    static let words = ["dark", "dull", "ashy", "sallow", "washed-out", "washed out", "flaw", "flaws", "problem", "problems"]
    static let demographic = ["ethnic", "race", "racial", "african", "asian", "caucasian", "european", "latina", "latino", "hispanic", "skin of colour", "women of colour", "poc"]

    static func violations(in text: String) -> [String] {
        let lower = text.lowercased()
        var found: [String] = []
        for word in words + demographic {
            let pattern = "\\b" + NSRegularExpression.escapedPattern(for: word) + "\\b"
            if lower.range(of: pattern, options: .regularExpression) != nil { found.append(word) }
        }
        if lower.contains("color") { found.append("US spelling 'color'") }
        return found
    }
}
