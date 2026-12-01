import FaceScan
import Testing
@testable import Recs

@Suite struct ColorNamerTests {
    @Test(arguments: [
        ("#FF0000", "red"), ("#FFC0CB", "pink"), ("#0000FF", "blue"), ("#800080", "purple"), ("#FF00FF", "magenta"),
        ("#FFFFFF", "white"), ("#000000", "black"), ("#808080", "grey"), ("#008000", "green"), ("#FF7F50", "coral"),
        ("#B22222", "brick red"), ("#FFA500", "orange"),
    ])
    func namesCommonColours(hex: String, expected: String) throws {
        let name = ColorNamer.name(for: try #require(LabColor(hex: hex)))
        #expect(name.hasSuffix(expected), "\(hex) named \"\(name)\"")
    }

    @Test func namesSkinWithoutJudgement() {
        #expect(ColorNamer.name(for: Skin.extraDeep) == "deep brown")
        #expect(ColorNamer.name(for: Skin.ultraDeep) == "very deep brown")
        #expect(ColorNamer.name(for: Skin.light) == "light beige")
    }

    @Test func skinIsAlwaysABrownOrBeige() {
        #expect(ColorNamer.skinName(for: LabColor(l: 30, a: 4, b: 4)) == "deep brown")
        #expect(ColorNamer.skinName(for: LabColor(l: 22, a: 2, b: 1)) == "very deep brown")
        #expect(ColorNamer.skinName(for: LabColor(l: 70, a: 16, b: 12)) == "light rosy beige")
        #expect(ColorNamer.skinName(for: LabColor(l: 55, a: 6, b: 24)) == "medium golden brown")
        for l in stride(from: 15.0, through: 90, by: 5) {
            for c in [0.0, 3, 8, 20] {
                for h in stride(from: 0.0, to: 360, by: 30) {
                    let name = ColorNamer.skinName(for: lch(l, c, h))
                    #expect(name.hasSuffix("brown") || name.hasSuffix("beige"), "\(name)")
                }
            }
        }
        #expect(ColorNamer.describeSkin(Skin.extraDeep) == "deep brown (\(Skin.extraDeep.hex))")
    }

    @Test func describeAddsTheHex() {
        let c = LabColor(l: 38, a: 13, b: 19)
        #expect(ColorNamer.describe(c) == "deep brown (\(c.hex))")
    }
}
