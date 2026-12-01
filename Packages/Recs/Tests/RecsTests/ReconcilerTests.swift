import FaceScan
import Testing
@testable import Recs

@Suite struct ReconcilerTests {
    let reconciler = Reconciler()
    let orangeHex = LabColor(l: 39, a: 18, b: 32).hex
    let matchHex = Skin.extraDeep.hex

    @Test func mathFindsWarmthTheModelMissed() {
        let p = product(.foundation, hex: orangeHex, confidence: .medium, verdict: .great)
        let r = reconciler.reconcile(p, for: request())
        guard case .disagrees(let why) = r.colourCheck else {
            Issue.record("expected a disagreement, got \(r.colourCheck)")
            return
        }
        #expect(r.confidence == .low, "medium lowered one step")
        #expect(r.verdict == .great, "a colour disagreement lowers confidence, not the verdict")
        #expect(why.count == 1 && why[0].contains("runs warm") && why[0].contains("estimated"))
        #expect(why[0].contains(orangeHex) && why[0].contains(ColorNamer.name(for: LabColor(hex: orangeHex)!)))
        #expect(r.explanations.contains(why[0]))
    }

    @Test func modelFlagTheMathDoesNotSee() {
        let p = product(.foundation, hex: matchHex, method: .publishedHex, confidence: .high, flags: [.runsWarm], verdict: .caution)
        let r = reconciler.reconcile(p, for: request())
        guard case .disagrees(let why) = r.colourCheck else {
            Issue.record("expected a disagreement")
            return
        }
        #expect(r.confidence == .medium)
        #expect(why[0].contains("research says this shade runs warm") && why[0].contains("published"))
    }

    @Test func agreementKeepsConfidence() {
        let p = product(.foundation, hex: orangeHex, confidence: .medium, flags: [.runsWarm], verdict: .skip)
        let r = reconciler.reconcile(p, for: request())
        #expect(r.colourCheck == .agrees)
        #expect(r.confidence == .medium)
        #expect(r.verdict == .skip)
    }

    @Test func aCheckTheMathsCouldNotRunIsNotADisagreement() {
        // No lip colour measured: whether a sheer gloss shows as swatched can't be judged.
        let gloss = product(
            .lipGloss, hex: "#D9A38F", coverage: .sheer, flags: [.sheerOnDeepLips, .ashyRisk], verdict: .caution)
        let r = reconciler.reconcile(gloss, for: request(category: .lips))
        #expect(r.judgement?.evaluated.contains(.sheerOnDeepLips) == false)
        #expect(r.colourCheck == .agrees, "\(r.colourCheck)")

        // A grey shade has no hue to compare, so the research's "runs cool" stands unchallenged.
        let grey = product(.foundation, hex: lch(38, 2, 60).hex, flags: [.runsCool, .ashyRisk], verdict: .caution)
        let g = reconciler.reconcile(grey, for: request())
        #expect(g.colourCheck == .agrees, "\(g.colourCheck)")
        #expect(g.confidence == .medium)

        // No stated undertone: a lip colour's warm/cool lean can't be judged either.
        let coral = product(.lipstick, hex: lch(60, 45, 55).hex, coverage: .full, flags: [.runsWarm], verdict: .caution)
        let u = reconciler.reconcile(coral, for: request(undertone: nil, category: .lips))
        #expect(u.colourCheck == .agrees, "\(u.colourCheck)")
    }

    @Test func flagsTheMathCannotCheckDontCount() {
        // White cast comes from wearer reports; the colour maths can neither confirm nor contradict it.
        let p = product(.foundation, hex: matchHex, flags: [.whiteCast], verdict: .caution)
        #expect(reconciler.reconcile(p, for: request()).colourCheck == .agrees)
    }

    @Test func positiveVerdictOnAShadeThatMayNotShowIsADisagreement() {
        let p = product(.blush, hex: lch(36, 26, 50).hex, verdict: .great)
        guard case .disagrees(let why) = reconciler.reconcile(p, for: request(category: .blushBronzer)).colourCheck else {
            Issue.record("expected a disagreement")
            return
        }
        #expect(why.contains { $0.contains("barely show") })
    }

    @Test func noHexMeansNotCheckedAndLowConfidence() {
        let r = reconciler.reconcile(product(.foundation, confidence: .medium), for: request())
        #expect(r.colourCheck == .notChecked)
        #expect(r.confidence == .low)
        #expect(r.explanations.last?.contains("couldn't check it") == true)
    }

    @Test func mascaraIsNotColourChecked() {
        let r = reconciler.reconcile(product(.mascara, hex: "#111111", confidence: .high), for: request(category: .eyes))
        #expect(r.colourCheck == .notApplicable)
        #expect(r.confidence == .high)
    }

    @Test func sampleResponseReconcilesAsExpected() throws {
        let results = reconciler.reconcile(RecsSamples.response, for: try sampleRequest())
        #expect(results.count == 3)

        let lipstick = results[0]
        #expect(lipstick.colourCheck == .agrees)
        #expect(lipstick.verdict == .great && lipstick.confidence == .medium)
        #expect(lipstick.nuanceConflicts.isEmpty)
        #expect(lipstick.explanations.contains { $0.contains("about the same on both lips") })

        let gloss = results[1]
        #expect(gloss.colourCheck == .agrees, "the research flagged ashy and sheer, and so does the maths")
        #expect(gloss.judgement?.findings.isSuperset(of: [.ashyRisk, .sheerOnDeepLips]) == true)
        #expect(gloss.verdict == .skip)
        #expect(gloss.nuanceConflicts.map(\.nuance.kind) == [.twoToneLips], "rule and research note merge into one")

        let liner = results[2]
        #expect(liner.colourCheck == .notChecked && liner.confidence == .low)
        #expect(liner.verdict == .good)
    }

    @Test func everyExplanationUsesNeutralWording() throws {
        var texts: [String] = []
        let req = try sampleRequest()
        texts += reconciler.reconcile(RecsSamples.response, for: req).flatMap(\.explanations)
        let shades = [orangeHex, matchHex, lch(82, 28, 62).hex, lch(70, 30, 150).hex, lch(36, 26, 50).hex, "#F4C2C9"]
        for type in ProductType.allCases {
            for hex in shades {
                for flags in [[], [ProductFlag.runsWarm, .ashyRisk, .tooLight, .sheerOnDeepLips]] {
                    let p = product(type, hex: hex, consistency: .thick, settles: .yes, emphasisesTexture: .yes,
                                    hydration: .drying, flags: flags)
                    let r = request(category: type.category ?? .lips, upperLip: LabColor(l: 31, a: 12, b: 10.5),
                                    lowerLip: LabColor(l: 43.5, a: 22, b: 11), nuances: allNuances)
                    texts += reconciler.reconcile(p, for: r).explanations
                }
            }
        }
        #expect(texts.count > 100)
        #expect(wordingViolations(texts).isEmpty, "\(wordingViolations(texts).prefix(3))")
    }

    let allNuances = NuanceKind.known.map { Nuance(kind: $0, source: .scan, detail: $0 == .other ? "freckles" : nil) }
}
