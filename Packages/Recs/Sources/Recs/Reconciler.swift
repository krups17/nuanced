/// Whether the on-device colour check agrees with what the model said about a shade.
public enum ColourCheck: Sendable, Equatable {
    case agrees
    /// Each string explains one disagreement in plain language.
    case disagrees([String])
    /// No shade colour to check.
    case notChecked
    /// Not a product judged by colour (mascara, brow).
    case notApplicable
}

/// A product after the app's own checks: the model's research, plus the colour maths and nuance rules.
public struct ReconciledRecommendation: Sendable, Equatable, Identifiable {
    public var product: Product
    public var modelVerdict: Verdict
    /// The model's verdict, lowered to `.caution` when the formula conflicts with a stated nuance.
    public var verdict: Verdict
    public var colourCheck: ColourCheck
    /// Confidence in the colour fit: the shade estimate's confidence, one step lower when the maths and the
    /// model disagree, low when there was no colour to check.
    public var confidence: Confidence
    public var judgement: ShadeJudgement?
    public var nuanceConflicts: [NuanceConflict]
    /// Plain-language reasons, most important first.
    public var explanations: [String]

    public var id: String { product.id }
}

public struct Reconciler: Sendable {
    public var judge: ShadeJudge

    public init(configuration: RecsJudgementConfiguration = RecsJudgementConfiguration()) {
        judge = ShadeJudge(configuration: configuration)
    }

    public func reconcile(_ response: RecResponse, for request: RecRequest) -> [ReconciledRecommendation] {
        response.products.map { reconcile($0, for: request, considered: response.meta.nuances) }
    }

    /// `considered` maps the product's nuance notes back to nuances, so a note where the research itself
    /// found a conflict also counts.
    public func reconcile(
        _ product: Product, for request: RecRequest, considered: [ConsideredNuance] = []
    ) -> ReconciledRecommendation {
        var conflicts = NuanceRules.conflicts(for: product, nuances: request.nuances)
        for note in product.nuanceNotes where note.handling == .conflicts {
            guard let n = considered.first(where: { $0.ref == note.ref }) else { continue }
            let nuance = Nuance(kind: n.kind, area: n.area, severity: n.severity, source: .user, detail: n.detail)
            if !conflicts.contains(where: { $0.nuance.kind == nuance.kind && $0.nuance.area == nuance.area }) {
                conflicts.append(NuanceConflict(nuance: nuance, reason: note.note))
            }
        }

        var verdict = product.verdict
        if !conflicts.isEmpty, verdict == .great || verdict == .good { verdict = .caution }

        let mode = JudgementMode(product.productType)
        let judgement = judge.judge(product, for: request)
        let check: ColourCheck
        var confidence = product.shadeColor.confidence
        var explanations = conflicts.map(\.reason)

        if mode == .notJudged {
            check = .notApplicable
        } else if let judgement {
            let disagreements = Self.disagreements(
                product: product, judgement: judgement, checkable: mode.checkableFlags)
            check = disagreements.isEmpty ? .agrees : .disagrees(disagreements)
            if !disagreements.isEmpty {
                confidence = confidence.lowered
                explanations += disagreements
            }
            explanations += judgement.notes.filter { !explanations.contains($0) }
        } else {
            check = .notChecked
            confidence = .low
            explanations.append(
                "No colour was published for this shade, so the app couldn't check it against your skin. Try a swatch before buying if you can.")
        }

        return ReconciledRecommendation(
            product: product, modelVerdict: product.verdict, verdict: verdict, colourCheck: check,
            confidence: confidence, judgement: judgement, nuanceConflicts: conflicts, explanations: explanations)
    }

    static func disagreements(product: Product, judgement: ShadeJudgement, checkable: Set<ProductFlag>) -> [String] {
        // Only flags the maths could actually decide: "couldn't tell" isn't a disagreement.
        let decided = checkable.intersection(judgement.evaluated)
        let modelFlags = Set(product.flags.map(\.flag)).intersection(decided)
        let mathFlags = Set(judgement.findings.compactMap(\.flag)).intersection(decided)
        let estimate = product.shadeColor.method == .publishedHex ? "published" : "estimated"
        var out: [String] = []
        for flag in mathFlags.subtracting(modelFlags).sorted(by: { $0.rawValue < $1.rawValue }) {
            out.append(
                "The app's colour check says this shade \(Self.words(flag)) for you, but the research didn't mention it. The check uses the \(estimate) shade colour, \(ColorNamer.describe(judgement.shade)).")
        }
        for flag in modelFlags.subtracting(mathFlags).sorted(by: { $0.rawValue < $1.rawValue }) {
            out.append(
                "The research says this shade \(Self.words(flag)) for you, but its \(estimate) colour, \(ColorNamer.describe(judgement.shade)), doesn't look that way next to your skin. Colours online are often off, so check a swatch if you can.")
        }
        let modelPositive = product.verdict == .great || product.verdict == .good
        if modelPositive, judgement.findings.contains(.mayNotShow) {
            out.append("The research rates this well, but the app's colour check thinks it may barely show on you.")
        }
        if modelPositive, judgement.findings.contains(.correctorColourOff) {
            out.append("The research rates this corrector well, but its colour is outside the family usually used at your depth.")
        }
        return out
    }

    static func words(_ flag: ProductFlag) -> String {
        switch flag {
        case .runsWarm: "runs warm"
        case .runsCool: "runs cool"
        case .ashyRisk: "may look ashy"
        case .whiteCast: "may leave a white cast"
        case .sheerOnDeepLips: "is too sheer to show as swatched"
        case .tooLight: "is too light"
        case .tooDark: "is too deep"
        case .unknown: "has a concern this app version doesn't recognise"
        }
    }
}
