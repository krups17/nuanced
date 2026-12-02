import Foundation

/// The person's choices, read by round and colour id. A later choice for the same round replaces an earlier
/// one (the person changed their mind), and a skip replaces a pick the same way.
struct SessionChoices {
    var opener: String?
    var metal: Metal?
    /// cool, neutral, warm or olive.
    var undertone: DrapeFamily?
    /// light, medium or deep.
    var depth: DrapeFamily?
    /// soft, medium or bright.
    var chroma: DrapeFamily?
    var contrast: ContrastLevel?
    var faceOff: Season?
    /// The round ids answered, with the colour id chosen (`DrapeChoice.skippedColorID` when skipped).
    var answered: [String: String] = [:]
    /// Choices whose round or colour id isn't one the planner makes.
    var ignored: [DrapeChoice] = []

    static let roundIDs = ["opener", "metals", "undertone", "depth", "chroma", "contrast", "faceoff"]

    init(_ choices: [DrapeChoice]) {
        for choice in choices {
            if choice.isSkipped {
                if Self.roundIDs.contains(choice.roundID) {
                    forget(choice.roundID)
                    answered[choice.roundID] = choice.chosenColorID
                } else {
                    ignored.append(choice)
                }
                continue
            }
            let id = choice.chosenColorID
            func suffix(_ prefix: String) -> String? {
                id.hasPrefix(prefix) ? String(id.dropFirst(prefix.count)) : nil
            }
            var understood = true
            switch choice.roundID {
            case "opener":
                if id.hasPrefix("opener.") { opener = id } else { understood = false }
            case "metals":
                if let metal = suffix("metal.").flatMap(Metal.init(rawValue:)) { self.metal = metal } else { understood = false }
            case "undertone":
                if let f = suffix("undertone.").flatMap(DrapeFamily.init(rawValue:)), [.cool, .neutral, .warm, .olive].contains(f) {
                    undertone = f
                } else { understood = false }
            case "depth":
                if let f = suffix("depth.").flatMap(DrapeFamily.init(rawValue:)), [.light, .medium, .deep].contains(f) {
                    depth = f
                } else { understood = false }
            case "chroma":
                if let f = suffix("chroma.").flatMap(DrapeFamily.init(rawValue:)), [.soft, .medium, .bright].contains(f) {
                    chroma = f
                } else { understood = false }
            case "contrast":
                if let level = suffix("contrast.").flatMap(ContrastLevel.init(rawValue:)) { contrast = level } else { understood = false }
            case "faceoff":
                let season = suffix("faceoff.")?.split(separator: ".").first.flatMap { Season(rawValue: String($0)) }
                if let season { faceOff = season } else { understood = false }
            default:
                understood = false
            }
            if understood { answered[choice.roundID] = id } else { ignored.append(choice) }
        }
    }

    /// Drops the pick for a round, so a later skip replaces it.
    private mutating func forget(_ roundID: String) {
        switch roundID {
        case "opener": opener = nil
        case "metals": metal = nil
        case "undertone": undertone = nil
        case "depth": depth = nil
        case "chroma": chroma = nil
        case "contrast": contrast = nil
        case "faceoff": faceOff = nil
        default: break
        }
    }

    func skipped(_ roundID: String) -> Bool {
        answered[roundID] == DrapeChoice.skippedColorID
    }

    /// How many of temperature, value and chroma the person's own picks set. A skipped round sets none.
    func chosenAxes(_ decision: SeasonDecision) -> Int {
        [temperature(decision), value, chromaValue].compactMap { $0 }.count
    }

    /// The temperature the choices point to: the warm-or-cool round and the metals, weighted.
    func temperature(_ decision: SeasonDecision) -> Double? {
        var votes: [(Double, Double)] = []
        if let undertone, let t = Traits.temperature(of: undertone) { votes.append((t, decision.undertoneVoteWeight)) }
        if let metal { votes.append((metal.temperature, decision.metalVoteWeight)) }
        guard !votes.isEmpty else { return nil }
        return votes.reduce(0) { $0 + $1.0 * $1.1 } / votes.reduce(0) { $0 + $1.1 }
    }

    var value: Double? {
        depth.map { $0 == .light ? -1 : $0 == .deep ? 1 : 0 }
    }

    var chromaValue: Double? {
        chroma.map { $0 == .soft ? -1 : $0 == .bright ? 1 : 0 }
    }

    /// Olive from the warm-or-cool round when answered, otherwise from the photo.
    func olive(photo: Traits) -> Bool {
        undertone.map { $0 == .olive } ?? photo.olive
    }
}

/// Decides the season: the person's choices on each axis, with the photo's reading breaking ties and
/// filling axes not compared (not shown yet, or skipped).
struct SeasonEngine {
    let config: PaletteConfiguration
    let photo: Traits

    var data: SeasonData { config.seasons }
    var decision: SeasonDecision { data.decision }

    /// A position on the three axes, with each axis's weight: 1 when a choice or the photo says something
    /// about it, 0 when nothing does (so an unknown axis can't favour seasons that sit near its middle).
    struct Point: Equatable {
        var t: Double
        var v: Double
        var c: Double
        var known: (t: Double, v: Double, c: Double) = (1, 1, 1)

        static func == (a: Point, b: Point) -> Bool {
            a.t == b.t && a.v == b.v && a.c == b.c && a.known == b.known
        }
    }

    /// The photo's reading on each axis; `nil` where the photo can't say. Value comes from contrast only,
    /// never from skin depth.
    var prior: (t: Double?, v: Double?, c: Double?) {
        (photo.temperature, photo.contrast.map { decision.valuePrior[$0] }, photo.chroma)
    }

    func point(_ choices: SessionChoices) -> Point {
        let p = prior
        func axis(_ chosen: Double?, _ prior: Double?) -> (Double, Double) {
            guard let chosen else { return (prior ?? 0, prior == nil ? 0 : 1) }
            // The photo only breaks ties once the person has chosen.
            return (chosen + decision.priorTieBreak * ((prior ?? chosen) - chosen), 1)
        }
        let t = axis(choices.temperature(decision), p.t)
        let v = axis(choices.value, p.v)
        let c = axis(choices.chromaValue, p.c)
        return Point(t: t.0, v: v.0, c: c.0, known: (t.1, v.1, c.1))
    }

    func distance(_ p: Point, _ s: SeasonDefinition) -> Double {
        let w = decision.axisWeights
        return w.temperature * p.known.t * pow(p.t - s.temperature, 2)
            + w.value * p.known.v * pow(p.v - s.value, 2)
            + w.chroma * p.known.c * pow(p.c - s.chroma, 2)
    }

    struct Ranked {
        var season: Season
        var distance: Double
        /// The distance from the photo's reading alone, which breaks ties.
        var prior: Double
    }

    private static let tolerance = 1e-9

    /// Seasons nearest first. Ties go to the one nearer the photo's reading, then to `Season` order, which
    /// means nothing: `tied` says when it was used.
    func ranked(_ choices: SessionChoices) -> [Ranked] {
        let p = point(choices)
        let priorPoint = point(SessionChoices([]))
        let order = Season.allCases
        return data.seasons
            .map { Ranked(season: $0.season, distance: distance(p, $0), prior: distance(priorPoint, $0)) }
            .sorted { a, b in
                if abs(a.distance - b.distance) > Self.tolerance { return a.distance < b.distance }
                if abs(a.prior - b.prior) > Self.tolerance { return a.prior < b.prior }
                return (order.firstIndex(of: a.season) ?? 0) < (order.firstIndex(of: b.season) ?? 0)
            }
    }

    /// Neither the choices nor the photo can tell the two apart; only `Season` order put one first.
    func tied(_ a: Ranked, _ b: Ranked) -> Bool {
        abs(a.distance - b.distance) <= Self.tolerance && abs(a.prior - b.prior) <= Self.tolerance
    }

    /// (d₂ − d₁) / (d₂ + d₁): 0 for a tie, 1 when the best sits exactly on a season.
    func margin(_ ranked: [Ranked]) -> Double {
        guard ranked.count >= 2 else { return 1 }
        let d1 = ranked[0].distance, d2 = ranked[1].distance
        return d1 + d2 > 0 ? (d2 - d1) / (d2 + d1) : 0
    }

    /// After the opener (which the caller shows from `plan(for:).opener`, and which decides nothing): the
    /// metals, then warm or cool, light or deep and soft or bright.
    static let sequence = ["metals", "undertone", "depth", "chroma"]

    /// The two seasons a face-off compares, nearest first, or `nil` when there's no face-off: only when the
    /// person's own picks set all three axes (a skipped round leaves its axis to the photo, and the pair
    /// must not hinge on that) and the two nearest are within `faceOffBelowMargin`. A face-off pick
    /// doesn't change the pair. `nextRound` offers it once the sequence is answered.
    func faceOffPair(_ choices: SessionChoices) -> (Season, Season)? {
        guard choices.chosenAxes(decision) == 3 else { return nil }
        let ranked = ranked(choices)
        guard ranked.count >= 2, margin(ranked) < decision.faceOffBelowMargin else { return nil }
        return (ranked[0].season, ranked[1].season)
    }

    /// The face-off pick, if it's one of the two seasons the face-off offers for these choices. A pick
    /// from any other face-off (made before a round was changed or skipped, say) counts for nothing.
    func faceOffPick(_ choices: SessionChoices) -> Season? {
        guard let pick = choices.faceOff, let pair = faceOffPair(choices), pick == pair.0 || pick == pair.1 else { return nil }
        return pick
    }

    /// `nil` when there is no honest result: nothing was chosen and the photo couldn't read an undertone,
    /// or the two nearest seasons are tied with nothing to separate them.
    func verdict(_ choices: SessionChoices) -> SeasonVerdict? {
        let ranked = ranked(choices)
        let faceOff = faceOffPick(choices)
        let chosenAxes = choices.chosenAxes(decision)
        if faceOff == nil {
            if chosenAxes == 0 && photo.temperature == nil { return nil }
            if ranked.count >= 2 && tied(ranked[0], ranked[1]) { return nil }
        }
        let season = faceOff ?? ranked[0].season
        let runnerUp: Season?
        if let faceOff, let pair = faceOffPair(choices) {
            runnerUp = faceOff == pair.0 ? pair.1 : pair.0
        } else if ranked.count >= 2, margin(ranked) < decision.faceOffBelowMargin,
                  ranked.count < 3 || !tied(ranked[1], ranked[2]) {
            runnerUp = ranked[1].season
        } else {
            runnerUp = nil
        }
        let basis: SeasonBasis = chosenAxes == 3 ? .yourChoices : chosenAxes == 0 ? .photoEstimate : .both
        let margin = faceOff != nil ? 1 : margin(ranked)
        let confidence = basis == .photoEstimate
            ? min(decision.photoOnlyConfidenceCap, 0.2 + 0.3 * margin)
            : min(0.95, 0.35 + 0.35 * Double(chosenAxes) / 3 + 0.3 * margin)
        return SeasonVerdict(
            season: season, runnerUp: runnerUp, confidence: (confidence * 100).rounded() / 100,
            reasons: reasons(choices, faceOff: faceOff, runnerUp: runnerUp, basis: basis), basis: basis
        )
    }

    private func reasons(_ choices: SessionChoices, faceOff: Season?, runnerUp: Season?, basis: SeasonBasis) -> [String] {
        var lead: [String] = []
        var rest: [String] = []
        let p = prior
        let gap = decision.contradictionGap

        if let faceOff, let runnerUp {
            lead.append("In the final face-off you chose \(faceOff.name) over \(runnerUp.name).")
        }

        // Temperature.
        if let t = choices.temperature(decision) {
            let word = choices.undertone == .olive ? "the softened, olive-leaning options" : t >= 0.25 ? "the warmer options" : t <= -0.25 ? "the cooler options" : "the balanced options"
            let contradictsOlive = photo.olive && choices.undertone != nil && choices.undertone != .olive
            if let pt = p.t, abs(t - pt) >= gap || contradictsOlive {
                lead.append("The photo suggested \(temperatureWord(pt)) colouring, but you chose \(word): your eyes win.")
            } else {
                rest.append("You chose \(word) in the warm-or-cool and metal rounds.")
            }
        } else if let pt = p.t {
            rest.append("Your photo reads \(temperatureWord(pt)) colouring; the warm-or-cool round will check it.")
        } else {
            rest.append("Your photo couldn't show your undertone, so warm or cool waits for your choices.")
        }

        // Value.
        if let v = choices.value {
            let word = v < 0 ? "the lighter drapes for your depth" : v > 0 ? "the deeper drapes for your depth" : "the drapes closest to your own depth"
            if let pv = p.v, pv != 0, abs(v - pv) >= gap {
                lead.append("Your contrast suggested \(pv < 0 ? "lighter" : "deeper") colours, but you preferred \(word): your eyes win.")
            } else {
                rest.append("You preferred \(word).")
            }
        } else {
            rest.append("Light or deep hasn't been compared yet.")
        }

        // Chroma.
        if let c = choices.chromaValue {
            let word = c < 0 ? "the soft, muted drapes" : c > 0 ? "the clear, bright drapes" : "the drapes between soft and bright"
            if let pc = p.c, abs(c - pc) >= gap {
                lead.append("The photo suggested \(pc <= -0.4 ? "soft" : pc >= 0.4 ? "clear" : "moderate") colouring, but you preferred \(word): your eyes win.")
            } else {
                rest.append("You preferred \(word).")
            }
        } else if let pc = p.c {
            rest.append("Your photo reads \(pc <= -0.4 ? "soft, muted" : pc >= 0.4 ? "clear, bright" : "moderate") colouring; the soft-or-bright round will check it.")
        } else {
            rest.append("Your photo couldn't show how soft or clear your colouring is, so soft or bright waits for your choices.")
        }

        if faceOff == nil, let runnerUp {
            rest.append("\(runnerUp.name) is a close second.")
        }
        if basis == .photoEstimate {
            rest.append("This is the photo's estimate only; your own eyes in the draping rounds decide.")
        }
        return lead + rest
    }

    private func temperatureWord(_ t: Double) -> String {
        if photo.olive { return "olive" }
        return t >= 0.75 ? "warm" : t >= 0.25 ? "warm-leaning" : t > -0.25 ? "balanced" : t > -0.75 ? "cool-leaning" : "cool"
    }
}
