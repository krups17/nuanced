import Testing
@testable import FaceScan

@Suite struct LipToneTests {
    let pink = LabColor(l: 55, a: 30, b: 12)

    @Test func identicalLipsAreNotTwoTone() {
        #expect(!LipReading.isTwoTone(upper: pink, lower: pink))
        let d = LipDifference(upper: pink, lower: pink)
        #expect(d.lightness == 0 && d.deltaE == 0 && d.hueShift == 0 && d.rednessDrop == 0)
    }

    @Test func lightnessOnlyDifferenceIsNotTwoTone() {
        // Same a* and b*, upper 10 L* darker.
        #expect(!LipReading.isTwoTone(upper: LabColor(l: 45, a: 30, b: 12), lower: pink))
    }

    @Test(arguments: [0.8, 0.6, 0.4, 0.25])
    func shadowedUpperLipIsNotTwoTone(light: Double) {
        // The same lip colour under less light, as overhead lighting does to the upper lip.
        let lower = RGB(hex: "#C0706A")
        let upper = lower.lit(by: light)
        let d = LipDifference(upper: upper.lab, lower: lower.lab)
        #expect(d.lightness > 3, "the shadow should make a real lightness gap")
        #expect(!LipReading.isTwoTone(upper: upper.lab, lower: lower.lab), "\(d)")
    }

    @Test func brownOverPinkIsTwoTone() {
        let brown = LabColor(l: 42, a: 16, b: 16)
        let d = LipDifference(upper: brown, lower: pink)
        #expect(d.lightness == 13)
        #expect(d.a == -14 && d.b == 4)
        #expect(d.hueShift > 20)
        #expect(d.rednessDrop > 0.1)
        #expect(LipReading.isTwoTone(upper: brown, lower: pink))
    }

    @Test func deepSkinBrownOverPinkIsTwoTone() {
        #expect(LipReading.isTwoTone(upper: LabColor(l: 32, a: 12, b: 11), lower: LabColor(l: 44, a: 23, b: 11)))
    }

    @Test func brownerUpperLipWithoutLightnessGapIsNotTwoTone() {
        #expect(!LipReading.isTwoTone(upper: LabColor(l: 54, a: 16, b: 16), lower: pink))
    }

    @Test func upperLipLighterAndBrownerIsNotTwoTone() {
        #expect(!LipReading.isTwoTone(upper: LabColor(l: 60, a: 16, b: 16), lower: pink))
    }

    @Test func hueShiftAloneCountsOnlyWithEnoughChroma() {
        // Same shading-invariant redness, hue rotated towards yellow.
        let lower = LabColor(l: 50, a: 20, b: 0)
        let upper = LabColor(l: 40, a: 20 * 56 / 66, b: 9)
        #expect(LipDifference(upper: upper, lower: lower).rednessDrop < 0.04)
        #expect(LipReading.isTwoTone(upper: upper, lower: lower))
        var strict = FaceScanConfiguration()
        strict.twoToneMinChromaForHue = 30
        #expect(!LipReading.isTwoTone(upper: upper, lower: lower, configuration: strict))
    }

    @Test func hueShiftWrapsAroundRed() {
        let d = LipDifference(upper: LabColor(l: 50, a: 20, b: 3), lower: LabColor(l: 55, a: 20, b: -3))
        #expect(abs(d.hueShift - 17.06) < 0.05)
    }
}
