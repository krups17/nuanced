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
        #expect(base.undertone.label == .neutral && abs(base.undertone.score) < 1e-9)
        for shift in [3.0, 8, 15] {
            let warm = try profile(rotated(typical, by: shift)), cool = try profile(rotated(typical, by: -shift))
            #expect(abs(warm.undertone.score - shift / config.undertoneUnitDegrees) < 1e-9)
            #expect(abs(warm.undertone.score + cool.undertone.score) < 1e-9)
        }
        #expect(try profile(rotated(typical, by: 8)).undertone.label == .warm)
        #expect(try profile(rotated(typical, by: -8)).undertone.label == .cool)
    }

    /// A more or less saturated photo of the same skin keeps its undertone; chroma and redness move.
    @Test(arguments: depths)
    func overallSaturationDoesNotMoveTheUndertone(lightness l: Double) throws {
        let bases = [try config.typicalSkin(atLightness: l)]
            + [40.0, 52, 64].map { skinColor(lightness: l, hueDegrees: $0, saturation: 0.3) }
        for base in bases {
            let p = try profile(base)
            for k in [0.6, 0.8, 1.25, 1.6] {
                let q = try profile(scaled(base, a: k, b: k))
                #expect(abs(q.undertone.score - p.undertone.score) < 1e-9, "\(base) x\(k)")
                #expect(abs(q.chroma.score - p.chroma.score - log(k) / config.chromaUnit) < 1e-9)
                #expect(abs(q.redness.score - p.redness.score - log(k) / config.rednessUnit) < 1e-9)
            }
        }
    }

    /// Skin colours chosen without the reference: a hue shift still scores exactly the same either way.
    @Test(arguments: depths)
    func hueShiftsAreExactAwayFromTheReference(lightness l: Double) throws {
        for hue in [40.0, 48, 56, 64] {
            for saturation in [0.2, 0.3, 0.4] {
                let skin = skinColor(lightness: l, hueDegrees: hue, saturation: saturation)
                let base = try profile(skin).undertone.score
                #expect(abs(try profile(rotated(skin, by: 6)).undertone.score - base - 6 / config.undertoneUnitDegrees) < 1e-9)
                #expect(abs(try profile(rotated(skin, by: -6)).undertone.score - base + 6 / config.undertoneUnitDegrees) < 1e-9)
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
                    .undertone.label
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
        #expect(lightAtSixty.undertone.label < .neutral, "\(lightAtSixty.undertone)")
        #expect(darkerAtEightyFive.undertone.label > .neutral, "\(darkerAtEightyFive.undertone)")
    }

    @Test func exposureLeavesTheUndertoneAloneWhereTheReferenceHueIsFlat() throws {
        // Typical hue is the same at every L* from 50 down, so a brighter or darker photo of the same skin
        // there keeps its undertone; only lightness and depth move.
        let skin = rotated(try config.typicalSkin(atLightness: 40), by: 5)
        let darker = exposed(skin, by: 0.7)
        #expect(darker.l < skin.l - 5 && darker.l > 20)
        #expect(abs(try profile(darker).undertone.score - profile(skin).undertone.score) < 1e-9)
        #expect(try profile(darker).depth.score > profile(skin).depth.score)
    }

    struct OliveCase: Sendable, CustomTestStringConvertible {
        var a: Double, b: Double, issues: [QualityIssue] = [], expected: PersonalColorProfile.OliveLean
        var testDescription: String { "a x\(a), b x\(b) \(issues) -> \(expected)" }
    }

    /// Olive is less red than typical, not vivid and not pinker than typical, and only when the undertone is
    /// stated.
    @Test(arguments: [
        OliveCase(a: 0.7, b: 1.0, expected: .olive),          // less red, moderate colouring
        OliveCase(a: 0.85, b: 0.85, expected: .slight),       // a little less red, slightly soft
        OliveCase(a: 0.7, b: 0.7, expected: .olive),          // less red, soft
        OliveCase(a: 0.75, b: 1.4, expected: .none),          // less red but vivid: strongly yellow, reads warm
        OliveCase(a: 1.0, b: 0.6, expected: .none),           // soft but not less red (and pinker)
        OliveCase(a: 1.2, b: 1.0, expected: .none),           // rosy
        OliveCase(a: 0.7, b: 1.0, issues: [.colorCast], expected: .none),
    ])
    func oliveNeedsLessRedNoVividColourAndNoPinkerHue(_ c: OliveCase) throws {
        let p = try profile(scaled(try config.typicalSkin(atLightness: 60), a: c.a, b: c.b), issues: c.issues)
        #expect(p.oliveLean == c.expected, "redness \(p.redness.score), chroma \(p.chroma.score)")
        #expect((p.undertone.family == .olive) == (c.expected == .olive))
        #expect(p.summary.contains("olive") == (c.expected != .none), "\(p.summary)")
    }

    /// Less red alone reads olive, never warm or golden; more yellow alone reads warm, never olive.
    @Test(arguments: depths)
    func lessRedIsOliveAndMoreYellowIsWarm(lightness l: Double) throws {
        let typical = try config.typicalSkin(atLightness: l)
        let lessRed = try profile(scaled(typical, a: 0.75))
        #expect(lessRed.undertone.family == .olive && lessRed.oliveLean == .olive)
        #expect(lessRed.summary.contains("with an olive undertone"), "\(lessRed.summary)")
        #expect(!lessRed.summary.contains("warm") && !lessRed.summary.contains("golden"), "\(lessRed.summary)")

        let moreYellow = try profile(scaled(typical, b: 1.25))
        #expect([.neutralWarm, .warm].contains(moreYellow.undertone.family) && moreYellow.oliveLean == .none)
        #expect(!moreYellow.summary.contains("olive"), "\(moreYellow.summary)")

        let golden = try profile(scaled(typical, b: 1.4))
        #expect(golden.undertone.family == .warm && golden.summary.contains("with a warm, golden undertone"), "\(golden.summary)")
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
                    if p.oliveLean != .none { #expect(p.undertone.label >= .neutral, "\(context)") }

                    let text = [p.summary, p.undertone.family.name, p.undertone.label.name, p.redness.label.name, p.oliveLean.rawValue]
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
