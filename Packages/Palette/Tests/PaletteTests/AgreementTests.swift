import FaceScan
import Foundation
import Testing
import ToneProfile
@testable import Palette

struct AgreementTests {
    let planner = DrapingPlanner()

    @Test(arguments: Fixtures.depths.map(\.lightness))
    func choicesThatContradictThePhotoAreReportedAndFollowed(lightness: Double) throws {
        let profile = try Fixtures.profile(.warm, lightness: lightness)
        let plan = planner.plan(for: profile)
        let choices = [
            DrapeChoice(roundID: "undertone", chosenColorID: "undertone.cool"),
            DrapeChoice(roundID: "metals", chosenColorID: "metal.silver"),
        ]
        let agreement = planner.agreement(of: choices, with: plan)
        #expect(agreement.rounds.map(\.roundID) == ["undertone", "metals"])
        #expect(agreement.rounds.allSatisfy { $0.verdict == .contradicted })
        #expect(agreement.contradictedCount == 2 && agreement.confirmedCount == 0)
        #expect(agreement.implications.contains("You chose the cooler options each time: you may be cooler than the photo suggested."),
                "\(agreement.implications)")
        #expect(agreement.summary.hasPrefix("Your eyes agreed with 0 of the 2"))

        let palette = try #require(planner.palette(for: profile, choices: choices))
        #expect(palette != plan.palette)
        #expect(planner.configuration.seasons.definition(palette.season).temperature < 0, "\(palette.season)")
        // At lower contrast the photo sits exactly between Warm Spring and Warm Autumn and has no palette.
        if let predicted = plan.palette {
            #expect(planner.configuration.seasons.definition(predicted.season).temperature > 0)
        }
    }

    @Test func matchingChoicesAreConfirmed() throws {
        let profile = try Fixtures.profile(.cool, lightness: 40)
        let plan = planner.plan(for: profile)
        let choices = plan.allRounds.map { round in
            DrapeChoice(roundID: round.id, chosenColorID: round.options.first { $0.predictedFit == .flattering }!.color.id)
        }
        let agreement = planner.agreement(of: choices, with: plan)
        #expect(agreement.rounds.count == 6)
        #expect(agreement.confirmedCount == 6 && agreement.implications.isEmpty)
        #expect(agreement.summary == "Your eyes agreed with 6 of the 6 rounds the photo could predict.")
    }

    @Test func otherDirectionsAreNamed() throws {
        let profile = try Fixtures.profile(.olive, lightness: 40)
        let plan = planner.plan(for: profile)
        let agreement = planner.agreement(of: [
            DrapeChoice(roundID: "undertone", chosenColorID: "undertone.cool"),
            DrapeChoice(roundID: "chroma", chosenColorID: "chroma.bright"),
            DrapeChoice(roundID: "opener", chosenColorID: "opener.fights"),
        ], with: plan)
        let text = agreement.implications.joined(separator: " ")
        #expect(text.contains("passed over the olive-leaning red"), "\(text)")
        #expect(text.contains("brighter colours than the photo suggested"), "\(text)")
        #expect(text.contains("expected to fight your colouring"), "\(text)")
        #expect(agreement.rounds.first?.roundID == "opener" && agreement.rounds.first?.verdict == .contradicted)
    }

    @Test func anUnstatedUndertoneIsSetByTheChoices() throws {
        let profile = try Fixtures.unstated(lightness: 30)
        let plan = planner.plan(for: profile)
        let choices = [
            DrapeChoice(roundID: "undertone", chosenColorID: "undertone.warm"),
            DrapeChoice(roundID: "metals", chosenColorID: "metal.gold"),
        ]
        let agreement = planner.agreement(of: choices, with: plan)
        #expect(agreement.rounds.allSatisfy { $0.verdict == .open })
        #expect(agreement.implications.contains("Your photo couldn't show your undertone, so your choices set it: you chose warm colours."))
        #expect(agreement.summary.contains("couldn't predict any"))

        // Such a photo can't read chroma either, so a soft-or-bright pick separates the warm (or cool) seasons.
        let soft = DrapeChoice(roundID: "chroma", chosenColorID: "chroma.soft")
        let warm = try #require(planner.palette(for: profile, choices: choices + [soft]))
        let cool = try #require(planner.palette(for: profile, choices: [
            DrapeChoice(roundID: "undertone", chosenColorID: "undertone.cool"),
            DrapeChoice(roundID: "metals", chosenColorID: "metal.silver"),
            soft,
        ]))
        let data = planner.configuration.seasons
        #expect(data.definition(warm.season).temperature > 0 && data.definition(cool.season).temperature < 0)
        #expect(warm.headline.contains("Your choices so far point to"), "\(warm.headline)")
    }

    @Test func aSkipClearsItsRoundWithoutBeingIgnored() throws {
        let plan = planner.plan(for: try Fixtures.profile(.cool, lightness: 40))
        let agreement = planner.agreement(of: [
            DrapeChoice(roundID: "undertone", chosenColorID: "undertone.warm"),
            .skipped(roundID: "undertone"),
            .skipped(roundID: "metals"),
            DrapeChoice(roundID: "chroma", chosenColorID: "chroma.soft"),
        ], with: plan)
        #expect(agreement.rounds.map(\.roundID) == ["chroma"])
        #expect(agreement.ignoredChoices.isEmpty)
        #expect(!agreement.implications.contains { $0.contains("warmer") })
    }

    @Test func unknownChoicesAreIgnoredNotGuessed() throws {
        let plan = planner.plan(for: try Fixtures.profile(.neutral, lightness: 60))
        let agreement = planner.agreement(of: [
            DrapeChoice(roundID: "nonsense", chosenColorID: "x"),
            DrapeChoice(roundID: "undertone", chosenColorID: "undertone.purple"),
            DrapeChoice(roundID: "faceoff", chosenColorID: "faceoff.softAutumn.1"),
        ], with: plan)
        #expect(agreement.rounds.isEmpty && agreement.ignoredChoices.count == 3)
        #expect(agreement.summary == "No choices yet.")
    }
}
