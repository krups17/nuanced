import FaceScan
import Foundation
import Testing
import ToneProfile
@testable import Palette

/// Each season's palette, personalised for fair, medium, deep and ultra deep skin.
struct SeasonPaletteTests {
    let planner = DrapingPlanner()
    var config: PaletteConfiguration { planner.configuration }
    var data: SeasonData { config.seasons }

    func palettes(lightness: Double, family: Family = .neutral) throws -> [Season: PersonalPalette] {
        let profile = try Fixtures.profile(family, lightness: lightness)
        return Dictionary(uniqueKeysWithValues: Season.allCases.map { ($0, planner.palette(for: $0, profile: profile)) })
    }

    func mean(_ values: [Double]) -> Double { values.reduce(0, +) / Double(max(values.count, 1)) }

    @Test(arguments: Fixtures.depths.map(\.lightness))
    func eachPaletteMatchesItsSeasonsTemperature(lightness: Double) throws {
        for (season, palette) in try palettes(lightness: lightness) {
            let t = data.definition(season).temperature
            #expect(palette.season == season)
            for slot in config.hueSlots {
                guard let color = palette.mainColors.first(where: { $0.id == "main.\(slot.id)" }) else {
                    Issue.record("\(season) has no \(slot.id)")
                    continue
                }
                // Signed hue offset from the slot's neutral hue, toward its warm pole positive.
                var offset = color.lab.hueDegrees - slot.hues.neutral
                if offset > 180 { offset -= 360 }
                if offset < -180 { offset += 360 }
                var warmward = slot.hues.warm - slot.hues.neutral
                if warmward > 180 { warmward -= 360 }
                if warmward < -180 { warmward += 360 }
                let expected = slot.hues.hue(temperature: t, olive: false)
                guard hueDistance(expected, slot.hues.neutral) >= 2, color.lab.chroma >= 8 else { continue }
                #expect(offset * warmward * t > 0, "\(season) \(color.name) leans the wrong way (hue \(color.lab.hueDegrees))")
                #expect(hueDistance(color.lab.hueDegrees, expected) <= 3, "\(season) \(color.name)")
            }
        }
    }

    @Test(arguments: Fixtures.depths.map(\.lightness))
    func lightSeasonsAreLighterAndBrightSeasonsBrighterAtEveryDepth(lightness: Double) throws {
        let p = try palettes(lightness: lightness)
        func meanL(_ seasons: [Season]) -> Double { mean(seasons.flatMap { p[$0]!.mainColors.map(\.lab.l) }) }
        func meanC(_ seasons: [Season]) -> Double { mean(seasons.flatMap { p[$0]!.mainColors.map(\.lab.chroma) }) }
        let byValue = Season.allCases.sorted { data.definition($0).value < data.definition($1).value }
        let light = byValue.filter { data.definition($0).value <= -0.5 }, deep = byValue.filter { data.definition($0).value >= 0.5 }
        let middle = byValue.filter { abs(data.definition($0).value) < 0.5 }
        #expect(meanL(light) > meanL(middle) && meanL(middle) > meanL(deep), "L* \(lightness): \(meanL(light)) \(meanL(middle)) \(meanL(deep))")
        for a in Season.allCases {
            for b in Season.allCases where data.definition(a).value - data.definition(b).value >= 1 {
                #expect(meanL([a]) < meanL([b]), "\(a) should be deeper than \(b) at L* \(lightness)")
            }
        }
        let bright = Season.allCases.filter { data.definition($0).chroma >= 0.5 }
        let soft = Season.allCases.filter { data.definition($0).chroma <= -0.5 }
        #expect(meanC(bright) > meanC(soft) * 1.3, "L* \(lightness): bright \(meanC(bright)) soft \(meanC(soft))")
        for a in Season.allCases {
            for b in Season.allCases where data.definition(a).chroma - data.definition(b).chroma >= 1 {
                #expect(meanC([a]) > meanC([b]), "\(a) should be brighter than \(b) at L* \(lightness)")
            }
        }
    }

    @Test func aSeasonIsPersonalisedForDepthButKeepsItsCharacter() throws {
        let fair = try palettes(lightness: 83), ultra = try palettes(lightness: 22)
        for season in Season.allCases {
            let f = mean(fair[season]!.mainColors.map(\.lab.l)), u = mean(ultra[season]!.mainColors.map(\.lab.l))
            #expect(u < f, "\(season) moves toward deeper skin")
            #expect(f - u < 20, "\(season) stays \(season.name): \(f) vs \(u)")
        }
        // A light season on ultra deep skin is still lighter than a deep season on fair skin.
        #expect(mean(ultra[.lightSpring]!.mainColors.map(\.lab.l)) > mean(fair[.deepWinter]!.mainColors.map(\.lab.l)))
    }

    @Test(arguments: Fixtures.depths.map(\.lightness))
    func avoidColoursAreFarFromTheMainColours(lightness: Double) throws {
        for family in Fixtures.families {
            for (season, palette) in try palettes(lightness: lightness, family: family) {
                #expect(palette.avoid.count >= 2, "\(season) \(family): \(palette.avoid.map(\.name))")
                for a in palette.avoid {
                    for m in palette.mainColors {
                        let hueApart = hueDistance(a.lab.hueDegrees, m.lab.hueDegrees) >= config.avoidMinHueSeparation - 1
                            && min(a.lab.chroma, m.lab.chroma) >= 3
                        let chromaApart = abs(a.lab.chroma - m.lab.chroma) >= config.avoidMinChromaSeparation - 1
                        #expect(hueApart || chromaApart, "\(season) \(family) L* \(lightness): avoid \(a.name) vs \(m.name)")
                    }
                    #expect(!palette.mainColors.contains { $0.name == a.name })
                }
            }
        }
    }

    /// No pale-skin assumptions: black and white are offered, never ruled out, at every depth.
    @Test(arguments: Fixtures.depths.map(\.lightness))
    func deepSkinGetsWhiteBlackJewelAndEarthTones(lightness: Double) throws {
        for (season, palette) in try palettes(lightness: lightness) {
            for a in palette.avoid {
                #expect(!(a.lab.chroma < 6 && (a.lab.l > 90 || a.lab.l < 14)), "\(season) avoids \(a.name)")
            }
            if data.definition(season).contrast == .high {
                #expect(palette.neutrals.contains { $0.lab.l >= 90 }, "\(season) at L* \(lightness) offers white")
                #expect(palette.neutrals.contains { $0.lab.l <= 15 }, "\(season) at L* \(lightness) offers near-black")
            }
            let wardrobe = palette.mainColors + palette.accents + palette.neutrals
            // Soft seasons get softened jewels, so the bar is a rich colour rather than a vivid one.
            #expect(wardrobe.contains { $0.lab.chroma >= 25 && $0.lab.l <= 50 && !(40...100).contains($0.lab.hueDegrees) },
                    "\(season) at L* \(lightness) has a jewel tone")
            #expect(wardrobe.contains { (15...100).contains($0.lab.hueDegrees) && (10...50).contains($0.lab.chroma) && $0.lab.l <= 65 },
                    "\(season) at L* \(lightness) has an earth tone")
        }
    }

    @Test func theDeepEndHasAsMuchVarietyAsTheFairEnd() throws {
        let fair = try palettes(lightness: 83), ultra = try palettes(lightness: 22)
        func sectors(_ p: PersonalPalette) -> Int {
            Set((p.mainColors + p.accents).filter { $0.lab.chroma >= 10 }.map { Int($0.lab.hueDegrees / 30) }).count
        }
        func spread(_ p: PersonalPalette) -> Double {
            let colours = p.mainColors + p.accents
            var total = 0.0, n = 0.0
            for (i, a) in colours.enumerated() { for b in colours.dropFirst(i + 1) { total += deltaE2000(a.lab, b.lab); n += 1 } }
            return total / n
        }
        for season in Season.allCases {
            #expect(sectors(ultra[season]!) >= sectors(fair[season]!) - 1, "\(season) hue variety")
            #expect(spread(ultra[season]!) >= spread(fair[season]!) * 0.8, "\(season): \(spread(ultra[season]!)) vs \(spread(fair[season]!))")
            #expect(Set(ultra[season]!.mainColors.map(\.name)).count == 8)
        }
    }

    @Test(arguments: Fixtures.depths.map(\.lightness))
    func oliveGetsItsOwnPaletteInWarmSeasons(lightness: Double) throws {
        let olive = try Fixtures.profile(.olive, lightness: lightness)
        let warm = try Fixtures.profile(.neutralWarm, lightness: lightness)
        for season in Season.allCases where data.definition(season).temperature > 0 {
            let o = planner.palette(for: season, profile: olive), w = planner.palette(for: season, profile: warm)
            #expect(o.mainColors.map(\.hex) != w.mainColors.map(\.hex), "\(season): olive differs")
            for color in o.mainColors + o.accents {
                let h = color.lab.hueDegrees
                let orange = (45...70).contains(h) && color.lab.chroma >= 45
                let bubblegum = (h >= 335 || h <= 10) && color.lab.l >= 65 && color.lab.chroma >= 30
                #expect(!orange && !bubblegum, "\(season) olive at L* \(lightness): \(color.name)")
            }
            #expect(o.avoid.contains { (40...70).contains($0.lab.hueDegrees) && $0.lab.chroma >= 45 }
                    || o.avoid.contains { $0.lab.hueDegrees >= 335 && $0.lab.chroma >= 30 },
                    "\(season) olive avoid: \(o.avoid.map(\.name))")
            #expect(mean(o.mainColors.map(\.lab.chroma)) < mean(w.mainColors.map(\.lab.chroma)), "olive is muted")
        }
    }

    @Test func theMetalFollowsTheSeasonOrTheChoice() throws {
        let profile = try Fixtures.profile(.neutral, lightness: 30)
        for season in Season.allCases {
            let palette = planner.palette(for: season, profile: profile)
            let t = data.definition(season).temperature
            #expect(t > 0 ? palette.bestMetal.family == .warm || palette.bestMetal.family == .olive : palette.bestMetal.family == .cool,
                    "\(season): \(palette.bestMetal.name)")
            #expect(palette.metalNote.hasSuffix(".") && !palette.metalNote.dropLast().contains(". "))
            #expect(palette.tagline == data.definition(season).tagline)
        }
        // Rose gold alone leaves a balanced photo exactly between warm and cool seasons, so there's no
        // palette yet; with a warm-or-cool pick there is, and the chosen metal leads it.
        let roseGold = DrapeChoice(roundID: "metals", chosenColorID: "metal.roseGold")
        #expect(planner.palette(for: profile, choices: [roseGold]) == nil)
        let chosen = try #require(planner.palette(for: profile, choices: [roseGold, DrapeChoice(roundID: "undertone", chosenColorID: "undertone.cool")]))
        #expect(chosen.bestMetal.id == "metal.roseGold" && chosen.metalNote.hasPrefix("You chose rose gold"))
    }

    /// The metal at the reveal is exactly the swatch they tapped in the metals round (id, name, hex and
    /// colour), whatever season the rounds then decide, including with a confirmed depth.
    @Test(arguments: Fixtures.matrix)
    func theChosenMetalIsTheSwatchTheyTapped(_ c: Fixtures.Case) throws {
        let profile = try Fixtures.profile(c.family, lightness: c.lightness)
        for confirmed: PersonalColorProfile.DepthLevel? in [nil, .fair, .ultraDeep] {
            let metals = try #require(planner.nextRound(for: profile, confirmedDepth: confirmed, choices: []))
            #expect(metals.id == "metals")
            for option in metals.options {
                for chroma in ["chroma.soft", "chroma.bright"] {
                    var session = Session(planner, profile: profile, confirmedDepth: confirmed)
                    _ = session.run { round in
                        switch round.id {
                        case "metals": option
                        case "chroma": round.options.first { $0.color.id == chroma }
                        default: round.options.last
                        }
                    }
                    let palette = try #require(planner.palette(for: profile, confirmedDepth: confirmed, choices: session.choices))
                    #expect(palette.bestMetal == option.color,
                            "\(c) \(String(describing: confirmed)): tapped \(option.color.name) \(option.color.hex), shown \(palette.bestMetal.name) \(palette.bestMetal.hex)")
                    #expect(palette.metalNote.hasPrefix("You chose \(option.color.name) "), "\(palette.metalNote)")
                }
            }
        }
    }

    /// The review's case: a cool photo at L* 83 taps yellow gold, then warm, medium and soft.
    @Test func yellowGoldStaysYellowGold() throws {
        let profile = try Fixtures.profile(.cool, lightness: 83)
        let gold = try #require(planner.plan(for: profile).metals.options.first { $0.color.id == "metal.gold" }).color
        #expect(gold.name == "yellow gold" && gold.hex == "#D4AF37")
        var choices = [
            DrapeChoice(roundID: "metals", chosenColorID: gold.id),
            DrapeChoice(roundID: "undertone", chosenColorID: "undertone.warm"),
            DrapeChoice(roundID: "depth", chosenColorID: "depth.medium"),
            DrapeChoice(roundID: "chroma", chosenColorID: "chroma.soft"),
        ]
        if let faceOff = planner.nextRound(for: profile, choices: choices) {
            let pick = faceOff.options.first { $0.color.id.hasPrefix("faceoff.softAutumn.") } ?? faceOff.options[0]
            choices.append(DrapeChoice(roundID: "faceoff", chosenColorID: pick.color.id))
        }
        let palette = try #require(planner.palette(for: profile, choices: choices))
        #expect(palette.bestMetal.name == "yellow gold" && palette.bestMetal.hex == "#D4AF37", "\(palette.season): \(palette.bestMetal)")
        #expect(palette.metalNote.hasPrefix("You chose yellow gold"))
    }

    @Test func makeupFamiliesFollowTheSkin() throws {
        let fair = try Fixtures.profile(.neutral, lightness: 83), ultra = try Fixtures.profile(.neutral, lightness: 22)
        let f = planner.palette(for: .warmAutumn, profile: fair), u = planner.palette(for: .warmAutumn, profile: ultra)
        #expect(f.lipFamilies.count == 4 && f.blushFamilies.count == 3)
        #expect(mean(u.blushFamilies.map(\.lab.l)) < mean(f.blushFamilies.map(\.lab.l)))
        #expect(mean(u.blushFamilies.map(\.lab.chroma)) > mean(f.blushFamilies.map(\.lab.chroma)), "more pigment to show on deep skin")
        #expect(mean(u.lipFamilies.map(\.lab.l)) < mean(f.lipFamilies.map(\.lab.l)))
    }
}
