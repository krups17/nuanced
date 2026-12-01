import Testing
@testable import Recs

@Suite struct NuanceRulesTests {
    let reconciler = Reconciler()
    let underEyeLines = Nuance(kind: .fineLines, area: .underEye, severity: .subtle, source: .user)
    let underEyeDarkness = Nuance(kind: .underEyeDarkness, area: .underEye, source: .scan)

    func reconcile(_ p: Product, _ nuances: [Nuance], category: MakeupCategory = .foundationConcealer) -> ReconciledRecommendation {
        reconciler.reconcile(p, for: request(category: category, nuances: nuances))
    }

    @Test func thickCorrectorWithUnderEyeFineLinesIsCaution() {
        let corrector = product(.colorCorrector, hex: lch(50, 50, 55).hex, consistency: .thick, verdict: .great)
        let r = reconcile(corrector, [underEyeLines, underEyeDarkness])
        #expect(r.verdict == .caution)
        #expect(r.modelVerdict == .great)
        #expect(r.nuanceConflicts.count == 1)
        let reason = r.nuanceConflicts[0].reason
        #expect(reason.contains("Described as thick") && reason.contains("fine lines under the eyes"))
        #expect(reason.contains("thin, flexible, hydrating"))
        #expect(r.explanations.first == reason, "conflicts come first")
    }

    @Test func thinHydratingCorrectorWithTheSameNuancesIsKept() {
        let corrector = product(.colorCorrector, hex: lch(50, 50, 55).hex, consistency: .thin, settles: .no,
                                hydration: .hydrating, verdict: .great)
        let r = reconcile(corrector, [underEyeLines, underEyeDarkness])
        #expect(r.verdict == .great && r.nuanceConflicts.isEmpty)
    }

    @Test func dryingOrCreasingConcealerWithUnderEyeLinesIsCaution() {
        #expect(reconcile(product(.concealer, finish: .matte, hydration: .drying, verdict: .good), [underEyeLines]).verdict == .caution)
        #expect(reconcile(product(.concealer, settles: .yes, verdict: .good), [underEyeLines]).verdict == .caution)
    }

    @Test func nuancesElsewhereOnTheFaceDontAffectConcealer() {
        let forehead = Nuance(kind: .fineLines, area: .forehead, source: .user)
        #expect(reconcile(product(.concealer, consistency: .thick), [forehead]).nuanceConflicts.isEmpty)
        let overall = Nuance(kind: .fineLines, area: .overall, source: .user)
        #expect(reconcile(product(.concealer, consistency: .thick), [overall]).nuanceConflicts.count == 1)
        let unspecified = Nuance(kind: .fineLines, source: .user)
        #expect(reconcile(product(.concealer, consistency: .thick), [unspecified]).nuanceConflicts.count == 1)
    }

    @Test func dryPatchesAndPowder() {
        let dryness = Nuance(kind: .dryness, area: .cheeks, source: .user)
        #expect(reconcile(product(.powder, verdict: .great), [dryness]).verdict == .caution)
        #expect(reconcile(product(.powder, hydration: .hydrating, verdict: .great), [dryness]).verdict == .great)
    }

    @Test func shimmerOnTextureIsCautionWithAChoiceNotAJudgement() {
        let pores = Nuance(kind: .visiblePores, area: .cheeks, source: .scan)
        let r = reconcile(product(.blush, finish: .shimmer, verdict: .great), [pores], category: .blushBronzer)
        #expect(r.verdict == .caution)
        #expect(r.nuanceConflicts[0].reason.contains("If you'd rather"))
        let satin = reconcile(product(.blush, finish: .satin, verdict: .great), [pores], category: .blushBronzer)
        #expect(satin.verdict == .great)
    }

    @Test func mattLiquidLipstickWithDryLipsIsCaution() {
        let dryLips = Nuance(kind: .dryness, area: .lips, source: .user)
        let r = reconcile(product(.liquidLipstick, finish: .matte, verdict: .good), [dryLips], category: .lips)
        #expect(r.verdict == .caution)
        #expect(r.nuanceConflicts[0].reason.contains("balm underneath"))
        let hydrating = product(.liquidLipstick, finish: .matte, hydration: .hydrating, verdict: .good)
        #expect(reconcile(hydrating, [dryLips], category: .lips).verdict == .good)
    }

    @Test func sheerLipColourWithTwoToneLipsIsCautionAndLinerIsOpaqueOnlyWhenUnstated() {
        let twoTone = Nuance(kind: .twoToneLips, area: .lips, source: .scan)
        let gloss = reconcile(product(.lipGloss, verdict: .great), [twoTone], category: .lips)
        #expect(gloss.verdict == .caution)
        #expect(gloss.nuanceConflicts[0].reason.contains("difference between your two lips"))
        #expect(!gloss.nuanceConflicts[0].reason.contains("upper"), "doesn't assume which lip is deeper")
        #expect(reconcile(product(.lipstick, coverage: .full, verdict: .great), [twoTone], category: .lips).verdict == .great)
        #expect(reconcile(product(.lipLiner, verdict: .great), [twoTone], category: .lips).verdict == .great)
        #expect(reconcile(product(.lipLiner, coverage: .sheer, verdict: .great), [twoTone], category: .lips).verdict == .caution)
    }

    @Test func glossWithFineLinesAroundTheMouth() {
        let lines = Nuance(kind: .fineLines, area: .aroundMouth, source: .user)
        let gloss = product(.lipGloss, finish: .glossy, coverage: .medium, consistency: .thin, verdict: .good)
        #expect(reconcile(gloss, [lines], category: .lips).nuanceConflicts[0].reason.contains("liner around the edge"))
    }

    @Test func sheerConcealerForUnderEyeDarkness() {
        #expect(reconcile(product(.concealer, coverage: .sheer, verdict: .good), [underEyeDarkness]).verdict == .caution)
    }

    @Test func conflictsNeverRaiseAVerdict() {
        let r = reconcile(product(.colorCorrector, consistency: .thick, verdict: .skip), [underEyeLines])
        #expect(r.verdict == .skip)
    }

    @Test func researchNotesThatFoundAConflictAlsoDowngrade() {
        let note = Product.NuanceNote(
            ref: "n1", handling: .conflicts, note: "Wearers with fine lines say it creases by midday.",
            sourceUrls: ["https://www.example.org/r"])
        let p = product(.concealer, verdict: .great, nuanceNotes: [note])
        let considered = [ConsideredNuance(ref: "n1", kind: .fineLines, area: .underEye, severity: nil, detail: nil)]
        let r = reconciler.reconcile(p, for: request(nuances: [underEyeLines]), considered: considered)
        #expect(r.verdict == .caution)
        #expect(r.explanations.contains("Wearers with fine lines say it creases by midday."))
    }

    @Test func unknownNuanceKindsAreCarriedButTriggerNoRule() {
        let freckles = Nuance(kind: "freckles", source: .user)
        #expect(reconcile(product(.foundation, consistency: .thick, hydration: .drying), [freckles]).nuanceConflicts.isEmpty)
    }
}
