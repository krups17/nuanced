import FaceScan
import Foundation
import Testing
import ToneProfile
@testable import Palette

/// The fixed plan, for every undertone family at fair, medium, deep and ultra deep.
struct PlanTests {
    let planner = DrapingPlanner()
    var config: PaletteConfiguration { planner.configuration }

    @Test(arguments: Fixtures.matrix)
    func openerShowsOneColourThatFightsThenOnesThatSuit(_ c: Fixtures.Case) throws {
        let profile = try Fixtures.profile(c.family, lightness: c.lightness)
        let opener = planner.plan(for: profile).opener
        #expect(opener.dimension == .overall)
        #expect(opener.options.first?.predictedFit == .unflattering, "the clash comes first")
        #expect(opener.options.filter { $0.predictedFit == .unflattering }.count == 1)
        #expect(opener.options.dropFirst().filter { $0.predictedFit == .flattering }.count >= 2)
        #expect((3...4).contains(opener.options.count))

        // Chosen against this person: the opposite temperature, never their own.
        let fights = try #require(opener.options.first).color
        switch c.family {
        case .cool, .neutralCool: #expect(fights.family == .warm, "\(fights.name)")
        case .warm, .neutralWarm: #expect(fights.family == .cool, "\(fights.name)")
        case .olive: #expect(fights.family != .olive, "\(fights.name)")
        case .neutral: #expect(fights.family != .neutral, "\(fights.name)")
        }
        // Kind and about the colour.
        let why = try #require(opener.options.first).why
        #expect(why.hasPrefix(Wording.capitalized(fights.name)), "\(why)")
        #expect(why.contains("fights"), "\(why)")
    }

    @Test(arguments: Fixtures.matrix)
    func roundsCoverTheFourComparisonsAndMetals(_ c: Fixtures.Case) throws {
        let plan = planner.plan(for: try Fixtures.profile(c.family, lightness: c.lightness))
        #expect(plan.rounds.map(\.dimension) == [.undertone, .chroma, .depth, .contrast])
        #expect(plan.rounds.map(\.id) == ["undertone", "chroma", "depth", "contrast"])
        #expect(plan.metals.dimension == .metal && plan.metals.id == "metals")
        for round in plan.allRounds {
            #expect((2...4).contains(round.options.count), "\(round.id)")
            #expect(Set(round.options.map(\.color.id)).count == round.options.count, "\(round.id) ids")
            #expect(Set(round.options.map(\.color.name)).count == round.options.count, "\(round.id) names")
        }
    }

    @Test(arguments: Fixtures.matrix)
    func everyColourHasANameAValidHexAndItsOwnLab(_ c: Fixtures.Case) throws {
        let plan = planner.plan(for: try Fixtures.profile(c.family, lightness: c.lightness))
        let colours = plan.allRounds.flatMap { $0.options.map(\.color) } + (plan.palette?.allColours ?? [])
        for color in colours {
            #expect(!color.name.trimmingCharacters(in: .whitespaces).isEmpty, "\(color.id)")
            #expect(color.hex.range(of: "^#[0-9A-F]{6}$", options: .regularExpression) != nil, "\(color.id) \(color.hex)")
            #expect(LabColor(hex: color.hex) == color.lab, "\(color.id): lab is exactly the hex")
        }
    }

    @Test(arguments: Fixtures.matrix)
    func noTwoOptionsInARoundAreHardToTellApart(_ c: Fixtures.Case) throws {
        let plan = planner.plan(for: try Fixtures.profile(c.family, lightness: c.lightness))
        for round in plan.allRounds {
            for (i, a) in round.options.enumerated() {
                for b in round.options.dropFirst(i + 1) {
                    let d = deltaE2000(a.color.lab, b.color.lab)
                    #expect(d >= config.minOptionDifference, "\(round.id): \(a.color.name) vs \(b.color.name) ΔE00 \(d)")
                }
            }
        }
    }

    @Test(arguments: Fixtures.matrix)
    func predictionsFollowThePhoto(_ c: Fixtures.Case) throws {
        let profile = try Fixtures.profile(c.family, lightness: c.lightness)
        let plan = planner.plan(for: profile)
        let undertone = plan.rounds[0]
        let favourite = undertone.options.filter { $0.predictedFit == .flattering }.map(\.color.family)
        switch c.family {
        case .cool: #expect(favourite == [.cool])
        case .neutralCool: #expect(Set(favourite) == [.cool, .neutral])
        case .neutral: #expect(favourite == [.neutral])
        case .neutralWarm: #expect(Set(favourite) == [.neutral, .warm])
        case .warm: #expect(favourite == [.warm])
        case .olive: #expect(favourite == [.olive])
        }
        #expect(undertone.options.last?.predictedFit == .flattering, "the expected best comes last")

        // Light or deep is never predicted to fight, at any depth.
        #expect(plan.rounds[2].options.allSatisfy { $0.predictedFit != .unflattering })
    }

    @Test(arguments: Fixtures.matrix)
    func theMetalSuggestionMatchesTheFamily(_ c: Fixtures.Case) throws {
        let profile = try Fixtures.profile(c.family, lightness: c.lightness)
        let metals = planner.plan(for: profile).metals
        func fit(_ metal: String) -> DrapeFit? { metals.options.first { $0.color.id == "metal.\(metal)" }?.predictedFit }
        // The same four metals at every depth: depth never decides which temperature votes are on offer.
        #expect(metals.options.map(\.color.id).sorted() == ["metal.bronze", "metal.gold", "metal.roseGold", "metal.silver"])
        switch c.family {
        case .cool, .neutralCool:
            #expect(fit("silver") == .flattering && fit("gold") != .flattering)
        case .warm, .neutralWarm:
            #expect(fit("gold") == .flattering && fit("silver") != .flattering)
        case .olive:
            #expect(fit("gold") == .flattering && fit("silver") != .flattering)
            #expect(fit("bronze") == .flattering)
        case .neutral:
            #expect(fit("gold") == .flattering && fit("silver") == .flattering, "neutral suits both")
        }
        for option in metals.options {
            #expect(option.why.hasSuffix(".") && !option.why.dropLast().contains(". "), "one sentence: \(option.why)")
        }
    }

    /// Every family, every depth and every confirmed depth gets the same metals, each voting the same way
    /// on warm or cool: depth may change a metal's shade, never which metals are offered.
    @Test func everyDepthGetsTheSameMetals() throws {
        var offered: Set<[String]> = []
        for family in Fixtures.families {
            for d in Fixtures.depths {
                let profile = try Fixtures.profile(family, lightness: d.lightness)
                for confirmed in [nil] + PersonalColorProfile.DepthLevel.allCases.map(Optional.some) {
                    let metals = planner.plan(for: profile, confirmedDepth: confirmed).metals
                    let votes = try metals.options.map { option in
                        let vote = try #require(SessionChoices([DrapeChoice(roundID: "metals", chosenColorID: option.color.id)])
                            .temperature(config.seasons.decision))
                        return "\(option.color.id) \(vote)"
                    }
                    offered.insert(votes.sorted())
                }
            }
        }
        #expect(offered.count == 1, "\(offered)")
    }

    @Test(arguments: Fixtures.matrix)
    func thePredictedSeasonSitsOnTheFamilysSide(_ c: Fixtures.Case) throws {
        let profile = try Fixtures.profile(c.family, lightness: c.lightness)
        #expect(planner.plan(for: profile).palette?.season == planner.predictedSeason(for: profile)?.season)
        // No estimate only when the photo's reading sits exactly between two seasons.
        guard let predicted = planner.predictedSeason(for: profile) else {
            let engine = SeasonEngine(config: config, photo: Traits(profile: profile, confirmedDepth: nil, configuration: config))
            let ranked = engine.ranked(SessionChoices([]))
            #expect(engine.tied(ranked[0], ranked[1]), "\(c): no estimate without a tie")
            return
        }
        let t = config.seasons.definition(predicted.season).temperature
        switch c.family {
        case .cool, .neutralCool: #expect(t < 0, "\(predicted.season)")
        case .warm, .neutralWarm, .olive: #expect(t > 0, "\(predicted.season)")
        case .neutral: break
        }
        #expect(predicted.basis == .photoEstimate)
        #expect(predicted.confidence <= config.seasons.decision.photoOnlyConfidenceCap)
    }

    @Test func theConfirmedDepthMovesTheDrapes() throws {
        // Cool rather than warm: a warm photo at this depth sits exactly between Warm Spring and Warm
        // Autumn, so it has no palette before any choices.
        let profile = try Fixtures.profile(.cool, lightness: 50)
        let asRead = planner.plan(for: profile)
        let deeper = planner.plan(for: profile, confirmedDepth: .ultraDeep)
        #expect(asRead.rounds[2].options.map(\.color.lab.l) != deeper.rounds[2].options.map(\.color.lab.l))
        let meanL = { (p: PersonalPalette) in p.mainColors.map(\.lab.l).reduce(0, +) / 8 }
        #expect(meanL(try #require(deeper.palette)) < meanL(try #require(asRead.palette)))
        #expect(deeper.metals.options.map(\.color.id) == asRead.metals.options.map(\.color.id), "the same metals at any depth")
        // Confirming the photo's own depth changes nothing.
        #expect(planner.plan(for: profile, confirmedDepth: profile.depth.level) == asRead)
    }

    @Test func aPhotoWithoutAnUndertoneMakesNoTemperaturePredictions() throws {
        for d in Fixtures.depths {
            let plan = planner.plan(for: try Fixtures.unstated(lightness: d.lightness))
            for round in [plan.rounds[0], plan.rounds[1], plan.metals] {
                #expect(round.options.allSatisfy { $0.predictedFit == .fine }, "\(round.id) at \(d.name)")
                #expect(round.teaches.contains("couldn't"), "\(round.teaches)")
            }
            #expect(plan.rounds[0].options.map(\.color.family) == [.cool, .neutral, .warm, .olive], "fixed, neutral order")
            // No season is guessed from such a photo, so there's no palette before any choices.
            #expect(plan.palette == nil)
            // The opener still has its one clash, from depth and greyness alone.
            #expect(plan.opener.options.first?.predictedFit == .unflattering)
            #expect(plan.opener.options.first?.color.family == .neutral)
        }
    }
}
