import FaceScan
import Foundation
import Testing
import ToneProfile
@testable import Nuanced

struct ColourNameTests {
    /// Readings from the fixture portraits, named the way a person would describe them.
    @Test(arguments: [
        // portrait-1, deep skin
        (LabColor(l: 47.79, a: 14.22, b: 19.84), "medium-deep warm brown"),
        (LabColor(l: 32.94, a: 13.63, b: 12.80), "deep warm brown"),
        (LabColor(l: 45.02, a: 19.08, b: 10.57), "medium-deep dusty rose"),
        (LabColor(l: 2.91, a: 2.88, b: 1.81), "near-black brown"),
        // portrait-6, fair skin
        (LabColor(l: 81.19, a: 11.47, b: 8.97), "very light rosy beige"),
        (LabColor(l: 56.24, a: 17.34, b: 9.69), "medium dusty rose"),
        (LabColor(l: 33.12, a: -1.39, b: 3.40), "deep grey"),
        (LabColor(l: 29.34, a: 4.72, b: 10.70), "deep neutral brown"),
        // other portraits
        (LabColor(l: 72.20, a: 15.24, b: 18.80), "light warm beige"),
        (LabColor(l: 5.06, a: 0, b: 0), "black"),
        (LabColor(l: 20.36, a: -0.01, b: 2.79), "charcoal"),
        (LabColor(l: 18.28, a: 4.50, b: 4.45), "very deep neutral brown"),
        (LabColor(l: 45.54, a: 29.12, b: 28.57), "medium-deep copper"),
    ])
    func namesFixtureReadings(lab: LabColor, expected: String) {
        #expect(ColourName.describe(lab) == expected)
    }

    @Test(arguments: [
        (LabColor(l: 50, a: 0, b: -30), "medium-deep blue"),
        (LabColor(l: 60, a: -25, b: 10), "medium green"),
        (LabColor(l: 45, a: 15, b: -6), "medium-deep plum"),
        (LabColor(l: 40, a: 20, b: -15), "deep violet"),
        (LabColor(l: 50, a: 60, b: 20), "medium-deep red"),
        (LabColor(l: 96, a: 0.5, b: 1), "off-white"),
        (LabColor(l: 60, a: 1, b: 2), "medium grey"),
        (LabColor(l: 10, a: -8, b: -12), "near-black blue"),
    ])
    func namesOtherHues(lab: LabColor, expected: String) {
        #expect(ColourName.describe(lab) == expected)
    }

    @Test func hueWrapsAroundRed() {
        // 350° and 10° are both pinkish red, on either side of 0°.
        #expect(ColourName.describe(LabColor(l: 72, a: 30, b: -5)) == "light pink")
        #expect(ColourName.describe(LabColor(l: 72, a: 30, b: 5)) == "light pink")
    }

    @Test func depthBandsAreOrdered() {
        let names = [20.0, 35, 48, 60, 70, 85].map { ColourName.describe(LabColor(l: $0, a: 12, b: 20)) }
        #expect(names.map { $0.components(separatedBy: " ").first! } == ["very", "deep", "medium-deep", "medium", "light", "very"])
        #expect(names.first!.hasPrefix("very deep"))
        #expect(names.last!.hasPrefix("very light"))
    }

    /// Every colour gets a usable name, and none uses words that read as judgements of skin.
    @Test func everyColourGetsAKindName() {
        let banned = ["dark", "dirty", "muddy", "ashy", "sallow", "dull"]
        for l in stride(from: 0.0, through: 100, by: 4) {
            for a in stride(from: -60.0, through: 60, by: 6) {
                for b in stride(from: -60.0, through: 60, by: 6) {
                    let name = ColourName.describe(LabColor(l: l, a: a, b: b))
                    #expect(!name.isEmpty)
                    #expect(!name.contains("  "))
                    #expect(name == name.trimmingCharacters(in: .whitespaces))
                    #expect(!banned.contains(where: name.contains), "\(name)")
                }
            }
        }
    }

    /// portrait-6's lips: both "medium dusty rose", visibly different in depth.
    @Test func tellsApartTwoColoursWithTheSameName() {
        let upper = LabColor(l: 56.24, a: 17.34, b: 9.69)
        let lower = LabColor(l: 63.08, a: 20.84, b: 9.26)
        #expect(ColourName.describe(upper) == ColourName.describe(lower))
        #expect(ColourName.depth(of: upper, comparedWith: lower) == .deeper)
        #expect(ColourName.depth(of: lower, comparedWith: upper) == .lighter)
        #expect(ResultsCopy.lipNote(upper, comparedWith: lower, otherLip: "lower lip") == "Deeper than your lower lip")
    }

    @Test func noComparisonWhenNamesDifferOrDepthsMatch() {
        // portrait-1's lips already have different names.
        let upper = LabColor(l: 32.94, a: 13.63, b: 12.80)
        let lower = LabColor(l: 45.02, a: 19.08, b: 10.57)
        #expect(ColourName.depth(of: upper, comparedWith: lower) == nil)
        // Same name, under 3 L* apart: not a difference anyone would see.
        #expect(ColourName.depth(of: LabColor(l: 60, a: 18, b: 9), comparedWith: LabColor(l: 61.5, a: 18, b: 9)) == nil)
    }

    /// Skin of any depth, dimly or tint-lit, is a beige, tan or brown: never grey, charcoal or black,
    /// and never deeper than "very deep". Always "<depth> <tone> <noun>", so no name is empty or odd.
    @Test func skinNamesStayKind() {
        let forbidden = ["grey", "black", "charcoal", "near", "fair", "dark", "ashy", "dusky", "extra", "ultra"]
        let depths = ["lightest", "very light", "light", "light-medium", "medium", "medium-deep", "deep", "very deep"]
        let tones = ["neutral", "rosy", "warm", "golden"]
        let nouns = ["beige", "tan", "brown"]
        for l in stride(from: 2.0, through: 96, by: 2) {
            for a in stride(from: -6.0, through: 36, by: 3) {
                for b in stride(from: -12.0, through: 48, by: 3) {
                    let name = ColourName.skin(LabColor(l: l, a: a, b: b))
                    #expect(!forbidden.contains(where: name.contains), "\(name)")
                    var words = name.components(separatedBy: " ")
                    let noun = words.removeLast(), tone = words.removeLast()
                    #expect(nouns.contains(noun) && tones.contains(tone), "\(name)")
                    #expect(depths.contains(words.joined(separator: " ")), "\(name)")
                }
            }
        }
        // The reviewer's examples: a muted mid-depth reading, and a dim selfie of very deep skin.
        #expect(ColourName.skin(LabColor(l: 55, a: 2.5, b: 3)) == "deep neutral tan")
        #expect(ColourName.skin(LabColor(l: 12, a: 3, b: 4)) == "very deep neutral brown")
        #expect(ColourName.skin(LabColor(l: 3, a: 1, b: 1)) == "very deep neutral brown")
    }

    /// The skin name's depth is ToneProfile's, so results, profile and portrait agree (up to "very
    /// deep", where the name stops).
    @Test(arguments: ["portrait-1", "portrait-6"])
    func skinNamesMatchTheProfileDepth(sample: String) throws {
        let result = try Samples.result(sample)
        let skin = try #require(result.skin?.combined.lab)
        let profile = try ToneProfiler().profile(result)
        #expect(ColourName.skin(skin).hasPrefix(ProfileWording.word(for: profile.depth.level) + " "))
    }

    @Test func lipNamesNeverSayBlackOrGrey() {
        for l in stride(from: 2.0, through: 80, by: 3) {
            for a in stride(from: -6.0, through: 50, by: 4) {
                for b in stride(from: -20.0, through: 36, by: 4) {
                    let name = ColourName.lips(LabColor(l: l, a: a, b: b))
                    for word in ["grey", "black", "charcoal", "off-white"] {
                        #expect(!name.contains(word), "\(name)")
                    }
                    let words = name.components(separatedBy: " ")
                    #expect(words.count >= 2 && !words.contains(""), "\(name)")
                    #expect(Set(words).count == words.count, "\(name)")
                }
            }
        }
        // Ordinary lips keep the general names.
        #expect(ColourName.lips(LabColor(l: 45.02, a: 19.08, b: 10.57)) == "medium-deep dusty rose")
        #expect(ColourName.lips(LabColor(l: 8, a: 6, b: 4)) == "very deep brown")
        #expect(ColourName.lips(LabColor(l: 40, a: 2, b: 3)) == "deep muted brown")
    }

    @Test func spellsOutHexForVoiceOver() {
        #expect(ColourName.spokenHex("#936851") == "9 3 6 8 5 1")
        #expect(ColourName.spokenHex("E6C2B9") == "E 6 C 2 B 9")
    }
}
