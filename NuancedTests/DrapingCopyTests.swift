import FaceScan
import Foundation
import Testing
import ToneProfile
@testable import Nuanced

/// Every line the draping can show: kind, about the colour, UK spelling.
struct DrapingCopyTests {
    private static var appLines: [String] {
        let verdict = SeasonResult(season: .softAutumn, runnerUp: .softSummer, confidence: 0.7, reasons: [], basis: .both)
        let picked = SeasonResult(season: .softAutumn, runnerUp: nil, confidence: 0.9, reasons: [], basis: .yourChoices)
        let photoOnly = SeasonResult(season: .deepAutumn, runnerUp: nil, confidence: 0.4, reasons: [], basis: .photoEstimate)
        let stages: [DrapingSequence.Stage] = [.opener, .round(answered: 0), .round(answered: 2), .metals, .reveal]
        let dimensions: [DrapingDimension] = [.overall, .undertone, .chroma, .depth, .contrast, .metal, .faceOff]
        let someAxes: [Set<SeasonAxis>] = [[], [.warmCool], [.lightDeep, .softBright], Set(SeasonAxis.allCases)]
        return [
            DrapingCopy.openerIntro, DrapingCopy.clashFallback, DrapingCopy.handOver, DrapingCopy.voiceOverHandOver,
            DrapingCopy.roundQuestion, DrapingCopy.metalQuestion, DrapingCopy.choiceWins,
            DrapingCopy.metalReveal("rose gold"), DrapingCopy.revealBeat, DrapingCopy.revealEyebrow,
            DrapingCopy.seasonHeadline(.softAutumn, basis: .yourChoices), DrapingCopy.seasonHeadline(.softAutumn, basis: .photoEstimate),
            DrapingCopy.runnerUp(.softSummer),
            DrapingCopy.revealAnnouncement(verdict, tagline: ""), DrapingCopy.revealAnnouncement(photoOnly, tagline: ""),
            DrapingCopy.cardLead(.yourChoices), DrapingCopy.cardLead(.photoEstimate),
            DrapingCopy.photoGuess(predicted: .deepAutumn, verdict: picked, compared: Set(SeasonAxis.allCases)),
            DrapingCopy.photoGuess(predicted: .softAutumn, verdict: picked, compared: Set(SeasonAxis.allCases)),
            DrapingCopy.photoGuess(predicted: nil, verdict: picked, compared: Set(SeasonAxis.allCases)),
            DrapingCopy.photoGuess(predicted: .deepAutumn, verdict: photoOnly, compared: []),
            DrapingCopy.noSeasonTitle, DrapingCopy.noSeasonBody, DrapingCopy.drapeAgain, DrapingCopy.carryOnWithoutSeason,
            DrapingCopy.neutralsTitle, DrapingCopy.mainTitle, DrapingCopy.accentsTitle, DrapingCopy.metalTitle,
            DrapingCopy.lipsTitle, DrapingCopy.blushTitle, DrapingCopy.skipTitle, DrapingCopy.skipNote, DrapingCopy.shareTitle,
        ]
        + someAxes.map { DrapingCopy.photoGuess(predicted: .deepAutumn, verdict: verdict, compared: $0) }
        + DrapingCopy.delights
        + [GuessFeedback.agreed, .leaned, .differed, .open].map(DrapingCopy.feedback)
        + stages.flatMap { stage in dimensions.map { DrapingCopy.eyebrow(stage, dimension: $0) } }
    }

    private static func scriptLines(_ script: DrapingScript) -> [String] {
        var lines: [String] = []
        var sequence = DrapingSequence(opener: script.opener)
        var guardrail = 0
        while let step = sequence.current, guardrail < 20 {
            guardrail += 1
            lines += [step.question, step.teaches] + step.cloths.flatMap { [$0.why, $0.swatch.name] }
            if sequence.stage != .opener { sequence.choose() }
            sequence.advance { script.upcoming(after: $0, shown: $1) }
        }
        if let verdict = script.verdict(sequence.orderedChoices), let palette = script.palette(sequence.orderedChoices) {
            lines += verdict.reasons + [palette.tagline, palette.headline, palette.metalNote]
            lines += (palette.neutrals + palette.mainColors + palette.accents + palette.avoid + palette.lipFamilies + palette.blushFamilies).map(\.name)
        } else {
            Issue.record("a fully picked draping always names a season")
        }
        return lines
    }

    private func check(_ lines: [String]) {
        for line in lines {
            let lower = line.lowercased()
            for word in DrapingCopy.avoidedWords {
                #expect(!lower.contains(word), "\"\(word)\" in: \(line)")
            }
        }
    }

    @Test func theAppsOwnWords() {
        check(Self.appLines)
        let all = Set(SeasonAxis.allCases)
        #expect(DrapingCopy.photoGuess(predicted: .deepAutumn, verdict: SeasonResult(season: .softAutumn, runnerUp: nil, confidence: 1, reasons: [], basis: .yourChoices), compared: all)
            == "The photo guessed Deep Autumn; your eyes said Soft Autumn, and your eyes win.")
        #expect(DrapingCopy.metalReveal("gold") == "Gold girl it is!")
        #expect(DrapingCopy.seasonHeadline(.softAutumn, basis: .yourChoices) == "You're a Soft Autumn")
        #expect(DrapingCopy.seasonHeadline(.softAutumn, basis: .both) == "You're a Soft Autumn")
        #expect(DrapingCopy.runnerUp(.softSummer) == "with a little Soft Summer in you")
    }

    /// The photo's estimate is never stated as fact: not on screen, not to VoiceOver, not on the card.
    @Test func thePhotosEstimateIsSaidAsAnEstimate() {
        let estimate = SeasonResult(season: .deepWinter, runnerUp: nil, confidence: 0.4, reasons: [], basis: .photoEstimate)
        #expect(DrapingCopy.seasonHeadline(.deepWinter, basis: .photoEstimate) == "Your photo suggests Deep Winter")
        #expect(DrapingCopy.revealAnnouncement(estimate, tagline: "Deep and clear.") == "Your photo suggests Deep Winter. Deep and clear.")
        #expect(DrapingCopy.cardLead(.photoEstimate) == "My photo suggests")
        #expect(DrapingCopy.cardLead(.yourChoices) == "I'm a")
        #expect(DrapingCopy.cardLead(.both) == "I'm a")
        let picked = SeasonResult(season: .deepWinter, runnerUp: .coolWinter, confidence: 0.9, reasons: [], basis: .yourChoices)
        #expect(DrapingCopy.revealAnnouncement(picked, tagline: "Deep and clear.") == "You're a Deep Winter, with a little Cool Winter in you. Deep and clear.")
    }

    /// When some rounds were skipped, the reveal names what their eyes chose and what the photo filled
    /// in; it never says their eyes decided the whole season.
    @Test func aMixedResultNamesWhatTheyChose() {
        let mixed = SeasonResult(season: .coolSummer, runnerUp: nil, confidence: 0.5, reasons: [], basis: .both)
        #expect(DrapingCopy.photoGuess(predicted: .warmSpring, verdict: mixed, compared: [.warmCool])
            == "Your own eyes chose warm or cool. The photo filled in light or deep, and soft or bright. Drape again any time to choose those yourself.")
        #expect(DrapingCopy.photoGuess(predicted: nil, verdict: mixed, compared: [.softBright, .lightDeep])
            == "Your own eyes chose light or deep, and soft or bright. The photo filled in warm or cool. Drape again any time to choose those yourself.")
        for compared in [Set<SeasonAxis>(), Set(SeasonAxis.allCases)] {
            let line = DrapingCopy.photoGuess(predicted: .warmSpring, verdict: mixed, compared: compared)
            #expect(!line.contains("your eyes said") && !line.contains("Warm Spring"), "\(line)")
        }
    }

    /// No "the photo guessed" when the photo made no guess.
    @Test func noPhotoGuessWithoutAnEstimate() {
        let picked = SeasonResult(season: .softAutumn, runnerUp: nil, confidence: 0.9, reasons: [], basis: .yourChoices)
        let line = DrapingCopy.photoGuess(predicted: nil, verdict: picked, compared: Set(SeasonAxis.allCases))
        #expect(line == "The photo couldn't make a guess, so this one is all your own eyes.")
    }

    @Test(arguments: DrapingSamples.Kind.allCases)
    func theSamplesWords(kind: DrapingSamples.Kind) {
        check(Self.scriptLines(DrapingSamples.script(kind)))
    }

    /// The planner's words as the app shows them, for both fixture portraits.
    @Test(arguments: ["portrait-1", "portrait-6"])
    func thePlannersWords(sample: String) throws {
        let profile = try ToneProfiler().profile(Samples.result(sample))
        check(Self.scriptLines(DrapingScript.forPerson(profile, confirmedDepth: nil)))
    }

    @Test func progressNeverPromisesACount() {
        for line in [DrapingSequence.Stage.round(answered: 0), .round(answered: 3), .metals].map({ DrapingCopy.eyebrow($0, dimension: .depth) }) {
            #expect(!line.contains(" of "), "\(line)")
            #expect(line.rangeOfCharacter(from: .decimalDigits) == nil, "\(line)")
        }
    }
}
