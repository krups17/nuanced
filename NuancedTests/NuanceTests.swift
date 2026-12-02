import Foundation
import Testing
@testable import Nuanced

struct NuanceTests {
    private func json(_ nuance: Nuance) throws -> [String: String] {
        let object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(nuance))
        return try #require(object as? [String: String])
    }

    /// The shape the Recs request (and the `recommend` function) expects: plain strings, absent when nil.
    @Test func encodesLikeTheRecsRequest() throws {
        #expect(try json(Nuance(kind: .twoToneLips, area: .lips, source: .scan))
            == ["kind": "twoToneLips", "area": "lips", "source": "scan"])
        #expect(try json(Nuance(kind: .dryness, area: .underEye, severity: .subtle, source: .user))
            == ["kind": "dryness", "area": "underEye", "severity": "subtle", "source": "user"])
        #expect(try json(Nuance(kind: .other, source: .user, detail: "Blush disappears on me"))
            == ["kind": "other", "source": "user", "detail": "Blush disappears on me"])
    }

    @Test func decodesWhatItEncodes() throws {
        let nuance = Nuance(kind: .other, area: .forehead, severity: .moderate, source: .user, detail: "Gets shiny")
        #expect(try JSONDecoder().decode(Nuance.self, from: JSONEncoder().encode(nuance)) == nuance)
    }

    @Test func unknownKindsRoundTrip() throws {
        let data = Data(#"{"kind":"somethingNew","area":"temple","source":"scan"}"#.utf8)
        let nuance = try JSONDecoder().decode(Nuance.self, from: data)
        #expect(nuance.kind.rawValue == "somethingNew")
        #expect(nuance.area?.rawValue == "temple")
        #expect(try json(nuance) == ["kind": "somethingNew", "area": "temple", "source": "scan"])
    }

    /// The server rejects detail on known kinds and outside 1–80 characters, so it's never sent that way.
    @Test func detailOnlyOnOtherAndWithinLimits() {
        #expect(Nuance(kind: .dryness, source: .user, detail: "dry").detail == nil)
        #expect(Nuance(kind: .other, source: .user, detail: "   ").detail == nil)
        #expect(Nuance(kind: .other, source: .user, detail: "  shiny  ").detail == "shiny")
        let long = String(repeating: "a", count: 120)
        #expect(Nuance(kind: .other, source: .user, detail: long).detail?.count == Nuance.maxDetailLength)
    }

    @Test func identityIgnoresSource() {
        let seen = Nuance(kind: .twoToneLips, area: .lips, source: .scan)
        let told = Nuance(kind: .twoToneLips, area: .lips, source: .user)
        #expect(seen.identity == told.identity)
        #expect(seen.identity != Nuance(kind: .twoToneLips, source: .user).identity)
    }
}

struct NuanceCatalogTests {
    private var everything: [NuanceOption] { JourneyState.allOptions }

    @Test func optionIdsAreUnique() {
        #expect(Set(everything.map(\.id)).count == everything.count)
    }

    @Test(arguments: FaceArea.allCases)
    func areaOptionsAskAboutThatAreaOnly(area: FaceArea) {
        #expect((2...3).contains(area.options.count))
        for option in area.options {
            #expect(option.nuance.area == area.nuanceArea)
            #expect(option.nuance.source == .user)
        }
    }

    @Test func chipsMapToNuancesAndOtherKeepsTheirWords() {
        for chip in NuanceCatalog.chips {
            #expect(chip.nuance.source == .user)
            if chip.nuance.kind == .other {
                let detail = chip.nuance.detail ?? ""
                #expect((1...Nuance.maxDetailLength).contains(detail.count))
            }
        }
        #expect(NuanceCatalog.chips.contains { $0.nuance.kind == .twoToneLips && $0.nuance.area == .lips })
    }

    /// From docs/research ("Wording: use and avoid"): a nuance is never a flaw, a fix or a diagnosis.
    @Test func wordingAvoidsDeficitAndColourismLanguage() {
        let banned = ["uneven", "problem", "discolo", "flaw", "fix", "correct ", "brighten", "fair", "dusky",
                      "wheatish", "exotic", "normal skin", "anti-age", "universal", "color", "diagnos", "condition"]
        let texts = everything.flatMap { [$0.label, $0.acknowledgement, NuanceCatalog.portraitLine(for: $0.nuance)] }
            + FaceArea.allCases.flatMap { [$0.name, $0.title] }
        for text in texts {
            for word in banned {
                #expect(!text.lowercased().contains(word), "\(text)")
            }
        }
    }

    /// Acknowledgements only promise what Recs' NuanceRules checks; kinds without a rule are just kept.
    @Test func acknowledgementsOnlyPromiseRulesThatExist() {
        let withRules: Set<NuanceKind> = [.fineLines, .dryness, .visiblePores, .textureOrScarring, .underEyeDarkness, .twoToneLips]
        for option in everything {
            if withRules.contains(option.nuance.kind) {
                #expect(option.acknowledgement.hasPrefix("Noted. Recommendations will flag"), "\(option.id)")
            } else {
                #expect(option.acknowledgement == Acknowledgement.kept, "\(option.id)")
            }
        }
    }

    @Test func portraitLinesReadNaturally() {
        #expect(NuanceCatalog.portraitLine(for: Nuance(kind: .twoToneLips, area: .lips, source: .scan)) == "Two-tone lips: the top lip is deeper")
        #expect(NuanceCatalog.portraitLine(for: Nuance(kind: .dryness, area: .cheeks, source: .user)) == "Dryness on the cheeks")
        #expect(NuanceCatalog.portraitLine(for: Nuance(kind: .other, source: .user, detail: "Blush disappears on me")) == "Blush disappears on me")
        #expect(NuanceCatalog.portraitLine(for: Nuance(kind: "newKind", source: .user)) == "Something else")
    }
}
