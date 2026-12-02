/// Compares the person's choices with a plan's predictions.
struct Agreement {
    let decision: SeasonDecision

    func agreement(of choices: [DrapeChoice], with plan: DrapingPlan) -> DrapeAgreement {
        let rounds = plan.allRounds
        var latest: [String: DrapeChoice] = [:]
        var ignored: [DrapeChoice] = []
        for choice in choices {
            if rounds.contains(where: { $0.id == choice.roundID }) {
                // A later choice for the same round replaces an earlier one.
                latest[choice.roundID] = choice
            } else {
                ignored.append(choice)
            }
        }

        var rows: [DrapeRoundAgreement] = []
        var picked: [String: (round: DrapeRound, option: DrapeOption)] = [:]
        for round in rounds {
            // A skip answers the round with nothing to compare.
            guard let choice = latest[round.id], !choice.isSkipped else { continue }
            guard let option = round.options.first(where: { $0.color.id == choice.chosenColorID }) else {
                ignored.append(choice)
                continue
            }
            picked[round.id] = (round, option)
            let predicted = round.options.contains { $0.predictedFit == .flattering }
            let verdict: DrapeVerdict = if !predicted {
                .open
            } else {
                switch option.predictedFit {
                case .flattering: .confirmed
                case .fine: .leaned
                case .unflattering: .contradicted
                }
            }
            rows.append(DrapeRoundAgreement(
                roundID: round.id, dimension: round.dimension, chosenColorID: option.color.id,
                predictedFit: option.predictedFit, verdict: verdict, note: note(round, option, verdict)
            ))
        }

        let implications = implications(picked)
        let predictedRows = rows.filter { $0.verdict != .open }
        let open = rows.count - predictedRows.count
        var summary: String
        if rows.isEmpty {
            summary = "No choices yet."
        } else if predictedRows.isEmpty {
            summary = "The photo couldn't predict any of these rounds, so your choices decided them all."
        } else {
            let agreed = predictedRows.filter { $0.verdict == .confirmed }.count
            summary = "Your eyes agreed with \(agreed) of the \(predictedRows.count) rounds the photo could predict."
            if open > 0 {
                summary += " The photo couldn't predict \(open) more, so your choices decided \(open == 1 ? "that one" : "those")."
            }
        }
        return DrapeAgreement(rounds: rows, implications: implications, summary: summary, ignoredChoices: ignored)
    }

    private func note(_ round: DrapeRound, _ option: DrapeOption, _ verdict: DrapeVerdict) -> String {
        let name = option.color.name
        switch verdict {
        case .confirmed:
            return "You chose \(name), which the photo expected to suit you."
        case .leaned:
            let best = round.options.filter { $0.predictedFit == .flattering }.map(\.color.name)
            return "You chose \(name); the photo expected \(Wording.list(best)) to suit you most, but your eyes have the final say."
        case .contradicted:
            return round.dimension == .overall
                ? "You chose \(name), the colour the photo expected to fight your colouring, so trust what you see and let the rounds that follow show why."
                : "You chose \(name), which the photo expected to fight your colouring: your eyes win, and your palette follows your choice."
        case .open:
            return "The photo couldn't predict this one, so your choice of \(name) decides it."
        }
    }

    private func implications(_ picked: [String: (round: DrapeRound, option: DrapeOption)]) -> [String] {
        var result: [String] = []
        func flattering(_ id: String) -> [DrapeOption] {
            picked[id]?.round.options.filter { $0.predictedFit == .flattering } ?? []
        }

        if picked["opener"]?.option.predictedFit == .unflattering {
            result.append("You picked the colour the photo expected to fight your colouring, so the photo's reading may be off: the rounds that follow show which part your eyes liked.")
        }

        // Temperature: the warm-or-cool round and the metals.
        var votes: [(t: Double, weight: Double)] = []
        if let option = picked["undertone"]?.option, let t = Traits.temperature(of: option.color.family) {
            votes.append((t, decision.undertoneVoteWeight))
        }
        if let option = picked["metals"]?.option, let metal = Metal(rawValue: String(option.color.id.dropFirst("metal.".count))) {
            votes.append((metal.temperature, decision.metalVoteWeight))
        }
        let predictedTemps = (flattering("undertone").isEmpty ? flattering("metals") : flattering("undertone"))
            .compactMap { Traits.temperature(of: $0.color.family) }
        if !votes.isEmpty {
            let chosen = votes.reduce(0) { $0 + $1.t * $1.weight } / votes.reduce(0) { $0 + $1.weight }
            let chosenOlive = picked["undertone"]?.option.color.family == .olive
            let predictedOlive = flattering("undertone").contains { $0.color.family == .olive }
            if predictedTemps.isEmpty {
                let word = chosenOlive ? "olive-leaning" : chosen >= 0.25 ? "warm" : chosen <= -0.25 ? "cool" : "balanced"
                result.append("Your photo couldn't show your undertone, so your choices set it: you chose \(word) colours.")
            } else if chosenOlive && !predictedOlive {
                result.append("You chose the softened, olive-leaning red: your skin may have more olive in it than the photo showed.")
            } else if predictedOlive && picked["undertone"] != nil && !chosenOlive {
                let word = chosen >= 0.75 ? "warmer" : chosen <= 0 ? "cooler" : "more balanced"
                result.append("You passed over the olive-leaning red: your undertone may be \(word) than olive.")
            } else {
                let expected = predictedTemps.reduce(0, +) / Double(predictedTemps.count)
                let each = votes.allSatisfy { $0.t < expected } || votes.allSatisfy { $0.t > expected }
                if chosen - expected <= -0.5 {
                    result.append("You chose the cooler options \(each ? "each time" : "mostly"): you may be cooler than the photo suggested.")
                } else if chosen - expected >= 0.5 {
                    result.append("You chose the warmer options \(each ? "each time" : "mostly"): you may be warmer than the photo suggested.")
                }
            }
        }

        // Steps on a three-point scale.
        func step(_ id: String, _ scale: [DrapeFamily]) -> Int? {
            guard let option = picked[id]?.option, let expected = flattering(id).first,
                  let i = scale.firstIndex(of: option.color.family), let j = scale.firstIndex(of: expected.color.family) else { return nil }
            return i - j
        }
        if let d = step("chroma", [.soft, .medium, .bright]), d != 0 {
            result.append(d > 0
                ? "You preferred brighter colours than the photo suggested: your colouring may be clearer than it looked."
                : "You preferred softer colours than the photo suggested: your colouring may be softer than it looked.")
        }
        if let d = step("depth", [.light, .medium, .deep]), d != 0 {
            result.append(d > 0
                ? "You preferred deeper drapes than your contrast suggested: deeper colours may harmonise with you more."
                : "You preferred lighter drapes than your contrast suggested: lighter colours may harmonise with you more.")
        }
        if let d = step("contrast", [.lowContrast, .medium, .highContrast]), d != 0 {
            result.append(d > 0
                ? "You preferred bolder contrast than the photo suggested: crisp light-and-deep pairings may suit you."
                : "You preferred softer contrast than the photo suggested: tonal pairings may suit you.")
        }
        return result
    }
}
