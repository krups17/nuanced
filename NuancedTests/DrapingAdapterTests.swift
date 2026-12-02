import CoreGraphics
import FaceScan
import Foundation
import Testing
import ToneProfile
@testable import Nuanced
#if canImport(Palette)
import Palette
#endif

/// The sample plans (the stand-in until the planner is linked), the season types, and, when the Palette
/// package is linked, the adapter's mapping.
struct DrapingAdapterTests {
    /// Walks a script to the reveal, picking with `pick` (nil skips), and returns the steps shown.
    private func walk(_ script: DrapingScript, seed: UInt64 = 1, pick: (DrapeStep) -> String?) -> DrapingSequence {
        var sequence = DrapingSequence(opener: script.opener, seed: seed)
        var guardrail = 0
        while !sequence.isRevealed && guardrail < 40 {
            guardrail += 1
            if let step = sequence.current, sequence.stage != .opener, let id = pick(step) {
                while sequence.top?.id != id { sequence.lift() }
                sequence.choose()
            }
            sequence.advance(skipping: false) { script.upcoming(after: $0, shown: $1) }
        }
        return sequence
    }

    @Test(arguments: DrapingSamples.Kind.allCases)
    func sampleScriptsAreWellFormed(kind: DrapingSamples.Kind) {
        let script = DrapingSamples.script(kind)
        let opener = script.opener.openerStack
        #expect(opener.first?.guess == .unflattering, "the clash comes first")
        #expect(opener.dropFirst().prefix(3).allSatisfy { $0.guess == .flattering })
        let sequence = walk(script) { $0.cloths.first { $0.guess == .flattering }?.id ?? $0.cloths.first?.id }
        let steps = sequence.steps
        #expect(steps.count >= 4)
        #expect(Set(steps.map(\.id)).count == steps.count, "step ids are unique")
        #expect(steps.last?.isMetal == true, "the metals come last")
        #expect(steps.contains { $0.dimension == .faceOff }, "a face-off before the metals")
        for step in steps {
            #expect(step.id == steps.first?.id || (2...4).contains(step.cloths.count))
            #expect(Set(step.cloths.map(\.id)).count == step.cloths.count)
            for cloth in step.cloths {
                #expect(LabColor(hex: cloth.swatch.hex) != nil)
                #expect(cloth.swatch.lab.hex == cloth.swatch.hex.uppercased(), "lab matches the hex")
            }
        }
        #expect(script.predicted?.basis == .photoEstimate)
    }

    @Test func picksDecideTheSeasonAndThePhotoGuessIsOnlyASuggestion() throws {
        let script = DrapingSamples.script(.soft)
        // Pick against every guess: warm, bright, deep.
        let sequence = walk(script) { step in
            switch step.dimension {
            case .undertone: step.cloths.first { $0.swatch.family == "warm" }?.id
            case .chroma: step.cloths.first { $0.swatch.family == "bright" }?.id
            case .depth: step.cloths.first { $0.swatch.family == "deep" }?.id
            default: step.cloths.first?.id
            }
        }
        let verdict = try #require(script.verdict(sequence.orderedChoices))
        #expect(verdict.basis == .yourChoices)
        #expect(verdict.season != script.predicted?.season)
        #expect([DrapingSeason.Family.autumn, .spring].contains(verdict.season.family), "warm picks give a warm season")
        let faceOff = sequence.steps.first { $0.dimension == .faceOff }
        let faceOffPick = sequence.orderedChoices.first { $0.roundID == faceOff?.id }
        #expect(faceOffPick != nil)
        #expect(verdict.season == DrapingSamples.seasons.first { $0.value.drape.id == faceOffPick?.chosenColorID }?.key, "the face-off pick wins")
        #expect(verdict.runnerUp != nil && verdict.runnerUp != verdict.season)
    }

    @Test func skippingEverythingFallsBackToThePhoto() throws {
        let script = DrapingSamples.script(.rich)
        let sequence = walk(script) { _ in nil }
        #expect(sequence.orderedChoices.isEmpty)
        let verdict = try #require(script.verdict([]))
        #expect(verdict.basis == .photoEstimate)
        #expect(verdict.season == script.predicted?.season)
    }

    @Test func theChosenMetalLeadsThePalette() throws {
        let script = DrapingSamples.script(.rich)
        let palette = try #require(script.palette([]))
        #expect(palette.season == script.predicted?.season)
        #expect(!palette.tagline.isEmpty)
        #expect(palette.leading(metal: nil) == palette)
        #expect(palette.leading(metal: palette.bestMetal) == palette)
        #expect(palette.bestMetal != DrapingSamples.gold)
        let gold = try #require(script.palette([DrapingChoice(roundID: "metals", chosenColorID: DrapingSamples.gold.id)]))
        #expect(gold.bestMetal == DrapingSamples.gold)
        #expect(gold.metalNote.hasPrefix("Gold"))
        #expect(gold.mainColors == palette.mainColors)
    }

    @Test func seasonNames() {
        #expect(DrapingSeason.softAutumn.name == "Soft Autumn")
        #expect(DrapingSeason.brightWinter.name == "Bright Winter")
        #expect(DrapingSeason.allCases.count == 12)
        #expect(Set(DrapingSeason.allCases.map(\.name)).count == 12)
        #expect(DrapingSeason.allCases.filter { $0.family == .summer } == [.lightSummer, .coolSummer, .softSummer])
        #expect(Set(DrapingSamples.seasons.keys) == Set(DrapingSeason.allCases))
    }

    @Test(arguments: [("portrait-1", DrapingSamples.Kind.rich), ("portrait-6", .soft)])
    func samplesFollowDepth(sample: String, kind: DrapingSamples.Kind) throws {
        let profile = try ToneProfiler().profile(Samples.result(sample))
        #expect(DrapingSamples.kind(for: profile, confirmedDepth: nil) == kind)
        #expect(DrapingSamples.kind(for: profile, confirmedDepth: .deep) == .rich, "their confirmed depth wins")
    }

    @Test func resultRoundTripsForSaving() throws {
        let script = DrapingSamples.script(.soft)
        let verdict = try #require(script.verdict([]))
        let choices = [DrapingChoice(roundID: "metals", chosenColorID: "metal.silver")]
        let result = DrapingResult(verdict: verdict, palette: try #require(script.palette(choices)), choices: choices)
        let decoded = try JSONDecoder().decode(DrapingResult.self, from: JSONEncoder().encode(result))
        #expect(decoded == result)
    }

    #if canImport(Palette)
    @Test func adapterMapsThePlanner() throws {
        let profile = try ToneProfiler().profile(Samples.result("portrait-1"))
        let planner = DrapingPlanner()
        let plan = planner.plan(for: profile, confirmedDepth: nil)
        let script = DrapingAdapter.script(planner: planner, profile: profile, confirmedDepth: nil)
        let opener = plan.opener
        #expect(script.opener.id == opener.id)
        #expect(script.opener.dimension == .overall)
        #expect(script.opener.cloths.map(\.id) == opener.options.map(\.color.id))
        #expect(script.opener.cloths.map(\.swatch.hex) == opener.options.map(\.color.hex))
        #expect(script.opener.cloths.map(\.why) == opener.options.map(\.why))
        #expect(script.opener.openerStack.first?.guess == .unflattering, "the planner's opener has a clash to show first")
        #expect(script.metals?.cloths.count == plan.metals.options.count)

        // After the opener, the planner's own first round.
        let afterOpener = try #require(script.upcoming(after: [], shown: [script.opener]))
        let expected = try #require(planner.nextRound(for: profile, confirmedDepth: nil, choices: []))
        #expect(afterOpener.id == expected.id)
        #expect(afterOpener.id != script.opener.id)
        #expect(afterOpener.cloths.map(\.guess.rawValue) == expected.options.map(\.predictedFit.rawValue))

        // This deep portrait reads as a neutral undertone, which gives the photo no estimate.
        #expect(planner.predictedSeason(for: profile, confirmedDepth: nil) == nil)
        #expect(script.predicted == nil)

        // Walking the planner's rounds, picking the last drape each time, reaches a verdict made from
        // those picks, and the palette is that season's with the chosen metal.
        let sequence = walk(script) { $0.cloths.last?.id }
        #expect(sequence.isRevealed)
        let choices = sequence.orderedChoices
        #expect(choices.contains { $0.roundID == "metals" })
        #expect(!choices.contains { $0.roundID == script.opener.id }, "the opener is never a pick")
        let verdict = try #require(script.verdict(choices))
        let packageVerdict = try #require(planner.verdict(for: profile, confirmedDepth: nil, choices: choices.map(DrapingAdapter.choice)))
        #expect(verdict.season == DrapingAdapter.season(packageVerdict.season))
        #expect(verdict.runnerUp == packageVerdict.runnerUp.map(DrapingAdapter.season))
        #expect(verdict.basis != .photoEstimate)
        let palette = try #require(script.palette(choices))
        #expect(palette.season == verdict.season)
        let metal = try #require(choices.first { $0.roundID == "metals" })
        #expect(palette.bestMetal.id == metal.chosenColorID)
        #expect(!palette.mainColors.isEmpty && !palette.tagline.isEmpty)
        for step in sequence.steps {
            #expect(step.cloths.allSatisfy { LabColor(hex: $0.swatch.hex) != nil })
        }
        // The entry point's plan is the planner's, not the samples'.
        #expect(DrapingScript.forPerson(profile, confirmedDepth: nil).opener.cloths.map(\.id) == plan.opener.options.map(\.color.id))
    }

    /// The planner keeps returning a round until it has a pick, so a skipped round (metals first of
    /// all) must not end the draping early.
    @Test(arguments: ["portrait-1", "portrait-6"])
    func skippingRoundsWithThePlannerStillVisitsTheRest(sample: String) throws {
        let profile = try ToneProfiler().profile(Samples.result(sample))
        let script = DrapingAdapter.script(planner: DrapingPlanner(), profile: profile, confirmedDepth: nil)
        var sequence = DrapingSequence(opener: script.opener)
        sequence.advance { script.upcoming(after: $0, shown: $1) }
        #expect(sequence.current?.id == "metals")
        sequence.advance(skipping: true) { script.upcoming(after: $0, shown: $1) }
        #expect(sequence.current?.id == "undertone", "skipping the metals moves on to warm or cool")
        #expect(!sequence.isRevealed)

        var guardrail = 0
        while !sequence.isRevealed && guardrail < 20 {
            guardrail += 1
            sequence.advance(skipping: true) { script.upcoming(after: $0, shown: $1) }
        }
        let shown = sequence.steps.map(\.id)
        #expect(shown == ["opener", "metals", "undertone", "depth", "chroma"], "no face-off without their own picks")
        #expect(Set(shown).count == shown.count, "no round shown twice")
        #expect(sequence.orderedChoices.isEmpty, "skips are never saved as picks")
        // The photo's estimate, or no season at all when the photo has none (the deep portrait's
        // neutral undertone): never a season picked by list order.
        #expect(script.verdict(sequence.orderedChoices) == script.predicted)
        #expect(script.predicted == nil || script.predicted?.basis == .photoEstimate)
    }

    /// Walks a whole draping with the real planner, taking the drape on top each time.
    private func topEveryTime(_ script: DrapingScript, seed: UInt64) -> DrapingSequence {
        var sequence = DrapingSequence(opener: script.opener, seed: seed)
        var guardrail = 0
        while !sequence.isRevealed && guardrail < 20 {
            guardrail += 1
            if sequence.stage != .opener { sequence.choose() }
            sequence.advance { script.upcoming(after: $0, shown: $1) }
        }
        return sequence
    }

    /// The planner lists its expected best last and "light" first; taking the top drape every time used
    /// to land the deep portrait on Light Spring or Light Summer every time.
    @Test(arguments: ["portrait-1", "portrait-6"])
    func takingTheTopDrapeEveryTimeDoesNotAlwaysGiveTheSameSeason(sample: String) throws {
        let profile = try ToneProfiler().profile(Samples.result(sample))
        let script = DrapingAdapter.script(planner: DrapingPlanner(), profile: profile, confirmedDepth: nil)
        let seasons = (0..<24).compactMap { script.verdict(topEveryTime(script, seed: UInt64($0) &* 0x2545_F491_4F6C_DD1D).orderedChoices)?.season }
        #expect(Set(seasons).count > 2, "\(Set(seasons.map(\.name)))")
        let firstDepthPicks = (0..<24).compactMap { seed in
            topEveryTime(script, seed: UInt64(seed) &* 0x2545_F491_4F6C_DD1D).steps.first { $0.dimension == .depth }?.cloths.first?.swatch.family
        }
        #expect(Set(firstDepthPicks).count > 1, "light isn't always on top in the light-or-deep round")
    }

    /// "Your eyes win" only when their picks moved the season away from the photo's guess, and the
    /// photo's guess is only named when it made one.
    @Test(arguments: ["portrait-1", "portrait-6"])
    func theRevealOnlySaysYourEyesWonWhenThePicksChangedTheSeason(sample: String) throws {
        let profile = try ToneProfiler().profile(Samples.result(sample))
        let script = DrapingAdapter.script(planner: DrapingPlanner(), profile: profile, confirmedDepth: nil)
        let predicted = script.predicted?.season
        #expect((predicted == nil) == (sample == "portrait-1"), "only the fair portrait's photo makes a guess")

        // Taking a drape the photo expected to suit every round. A round can mark several as suiting (the
        // deep portrait's metals mark gold, silver and rose gold), and which one they take can move the
        // season, so the line must follow the outcome: "your eyes win" exactly when the season moved.
        var sawSame = false
        for seed in UInt64(0)..<16 {
            let agreeing = walk(script, seed: seed &* 0x9E37_79B9_7F4A_7C15) { $0.cloths.first { $0.guess == .flattering }?.id ?? $0.cloths.first?.id }
            let verdict = try #require(script.verdict(agreeing.orderedChoices))
            #expect(verdict.basis == .yourChoices)
            let line = DrapingCopy.photoGuess(predicted: predicted, verdict: verdict, compared: agreeing.comparedAxes)
            if let predicted {
                #expect(line.contains("your eyes win") == (verdict.season != predicted), "\(line)")
            } else {
                #expect(!line.contains("guessed"), "\(line)")
            }
            sawSame = sawSame || verdict.season == predicted
        }
        #expect(sawSame || predicted == nil, "following the photo's guesses can land on its season, and then it says so")

        // Skipping everything: the photo's estimate, said as such, or no season at all.
        if let skipped = script.verdict([]) {
            #expect(skipped.basis == .photoEstimate)
            #expect(!DrapingCopy.photoGuess(predicted: predicted, verdict: skipped, compared: []).contains("your eyes"))
        } else {
            #expect(predicted == nil)
        }

        // Picking against the photo every round: a different season, and their eyes win.
        let against = walk(script) { step in
            step.cloths.first { $0.guess == .unflattering }?.id ?? step.cloths.first { $0.guess == .fine }?.id ?? step.cloths.first?.id
        }
        let verdict = try #require(script.verdict(against.orderedChoices))
        #expect(verdict.season != predicted)
        let line = DrapingCopy.photoGuess(predicted: predicted, verdict: verdict, compared: against.comparedAxes)
        #expect(line.contains("your eyes win") == (predicted != nil), "\(line)")
    }

    /// A pick or a skip in every round, in many patterns: a face-off only ever comes after their own
    /// picks set all three axes, the basis says exactly which axes they set, a face-off pick decides with
    /// the other season in it as the runner-up, and the reveal never credits their eyes for a season a
    /// skipped round decided.
    @Test(arguments: ["portrait-1", "portrait-6"])
    func aSkippedRoundNeverStandsInForAPick(sample: String) throws {
        let profile = try ToneProfiler().profile(Samples.result(sample))
        let script = DrapingAdapter.script(planner: DrapingPlanner(), profile: profile, confirmedDepth: nil)
        var faceOffs = 0, both = 0
        for seed in UInt64(0)..<64 {
            var sequence = DrapingSequence(opener: script.opener, seed: seed &* 0x9E37_79B9_7F4A_7C15)
            var guardrail = 0
            while !sequence.isRevealed && guardrail < 20 {
                guardrail += 1
                // Each round skipped or not by the seed's bits; the face-off is always answered.
                let skips = sequence.stage != .opener && sequence.current?.dimension != .faceOff && (seed >> UInt64(guardrail % 6)) & 1 == 1
                if sequence.stage != .opener && !skips { sequence.choose() }
                sequence.advance(skipping: skips) { script.upcoming(after: $0, shown: $1) }
            }
            let compared = sequence.comparedAxes
            let faceOff = sequence.steps.first { $0.dimension == .faceOff }
            if faceOff != nil {
                faceOffs += 1
                #expect(compared == Set(SeasonAxis.allCases), "a face-off after a skipped round, seed \(seed)")
            }
            guard let verdict = script.verdict(sequence.orderedChoices) else { continue }
            let expectedBasis: SeasonResult.Basis = compared.count == 3 ? .yourChoices : compared.isEmpty ? .photoEstimate : .both
            #expect(verdict.basis == expectedBasis, "seed \(seed)")
            if verdict.basis == .both { both += 1 }
            let line = DrapingCopy.photoGuess(predicted: script.predicted?.season, verdict: verdict, compared: compared)
            if verdict.basis != .yourChoices {
                #expect(!line.contains("your eyes said") && !line.contains("all your own eyes"), "\(line)")
            }
            if let faceOff, let pick = sequence.orderedChoices.first(where: { $0.roundID == faceOff.id }) {
                let pair = Set(faceOff.cloths.compactMap { Self.season(ofFaceOffCloth: $0.id) })
                #expect(pair.count == 2)
                #expect(verdict.season == Self.season(ofFaceOffCloth: pick.chosenColorID), "the face-off pick decides")
                #expect(verdict.runnerUp.map { pair.contains($0) && $0 != verdict.season } == true, "the runner-up is the other season in it")
            }
        }
        #expect(faceOffs > 0 && both > 0, "the patterns reach face-offs and mixed results")
    }

    /// Cool, fair portrait: gold, warm and soft picked, light or deep skipped. There's no face-off (the
    /// old stand-in for the skipped round offered one and let it decide), the season rests on both, and
    /// the reveal names what they chose and what the photo filled in.
    @Test func theSkippedLightOrDeepRoundIsFilledByThePhotoAndSaidSo() throws {
        let profile = try ToneProfiler().profile(Samples.result("portrait-6"))
        let script = DrapingAdapter.script(planner: DrapingPlanner(), profile: profile, confirmedDepth: nil)
        var sequence = DrapingSequence(opener: script.opener, seed: 7)
        var guardrail = 0
        while !sequence.isRevealed && guardrail < 20 {
            guardrail += 1
            let wanted: String? = switch sequence.current?.id {
            case "metals": "metal.gold"
            case "undertone": "undertone.warm"
            case "chroma": "chroma.soft"
            default: nil
            }
            if let wanted {
                while sequence.top?.id != wanted { sequence.lift() }
                sequence.choose()
            }
            sequence.advance(skipping: wanted == nil && sequence.stage != .opener) { script.upcoming(after: $0, shown: $1) }
        }
        #expect(sequence.steps.map(\.id) == ["opener", "metals", "undertone", "depth", "chroma"])
        let verdict = try #require(script.verdict(sequence.orderedChoices))
        #expect(verdict.basis == .both)
        #expect([DrapingSeason.Family.autumn, .spring].contains(verdict.season.family), "warm picks give a warm season")
        #expect(DrapingCopy.photoGuess(predicted: script.predicted?.season, verdict: verdict, compared: sequence.comparedAxes)
            == "Your own eyes chose warm or cool, and soft or bright. The photo filled in light or deep. Drape again any time to choose those yourself.")
    }

    /// The metal shown and saved at the reveal is the very swatch they picked: same name and hex.
    @Test(arguments: ["portrait-1", "portrait-6"])
    func theChosenMetalIsTheSwatchTheyPicked(sample: String) throws {
        let profile = try ToneProfiler().profile(Samples.result(sample))
        let script = DrapingAdapter.script(planner: DrapingPlanner(), profile: profile, confirmedDepth: nil)
        let metals = try #require(script.upcoming(after: [], shown: [script.opener]))
        #expect(metals.isMetal)
        for metal in metals.cloths {
            let sequence = walk(script) { step in step.isMetal ? metal.id : step.cloths.first?.id }
            let result = DrapingResult(
                verdict: try #require(script.verdict(sequence.orderedChoices)),
                palette: try #require(script.palette(sequence.orderedChoices)), choices: sequence.orderedChoices
            )
            #expect(result.palette.bestMetal.id == metal.swatch.id)
            #expect(result.palette.bestMetal.name == metal.swatch.name, "\(sample): \(metal.swatch.name)")
            #expect(result.palette.bestMetal.hex == metal.swatch.hex, "\(sample): \(metal.swatch.name)")
            let record = ColourAnalysisRecord(result)
            #expect(record.metalName == DrapingCopy.capitalised(metal.swatch.name))
            #expect(record.palette.first { $0.role == .metal }?.hex == metal.swatch.hex)
        }
    }

    /// "With a little X in you" only when the planner calls X close.
    @Test func aRunnerUpOnlyWhenItIsClose() throws {
        // The deep portrait taking the first drape of each kind: bronze, cool, light, soft. Clearly Light
        // Summer, with nothing close.
        let deep = DrapingAdapter.script(planner: DrapingPlanner(), profile: try ToneProfiler().profile(Samples.result("portrait-1")), confirmedDepth: nil)
        let wanted = ["metals": "metal.bronze", "undertone": "undertone.cool", "depth": "depth.light", "chroma": "chroma.soft"]
        let clear = walk(deep) { wanted[$0.id] ?? $0.cloths.first?.id }
        #expect(!clear.steps.contains { $0.dimension == .faceOff })
        let verdict = try #require(deep.verdict(clear.orderedChoices))
        #expect(verdict.runnerUp == nil)
        #expect(!DrapingCopy.revealAnnouncement(verdict, tagline: "").contains("with a little"))
        let result = DrapingResult(verdict: verdict, palette: try #require(deep.palette(clear.orderedChoices)), choices: clear.orderedChoices)
        #expect(PaletteCardContent(result: result, faceCrop: nil, includesPhoto: false).runnerUp == nil)
        #expect(ColourAnalysisRecord(result).runnerUpName == nil)

        // The fair portrait's photo estimate has Soft Summer close behind Cool Summer, and says so.
        let fair = DrapingAdapter.script(planner: DrapingPlanner(), profile: try ToneProfiler().profile(Samples.result("portrait-6")), confirmedDepth: nil)
        let estimate = try #require(fair.verdict([]))
        #expect(estimate.runnerUp == .softSummer)
        #expect(DrapingCopy.revealAnnouncement(estimate, tagline: "").contains("with a little Soft Summer in you"))
    }

    /// No estimate from the photo and nothing picked: no season at all, nothing to hand back, and a way
    /// to drape again.
    @MainActor
    @Test func noSeasonWhenThereIsNothingToGoOn() throws {
        let scan = try Samples.result("portrait-1")
        let script = DrapingScript.forPerson(try ToneProfiler().profile(scan), confirmedDepth: nil)
        #expect(script.predicted == nil)
        let photo = try #require(CGContext(
            data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )?.makeImage())
        let model = DrapingModel(script: script, photo: photo, scan: scan)
        var guardrail = 0
        while !model.sequence.isRevealed && guardrail < 20 {
            guardrail += 1
            model.skip()
        }
        #expect(model.sequence.isRevealed)
        #expect(model.result == nil, "no season is named, so none can be saved")

        model.drapeAgain()
        #expect(!model.sequence.isRevealed)
        #expect(model.sequence.steps.map(\.id) == ["opener", "metals"], "back to the first round, past the opener")
        #expect(model.sequence.current?.id == "metals")
        #expect(model.sequence.orderedChoices.isEmpty)
        model.choose()
        #expect(model.sequence.orderedChoices.count == 1, "the rounds work again")
    }

    private static func season(ofFaceOffCloth id: String) -> DrapingSeason? {
        let parts = id.split(separator: ".")
        return parts.count > 1 && parts[0] == "faceoff" ? DrapingSeason(rawValue: String(parts[1])) : nil
    }
    #endif
}
