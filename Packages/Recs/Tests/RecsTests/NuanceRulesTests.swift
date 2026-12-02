import Testing
@testable import Recs

@Suite struct NuanceRulesTests {
    let underEyeLines = Nuance(kind: .fineLines, area: .underEye, severity: .subtle, source: .user)
    let underEyeDarkness = Nuance(kind: .underEyeDarkness, area: .underEye, source: .scan)

    func conflicts(_ p: CatalogueProduct, _ nuances: [Nuance]) -> [NuanceConflict] {
        NuanceRules.conflicts(for: p, nuances: nuances)
    }

    @Test func thickCorrectorWithUnderEyeFineLinesConflicts() throws {
        let found = conflicts(product(.colorCorrector, consistency: .thick), [underEyeLines, underEyeDarkness])
        #expect(found.count == 1)
        let reason = try #require(found.first).reason
        #expect(reason.contains("Described as thick") && reason.contains("fine lines under the eyes"))
        #expect(reason.contains("thin, flexible, hydrating"))
    }

    @Test func thinHydratingCorrectorWithTheSameNuancesIsFine() {
        let corrector = product(.colorCorrector, consistency: .thin, settles: .no, hydration: .hydrating)
        #expect(conflicts(corrector, [underEyeLines, underEyeDarkness]).isEmpty)
    }

    @Test func dryingOrCreasingConcealerWithUnderEyeLinesConflicts() {
        #expect(conflicts(product(.concealer, finish: .matte, hydration: .drying), [underEyeLines]).count == 1)
        #expect(conflicts(product(.concealer, settles: .yes), [underEyeLines]).count == 1)
    }

    @Test func nuancesElsewhereOnTheFaceDontAffectConcealer() {
        let thick = product(.concealer, consistency: .thick)
        #expect(conflicts(thick, [Nuance(kind: .fineLines, area: .forehead, source: .user)]).isEmpty)
        #expect(conflicts(thick, [Nuance(kind: .fineLines, area: .overall, source: .user)]).count == 1)
        #expect(conflicts(thick, [Nuance(kind: .fineLines, source: .user)]).count == 1)
    }

    @Test func dryPatchesAndPowder() {
        let dryness = Nuance(kind: .dryness, area: .cheeks, source: .user)
        #expect(conflicts(product(.powder), [dryness]).count == 1)
        #expect(conflicts(product(.powder, hydration: .hydrating), [dryness]).isEmpty)
    }

    @Test func shimmerOnTextureIsAChoiceNotAJudgement() {
        let pores = Nuance(kind: .visiblePores, area: .cheeks, source: .scan)
        let found = conflicts(product(.blush, finish: .shimmer), [pores])
        #expect(found.first?.reason.contains("If you'd rather") == true)
        #expect(conflicts(product(.blush, finish: .satin), [pores]).isEmpty)
    }

    @Test func mattLiquidLipstickWithDryLips() {
        let dryLips = Nuance(kind: .dryness, area: .lips, source: .user)
        #expect(conflicts(product(.liquidLipstick, finish: .matte), [dryLips]).first?.reason.contains("balm underneath") == true)
        #expect(conflicts(product(.liquidLipstick, finish: .matte, hydration: .hydrating), [dryLips]).isEmpty)
    }

    @Test func sheerLipColourWithTwoToneLipsAndLinerIsOpaqueOnlyWhenUnstated() {
        let twoTone = Nuance(kind: .twoToneLips, area: .lips, source: .scan)
        let gloss = conflicts(product(.lipGloss), [twoTone])
        #expect(gloss.first?.reason.contains("difference between your two lips") == true)
        #expect(gloss.first?.reason.contains("upper") == false, "doesn't assume which lip is deeper")
        #expect(conflicts(product(.lipstick, coverage: .full), [twoTone]).isEmpty)
        #expect(conflicts(product(.lipLiner), [twoTone]).isEmpty)
        #expect(conflicts(product(.lipLiner, coverage: .sheer), [twoTone]).count == 1)
    }

    @Test func glossWithFineLinesAroundTheMouth() {
        let lines = Nuance(kind: .fineLines, area: .aroundMouth, source: .user)
        let gloss = product(.lipGloss, finish: .glossy, coverage: .medium, consistency: .thin)
        #expect(conflicts(gloss, [lines]).first?.reason.contains("liner around the edge") == true)
    }

    @Test func sheerConcealerForUnderEyeDarkness() {
        #expect(conflicts(product(.concealer, coverage: .sheer), [underEyeDarkness]).count == 1)
    }

    @Test func unknownNuanceKindsAreCarriedButTriggerNoRule() {
        let freckles = Nuance(kind: "freckles", source: .user)
        #expect(conflicts(product(.foundation, consistency: .thick, hydration: .drying), [freckles]).isEmpty)
    }

    @Test func rulesNeverUseFlawWording() {
        let every: [(CatalogueProduct, Nuance)] = [
            (product(.concealer, consistency: .thick), underEyeLines),
            (product(.concealer, settles: .yes), underEyeLines),
            (product(.concealer, hydration: .drying), underEyeLines),
            (product(.lipGloss, finish: .glossy, consistency: .thin), Nuance(kind: .fineLines, area: .aroundMouth, source: .user)),
            (product(.powder), Nuance(kind: .dryness, source: .user)),
            (product(.liquidLipstick, finish: .matte), Nuance(kind: .dryness, area: .lips, source: .user)),
            (product(.eyeshadow, finish: .matte, hydration: .drying), Nuance(kind: .dryness, source: .user)),
            (product(.blush, emphasisesTexture: .yes), Nuance(kind: .textureOrScarring, source: .user)),
            (product(.blush, finish: .metallic), Nuance(kind: .visiblePores, source: .user)),
            (product(.concealer, coverage: .sheer), underEyeDarkness),
            (product(.lipTint, coverage: .sheer), Nuance(kind: .twoToneLips, source: .scan)),
        ]
        let reasons = every.flatMap { conflicts($0.0, [$0.1]).map(\.reason) }
        #expect(reasons.count == every.count)
        #expect(wordingViolations(reasons).isEmpty, "\(wordingViolations(reasons))")
    }
}
