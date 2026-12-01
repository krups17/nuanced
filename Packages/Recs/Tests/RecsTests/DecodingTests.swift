import FaceScan
import Foundation
import Testing
@testable import Recs

@Suite struct DecodingTests {
    @Test func sampleResponseDecodes() throws {
        let r = RecsSamples.response
        #expect(r.products.count == 3)
        #expect(r.meta.market == .canada && r.meta.category == .lips)
        #expect(r.meta.generatedAt == Date(timeIntervalSince1970: 1_796_148_000))
        #expect(r.meta.nuances.map(\.ref) == ["n1", "n2"])
        #expect(r.meta.nuances[1].kind == .twoToneLips)
        #expect(r.meta.dropped == DroppedSummary(count: 0, reasons: []))

        let lipstick = r.products[0]
        #expect(lipstick.shadeColor.hex == "#8A4B4A")
        #expect(lipstick.formula.consistency == .medium && lipstick.formula.hydration == .hydrating)
        #expect(lipstick.price.amount == 16.99 && lipstick.price.currency == .cad)
        #expect(lipstick.twoToneLips?.upperLip.contains("upper lip") == true)
        #expect(r.nuance(for: lipstick.nuanceNotes[1])?.kind == .twoToneLips)

        let liner = r.products[2]
        #expect(liner.shadeColor.hex == nil && liner.shadeColor.method == .unknown)
        #expect(liner.price.amount == nil)
        #expect(liner.deepSkin.evidence == .noEvidence && liner.wear.oxidation == .unknown)
        #expect(r.products[1].flags.map(\.flag) == [.sheerOnDeepLips, .ashyRisk])
    }

    @Test func fakeClientReturnsTheSample() async throws {
        let response = try await FakeRecommendationClient().recommendations(for: try sampleRequest())
        #expect(response == RecsSamples.response)
    }

    @Test func sampleRequestDecodesAndEncodesTheServerShape() throws {
        let r = try sampleRequest()
        #expect(r.depth == .extraDeep && r.depthConfirmed && r.market == .canada && r.category == .lips)
        #expect(r.budget == .drugstore)
        #expect(r.undertoneScore == 0.3 && r.rednessScore == -0.2 && r.chromaScore == -0.4 && r.contrast == .high)
        #expect(r.skinLab == LabColor(l: 38.2, a: 13.1, b: 19.4))
        #expect(r.hasTwoToneLips)
        #expect(r.nuances[1] == Nuance(kind: .dryness, area: .lips, source: .user))

        // The whole document, nested values included, matches the fixture the server's tests also validate.
        let encoded = try JSONSerialization.jsonObject(with: RecsJSON.encoder().encode(r)) as! NSDictionary
        let original = try JSONSerialization.jsonObject(with: fixtureData("sample-request")) as! NSDictionary
        #expect(encoded.isEqual(to: original as! [AnyHashable: Any]), "\(encoded) vs \(original)")
        #expect(try RecsJSON.decoder().decode(RecRequest.self, from: RecsJSON.encoder().encode(r)) == r)
    }

    @Test func unstatedScoresAreOmittedAndDecodeAsNil() throws {
        var r = try sampleRequest()
        r.undertoneScore = nil
        r.rednessScore = nil
        r.chromaScore = nil
        let encoded = try JSONSerialization.jsonObject(with: RecsJSON.encoder().encode(r)) as! [String: Any]
        #expect(encoded["undertoneScore"] == nil && encoded["rednessScore"] == nil && encoded["chromaScore"] == nil)

        let json = #"{"depth":"light","depthConfirmed":false,"skinLab":{"l":75,"a":9,"b":12},"market":"US","category":"eyes"}"#
        let d = try RecsJSON.decoder().decode(RecRequest.self, from: Data(json.utf8))
        #expect(d.undertoneScore == nil && d.rednessScore == nil && d.chromaScore == nil && !d.depthConfirmed)
        #expect(d.nuances.isEmpty && d.contrast == nil && d.budget == nil && d.upperLipLab == nil)
    }

    @Test func unknownNuanceKindsAndAreasRoundTrip() throws {
        let json = #"{"area":"noseBridge","kind":"freckles","severity":"subtle","source":"user"}"#
        let nuance = try RecsJSON.decoder().decode(Nuance.self, from: Data(json.utf8))
        #expect(nuance.kind.rawValue == "freckles" && !nuance.kind.isKnown)
        #expect(nuance.kind.label == "freckles")
        #expect(nuance.area?.label == "nose bridge")
        #expect(String(decoding: try RecsJSON.encoder().encode(nuance), as: UTF8.self) == json)

        let considered = #"{"ref":"n1","kind":"rosyCheeks","area":null,"severity":null,"detail":null}"#
        let c = try RecsJSON.decoder().decode(ConsideredNuance.self, from: Data(considered.utf8))
        #expect(c.kind.label == "rosy cheeks")
    }

    @Test func otherNuancesCarryTheirOwnWords() throws {
        let json = #"{"kind":"other","detail":"freckles across the nose","source":"user"}"#
        let n = try RecsJSON.decoder().decode(Nuance.self, from: Data(json.utf8))
        #expect(n.kind == .other && n.detail == "freckles across the nose")
    }

    @Test func knownNuanceLabelsAreNeutral() {
        let labels = NuanceKind.known.map(\.label)
        #expect(labels.contains("under-eye darkness"))
        #expect(wordingViolations(labels).isEmpty)
    }

    @Test func newEnumValuesFromANewerServerDecodeAsUnknown() throws {
        var json = String(decoding: try RecsJSON.encoder().encode(RecsSamples.response), as: UTF8.self)
        for (old, new) in [
            (#""finish":"satin""#, #""finish":"velvet""#),
            (#""productType":"lipstick""#, #""productType":"lipOil""#),
            (#""verdict":"great""#, #""verdict":"loveIt""#),
            (#""flag":"ashyRisk""#, #""flag":"goesPatchy""#),
            (#""handling":"suited""#, #""handling":"partly""#),
            (#""currency":"CAD""#, #""currency":"MXN""#),
        ] {
            #expect(json.contains(old), "\(old) is in the sample")
            json = json.replacingOccurrences(of: old, with: new)
        }
        let r = try RecsJSON.decoder().decode(RecResponse.self, from: Data(json.utf8))
        #expect(r.products[0].formula.finish == .unknown)
        #expect(r.products[0].productType == .unknown && r.products[0].productType.category == nil)
        #expect(r.products[0].verdict == .unknown)
        #expect(r.products[1].flags.map(\.flag) == [.sheerOnDeepLips, .unknown])
        #expect(r.products[0].nuanceNotes[0].handling == .unknown)
        #expect(r.products[0].price.currency == .unknown)
        // And the app's own checks still run on it.
        #expect(Reconciler().reconcile(r, for: try sampleRequest()).count == 3)
    }
}
