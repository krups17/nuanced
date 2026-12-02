import FaceScan
import Foundation
import Testing
import ToneProfile
@testable import Palette

/// Every string a person can see: kind, about the colour, "colour" spelt the UK way, no demographic terms.
struct WordingTests {
    let planner = DrapingPlanner()

    /// Plans, every season's palette, every round a session can show, verdicts and agreements.
    func everyString(_ profile: PersonalColorProfile) -> [String] {
        let plan = planner.plan(for: profile)
        var text = plan.allText + (planner.predictedSeason(for: profile)?.allText ?? [])
        text += Season.allCases.flatMap { planner.palette(for: $0, profile: profile).allText }
        for season in Season.allCases {
            var picker = SeasonPicker(season)
            var session = Session(planner, profile: profile)
            let verdict = session.run { picker.pick($0) }
            text += (verdict?.allText ?? []) + session.shown.flatMap(\.allText)
            text += planner.palette(for: profile, choices: session.choices)?.allText ?? []
            let agreement = planner.agreement(of: session.choices, with: plan)
            text += [agreement.summary] + agreement.implications + agreement.rounds.map(\.note)
        }
        // Skipping each round in turn, and skipping everything.
        for skipped in SeasonEngine.sequence + ["faceoff"] {
            var session = Session(planner, profile: profile)
            let verdict = session.run { $0.id == skipped ? nil : $0.options.last }
            text += (verdict?.allText ?? []) + session.shown.flatMap(\.allText)
            text += planner.palette(for: profile, choices: session.choices)?.allText ?? []
        }
        var skipAll = Session(planner, profile: profile)
        text += skipAll.run { _ in nil }?.allText ?? []
        text += planner.palette(for: profile, choices: skipAll.choices)?.allText ?? []
        let contrary = plan.allRounds.map { round in
            DrapeChoice(roundID: round.id, chosenColorID: (round.options.first { $0.predictedFit == .unflattering } ?? round.options[0]).color.id)
        }
        let agreement = planner.agreement(of: contrary, with: plan)
        text += [agreement.summary] + agreement.implications + agreement.rounds.map(\.note)
        text += planner.verdict(for: profile, choices: contrary)?.allText ?? []
        return text
    }

    @Test(arguments: Fixtures.matrix)
    func noBannedWordsAndUKSpelling(_ c: Fixtures.Case) throws {
        for string in everyString(try Fixtures.profile(c.family, lightness: c.lightness)) {
            #expect(!string.isEmpty)
            #expect(Banned.violations(in: string).isEmpty, "\(Banned.violations(in: string)): \(string)")
        }
    }

    @Test(arguments: Fixtures.depths.map(\.lightness))
    func noBannedWordsWithoutAStatedUndertone(lightness: Double) throws {
        for string in everyString(try Fixtures.unstated(lightness: lightness)) {
            #expect(Banned.violations(in: string).isEmpty, "\(Banned.violations(in: string)): \(string)")
        }
    }

    @Test func theBannedWordCheckCatchesThem() {
        #expect(!Banned.violations(in: "This makes your skin look ashy.").isEmpty)
        #expect(!Banned.violations(in: "A Dark colour").isEmpty)
        #expect(!Banned.violations(in: "the best color").isEmpty)
        #expect(Banned.violations(in: "Deep teal suits your colouring.").isEmpty)
    }

    @Test(arguments: Fixtures.matrix)
    func whysAndNotesAreOneSentence(_ c: Fixtures.Case) throws {
        let profile = try Fixtures.profile(c.family, lightness: c.lightness)
        let plan = planner.plan(for: profile)
        var sentences = plan.allRounds.flatMap { $0.options.map(\.why) + [$0.teaches] }
        sentences += plan.palette.map { [$0.headline, $0.metalNote] } ?? []
        sentences += Season.allCases.flatMap { [planner.palette(for: $0, profile: profile).headline, planner.palette(for: $0, profile: profile).metalNote] }
        for s in sentences {
            #expect(s.hasSuffix("."), "\(s)")
            #expect(!s.dropLast().contains(". ") && !s.contains("?") && !s.contains("!"), "one sentence: \(s)")
            #expect(s.first?.isUppercase == true, "\(s)")
        }
    }
}
