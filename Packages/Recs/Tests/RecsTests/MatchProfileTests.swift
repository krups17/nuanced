import FaceScan
import Testing
import ToneProfile
@testable import Recs

@Suite struct MatchProfileTests {
    let profiler = ToneProfiler()

    func toneProfile(_ skin: LabColor, lips: LipColors? = nil, issues: [QualityIssue] = [],
                     source: ToneProfileInput.Source = .calibrated) throws -> PersonalColorProfile {
        try profiler.profile(ToneProfileInput(skin: skin, lips: lips, issues: issues, source: source))
    }

    @Test func aStatedUndertoneAndUnconfirmedDepthComeAcross() throws {
        let p = try toneProfile(Skin.deepWarm)
        try #require(p.undertone.isStated)
        let m = MatchProfile(profile: p, confirmedDepth: nil)
        #expect(m.depth == p.depth.level)
        #expect(!m.depthConfirmed)
        #expect(m.undertone == p.undertone.family)
        #expect(m.skin == p.skin)
        #expect(m.lips == nil && m.nuances.isEmpty)
    }

    @Test func oliveIsCarriedAsItsOwnFamily() throws {
        let p = try toneProfile(Skin.deepOlive)
        try #require(p.undertone.family == .olive, "fixture should read olive, got \(p.undertone.family)")
        #expect(MatchProfile(profile: p, confirmedDepth: p.depth.level).undertone == .olive)
    }

    @Test func anUnstatedUndertoneIsNil() throws {
        let p = try toneProfile(Skin.deepWarm, issues: [.colorCast], source: .photo)
        try #require(!p.undertone.isStated)
        let m = MatchProfile(profile: p, confirmedDepth: nil)
        #expect(m.undertone == nil)
    }

    @Test func confirmingTheEstimateKeepsTheSkinAsMeasured() throws {
        let p = try toneProfile(Skin.deepWarm)
        let m = MatchProfile(profile: p, confirmedDepth: p.depth.level)
        #expect(m.depthConfirmed && m.depth == p.depth.level && m.skin == p.skin)
    }

    @Test(arguments: [true, false])
    func confirmingANeighbouringStepMovesTheSkinIntoIt(deeper: Bool) throws {
        let p = try toneProfile(Skin.deepWarm)
        let chosen = try #require(deeper ? p.depth.deeper : p.depth.lighter)
        let m = MatchProfile(profile: p, confirmedDepth: chosen)
        #expect(m.depth == chosen && m.depthConfirmed)
        #expect(deeper ? m.skin.l < p.skin.l : m.skin.l > p.skin.l)
        #expect(m.skin.a == p.skin.a && m.skin.b == p.skin.b, "hue and chroma stay as measured")
        // ToneProfile itself puts the moved skin in the chosen step.
        #expect(try toneProfile(m.skin).depth.level == chosen)
    }

    @Test func theOpenEndedStepsMoveOnlyFromOneSide() {
        let boundaries = ToneProfileConfiguration().depthBoundaries
        #expect(MatchProfile.lightness(20, inside: .ultraDeep, boundaries: boundaries) == 20)
        #expect(MatchProfile.lightness(35, inside: .ultraDeep, boundaries: boundaries) == boundaries.last! - 1)
        #expect(MatchProfile.lightness(95, inside: .veryFair, boundaries: boundaries) == 95)
        #expect(MatchProfile.lightness(80, inside: .veryFair, boundaries: boundaries) == boundaries[0] + 1)
    }

    @Test func lipsComeAcrossAndTwoToneLipsAddTheNuanceOnce() throws {
        let lips = LipColors(upper: LabColor(l: 31, a: 12, b: 10.5), lower: LabColor(l: 43.5, a: 22, b: 11), isTwoTone: true)
        let p = try toneProfile(Skin.extraDeepNeutral, lips: lips)
        try #require(p.lips?.isTwoTone == true)
        let m = MatchProfile(profile: p, confirmedDepth: nil, nuances: [Nuance(kind: .dryness, area: .lips, source: .user)])
        #expect(m.lips == MatchProfile.Lips(upper: lips.upper, lower: lips.lower))
        #expect(m.nuances.map(\.kind) == [.dryness, .twoToneLips])
        #expect(m.hasTwoToneLips)
        let told = MatchProfile(profile: p, confirmedDepth: nil, nuances: [Nuance(kind: .twoToneLips, source: .user)])
        #expect(told.nuances.count == 1 && told.nuances[0].source == .user)
    }

    @Test func neighbouringStepsStopAtTheEnds() {
        #expect(profile(depth: .ultraDeep).deeper == nil)
        #expect(profile(depth: .ultraDeep).lighter == .extraDeep)
        #expect(profile(depth: .veryFair).lighter == nil)
    }
}
