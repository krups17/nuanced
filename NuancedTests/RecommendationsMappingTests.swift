import Foundation
import Recs
import Testing
import ToneProfile
@testable import Nuanced

/// The one mapping from the app's profile to what the Recs matcher reads.
@MainActor
struct RecommendationsMappingTests {
    static let date = Date(timeIntervalSince1970: 1_800_000_000)

    /// A saved profile from a real scan: portrait-1 is deep skin, portrait-6 fair skin.
    static func profile(
        _ sample: String = "portrait-1", nuances: [Nuanced.Nuance] = [], depth: DepthConfirmation? = nil,
        undertoneAgreed: Bool? = nil
    ) throws -> PersonalProfile {
        let result = try Samples.result(sample)
        let scan = ScanRecord(date: date, result: result, colourProfile: try ToneProfiler().profile(result))
        var profile = PersonalProfile(now: date, scan: scan)
        profile.nuances = nuances.map { SavedNuance(nuance: $0, addedAt: date) }
        profile.confirmedDepth = depth
        profile.undertoneAgreed = undertoneAgreed
        return profile
    }

    @Test func everyNuanceTheAppOffersMapsFieldForField() {
        for option in JourneyState.allOptions {
            let app = option.nuance
            let recs = Recs.Nuance(app)
            #expect(recs.kind.rawValue == app.kind.rawValue, "\(option.id)")
            #expect(recs.kind.isKnown, "\(option.id) is a kind Recs has no rules or research for")
            #expect(recs.area?.rawValue == app.area?.rawValue, "\(option.id)")
            #expect(recs.severity == nil && app.severity == nil, "\(option.id)")
            #expect(recs.source == .user, "\(option.id)")
            #expect(recs.detail == app.detail, "\(option.id)")
            #expect(Nuanced.Nuance(recs) == app, "\(option.id) round trip")
        }
    }

    @Test func severitySourceAndValuesNeitherSideKnowsSurvive() {
        let seen = Nuanced.Nuance(kind: .dryness, area: .underEye, severity: .pronounced, source: .scan)
        let mapped = Recs.Nuance(seen)
        #expect(mapped == Recs.Nuance(kind: .dryness, area: .underEye, severity: .pronounced, source: .scan))
        #expect(Nuanced.Nuance(mapped) == seen)

        let future = Nuanced.Nuance(kind: "somethingNew", area: "temple", source: .user)
        #expect(Recs.Nuance(future).kind.rawValue == "somethingNew")
        #expect(Recs.Nuance(future).area?.rawValue == "temple")
        #expect(Nuanced.Nuance(Recs.Nuance(future)) == future)
    }

    @Test func theirOwnWordsTravelOnlyOnOther() {
        let words = Nuanced.Nuance(kind: .other, source: .user, detail: "Blush disappears on me")
        #expect(Recs.Nuance(words).detail == "Blush disappears on me")
        #expect(Recs.Nuance(Nuanced.Nuance(kind: .dryness, source: .user, detail: "dry")).detail == nil)
    }

    @Test func matchesTheLatestScanWithTheirSavedNuances() throws {
        let nuances: [Nuanced.Nuance] = [
            Nuanced.Nuance(kind: .underEyeDarkness, area: .underEye, source: .user),
            Nuanced.Nuance(kind: .other, source: .user, detail: "Blush disappears on me"),
        ]
        let profile = try Self.profile(nuances: nuances)
        let colour = try #require(profile.latest.colourProfile)
        let person = try #require(MatchProfile(profile))
        #expect(person.skin == colour.skin)
        #expect(person.depth == colour.depth.level)
        #expect(!person.depthConfirmed)
        #expect(person.undertone == (colour.undertone.isStated ? colour.undertone.family : nil))
        #expect(person.lips == colour.lips.map { MatchProfile.Lips(upper: $0.upper, lower: $0.lower) })
        // Exactly what they saved: portrait-1 reads as two-tone, but they didn't keep it.
        #expect(colour.lips?.isTwoTone == true)
        #expect(person.nuances == nuances.map(Recs.Nuance.init))
    }

    @Test func aConfirmedDepthIsTheirs() throws {
        let profile = try Self.profile("portrait-6", depth: DepthConfirmation(choice: .deeper, level: .medium))
        let person = try #require(MatchProfile(profile))
        #expect(person.depth == .medium)
        #expect(person.depthConfirmed)
    }

    @Test func noColourReadingMeansNothingToMatch() throws {
        var profile = try Self.profile()
        profile.latest.colourProfile = nil
        #expect(MatchProfile(profile) == nil)
    }

    @Test func anUndertoneTheySaidIsntTheirsIsNotUsed() throws {
        let agreed = try #require(MatchProfile(try Self.profile(undertoneAgreed: true)))
        let photo = try #require(try Self.profile().latest.colourProfile)
        #expect(agreed.undertone == (photo.undertone.isStated ? photo.undertone.family : nil))

        let disagreed = try #require(MatchProfile(try Self.profile(undertoneAgreed: false)))
        #expect(disagreed.undertone == nil)
    }

    /// The journey promises a declined two-tone reading "won't count", and the profile lets them remove it.
    @Test func twoToneLipsCountOnlyWhenTheyKeptIt() throws {
        var declined = try Self.profile()
        declined.latest.colourProfile?.lips?.isTwoTone = true
        #expect(try #require(MatchProfile(declined)).hasTwoToneLips == false)

        var kept = try Self.profile(nuances: [Nuanced.Nuance(kind: .twoToneLips, area: .lips, source: .scan)])
        kept.latest.colourProfile?.lips?.isTwoTone = true
        let person = try #require(MatchProfile(kept))
        #expect(person.nuances.filter { $0.kind == .twoToneLips }.count == 1)
    }
}
