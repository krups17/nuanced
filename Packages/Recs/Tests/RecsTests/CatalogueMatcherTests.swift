import FaceScan
import Foundation
import Testing
@testable import Recs

@Suite struct CatalogueMatcherTests {
    let matcher = CatalogueMatcher()
    let catalogue = RecsSamples.catalogue

    func match(_ p: MatchProfile, _ category: MakeupCategory, market: Market = .canada,
               products: [CatalogueProduct]? = nil) -> MatchResult {
        matcher.match(products ?? catalogue, for: p, category: category, market: market)
    }

    func rec(_ result: MatchResult, _ id: String) throws -> Recommendation {
        try #require(result.recommendations.first { $0.product.id == id }, "no \(id)")
    }

    let deepWarm = profile(depth: .deep, skin: Skin.deepWarm, undertone: .warm)

    // MARK: Complexion at several depths

    @Test func deepWarmSkinGetsItsShadeAndHonestRangeCounts() throws {
        let result = match(deepWarm, .foundationConcealer)
        let even = try rec(result, "demo-colour-co/even-skin-foundation")
        #expect(even.shade?.shadeName == "5W Chestnut")
        #expect(even.verdict == .great && even.confidence == .high)
        #expect(even.range?.nearYours == 2 && even.range?.known == 7)
        #expect(even.range?.summary == "This range has 2 shades near yours. It has 40 shades in all, 12 for deep to ultra deep skin.")
        #expect(even.otherShades.map(\.shadeName) == ["5O Olive Bark"], "the olive shade is near but leans yellower")
        #expect(even.reasons.contains { $0.hasPrefix("Wearers with deeper skin:") })
        #expect(even.offer?.currency == .cad)

        let corrector = try rec(result, "placeholder-labs/colour-correct-stick")
        #expect(corrector.shade?.shadeName == "Orange", "orange is the usual corrector at deep")
        #expect(corrector.verdict == .great)
    }

    @Test func aRangeWithNoDeepShadesDoesntMakeADeepShade() throws {
        let soft = try rec(match(deepWarm, .foundationConcealer), "sample-beauty/soft-matte-foundation")
        #expect(soft.verdict == .skip)
        #expect(soft.shade == nil && soft.otherShades.isEmpty, "never forced onto the nearest shade")
        #expect(soft.range?.nearYours == 0)
        #expect(soft.reasons.first == "This range doesn't make your shade. It has 20 shades in all, 0 for deep to ultra deep skin.")
    }

    @Test func whenTheAppDoesntKnowTheWholeRangeItSaysSoInsteadOfDecidingForTheBrand() throws {
        let light = profile(depth: .light, skin: Skin.lightNeutral, undertone: .neutral)
        let result = match(light, .foundationConcealer)
        let even = try rec(result, "demo-colour-co/even-skin-foundation")
        #expect(even.verdict == .skip && even.shade == nil)
        #expect(even.reasons.first?.hasPrefix("This range doesn't seem to make your shade: none of the 7 shades the app knows are near yours.") == true)
        let soft = try rec(result, "sample-beauty/soft-matte-foundation")
        #expect(soft.shade?.shadeName == "Sand" && soft.verdict == .great)
        #expect(soft.range?.summary.hasPrefix("This range has 1 shade near yours.") == true)
        #expect(result.recommendations.last?.verdict == .skip, "ranges without the person's shade go last")
    }

    @Test func oliveSkinGetsTheOliveShadeFirst() throws {
        let olive = profile(depth: .deep, skin: Skin.deepOlive, undertone: .olive)
        let even = try rec(match(olive, .foundationConcealer), "demo-colour-co/even-skin-foundation")
        #expect(even.shade?.shadeName == "5O Olive Bark")
        #expect(even.verdict == .great)
        #expect(even.otherShades.map(\.shadeName) == ["5W Chestnut"])
    }

    @Test func ultraDeepSkinWithOnlyAnUncertainNearShadeGetsCaution() throws {
        let ultra = profile(depth: .ultraDeep, skin: Skin.ultraDeepNeutral, undertone: .neutral)
        let even = try rec(match(ultra, .foundationConcealer), "demo-colour-co/even-skin-foundation")
        #expect(even.shade?.shadeName == "8R Onyx")
        #expect(even.range?.nearYours == 1)
        #expect(even.verdict == .caution)
        #expect(even.reportedFlags.map(\.flag) == [.runsWarm])
        #expect(even.reasons.contains("Wearers report: SAMPLE DATA. Some wearers say it pulls red."))
        #expect(even.confidence == .low)
    }

    @Test func anUnclearUndertoneComparesDepthOnlyAndSaysSo() throws {
        let unclear = profile(depth: .deep, skin: Skin.deepWarm, undertone: nil)
        let result = match(unclear, .foundationConcealer)
        let even = try rec(result, "demo-colour-co/even-skin-foundation")
        #expect(Set([even.shade?.shadeName].compactMap(\.self) + even.otherShades.map(\.shadeName)) == ["5W Chestnut", "5O Olive Bark"])
        #expect(even.verdict == .good, "depth fits, but warm or cool wasn't checked")
        #expect(even.confidence == .medium)
        #expect(even.findings.isEmpty)
        #expect(result.notes.contains("Your undertone wasn't clear from the photo, so the app compared depth only, not warm or cool."))
    }

    @Test func anUnconfirmedDepthIncludesNeighbouringShadesButRatesNothingAboveGood() throws {
        let skin = Skin.deepWarm
        let foundation = product(.foundation, id: "brand/range", shades: [
            shade("Match", hex: skin.hex, method: .publishedHex, confidence: .high, product: "brand/range"),
            shade("Step Deeper", hex: lch(skin.l - 6, skin.chroma, skin.hueDegrees).hex, method: .publishedHex, confidence: .high, product: "brand/range"),
        ])
        let confirmed = try rec(match(deepWarm, .foundationConcealer, products: [foundation]), "brand/range")
        #expect(confirmed.range?.nearYours == 1 && confirmed.verdict == .great)
        let estimate = profile(depth: .deep, skin: skin, undertone: .warm, confirmed: false)
        let result = match(estimate, .foundationConcealer, products: [foundation])
        let provisional = try rec(result, "brand/range")
        #expect(provisional.range?.nearYours == 2)
        #expect(provisional.verdict == .good && provisional.confidence == .medium)
        #expect(result.notes.contains { $0.hasPrefix("Your depth is still the photo's estimate (deep)") })
    }

    @Test func aRangeWithNoKnownColoursIsntGuessed() throws {
        let unknown = product(.foundation, id: "brand/no-colours", shades: [shade("One", hex: nil, product: "brand/no-colours")])
        let r = try rec(match(deepWarm, .foundationConcealer, products: [unknown]), "brand/no-colours")
        #expect(r.shade == nil && r.verdict == .caution && r.range?.nearYours == nil)
        #expect(r.reasons.first?.hasPrefix("No colours are known for this range's shades") == true)

        let mixed = product(.foundation, id: "brand/mixed", shades: [
            shade("Light", hex: "#F3D7C6", product: "brand/mixed"), shade("Unknown", hex: nil, product: "brand/mixed"),
        ])
        let m = try rec(match(deepWarm, .foundationConcealer, products: [mixed]), "brand/mixed")
        #expect(m.shade == nil && m.verdict == .caution)
        #expect(m.reasons.first == "None of the shades with a known colour are near yours, and 1 more has no colour listed, so check those in person.")
    }

    // MARK: Nuances

    @Test func formulaConflictsWithANuanceLowerTheVerdict() throws {
        let p = profile(depth: .deep, skin: Skin.deepWarm, undertone: .warm, nuances: [
            Nuance(kind: .fineLines, area: .underEye, source: .user), Nuance(kind: .underEyeDarkness, area: .underEye, source: .scan),
        ])
        let result = match(p, .foundationConcealer)
        let stick = try rec(result, "placeholder-labs/colour-correct-stick")
        #expect(stick.verdict == .caution)
        let lines = try #require(stick.nuanceFits.first { $0.nuance.kind == .fineLines })
        #expect(lines.handling == .conflicts && lines.note.contains("Described as thick"))
        #expect(stick.reasons.first == lines.note, "conflicts come first")
        #expect(stick.nuanceFits.first { $0.nuance.kind == .underEyeDarkness }?.handling == .suited)

        let silk = try rec(result, "example-cosmetics/silk-corrector")
        #expect(silk.verdict == .great)
        #expect(silk.nuanceFits.map(\.handling) == [.suited, .suited])
        #expect(silk.nuanceFits[0].sourceUrls == ["https://reviews.example/silk-corrector"])

        let concealer = try rec(result, "example-cosmetics/flex-concealer")
        #expect(concealer.nuanceFits.map(\.handling) == [.suited, .workable])
        #expect(result.recommendations.firstIndex { $0.id == silk.id }! < result.recommendations.firstIndex { $0.id == stick.id }!)
    }

    @Test func researchThatFoundAConflictLowersTheVerdictToo() throws {
        let dryLips = profile(nuances: [Nuance(kind: .dryness, area: .lips, source: .user)])
        let matte = try rec(match(dryLips, .lips), "sample-beauty/stay-matte-liquid-lip")
        #expect(matte.verdict == .caution)
        let fit = try #require(matte.nuanceFits.first)
        #expect(fit.handling == .conflicts)
        #expect(fit.note.contains("balm underneath"), "the app's own rule wins when both apply")
    }

    @Test func nuancesWithNoResearchSayNoEvidenceAndNuancesElsewhereAreLeftOut() throws {
        let p = profile(nuances: [
            Nuance(kind: .dryness, area: .lips, source: .user), Nuance(kind: .fineLines, area: .forehead, source: .user),
            Nuance(kind: .other, source: .user, detail: "freckles"),
        ])
        let velvet = try rec(match(p, .lips), "sample-beauty/velvet-cream-lipstick")
        #expect(velvet.nuanceFits.count == 1)
        #expect(velvet.nuanceFits[0].handling == .noEvidence)
        #expect(velvet.nuanceFits[0].note == "No research yet on how it works with dryness.")
    }

    // MARK: Lips

    let upperLip = LabColor(l: 31, a: 12, b: 10.5)
    let lowerLip = LabColor(l: 43.5, a: 22, b: 11)
    var twoToneDeep: MatchProfile {
        profile(depth: .extraDeep, skin: Skin.extraDeepNeutral, upperLip: upperLip, lowerLip: lowerLip,
                nuances: [Nuance(kind: .twoToneLips, area: .lips, source: .scan)])
    }

    @Test func yourNudeComesFromYourOwnLipColour() throws {
        let result = match(twoToneDeep, .lips)
        let nude = try #require(result.yourNude)
        #expect(nude.color == lowerLip)
        #expect(nude.description == ColorNamer.describe(lowerLip))
        let velvet = try rec(result, "sample-beauty/velvet-cream-lipstick")
        #expect(velvet.shade?.shadeName == "Cocoa Rose")
        #expect(velvet.isYourNude)
        #expect(velvet.reasons.contains("Close to your nude: your own lip colour is \(ColorNamer.describe(lowerLip))."))
        #expect(!(try rec(result, "sample-beauty/stay-matte-liquid-lip")).isYourNude)
    }

    @Test func everyLipProductStatesItsOpacity() throws {
        let result = match(twoToneDeep, .lips)
        #expect(result.recommendations.count == 5)
        for r in result.recommendations {
            let opacity = try #require(r.lipOpacity, "\(r.id)")
            #expect(!opacity.statement.isEmpty)
            #expect((0...1).contains(opacity.opacity))
        }
        #expect(try rec(result, "sample-beauty/velvet-cream-lipstick").lipOpacity?.statement == "Full coverage: close to the swatch.")
        #expect(try rec(result, "example-cosmetics/satin-lip-liner").lipOpacity?.statement == "Coverage not stated; liners are usually opaque.")
        #expect(try rec(result, "demo-colour-co/glass-gloss").lipOpacity?.statement == "Coverage not stated; glosses and balms are usually sheer.")
    }

    @Test func sheerShadesThatWontShowCarryAPlainWarning() throws {
        let result = match(twoToneDeep, .lips)
        let tint = try rec(result, "placeholder-labs/water-lip-tint")
        #expect(tint.verdict == .caution)
        let warning = try #require(tint.lipOpacity?.warning)
        #expect(warning.hasPrefix("Likely won't show as swatched: on your lips expect something closer to "))
        #expect(tint.nuanceFits.first?.handling == .conflicts, "sheer with two-tone lips")
        #expect(try rec(result, "sample-beauty/velvet-cream-lipstick").lipOpacity?.warning == nil)

        // Lips not measured: the person is told why there's no nude, and a sheer shade can't be "great" on
        // deep skin since the app couldn't check how it shows.
        let deepSkin = profile(depth: .extraDeep, skin: Skin.extraDeepNeutral)
        let unmeasured = match(deepSkin, .lips)
        #expect(unmeasured.yourNude == nil)
        #expect(unmeasured.notes.contains { $0.hasPrefix("Your lips weren't measured") })
        let tint2 = try rec(unmeasured, "placeholder-labs/water-lip-tint")
        #expect(tint2.shade?.shadeName == "Coral Wash", "the shade with no wearer report against it")
        #expect(tint2.lipOpacity?.warning == "Sheer shades often barely show on deeper lips; your lips weren't measured, so try it on first if you can.")
        #expect(tint2.verdict == .good)
        #expect(tint2.otherShades.map(\.shadeName) == ["Berry Wash"])

        // A wearer report against the shade carries its own warning.
        let tintProduct = try #require(catalogue.first { $0.id == "placeholder-labs/water-lip-tint" })
        var berryOnly = tintProduct
        berryOnly.shades = tintProduct.shades.filter { $0.shadeName == "Berry Wash" }
        let berry = try rec(match(deepSkin, .lips, products: [berryOnly]), berryOnly.id)
        #expect(berry.lipOpacity?.warning == "Likely won't show as swatched on deeper lips. Wearers report: SAMPLE DATA. Wearers with deep lips say it barely shows.")
        #expect(berry.verdict == .caution)
    }

    @Test func aShadeWithNoColourIsOfferedWithLowConfidenceAndASwatchNudge() throws {
        let liner = try rec(match(twoToneDeep, .lips), "example-cosmetics/satin-lip-liner")
        #expect(liner.shade?.shadeName == "Espresso")
        #expect(liner.verdict == .good && liner.confidence == .low)
        #expect(liner.reasons.contains { $0.hasPrefix("No colour is known for this shade") })
        #expect(liner.reasons.contains("No reports yet from wearers with deeper skin."))
    }

    @Test func staleShadesAndProductsAreNeverRecommended() {
        let result = match(twoToneDeep, .lips)
        #expect(!result.recommendations.contains { $0.shade?.stale == true || $0.otherShades.contains(where: \.stale) })
        let foundations = match(deepWarm, .foundationConcealer)
        #expect(!foundations.recommendations.contains { $0.product.stale })
    }

    // MARK: Market, category, other kinds

    @Test func onlyTheMarketAndCategoryAskedFor() throws {
        let us = match(profile(depth: .medium, skin: Skin.medium, undertone: .warm), .blushBronzer, market: .unitedStates)
        #expect(us.recommendations.map(\.id) == ["demo-colour-co/cheek-tint"])
        #expect(us.recommendations[0].offer?.currency == .usd)
        let caFoundations = match(deepWarm, .foundationConcealer).recommendations.map(\.id)
        #expect(caFoundations.contains("sample-beauty/soft-matte-foundation"))
        let usFoundations = match(deepWarm, .foundationConcealer, market: .unitedStates).recommendations.map(\.id)
        #expect(!usFoundations.contains("sample-beauty/soft-matte-foundation"))
        #expect(Set(usFoundations).isSubset(of: Set(caFoundations)))
    }

    @Test func mascaraIsntJudgedByColour() throws {
        let r = try rec(match(deepWarm, .eyes), "example-cosmetics/lash-lift-mascara")
        #expect(r.verdict == .good && r.judgement == nil && r.findings.isEmpty)
        #expect(r.shade?.shadeName == "Black")
    }

    @Test func anEmptyCatalogueSaysSo() {
        let result = match(deepWarm, .lips, products: [])
        #expect(result.recommendations.isEmpty)
        #expect(result.notes.first == "The catalogue doesn't have anything in this category for your market yet.")
    }

    // MARK: Whole lists

    @Test(arguments: MakeupCategory.allCases)
    func theSameInputsGiveTheSameListWhateverTheCatalogueOrder(category: MakeupCategory) {
        let profiles = [deepWarm, twoToneDeep, profile(depth: .light, skin: Skin.lightNeutral, undertone: nil, confirmed: false)]
        for p in profiles {
            let forward = match(p, category)
            var generator = SeededGenerator(seed: 42)
            let shuffled = catalogue.shuffled(using: &generator).map { product in
                var p = product
                p.shades.shuffle(using: &generator)
                return p
            }
            #expect(match(p, category, products: shuffled) == forward)
            #expect(match(p, category, products: catalogue.reversed()) == forward)
        }
    }

    @Test func theListIsRankedGreatToSkip() {
        let ranks = match(deepWarm, .foundationConcealer).recommendations.map(\.verdict)
        #expect(ranks == ranks.sorted(by: >))
        #expect(ranks.first == .great && ranks.last == .skip)
    }

    @Test func noUserFacingTextFramesANuanceAsAFlaw() {
        let people = [
            deepWarm, twoToneDeep, profile(depth: .light, skin: Skin.lightNeutral, undertone: nil, confirmed: false),
            profile(depth: .deep, skin: Skin.deepOlive, undertone: .olive, nuances: [
                Nuance(kind: .fineLines, area: .underEye, source: .user), Nuance(kind: .dryness, source: .user),
                Nuance(kind: .visiblePores, source: .scan), Nuance(kind: .underEyeDarkness, source: .scan),
            ]),
        ]
        var texts: [String] = []
        for p in people {
            for category in MakeupCategory.allCases { texts += userFacingText(match(p, category)) }
        }
        #expect(texts.count > 100)
        #expect(wordingViolations(texts).isEmpty, "\(wordingViolations(texts))")
    }
}

/// A small deterministic random source for shuffling (SplitMix64).
struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
