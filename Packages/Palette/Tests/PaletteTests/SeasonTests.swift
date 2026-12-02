import FaceScan
import Foundation
import Testing
import ToneProfile
@testable import Palette

/// The adaptive session and the season verdict. Written against properties of the season data (each
/// season's axes), not its values, so they keep holding when the design spec's data replaces it.
struct SeasonTests {
    let planner = DrapingPlanner()
    var data: SeasonData { planner.configuration.seasons }

    /// Every season, from every family's photo and every depth, deep and ultra deep included.
    @Test(arguments: Fixtures.matrix)
    func everySeasonIsReachableByTheChoices(_ c: Fixtures.Case) throws {
        let profile = try Fixtures.profile(c.family, lightness: c.lightness)
        for season in Season.allCases {
            var picker = SeasonPicker(season, data: data)
            var session = Session(planner, profile: profile)
            let verdict = session.run { picker.pick($0) }
            #expect(verdict?.season == season, "\(c): aimed for \(season), got \(String(describing: verdict?.season)) after \(session.shown.map(\.id))")
            #expect(verdict?.basis == .yourChoices)
        }
    }

    @Test(arguments: Fixtures.depths.map(\.lightness))
    func everySeasonIsReachableWithoutAStatedUndertone(lightness: Double) throws {
        let profile = try Fixtures.unstated(lightness: lightness)
        for season in Season.allCases {
            var picker = SeasonPicker(season, data: data)
            var session = Session(planner, profile: profile)
            #expect(session.run { picker.pick($0) }?.season == season)
        }
    }

    /// Every pattern of picks (warm or cool, metal, light or deep, soft or bright, either face-off side):
    /// deep skin lands across the twelve, not in the deep seasons.
    @Test(arguments: Fixtures.families)
    func deepSkinReachesManySeasonsAcrossChoicePatterns(family: Family) throws {
        for lightness in [50.0, 22] {
            let profile = try Fixtures.profile(family, lightness: lightness)
            var reached: [Season: Int] = [:]
            var total = 0
            let metals = planner.plan(for: profile).metals.options.map(\.color.id)
            for metal in metals {
                for undertone in ["cool", "neutral", "warm", "olive"] {
                    for depth in ["light", "medium", "deep"] {
                        for chroma in ["soft", "medium", "bright"] {
                            for faceOffSide in [0, 1] {
                                var choices = [
                                    DrapeChoice(roundID: "metals", chosenColorID: metal),
                                    DrapeChoice(roundID: "undertone", chosenColorID: "undertone.\(undertone)"),
                                    DrapeChoice(roundID: "depth", chosenColorID: "depth.\(depth)"),
                                    DrapeChoice(roundID: "chroma", chosenColorID: "chroma.\(chroma)"),
                                ]
                                if let faceOff = planner.nextRound(for: profile, choices: choices) {
                                    #expect(faceOff.id == "faceoff")
                                    let seasons = faceOff.options.map { $0.color.id.split(separator: ".")[1] }
                                    let side = Array(NSOrderedSet(array: seasons.map(String.init))) as! [String]
                                    let pick = faceOff.options.first { $0.color.id.hasPrefix("faceoff.\(side[min(faceOffSide, side.count - 1)]).") }!
                                    choices.append(DrapeChoice(roundID: "faceoff", chosenColorID: pick.color.id))
                                }
                                reached[try #require(planner.verdict(for: profile, choices: choices)).season, default: 0] += 1
                                total += 1
                            }
                        }
                    }
                }
            }
            let context = "\(family) at L* \(lightness): \(reached.sorted { $0.value > $1.value }.map { "\($0.key.rawValue) \($0.value)" })"
            #expect(Set(reached.keys) == Set(Season.allCases), "\(context)")
            let deepShare = Double((reached[.deepAutumn] ?? 0) + (reached[.deepWinter] ?? 0)) / Double(total)
            #expect(deepShare < 0.35, "\(context)")
        }
    }

    @Test(arguments: Fixtures.families)
    func thePhotoAloneNeverSendsDeepSkinToADeepSeason(family: Family) throws {
        for lightness in [50.0, 22] {
            for hair: Double? in [20, 60, nil] {
                let profile = try Fixtures.profile(family, lightness: lightness, hair: hair)
                let season = planner.predictedSeason(for: profile)?.season
                #expect(season != .deepAutumn && season != .deepWinter, "\(family) L* \(lightness) hair \(String(describing: hair)): \(String(describing: season))")
            }
        }
    }

    @Test func choicesOutrankThePhoto() throws {
        let profile = try Fixtures.profile(.warm, lightness: 30)
        let choices = [
            DrapeChoice(roundID: "metals", chosenColorID: "metal.silver"),
            DrapeChoice(roundID: "undertone", chosenColorID: "undertone.cool"),
            DrapeChoice(roundID: "depth", chosenColorID: "depth.light"),
            DrapeChoice(roundID: "chroma", chosenColorID: "chroma.soft"),
        ]
        let verdict = try #require(planner.verdict(for: profile, choices: choices))
        #expect(verdict.season == .lightSummer || verdict.season == .softSummer || verdict.season == .coolSummer, "\(verdict.season)")
        #expect(verdict.season.family == .summer)
        #expect(verdict.basis == .yourChoices)
        #expect(verdict.reasons.first?.contains("your eyes win") == true, "the contradiction comes first: \(verdict.reasons)")
        #expect(verdict.reasons.first?.hasPrefix("The photo suggested warm colouring") == true, "\(verdict.reasons)")
        let palette = try #require(planner.palette(for: profile, choices: choices))
        #expect(palette.season == verdict.season)
        #expect(palette.headline.hasPrefix("Your own eyes chose"), "\(palette.headline)")
        #expect(palette.bestMetal.id == "metal.silver")
    }

    @Test func thePhotoOnlyBreaksTies() throws {
        // The same picks from a warm and a cool photo: a tie between seasons goes to the photo's side,
        // anything else is the same.
        let warm = try Fixtures.profile(.warm, lightness: 40), cool = try Fixtures.profile(.cool, lightness: 40)
        let choices = [
            DrapeChoice(roundID: "metals", chosenColorID: "metal.roseGold"),
            DrapeChoice(roundID: "undertone", chosenColorID: "undertone.neutral"),
            DrapeChoice(roundID: "depth", chosenColorID: "depth.deep"),
            DrapeChoice(roundID: "chroma", chosenColorID: "chroma.medium"),
        ]
        let w = try #require(planner.verdict(for: warm, choices: choices)), c = try #require(planner.verdict(for: cool, choices: choices))
        #expect(data.definition(w.season).temperature > 0 && data.definition(c.season).temperature < 0, "\(w.season) \(c.season)")
        // Picks that sit clearly nearest one season give that season whatever the photo.
        let clear = [
            DrapeChoice(roundID: "metals", chosenColorID: "metal.roseGold"),
            DrapeChoice(roundID: "undertone", chosenColorID: "undertone.warm"),
            DrapeChoice(roundID: "depth", chosenColorID: "depth.medium"),
            DrapeChoice(roundID: "chroma", chosenColorID: "chroma.bright"),
        ]
        let fromWarm = try #require(planner.verdict(for: warm, choices: clear)), fromCool = try #require(planner.verdict(for: cool, choices: clear))
        #expect(fromWarm.season == fromCool.season && fromWarm.season == .brightSpring, "\(fromWarm.season) \(fromCool.season)")
        #expect(planner.nextRound(for: cool, choices: clear) == nil, "clear enough that no face-off is needed")
    }

    @Test func theSessionRunsMetalsThenTheThreeComparisonsThenAFaceOff() throws {
        let profile = try Fixtures.profile(.neutral, lightness: 22)
        var session = Session(planner, profile: profile)
        let verdict = try #require(session.run { $0.options[0] })
        let ids = session.shown.map(\.id)
        #expect(Array(ids.prefix(4)) == ["metals", "undertone", "depth", "chroma"])
        #expect(ids.count <= 5)
        #expect(planner.nextRound(for: profile, choices: session.choices) == nil, "nil once decided")
        if ids.count == 5 {
            let faceOff = session.shown[4]
            #expect(faceOff.id == "faceoff" && faceOff.dimension == .faceOff)
            #expect((2...4).contains(faceOff.options.count))
            let seasons = Set(faceOff.options.compactMap { Season(rawValue: String($0.color.id.split(separator: ".")[1])) })
            #expect(seasons.count == 2)
            #expect(seasons.contains(verdict.season) && verdict.runnerUp.map(seasons.contains) == true)
        }
        // The opener is shown by the caller and never comes back from nextRound.
        #expect(planner.nextRound(for: profile, choices: [])?.id == "metals")
    }

    @Test func aFaceOffPickDecidesOutright() throws {
        let profile = try Fixtures.profile(.warm, lightness: 22)
        let base = [
            DrapeChoice(roundID: "metals", chosenColorID: "metal.gold"),
            DrapeChoice(roundID: "undertone", chosenColorID: "undertone.warm"),
            DrapeChoice(roundID: "depth", chosenColorID: "depth.medium"),
            DrapeChoice(roundID: "chroma", chosenColorID: "chroma.medium"),
        ]
        let faceOff = try #require(planner.nextRound(for: profile, choices: base))
        let sides = Array(Set(faceOff.options.compactMap { Season(rawValue: String($0.color.id.split(separator: ".")[1])) }))
        #expect(sides.count == 2)
        for side in sides {
            let pick = try #require(faceOff.options.first { $0.color.id.hasPrefix("faceoff.\(side.rawValue).") })
            let verdict = try #require(planner.verdict(for: profile, choices: base + [DrapeChoice(roundID: "faceoff", chosenColorID: pick.color.id)]))
            #expect(verdict.season == side)
            #expect(verdict.runnerUp == sides.first { $0 != side }, "the runner-up is the face-off's other season")
            #expect(verdict.reasons.first?.contains("face-off") == true)
            // Before the face-off there's a lower-confidence result, or none when the two sit exactly level.
            let before = planner.verdict(for: profile, choices: base)
            #expect(before.map { verdict.confidence > $0.confidence } ?? true)
        }
        for (i, a) in faceOff.options.enumerated() {
            for b in faceOff.options.dropFirst(i + 1) {
                #expect(deltaE2000(a.color.lab, b.color.lab) >= planner.configuration.minOptionDifference)
            }
        }
    }

    @Test func laterDrapesFollowTheChosenTemperature() throws {
        let profile = try Fixtures.profile(.warm, lightness: 40)
        let warm = try #require(planner.nextRound(for: profile, choices: [
            DrapeChoice(roundID: "metals", chosenColorID: "metal.gold"),
            DrapeChoice(roundID: "undertone", chosenColorID: "undertone.warm"),
        ]))
        let cool = try #require(planner.nextRound(for: profile, choices: [
            DrapeChoice(roundID: "metals", chosenColorID: "metal.silver"),
            DrapeChoice(roundID: "undertone", chosenColorID: "undertone.cool"),
        ]))
        #expect(warm.id == "depth" && cool.id == "depth")
        #expect(warm.options.map(\.color.hex) != cool.options.map(\.color.hex))
        // Predictions still come from the photo, not the picks.
        #expect(warm.options.map(\.predictedFit) == cool.options.map(\.predictedFit))
    }

    @Test func verdictBasisAndConfidence() throws {
        let profile = try Fixtures.profile(.cool, lightness: 60)
        let none = try #require(planner.verdict(for: profile, choices: []))
        let some = try #require(planner.verdict(for: profile, choices: [DrapeChoice(roundID: "undertone", chosenColorID: "undertone.cool")]))
        let all = try #require(planner.verdict(for: profile, choices: [
            DrapeChoice(roundID: "undertone", chosenColorID: "undertone.cool"),
            DrapeChoice(roundID: "depth", chosenColorID: "depth.deep"),
            DrapeChoice(roundID: "chroma", chosenColorID: "chroma.bright"),
        ]))
        #expect(none.basis == .photoEstimate && some.basis == .both && all.basis == .yourChoices)
        #expect(none.confidence <= data.decision.photoOnlyConfidenceCap)
        for v in [none, some, all] {
            #expect((0...1).contains(v.confidence))
            // A runner-up only when one is close (see runnerUpOnlyWhenClose).
            #expect(v.runnerUp != v.season)
            #expect(!v.reasons.isEmpty)
        }
        #expect(none.reasons.contains { $0.contains("estimate only") })
        // Unknown ids are ignored rather than guessed at.
        let junk = planner.verdict(for: profile, choices: [
            DrapeChoice(roundID: "undertone", chosenColorID: "undertone.purple"),
            DrapeChoice(roundID: "nope", chosenColorID: "x"),
        ])
        #expect(junk == none)
    }

    @Test func aLaterChoiceForTheSameRoundReplacesTheEarlierOne() throws {
        let profile = try Fixtures.profile(.neutral, lightness: 40)
        let changed = planner.verdict(for: profile, choices: [
            DrapeChoice(roundID: "undertone", chosenColorID: "undertone.warm"),
            DrapeChoice(roundID: "undertone", chosenColorID: "undertone.cool"),
        ])
        let direct = planner.verdict(for: profile, choices: [DrapeChoice(roundID: "undertone", chosenColorID: "undertone.cool")])
        #expect(direct != nil && changed == direct)
    }

    // MARK: Skipped rounds

    func engine(_ profile: PersonalColorProfile) -> SeasonEngine {
        let config = planner.configuration
        return SeasonEngine(config: config, photo: Traits(profile: profile, confirmedDepth: nil, configuration: config))
    }

    func sides(_ faceOff: DrapeRound) -> [Season] {
        let seasons = faceOff.options.compactMap { Season(rawValue: String($0.color.id.split(separator: ".")[1])) }
        return seasons.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }

    @Test func aSkipAndAPickForTheSameRoundReplaceEachOther() throws {
        let profile = try Fixtures.profile(.cool, lightness: 60)
        let cool = DrapeChoice(roundID: "undertone", chosenColorID: "undertone.cool")
        let skip = DrapeChoice.skipped(roundID: "undertone")
        let photo = try #require(planner.verdict(for: profile, choices: []))
        let picked = try #require(planner.verdict(for: profile, choices: [cool]))
        #expect(photo.basis == .photoEstimate && picked.basis == .both)
        #expect(planner.verdict(for: profile, choices: [cool, skip]) == photo, "a later skip replaces the pick")
        #expect(planner.verdict(for: profile, choices: [skip, cool]) == picked, "a later pick replaces the skip")
        #expect(planner.verdict(for: profile, choices: [cool, .skipped(roundID: "nope")]) == picked, "a skip for an unknown round is ignored")
        #expect(skip.isSkipped && !cool.isSkipped && skip.chosenColorID == DrapeChoice.skippedColorID)
        #expect(planner.nextRound(for: profile, choices: [.skipped(roundID: "metals")])?.id == "undertone", "a skip moves the session on")
    }

    /// Every pick pattern with every set of skipped rounds: a skip answers its round but adds nothing to the
    /// season, a face-off is only due when the person's own picks set all three axes, and the basis is
    /// "your choices" only then.
    @Test(arguments: Fixtures.matrix)
    func aSkippedRoundCountsForNothing(_ c: Fixtures.Case) throws {
        let profile = try Fixtures.profile(c.family, lightness: c.lightness)
        let engine = engine(profile)
        let options: [String: [String]] = [
            "metals": Metal.allCases.map(\.id),
            "undertone": ["cool", "neutral", "warm", "olive"].map { "undertone.\($0)" },
            "depth": ["light", "medium", "deep"].map { "depth.\($0)" },
            "chroma": ["soft", "medium", "bright"].map { "chroma.\($0)" },
        ]
        let rounds = SeasonEngine.sequence
        var checked = 0
        for mask in 1..<(1 << rounds.count) {
            let skipped = rounds.enumerated().filter { mask & (1 << $0.offset) != 0 }.map(\.element)
            var patterns: [[DrapeChoice]] = [[]]
            for round in rounds where !skipped.contains(round) {
                patterns = patterns.flatMap { p in options[round, default: []].map { p + [DrapeChoice(roundID: round, chosenColorID: $0)] } }
            }
            for picks in patterns {
                let withSkips = picks + skipped.map { DrapeChoice.skipped(roundID: $0) }
                let session = SessionChoices(withSkips)
                #expect(rounds.allSatisfy { session.answered[$0] != nil }, "a skip answers its round")
                #expect(engine.verdict(session) == engine.verdict(SessionChoices(picks)), "\(c): skipping \(skipped) adds something")
                let allAxes = session.chosenAxes(planner.configuration.seasons.decision) == 3
                if !allAxes {
                    #expect(engine.faceOffPair(session) == nil, "\(c): a face-off after skipping \(skipped)")
                }
                if let verdict = engine.verdict(session) {
                    #expect((verdict.basis == .yourChoices) == allAxes, "\(c) skipping \(skipped): \(verdict.basis)")
                }
                checked += 1
            }
        }
        #expect(checked == 256)
    }

    /// The review's case: a cool photo at L* 83 with dark hair, gold, warm and soft picked, light or deep
    /// skipped. The skip moves the session on, no face-off follows (its pair would hinge on the skipped
    /// axis), and the season comes from the real picks with the photo filling light or deep.
    @Test func aSkippedAxisNeverDecidesAFaceOff() throws {
        let profile = try Fixtures.profile(.cool, lightness: 83, hair: 20)
        var choices = [
            DrapeChoice(roundID: "metals", chosenColorID: "metal.gold"),
            DrapeChoice(roundID: "undertone", chosenColorID: "undertone.warm"),
            .skipped(roundID: "depth"),
        ]
        #expect(planner.nextRound(for: profile, choices: choices)?.id == "chroma")
        choices.append(DrapeChoice(roundID: "chroma", chosenColorID: "chroma.soft"))
        #expect(planner.nextRound(for: profile, choices: choices) == nil, "no face-off after a skipped axis")
        let verdict = try #require(planner.verdict(for: profile, choices: choices))
        #expect(verdict.season == .softAutumn && verdict.basis == .both, "\(verdict)")
        #expect(!verdict.reasons.contains { $0.contains("face-off") })
        // A face-off pick from before the skip counts for nothing.
        let stale = choices + [DrapeChoice(roundID: "faceoff", chosenColorID: "faceoff.deepAutumn.1")]
        #expect(planner.verdict(for: profile, choices: stale) == verdict)
        #expect(planner.palette(for: profile, choices: stale)?.season == .softAutumn)
    }

    /// With all three axes picked, the face-off's two seasons come from those picks, the person's pick
    /// decides, and the runner-up is the other season in the face-off.
    @Test(arguments: Fixtures.matrix)
    func theFaceOffRunnerUpIsTheOtherSeasonInIt(_ c: Fixtures.Case) throws {
        let profile = try Fixtures.profile(c.family, lightness: c.lightness)
        let engine = engine(profile)
        var faceOffs = 0
        for metal in ["metal.gold", "metal.silver", "metal.roseGold", "metal.bronze"] {
            for undertone in ["cool", "neutral", "warm", "olive"] {
                for depth in ["light", "medium", "deep"] {
                    for chroma in ["soft", "medium", "bright"] {
                        let base = [
                            DrapeChoice(roundID: "metals", chosenColorID: metal),
                            DrapeChoice(roundID: "undertone", chosenColorID: "undertone.\(undertone)"),
                            DrapeChoice(roundID: "depth", chosenColorID: "depth.\(depth)"),
                            DrapeChoice(roundID: "chroma", chosenColorID: "chroma.\(chroma)"),
                        ]
                        guard let pair = engine.faceOffPair(SessionChoices(base)) else { continue }
                        faceOffs += 1
                        for (side, other) in [(pair.0, pair.1), (pair.1, pair.0)] {
                            let pick = DrapeChoice(roundID: "faceoff", chosenColorID: "faceoff.\(side.rawValue).1")
                            let verdict = try #require(planner.verdict(for: profile, choices: base + [pick]))
                            #expect(verdict.season == side && verdict.runnerUp == other && verdict.basis == .yourChoices, "\(c) \(base)")
                            #expect(verdict.reasons.first == "In the final face-off you chose \(side.name) over \(other.name).")
                        }
                        // A pick for a season outside this face-off counts for nothing.
                        let outsider = try #require(Season.allCases.first { $0 != pair.0 && $0 != pair.1 })
                        let stray = DrapeChoice(roundID: "faceoff", chosenColorID: "faceoff.\(outsider.rawValue).1")
                        #expect(planner.verdict(for: profile, choices: base + [stray]) == planner.verdict(for: profile, choices: base))
                    }
                }
            }
        }
        #expect(faceOffs > 0)
        // And through nextRound: the face-off shown is that pair.
        var session = Session(planner, profile: profile)
        let verdict = session.run { $0.options.last }
        if let faceOff = session.shown.last, faceOff.id == "faceoff" {
            let shown = sides(faceOff)
            #expect(shown.count == 2 && verdict.map { shown.contains($0.season) && $0.runnerUp.map(shown.contains) == true } == true)
        }
    }

    /// Skipping the metals leaves warm or cool to the warm-or-cool pick, so a face-off can still follow,
    /// and its pick counts whether or not the caller passes the skip to `verdict`.
    @Test func aFaceOffAfterASkippedMetalsRound() throws {
        let profile = try Fixtures.profile(.cool, lightness: 83)
        let picks = [
            DrapeChoice(roundID: "undertone", chosenColorID: "undertone.cool"),
            DrapeChoice(roundID: "depth", chosenColorID: "depth.medium"),
            DrapeChoice(roundID: "chroma", chosenColorID: "chroma.medium"),
        ]
        let withSkip = [DrapeChoice.skipped(roundID: "metals")] + picks
        let faceOff = try #require(planner.nextRound(for: profile, choices: withSkip))
        #expect(faceOff.id == "faceoff" && Set(sides(faceOff)) == [.coolSummer, .coolWinter])
        let pick = try #require(faceOff.options.first { $0.color.id.hasPrefix("faceoff.coolSummer.") })
        let chosen = DrapeChoice(roundID: "faceoff", chosenColorID: pick.color.id)
        let verdict = try #require(planner.verdict(for: profile, choices: withSkip + [chosen]))
        #expect(verdict.season == .coolSummer && verdict.runnerUp == .coolWinter && verdict.basis == .yourChoices)
        #expect(planner.verdict(for: profile, choices: picks + [chosen]) == verdict)
    }

    @Test func skippingTheFaceOffEndsTheSessionWithoutAListOrderPick() throws {
        // Gold, warm, medium and medium on this photo sit exactly between Warm Spring and Warm Autumn.
        let profile = try Fixtures.profile(.warm, lightness: 22)
        let base = [
            DrapeChoice(roundID: "metals", chosenColorID: "metal.gold"),
            DrapeChoice(roundID: "undertone", chosenColorID: "undertone.warm"),
            DrapeChoice(roundID: "depth", chosenColorID: "depth.medium"),
            DrapeChoice(roundID: "chroma", chosenColorID: "chroma.medium"),
        ]
        let faceOff = try #require(planner.nextRound(for: profile, choices: base))
        #expect(faceOff.id == "faceoff" && Set(sides(faceOff)) == [.warmSpring, .warmAutumn])
        let skipped = base + [.skipped(roundID: "faceoff")]
        #expect(planner.nextRound(for: profile, choices: skipped) == nil)
        #expect(planner.verdict(for: profile, choices: skipped) == nil, "a tie is no result, not the first season in the list")
        #expect(planner.palette(for: profile, choices: skipped) == nil)
    }

    // MARK: Close seconds

    /// The review's case: a warm photo at L* 50, then rose gold, warm, medium and bright. Bright Spring is
    /// clearly ahead, so no face-off is asked and there is no close second.
    @Test func aRunnerUpOnlyWhenItIsClose() throws {
        let profile = try Fixtures.profile(.warm, lightness: 50)
        let choices = [
            DrapeChoice(roundID: "metals", chosenColorID: "metal.roseGold"),
            DrapeChoice(roundID: "undertone", chosenColorID: "undertone.warm"),
            DrapeChoice(roundID: "depth", chosenColorID: "depth.medium"),
            DrapeChoice(roundID: "chroma", chosenColorID: "chroma.bright"),
        ]
        #expect(planner.nextRound(for: profile, choices: choices) == nil)
        let verdict = try #require(planner.verdict(for: profile, choices: choices))
        #expect(verdict.season == .brightSpring && verdict.runnerUp == nil, "\(verdict)")
        #expect(!verdict.reasons.contains { $0.contains("close second") })
    }

    /// Sessions aimed at every season, with and without the face-off: a runner-up only after a face-off
    /// or when the next season is within the face-off margin, never one picked out of a tie.
    @Test(arguments: Fixtures.matrix)
    func theRunnerUpFollowsTheFaceOffMargin(_ c: Fixtures.Case) throws {
        let profile = try Fixtures.profile(c.family, lightness: c.lightness)
        let engine = engine(profile)
        let margin = planner.configuration.seasons.decision.faceOffBelowMargin
        for season in Season.allCases {
            for skipFaceOff in [false, true] {
                var picker = SeasonPicker(season, data: data)
                var session = Session(planner, profile: profile)
                let verdict = session.run { round in skipFaceOff && round.id == "faceoff" ? nil : picker.pick(round) }
                let ranked = engine.ranked(SessionChoices(session.choices))
                guard let verdict else {
                    #expect(skipFaceOff && engine.tied(ranked[0], ranked[1]), "\(c) \(season): no result without a tie")
                    continue
                }
                if session.choices.contains(where: { $0.roundID == "faceoff" && !$0.isSkipped }) {
                    let shown = try #require(session.shown.last.map(sides))
                    #expect(verdict.runnerUp.map { shown.contains($0) && $0 != verdict.season } == true)
                } else {
                    let close = engine.margin(ranked) < margin && !engine.tied(ranked[1], ranked[2])
                    #expect((verdict.runnerUp != nil) == close, "\(c) \(season): \(String(describing: verdict.runnerUp)) margin \(engine.margin(ranked))")
                    #expect(verdict.reasons.contains { $0.contains("close second") } == close)
                }
            }
        }
    }

    // MARK: No estimate

    /// A photo that couldn't read an undertone gives no estimate, with or without hair; skipping every
    /// round then gives no result rather than a season picked by list order.
    @Test(arguments: Fixtures.depths.map(\.lightness))
    func noUndertoneMeansNoEstimate(lightness: Double) throws {
        for hair: Double? in [20, 60, nil] {
            let profile = try Fixtures.unstated(lightness: lightness, hair: hair)
            #expect(planner.predictedSeason(for: profile) == nil)
            #expect(planner.plan(for: profile).palette == nil)
            var session = Session(planner, profile: profile)
            #expect(session.run { _ in nil } == nil, "every round skipped")
            #expect(session.shown.map(\.id) == SeasonEngine.sequence, "each round once, then no face-off")
            #expect(planner.palette(for: profile, choices: session.choices) == nil)
            // Light-or-deep and soft-or-bright picks can still name a season, and its metal note says the
            // undertone is still open.
            let picked = [DrapeChoice(roundID: "depth", chosenColorID: "depth.deep"), DrapeChoice(roundID: "chroma", chosenColorID: "chroma.soft")]
            #expect(planner.verdict(for: profile, choices: picked)?.basis == .both)
            let palette = try #require(planner.palette(for: profile, choices: picked))
            #expect(palette.metalNote.contains("couldn't show your undertone"), "\(palette.metalNote)")
        }
    }

    /// Not only because the bundled seasons happen to tie: with season data where the photo's contrast
    /// alone points at one season, a photo without an undertone still gives no estimate.
    @Test func noUndertoneMeansNoEstimateWhateverTheSeasonData() throws {
        var config = PaletteConfiguration()
        let i = try #require(config.seasons.seasons.firstIndex { $0.season == .warmAutumn })
        config.seasons.seasons[i].value = config.seasons.decision.valuePrior.high
        try config.seasons.validate()
        let custom = DrapingPlanner(configuration: config)
        let profile = try Fixtures.unstated(lightness: 83, hair: 20)
        try #require(profile.contrast?.level == .high)
        #expect(custom.predictedSeason(for: profile) == nil)
        #expect(custom.verdict(for: profile, choices: SeasonEngine.sequence.map { .skipped(roundID: $0) }) == nil)
    }

    /// The face-off marks the photo's favourite only when the photo can tell its two seasons apart.
    @Test func theFaceOffNeverFavoursASeasonByListOrder() throws {
        // A balanced photo and balanced temperature picks: Bright Spring and Bright Winter tie exactly.
        let neutral = try Fixtures.profile(.neutral, lightness: 50)
        let level = try #require(planner.nextRound(for: neutral, choices: [
            DrapeChoice(roundID: "metals", chosenColorID: "metal.roseGold"),
            DrapeChoice(roundID: "undertone", chosenColorID: "undertone.neutral"),
            DrapeChoice(roundID: "depth", chosenColorID: "depth.medium"),
            DrapeChoice(roundID: "chroma", chosenColorID: "chroma.bright"),
        ]))
        #expect(level.id == "faceoff" && Set(sides(level)) == [.brightSpring, .brightWinter])
        #expect(level.options.allSatisfy { $0.predictedFit == .fine })
        // A cool photo with high contrast leans to Cool Winter over Cool Summer, and says so.
        let cool = try Fixtures.profile(.cool, lightness: 83)
        let leaning = try #require(planner.nextRound(for: cool, choices: [
            DrapeChoice(roundID: "metals", chosenColorID: "metal.silver"),
            DrapeChoice(roundID: "undertone", chosenColorID: "undertone.cool"),
            DrapeChoice(roundID: "depth", chosenColorID: "depth.medium"),
            DrapeChoice(roundID: "chroma", chosenColorID: "chroma.medium"),
        ]))
        #expect(leaning.id == "faceoff" && Set(sides(leaning)) == [.coolSummer, .coolWinter])
        #expect(leaning.options.filter { $0.predictedFit == .flattering }.allSatisfy { $0.color.id.hasPrefix("faceoff.coolWinter.") })
        #expect(leaning.options.contains { $0.predictedFit == .flattering })
    }
}
