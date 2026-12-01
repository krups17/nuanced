import FaceScan
import Testing
import ToneProfile

struct LipTests {
    let profiler = ToneProfiler()
    let skin = LabColor(l: 47, a: 14, b: 20)
    let upper = LabColor(l: 33, a: 13.6, b: 12.8)
    let lower = LabColor(l: 45, a: 19.1, b: 10.6)

    func lips(skin: LabColor, _ lips: LipColors) throws -> PersonalColorProfile.Lips {
        try #require(try profiler.profile(ToneProfileInput(skin: skin, lips: lips)).lips)
    }

    @Test(arguments: [true, false])
    func twoToneFlagFlowsThrough(isTwoTone: Bool) throws {
        let p = try lips(skin: skin, LipColors(upper: upper, lower: lower, isTwoTone: isTwoTone))
        #expect(p.isTwoTone == isTwoTone)
        if isTwoTone {
            let note = try #require(p.twoToneNote)
            #expect(note.contains("upper lip is naturally deeper and browner") && note.contains("show both tones"))
        } else {
            #expect(p.twoToneNote == nil)
        }
    }

    @Test func twoToneDefaultsToFaceScansRule() {
        #expect(LipColors(upper: upper, lower: lower).isTwoTone)
        #expect(LipColors(upper: upper, lower: lower).isTwoTone == LipReading.isTwoTone(upper: upper, lower: lower))
        // The same lip colour, only in shadow, isn't two-tone.
        #expect(!LipColors(upper: exposed(lower, by: 0.5), lower: lower).isTwoTone)
    }

    @Test func lipDepthAndColourAreRelativeToSkin() throws {
        let deep = try lips(skin: skin, LipColors(upper: upper, lower: LabColor(l: 45, a: 19, b: 9)))
        #expect(deep.depth == .similar)
        #expect(deep.color == .muchRedder)

        let fair = try lips(
            skin: LabColor(l: 80, a: 12, b: 12),
            LipColors(upper: LabColor(l: 56, a: 18, b: 10), lower: LabColor(l: 62, a: 21, b: 11))
        )
        #expect(fair.depth == .deeper)
        #expect(fair.color == .redder)
    }

    @Test func violetLipIsBluerNotRedder() throws {
        let violet = LabColor(l: 40, a: 18, b: -4)
        #expect(try lips(skin: skin, LipColors(upper: violet, lower: violet)).color == .bluer)
    }

    @Test func missingLipsAreNotGuessed() throws {
        let p = try profiler.profile(ToneProfileInput(skin: skin))
        #expect(p.lips == nil)
        #expect(p.caveats.contains(.lipsNotMeasured))
    }
}
