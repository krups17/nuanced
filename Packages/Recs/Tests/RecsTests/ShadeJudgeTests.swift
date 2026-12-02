import FaceScan
import Foundation
import Testing
@testable import Recs

@Suite struct ShadeJudgeTests {
    let judge = ShadeJudge()

    func findings(_ shade: LabColor, _ type: ProductType, on skin: LabColor, depth: Depth = .extraDeep,
                  undertone: UndertoneFamily? = .neutral) -> Set<ShadeFinding> {
        judge.judge(shade: shade, type: type, for: profile(depth: depth, skin: skin, undertone: undertone))?.findings ?? []
    }

    // MARK: Foundation

    @Test func tooOrangeDeepFoundationRunsWarm() throws {
        // The classic: a deep shade made brassy, much more saturated orange than the skin.
        let shade = try #require(LabColor(hex: LabColor(l: 39, a: 18, b: 32).hex))
        let j = try #require(judge.judge(shade: shade, type: .foundation, for: profile()))
        #expect(j.findings == [.runsWarm])
        #expect(j.notes.first?.contains("more orange or red than your skin") == true)
        #expect(j.notes.first?.contains(shade.hex) == true, "colours are always given with the hex")
        #expect(j.notes.first?.contains(ColorNamer.name(for: shade)) == true, "and in words")
    }

    @Test func tooRedDeepFoundationRunsWarmNotCool() {
        // Redder (lower hue) but also more saturated: brassy red, not pink.
        #expect(findings(lch(38, 34, 35), .foundation, on: Skin.extraDeep) == [.runsWarm])
    }

    @Test func greyerFoundationIsAshyAndPinkerIsCool() {
        let skin = Skin.extraDeep
        #expect(findings(lch(38, skin.chroma - 9, skin.hueDegrees), .foundation, on: skin) == [.ashyRisk])
        #expect(findings(lch(38, skin.chroma, skin.hueDegrees - 20), .foundation, on: skin) == [.runsCool])
    }

    @Test(arguments: Skin.all)
    func sameRulesAtEveryDepth(depth: Depth, skin: LabColor) {
        // Identical relative offsets give identical findings, whatever the depth: no rule uses depth itself.
        let (l, c, h) = (skin.l, skin.chroma, skin.hueDegrees)
        let f = { (shade: LabColor, type: ProductType) in findings(shade, type, on: skin, depth: depth) }
        #expect(f(skin, .foundation).isEmpty)
        #expect(f(lch(l + 6, c, h), .foundation) == [.tooLight])
        #expect(f(lch(l - 6, c, h), .foundation) == [.tooDark])
        #expect(f(lch(l, c + 10, h), .foundation) == [.runsWarm])
        #expect(f(lch(l, c - 8, h), .foundation) == [.ashyRisk])
        #expect(f(lch(l + 6, c, h), .concealer).isEmpty, "concealer may be a little lighter")
    }

    @Test func muchPinkerFoundationRunsCoolEvenWhenMoreSaturated() throws {
        // Light skin with a pink foundation: more saturated, but the hue says pink, not orange.
        let skin = LabColor(l: 72, a: 11, b: 16)
        let j = try #require(judge.judge(shade: lch(70, 26, 20), type: .foundation, for: profile(depth: .light, skin: skin)))
        #expect(j.findings == [.runsCool])
        #expect(j.evaluated.isSuperset(of: [.runsWarm, .runsCool]))
    }

    @Test func hueIsComparedForMutedDeepSkinToo() throws {
        // C*ab 6 at L* 28: an absolute gate (C* ≥ 8) would switch hue off here; saturation keeps it on.
        let mutedDeep = lch(28, 6, 55)
        let j = try #require(judge.judge(shade: lch(28, 6, 20), type: .foundation, for: profile(depth: .ultraDeep, skin: mutedDeep)))
        #expect(j.metrics.hue != nil)
        #expect(j.evaluated.contains(.runsCool))
        #expect(j.findings.contains(.runsCool))
    }

    @Test func aGreyShadeLeavesWarmAndCoolUndecided() throws {
        let j = try #require(judge.judge(shade: lch(38, 2, 60), type: .foundation, for: profile()))
        #expect(j.metrics.hue == nil)
        #expect(!j.evaluated.contains(.runsWarm) && !j.evaluated.contains(.runsCool))
        #expect(j.evaluated.isSuperset(of: [.tooLight, .tooDark, .ashyRisk]))
        #expect(j.findings == [.ashyRisk])
    }

    @Test func tooOrangeLightFoundationRunsWarmToo() {
        #expect(findings(lch(73, Skin.light.chroma + 12, 62), .foundation, on: Skin.light, depth: .light) == [.runsWarm])
    }

    @Test func oliveSkinIsComparedWithItsOwnHue() {
        // A typical warm-brown shade at the same depth reads pinker than olive skin; an olive shade matches.
        let skin = Skin.deepOlive
        #expect(findings(lch(50, 17, 72), .foundation, on: skin, depth: .deep, undertone: .olive).isEmpty)
        #expect(findings(lch(50, 20, 55), .foundation, on: skin, depth: .deep, undertone: .olive) == [.runsCool])
    }

    @Test func withAnUnclearUndertoneOnlyDepthIsChecked() throws {
        // A brassy shade at the right depth: with the photo's colour unreliable, nothing is said about colour.
        let brassy = lch(Skin.deepWarm.l, 40, 60)
        let j = try #require(judge.judge(shade: brassy, type: .foundation, for: profile(depth: .deep, skin: Skin.deepWarm, undertone: nil)))
        #expect(j.findings.isEmpty)
        #expect(j.evaluated == [.tooLight, .tooDark])
        #expect(j.metrics.hue == nil)
        let deeper = lch(Skin.deepWarm.l - 8, 20, 58)
        #expect(judge.judge(shade: deeper, type: .foundation, for: profile(depth: .deep, skin: Skin.deepWarm, undertone: nil))?.findings == [.tooDark])
    }

    @Test func anUnconfirmedDepthAlsoAcceptsShadesAStepAway() {
        let skin = Skin.deepWarm
        let lighter = lch(skin.l + 6, skin.chroma, skin.hueDegrees)
        let muchLighter = lch(skin.l + 9, skin.chroma, skin.hueDegrees)
        let confirmed = profile(depth: .deep, skin: skin, confirmed: true)
        let estimate = profile(depth: .deep, skin: skin, confirmed: false)
        #expect(judge.judge(shade: lighter, type: .foundation, for: confirmed)?.findings == [.tooLight])
        #expect(judge.judge(shade: lighter, type: .foundation, for: estimate)?.findings == [])
        #expect(judge.judge(shade: muchLighter, type: .foundation, for: estimate)?.findings == [.tooLight])
        // Concealer keeps its extra room on top.
        #expect(judge.judge(shade: lch(skin.l + 11, skin.chroma, skin.hueDegrees), type: .concealer, for: estimate)?.findings == [])
    }

    // MARK: Blush and bronzer

    @Test func palePinkBlushOnDeepSkinIsAshy() throws {
        let palePink = try #require(LabColor(hex: "#F4C2C9"))
        let j = try #require(judge.judge(shade: palePink, type: .blush, for: profile()))
        #expect(j.findings.contains(.ashyRisk))
        #expect(j.notes.contains { $0.contains("chalky or ashy") })
    }

    @Test func palePinkBlushOnLightSkinIsFine() throws {
        let palePink = try #require(LabColor(hex: "#F4C2C9"))
        #expect(findings(palePink, .blush, on: Skin.light, depth: .light).isEmpty)
    }

    @Test func vividBlushOnDeepSkinIsNotAshy() throws {
        let fuchsia = try #require(LabColor(hex: "#D6247A"))
        #expect(!findings(fuchsia, .blush, on: Skin.extraDeep).contains(.ashyRisk))
        let brightCoral = lch(62, 55, 45)
        #expect(!findings(brightCoral, .blush, on: Skin.extraDeep).contains(.ashyRisk))
    }

    @Test func blushCloseToSkinMayNotShow() {
        #expect(findings(lch(36, 26, 50), .blush, on: Skin.extraDeep).contains(.mayNotShow))
    }

    @Test func blushLeansAgainstACoolOrWarmUndertoneOnly() {
        let coral = lch(60, 45, 55)
        #expect(findings(coral, .blush, on: Skin.medium, depth: .medium, undertone: .cool) == [.runsWarm])
        #expect(findings(coral, .blush, on: Skin.medium, depth: .medium, undertone: .neutralCool) == [.runsWarm])
        #expect(findings(coral, .blush, on: Skin.medium, depth: .medium, undertone: .neutral).isEmpty)
        #expect(findings(coral, .blush, on: Skin.medium, depth: .medium, undertone: .olive).isEmpty)
        let bluePink = lch(55, 45, 340)
        #expect(findings(bluePink, .blush, on: Skin.medium, depth: .medium, undertone: .warm) == [.runsCool])
        #expect(findings(bluePink, .blush, on: Skin.medium, depth: .medium, undertone: .olive).isEmpty)
    }

    @Test func mutedBrownNudeIsNotCalledCoral() {
        // Same hue angle as coral, but a muted brown: no warm lean, even against a cool undertone.
        let brownNude = lch(45, 18, 55)
        let p = profile(depth: .medium, skin: Skin.medium, undertone: .cool)
        #expect(judge.judge(shade: brownNude, type: .lipstick, coverage: .full, for: p)?.findings.contains(.runsWarm) == false)
    }

    @Test func bronzerMustBeDeeperAndNotOrange() {
        let skin = Skin.extraDeep
        #expect(findings(lch(42, 22, 60), .bronzer, on: skin) == [.tooLight, .ashyRisk])
        #expect(findings(lch(37, 24, 60), .bronzer, on: skin) == [.mayNotShow])
        #expect(findings(lch(32, 26, 60), .bronzer, on: skin).isEmpty)
        #expect(findings(lch(32, 40, 60), .bronzer, on: skin) == [.runsWarm])
    }

    // MARK: Correctors

    @Test func peachCorrectorOnDeepSkinIsFlaggedWithTheDepthGuide() throws {
        let peach = lch(82, 28, 62)
        let j = try #require(judge.judge(shade: peach, type: .colorCorrector, for: profile()))
        #expect(j.findings.contains(.ashyRisk))
        #expect(j.findings.contains(.correctorColourOff))
        #expect(j.notes.contains { $0.contains("For extra deep skin, red-orange to red") && $0.contains("rough guide") })
    }

    @Test func correctorsMatchedToDepthPass() {
        #expect(findings(lch(48, 50, 45), .colorCorrector, on: Skin.extraDeep).isEmpty)
        #expect(findings(lch(80, 26, 55), .colorCorrector, on: Skin.light, depth: .light).isEmpty)
        #expect(findings(lch(36, 45, 38), .colorCorrector, on: Skin.ultraDeep, depth: .ultraDeep).isEmpty)
    }

    @Test func greenOrMutedCorrectorIsOffForUnderEyeDarkness() {
        #expect(findings(lch(70, 30, 150), .colorCorrector, on: Skin.extraDeep).contains(.correctorColourOff))
        #expect(findings(lch(45, 8, 45), .colorCorrector, on: Skin.extraDeep).contains(.correctorColourOff))
    }

    @Test func pinkCorrectorSuitsTheFairestDepths() {
        // "Pink to peach" must accept pink, not only peach.
        let pink = lch(80, 25, 15)
        #expect(findings(pink, .colorCorrector, on: Skin.light, depth: .fair).isEmpty)
        #expect(findings(pink, .colorCorrector, on: Skin.light, depth: .light).contains(.correctorColourOff))
    }

    @Test func correctorGuideMatchesTheSharedFixture() throws {
        let expected = try JSONDecoder().decode([String: String].self, from: fixtureData("corrector-guide"))
        #expect(Set(expected.keys) == Set(Depth.allCases.map(\.rawValue)))
        for depth in Depth.allCases {
            #expect(CorrectorGuide.family(for: depth).name == expected[depth.rawValue], "\(depth)")
        }
    }

    @Test func correctorGuideRunsPeachToRedWithDepth() {
        #expect(CorrectorGuide.family(for: .veryFair).name.contains("peach"))
        #expect(CorrectorGuide.family(for: .deep).name == "orange")
        #expect(CorrectorGuide.family(for: .ultraDeep).name == "red")
        for depth in Depth.allCases {
            #expect(!CorrectorGuide.family(for: depth).name.isEmpty)
        }
    }

    // MARK: Lips

    let upperLip = LabColor(l: 31, a: 12, b: 10.5)
    let lowerLip = LabColor(l: 43.5, a: 22, b: 11)
    var twoTone: MatchProfile {
        profile(upperLip: upperLip, lowerLip: lowerLip, nuances: [Nuance(kind: .twoToneLips, area: .lips, source: .scan)])
    }

    @Test func sheerPaleGlossOnTwoToneLipsStaysTwoToneAndShowsAsOwnColour() throws {
        let nude = try #require(LabColor(hex: "#D9A38F"))
        let j = try #require(judge.judge(shade: nude, type: .lipGloss, finish: .glossy, coverage: .sheer, for: twoTone))
        #expect(j.findings.contains(.sheerOnDeepLips))
        #expect(j.findings.contains(.ashyRisk), "a pale nude much lighter than deep skin")
        #expect(j.lips?.twoToneStillVisible == true)
        #expect(j.notes.contains { $0.contains("upper lip will still look deeper") && $0.contains("liner") })
        #expect(j.notes.contains { $0.contains("It's sheer") })
    }

    @Test func opaqueLipstickEvensOutTwoToneLips() throws {
        let rosyBrown = try #require(LabColor(hex: "#8A4B4A"))
        let j = try #require(judge.judge(shade: rosyBrown, type: .lipstick, finish: .satin, coverage: .full, for: twoTone))
        #expect(j.findings.isEmpty)
        #expect(j.lips?.twoToneStillVisible == false)
        #expect(j.notes.contains { $0.contains("about the same on both lips") })
    }

    @Test func whicheverLipComesOutDeeperIsTheOneNamed() throws {
        // Here the lower lip is the deeper one.
        let p = profile(upperLip: lowerLip, lowerLip: upperLip, nuances: [Nuance(kind: .twoToneLips, area: .lips, source: .user)])
        let nude = try #require(LabColor(hex: "#D9A38F"))
        let j = try #require(judge.judge(shade: nude, type: .lipGloss, coverage: .sheer, for: p))
        #expect(j.notes.contains { $0.contains("Your lower lip will still look deeper than your upper lip") })
        #expect(!j.notes.contains { $0.contains("Your upper lip will still look deeper") })
    }

    @Test func linerUsesItsStatedCoverageAndIsOpaqueOnlyWhenUnknown() throws {
        let brown = lch(30, 20, 40)
        let sheer = try #require(judge.judge(shade: brown, type: .lipLiner, coverage: .sheer, for: twoTone))
        let unknown = try #require(judge.judge(shade: brown, type: .lipLiner, coverage: .unknown, for: twoTone))
        #expect(sheer.lips?.opacity == 0.35)
        #expect(unknown.lips?.opacity == 0.9)
    }

    @Test func withoutLipReadingsOrAnUndertoneThoseFlagsAreLeftUndecided() throws {
        let noLips = profile(undertone: nil)
        let j = try #require(judge.judge(shade: lch(60, 30, 20), type: .lipGloss, coverage: .sheer, for: noLips))
        #expect(!j.evaluated.contains(.sheerOnDeepLips))
        #expect(!j.evaluated.contains(.runsWarm) && !j.evaluated.contains(.runsCool))
        #expect(!j.evaluated.contains(.ashyRisk), "the photo's colour can't be trusted either")
        #expect(j.findings.isEmpty)
    }

    @Test func skinIsNamedAsSkinInEveryNote() throws {
        // A muted deep reading the general namer calls "charcoal".
        let mutedDeep = LabColor(l: 30, a: 4, b: 4)
        #expect(ColorNamer.name(for: mutedDeep).hasSuffix("charcoal"))
        let j = try #require(judge.judge(shade: lch(45, 12, 50), type: .foundation, for: profile(depth: .ultraDeep, skin: mutedDeep)))
        #expect(!j.notes.isEmpty)
        for note in j.notes {
            #expect(note.contains("your skin (deep brown"), "\(note)")
            #expect(!note.contains("charcoal") && !note.contains("grey"), "\(note)")
        }
    }

    @Test func sheerColourCloseToTheLipIsNotFlagged() {
        // A sheer pink over a similar pink lip looks like its swatch.
        let lip = LabColor(l: 58, a: 25, b: 10)
        let p = profile(depth: .light, skin: Skin.light, upperLip: lip, lowerLip: lip)
        let j = judge.judge(shade: LabColor(l: 60, a: 28, b: 8), type: .lipTint, coverage: .sheer, for: p)
        #expect(j?.findings.contains(.sheerOnDeepLips) == false)
        #expect(j?.lips?.twoToneStillVisible == nil, "no two-tone nuance, so nothing to say about it")
    }

    @Test func layeringInLinearLightStaysBetweenTheTwoColours() {
        let mixed = ShadeJudge.layer(LabColor(l: 80, a: 10, b: 10), over: LabColor(l: 30, a: 10, b: 10), opacity: 0.5)
        #expect(mixed.l > 30 && mixed.l < 80)
        #expect(ShadeJudge.layer(upperLip, over: lowerLip, opacity: 1).distance(to: upperLip) < 0.5)
        #expect(ShadeJudge.layer(upperLip, over: lowerLip, opacity: 0).distance(to: lowerLip) < 0.5)
    }

    @Test func noHexOrNoColourJudgementGivesNil() {
        let p = profile()
        let noHex = product(.foundation)
        #expect(judge.judge(noHex.shades[0], of: noHex, for: p) == nil)
        let mascara = product(.mascara, hex: "#111111")
        #expect(judge.judge(mascara.shades[0], of: mascara, for: p) == nil)
        let badHex = product(.foundation, hex: "not-a-hex")
        #expect(judge.judge(badHex.shades[0], of: badHex, for: p) == nil)
    }
}
