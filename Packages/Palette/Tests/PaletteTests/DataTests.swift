import FaceScan
import Foundation
import Testing
import ToneProfile
@testable import Palette

/// The season data loader, the configuration, determinism and encoding.
struct DataTests {
    let planner = DrapingPlanner()

    @Test func theBundledSeasonDataIsValidAndMarkedProvisional() throws {
        let data = SeasonData.bundled
        try data.validate()
        #expect(data.status == "provisional")
        #expect(data.seasons.count == 12)
        #expect(Season.allCases.count == 12 && Set(Season.allCases.map(\.name)).count == 12)
        #expect(Season.allCases.filter { $0.family == .autumn } == [.softAutumn, .warmAutumn, .deepAutumn])
        #expect(Season.deepWinter.name == "Deep Winter" && Season.softSummer.name == "Soft Summer")
        // Every season is a distinct point.
        let points = data.seasons.map { "\($0.temperature),\($0.value),\($0.chroma)" }
        #expect(Set(points).count == 12)
    }

    @Test func invalidSeasonDataIsRejected() throws {
        let valid = try JSONEncoder().encode(SeasonData.bundled)
        #expect(try SeasonData(json: valid) == SeasonData.bundled)

        var missing = SeasonData.bundled
        missing.seasons.removeLast()
        #expect(throws: PaletteDataError.self) { try SeasonData(json: JSONEncoder().encode(missing)) }

        var duplicate = SeasonData.bundled
        duplicate.seasons[1] = duplicate.seasons[0]
        #expect(throws: PaletteDataError.self) { try duplicate.validate() }

        var outOfRange = SeasonData.bundled
        outOfRange.seasons[0].value = 2
        #expect(throws: PaletteDataError.self) { try outOfRange.validate() }

        var badHex = SeasonData.bundled
        badHex.seasons[0].colours = SeasonColours(
            referenceDepth: 54, neutrals: [NamedSwatch(name: "ink", hex: "#12")], mainColors: [NamedSwatch(name: "x", hex: "#123456")],
            accents: [NamedSwatch(name: "y", hex: "#123456")], avoid: [NamedSwatch(name: "z", hex: "#123456")],
            lipFamilies: [NamedSwatch(name: "l", hex: "#123456")], blushFamilies: [NamedSwatch(name: "b", hex: "#123456")]
        )
        #expect(throws: PaletteDataError.self) { try badHex.validate() }

        var badDecision = SeasonData.bundled
        badDecision.decision.lightValueCentre = 20
        #expect(throws: PaletteDataError.self) { try badDecision.validate() }
    }

    /// The design spec can give a season's colours one by one; they're used as given, moved in L* for
    /// the person's depth.
    @Test func explicitSeasonColoursAreUsedAndPersonalised() throws {
        var data = SeasonData.bundled
        let swatches = { (names: [String], hexes: [String]) in zip(names, hexes).map { NamedSwatch(name: $0, hex: $1) } }
        let index = try #require(data.seasons.firstIndex { $0.season == .softAutumn })
        data.seasons[index].colours = SeasonColours(
            referenceDepth: 54,
            neutrals: swatches(["warm stone", "deep moss"], ["#B5A58E", "#4A4A30"]),
            mainColors: swatches(["sage leaf", "muted brick", "soft teal"], ["#8E9C78", "#9C5A48", "#5E8A86"]),
            accents: swatches(["old gold"], ["#B8963E"]),
            avoid: swatches(["electric blue", "hot fuchsia"], ["#1E6BF0", "#E0218A"]),
            lipFamilies: swatches(["rosewood"], ["#8A5050"]),
            blushFamilies: swatches(["terracotta"], ["#B86848"])
        )
        var config = PaletteConfiguration()
        config.seasons = data
        let custom = DrapingPlanner(configuration: config)
        let medium = custom.palette(for: .softAutumn, profile: try Fixtures.profile(.neutralWarm, lightness: 60))
        let ultra = custom.palette(for: .softAutumn, profile: try Fixtures.profile(.neutralWarm, lightness: 22))
        #expect(medium.mainColors.map(\.name) == ["sage leaf", "muted brick", "soft teal"])
        #expect(medium.avoid.map(\.name) == ["electric blue", "hot fuchsia"])
        #expect(zip(ultra.mainColors, medium.mainColors).allSatisfy { $0.lab.l < $1.lab.l }, "deeper skin, deeper swatches")
        for color in ultra.allColours { #expect(LabColor(hex: color.hex) == color.lab) }
        // Other seasons are still computed.
        #expect(custom.palette(for: .coolWinter, profile: try Fixtures.profile(.cool, lightness: 22)).mainColors.count == 8)
    }

    @Test func configurationRoundTripsAndFallsBackToDefaults() throws {
        let config = PaletteConfiguration()
        let decoded = try JSONDecoder().decode(PaletteConfiguration.self, from: JSONEncoder().encode(config))
        #expect(decoded == config)
        #expect(try JSONDecoder().decode(PaletteConfiguration.self, from: Data("{}".utf8)) == config)
        let partial = try JSONDecoder().decode(PaletteConfiguration.self, from: Data(#"{"chromaResponse": 0.5}"#.utf8))
        #expect(partial.chromaResponse == 0.5 && partial.hueSlots == config.hueSlots && partial.seasons == config.seasons)
    }

    @Test(arguments: [Family.olive, .cool, .neutralWarm])
    func everythingIsDeterministic(family: Family) throws {
        let profile = try Fixtures.profile(family, lightness: 35)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        #expect(try encoder.encode(planner.plan(for: profile)) == encoder.encode(DrapingPlanner().plan(for: profile)))
        var first = Session(planner, profile: profile), second = Session(DrapingPlanner(), profile: profile)
        let a = first.run { $0.options.last! }, b = second.run { $0.options.last! }
        #expect(a == b && first.shown == second.shown)
        #expect(planner.palette(for: .deepAutumn, profile: profile) == planner.palette(for: .deepAutumn, profile: profile))
    }

    @Test func plansVerdictsPalettesAndAgreementsRoundTripThroughJSON() throws {
        let profile = try Fixtures.profile(.neutralCool, lightness: 45)
        let plan = planner.plan(for: profile)
        #expect(try JSONDecoder().decode(DrapingPlan.self, from: JSONEncoder().encode(plan)) == plan)
        var session = Session(planner, profile: profile)
        let verdict = try #require(session.run { $0.options[0] })
        #expect(try JSONDecoder().decode(SeasonVerdict.self, from: JSONEncoder().encode(verdict)) == verdict)
        let palette = planner.palette(for: verdict.season, profile: profile)
        #expect(try JSONDecoder().decode(PersonalPalette.self, from: JSONEncoder().encode(palette)) == palette)
        let agreement = planner.agreement(of: session.choices, with: plan)
        #expect(try JSONDecoder().decode(DrapeAgreement.self, from: JSONEncoder().encode(agreement)) == agreement)
        let round = try #require(session.shown.last)
        #expect(try JSONDecoder().decode(DrapeRound.self, from: JSONEncoder().encode(round)) == round)
        #expect(try JSONDecoder().decode([DrapeChoice].self, from: JSONEncoder().encode(session.choices)) == session.choices)
    }

    /// Sharma, Wu & Dalal (2005), test pairs 1, 7 and 17.
    @Test func ciede2000MatchesPublishedValues() {
        let cases: [(LabColor, LabColor, Double)] = [
            (LabColor(l: 50, a: 2.6772, b: -79.7751), LabColor(l: 50, a: 0, b: -82.7485), 2.0425),
            (LabColor(l: 50, a: 0, b: 0), LabColor(l: 50, a: -1, b: 2), 2.3669),
            (LabColor(l: 50, a: 2.5, b: 0), LabColor(l: 73, a: 25, b: -18), 27.1492),
        ]
        for (a, b, expected) in cases {
            #expect(abs(deltaE2000(a, b) - expected) < 1e-4, "\(deltaE2000(a, b)) vs \(expected)")
        }
    }

    @Test func gamutMappingKeepsLightnessAndHue() {
        for h in stride(from: 0.0, to: 360, by: 30) {
            for l in [20.0, 50, 85] {
                let mapped = Gamut.mapped(LCh(l: l, c: 150, h: h))
                #expect(Gamut.contains(mapped.lab))
                #expect(abs(mapped.l - l) < 1e-9 && hueDistance(mapped.h, h) < 1e-6)
                #expect(!Gamut.contains(LCh(l: l, c: mapped.c + 1, h: h).lab))
            }
        }
    }
}
