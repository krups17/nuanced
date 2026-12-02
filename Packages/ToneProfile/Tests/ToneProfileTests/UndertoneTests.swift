import FaceScan
import Foundation
import Testing
import ToneProfile

struct UndertoneTests {
    let profiler = ToneProfiler()
    var config: ToneProfileConfiguration { profiler.configuration }

    /// Skin L* from the lightest photo readings to the darkest.
    static let depths: [Double] = [86, 78, 70, 62, 54, 46, 38, 30, 22]

    func profile(_ skin: LabColor, issues: [QualityIssue] = []) throws -> PersonalColorProfile {
        try profiler.profile(ToneProfileInput(skin: skin, lightingChecked: true, issues: issues))
    }

    @Test(arguments: depths)
    func equalHueShiftsGiveEqualAndOppositeScores(lightness l: Double) throws {
        let typical = try config.typicalSkin(atLightness: l)
        let base = try profile(typical)
        #expect(base.undertone.hueLabel == .neutral && abs(base.undertone.hueScore) < 1e-9)
        for shift in [3.0, 8, 15] {
            let warm = try profile(rotated(typical, by: shift)), cool = try profile(rotated(typical, by: -shift))
            #expect(abs(warm.undertone.hueScore - shift / config.undertoneUnitDegrees) < 1e-9)
            #expect(abs(warm.undertone.hueScore + cool.undertone.hueScore) < 1e-9)
        }
        #expect(try profile(rotated(typical, by: 8)).undertone.hueLabel == .warm)
        #expect(try profile(rotated(typical, by: -8)).undertone.hueLabel == .cool)
    }

    /// A more or less saturated photo of the same skin keeps its hue reading, and below neutral-warm its
    /// family and olive lean too; chroma and redness move. For a warm hue only the olive call can change,
    /// because olive needs soft colouring.
    @Test(arguments: depths)
    func overallSaturationDoesNotMoveTheUndertone(lightness l: Double) throws {
        // Base hues sit clear of the 2.8° and 7° label thresholds at every L*, so rounding can't flip a label.
        let bases = [try config.typicalSkin(atLightness: l)]
            + [40.0, 51, 63].map { skinColor(lightness: l, hueDegrees: $0, saturation: 0.3) }
        for base in bases {
            let p = try profile(base)
            for k in [0.6, 0.75, 0.8, 1.25, 1.6] {
                let q = try profile(scaled(base, a: k, b: k))
                let context = "\(base) x\(k): \(p.undertone.family) -> \(q.undertone.family)"
                #expect(abs(q.undertone.hueScore - p.undertone.hueScore) < 1e-9, "\(context)")
                #expect(q.undertone.hueLabel == p.undertone.hueLabel, "\(context)")
                #expect(abs(q.chroma.score - p.chroma.score - log(k) / config.chromaUnit) < 1e-9)
                #expect(abs(q.redness.score - p.redness.score - log(k) / config.rednessUnit) < 1e-9)
                if p.undertone.hueLabel < .neutralWarm {
                    #expect(q.undertone.family == p.undertone.family && q.oliveLean == p.oliveLean, "\(context)")
                    #expect(q.oliveLean == .none, "\(context)")
                } else {
                    #expect(q.undertone.family == .olive || q.undertone.family.rawValue == q.undertone.hueLabel.rawValue, "\(context)")
                }
            }
        }
    }

    /// Skin colours chosen without the reference: a hue shift still scores exactly the same either way.
    @Test(arguments: depths)
    func hueShiftsAreExactAwayFromTheReference(lightness l: Double) throws {
        for hue in [40.0, 48, 56, 64] {
            for saturation in [0.2, 0.3, 0.4] {
                let skin = skinColor(lightness: l, hueDegrees: hue, saturation: saturation)
                let base = try profile(skin).undertone.hueScore
                #expect(abs(try profile(rotated(skin, by: 6)).undertone.hueScore - base - 6 / config.undertoneUnitDegrees) < 1e-9)
                #expect(abs(try profile(rotated(skin, by: -6)).undertone.hueScore - base + 6 / config.undertoneUnitDegrees) < 1e-9)
            }
        }
    }

    /// Hue up to 12° either side of typical, at saturations 0.74x to 1.35x: exactly as many warm as cool.
    /// The 1.5° step keeps every sample off a label threshold, where rounding could tip it either way.
    @Test(arguments: depths)
    func evenHueSampleAroundTypicalIsBalanced(lightness l: Double) throws {
        let typical = try config.typicalSkin(atLightness: l)
        let saturation = typical.chroma / (l + 16)
        var warm = 0, cool = 0
        for shift in stride(from: -12.0, through: 12, by: 1.5) {
            for s in stride(from: -0.3, through: 0.3, by: 0.1) {
                let label = try profile(skinColor(lightness: l, hueDegrees: typical.hueDegrees + shift, saturation: saturation * exp(s)))
                    .undertone.hueLabel
                if label > .neutral { warm += 1 } else if label < .neutral { cool += 1 }
            }
        }
        #expect(warm == cool && warm > 0, "warm \(warm), cool \(cool)")
    }

    /// Redness ratios 0.64x to 1.57x around typical: exactly as many olive as rosy.
    @Test(arguments: depths)
    func evenRednessSampleAroundTypicalIsBalanced(lightness l: Double) throws {
        let typical = try config.typicalSkin(atLightness: l)
        var rosy = 0, olive = 0
        for i in -5...5 {
            for j in -5...5 {
                let label = try profile(scaled(typical, a: exp(Double(i) * 0.09), b: exp(Double(j) * 0.09))).redness.label
                if label > .balanced { rosy += 1 } else if label < .balanced { olive += 1 }
            }
        }
        #expect(rosy == olive && rosy > 0, "rosy \(rosy), olive \(olive)")
    }

    /// Fails for any reference that is the same at every L*: typical skin at L* 85 is pinker than at L* 60,
    /// so the same colour reads cooler at L* 60 than at L* 85.
    @Test func sameColourIsJudgedByItsOwnLightness() throws {
        let light = try config.typicalSkin(atLightness: 85), darker = try config.typicalSkin(atLightness: 60)
        #expect(light.hueDegrees < darker.hueDegrees)

        // Each typical colour moved to the other L* with its hue and C*/(L*+16) unchanged.
        let lightAtSixty = try profile(exposed(light, by: pow((60.0 + 16) / (85 + 16), 3)))
        let darkerAtEightyFive = try profile(exposed(darker, by: pow((85.0 + 16) / (60 + 16), 3)))
        #expect(lightAtSixty.undertone.hueLabel < .neutral, "\(lightAtSixty.undertone)")
        #expect(darkerAtEightyFive.undertone.hueLabel > .neutral, "\(darkerAtEightyFive.undertone)")
    }

    @Test func exposureLeavesTheUndertoneAloneWhereTheReferenceHueIsFlat() throws {
        // Typical hue is the same at every L* from 50 down, so a brighter or darker photo of the same skin
        // there keeps its undertone; only lightness and depth move.
        let skin = rotated(try config.typicalSkin(atLightness: 40), by: 5)
        let darker = exposed(skin, by: 0.7)
        #expect(darker.l < skin.l - 5 && darker.l > 20)
        #expect(abs(try profile(darker).undertone.hueScore - profile(skin).undertone.hueScore) < 1e-9)
        #expect(try profile(darker).depth.score > profile(skin).depth.score)
    }

    struct OliveCase: Sendable, CustomTestStringConvertible {
        var a: Double, b: Double, issues: [QualityIssue] = [], expected: PersonalColorProfile.OliveLean
        var testDescription: String { "a x\(a), b x\(b) \(issues) -> \(expected)" }
    }

    /// Olive needs a hue at least neutral-warm with less red than typical; the olive family also needs
    /// colouring at least slightly soft, otherwise it's the hue family with a slight olive lean.
    @Test(arguments: [
        OliveCase(a: 0.7, b: 0.9, expected: .olive),          // less red, neutral-warm hue, slightly soft
        OliveCase(a: 0.7, b: 1.0, expected: .slight),         // less red, warm hue, moderate colouring: warm
        OliveCase(a: 0.85, b: 1.0, expected: .slight),        // a little less red, neutral-warm hue
        // Both scaled together keeps the typical (neutral) hue: only a less saturated photo, not olive.
        OliveCase(a: 0.85, b: 0.85, expected: .none),
        OliveCase(a: 0.7, b: 0.7, expected: .none),
        OliveCase(a: 0.75, b: 1.4, expected: .none),          // less red but vivid: strongly yellow, reads warm
        OliveCase(a: 1.0, b: 0.6, expected: .none),           // soft but not less red (and pinker)
        OliveCase(a: 1.2, b: 1.0, expected: .none),           // rosy
        OliveCase(a: 0.7, b: 0.9, issues: [.colorCast], expected: .none),
    ])
    func oliveNeedsAYellowerHueLessRedAndSoftColouring(_ c: OliveCase) throws {
        let p = try profile(scaled(try config.typicalSkin(atLightness: 60), a: c.a, b: c.b), issues: c.issues)
        #expect(p.oliveLean == c.expected, "hue \(p.undertone.hueScore), redness \(p.redness.score), chroma \(p.chroma.score)")
        #expect((p.undertone.family == .olive) == (c.expected == .olive))
        #expect(p.summary.contains("olive") == (c.expected != .none), "\(p.summary)")
        #expect(!(p.summary.contains("golden") && p.summary.contains("olive")), "\(p.summary)")
    }

    /// Less red with soft colouring reads olive; less red alone is olive or, at typical colouring, its hue
    /// family with a slight olive lean; never golden. More yellow alone reads warm, never olive.
    @Test(arguments: depths)
    func lessRedIsOliveAndMoreYellowIsWarm(lightness l: Double) throws {
        let typical = try config.typicalSkin(atLightness: l)
        let lessRedSoft = try profile(scaled(typical, a: 0.75 * 0.85, b: 0.85))
        #expect(lessRedSoft.undertone.family == .olive && lessRedSoft.oliveLean == .olive)
        #expect(lessRedSoft.summary.contains("with an olive undertone"), "\(lessRedSoft.summary)")
        #expect(!lessRedSoft.summary.contains("warm") && !lessRedSoft.summary.contains("golden"), "\(lessRedSoft.summary)")

        let lessRed = try profile(scaled(typical, a: 0.75))
        #expect(!lessRed.summary.contains("golden"), "\(lessRed.summary)")
        if lessRed.undertone.family != .olive {
            #expect([.neutralWarm, .warm].contains(lessRed.undertone.family) && lessRed.oliveLean == .slight)
            #expect(lessRed.summary.contains("and a slight olive lean"), "\(lessRed.summary)")
        }

        let moreYellow = try profile(scaled(typical, b: 1.25))
        #expect([.neutralWarm, .warm].contains(moreYellow.undertone.family) && moreYellow.oliveLean == .none)
        #expect(!moreYellow.summary.contains("olive"), "\(moreYellow.summary)")

        let golden = try profile(scaled(typical, b: 1.4))
        #expect(golden.undertone.family == .warm && golden.summary.contains("with a warm, golden undertone"), "\(golden.summary)")
    }

    /// Olive is the narrower call: in an even sample, at most about a third of warm-side readings are olive,
    /// none of them at typical saturation or above. The 0.09 saturation step keeps samples off the "slightly
    /// soft" threshold.
    @Test(arguments: depths)
    func oliveIsANarrowCallAmongWarmReadings(lightness l: Double) throws {
        let typical = try config.typicalSkin(atLightness: l)
        let saturation = typical.chroma / (l + 16)
        var warmSide = 0, olive = 0
        for shift in stride(from: -12.0, through: 12, by: 1.5) {
            for step in -3...3 {
                let p = try profile(skinColor(lightness: l, hueDegrees: typical.hueDegrees + shift, saturation: saturation * exp(Double(step) * 0.09)))
                guard p.undertone.hueLabel > .neutral else { continue }
                warmSide += 1
                if p.undertone.family == .olive {
                    olive += 1
                    #expect(step < 0, "olive at typical or higher saturation: \(shift)°, step \(step)")
                }
            }
        }
        #expect(warmSide > 0 && Double(olive) / Double(warmSide) <= 0.35, "\(olive) of \(warmSide)")
    }

    /// A pinker hue with soft colouring is a greyish pink: cool, and neither rosy (red isn't above typical)
    /// nor olive.
    @Test func pinkerAndSoftIsCoolNotOliveOrRosy() throws {
        let p = try profile(scaled(rotated(try config.typicalSkin(atLightness: 60), by: -8), a: 0.65, b: 0.65))
        #expect(p.undertone.family == .cool && p.oliveLean == .none)
        #expect(!p.summary.contains("olive") && !p.summary.contains("rosy"), "\(p.summary)")
    }

    /// Across a wide sample at every L*: the family and `oliveLean` agree, the summary never pairs olive with
    /// rosy or golden (in its words or the labels), and it only names a redness `redness.label` agrees with.
    @Test(arguments: depths)
    func wordingIsConsistentAcrossAWideSample(lightness l: Double) throws {
        let typical = try config.typicalSkin(atLightness: l)
        for shift in [-12.0, -6, -2, 0, 2, 6, 12] {
            for a in [0.65, 0.8, 1.0, 1.25] {
                for b in [0.65, 0.8, 1.0, 1.25] {
                    let p = try profile(scaled(rotated(typical, by: shift), a: a, b: b))
                    let context = "L* \(l), \(shift)°, a x\(a), b x\(b): \(p.summary)"
                    #expect((p.undertone.family == .olive) == (p.oliveLean == .olive), "\(context)")
                    if p.oliveLean != .none { #expect(p.undertone.hueLabel >= .neutralWarm, "\(context)") }
                    if p.undertone.family == .olive { #expect(p.chroma.score <= -config.slightScore, "\(context)") }

                    let text = [p.summary, p.undertone.family.name, p.undertone.hueLabel.name, p.redness.label.name, p.oliveLean.rawValue]
                        .joined(separator: " ")
                    #expect(!(text.contains("olive") && text.contains("rosy")), "\(context)")
                    #expect(!(text.contains("olive") && text.contains("golden")), "\(context)")
                    if p.summary.contains("rosy") { #expect(p.redness.label > .balanced, "\(context)") }
                    if p.summary.contains("olive") { #expect(p.redness.label < .balanced, "\(context)") }
                    if p.summary.contains("golden") { #expect(p.redness.label == .balanced, "\(context)") }
                }
            }
        }
    }

    func rotated(_ color: LabColor, by degrees: Double) -> LabColor {
        let h = (color.hueDegrees + degrees) * .pi / 180
        return LabColor(l: color.l, a: color.chroma * cos(h), b: color.chroma * sin(h))
    }
}
