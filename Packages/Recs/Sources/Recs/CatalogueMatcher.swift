import FaceScan

public enum Verdict: String, Codable, Sendable, CaseIterable, Comparable {
    case great, good, caution, skip

    var rank: Int {
        switch self {
        case .great: 3
        case .good: 2
        case .caution: 1
        case .skip: 0
        }
    }

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rank < rhs.rank }

    /// The lower of the two.
    func capped(at cap: Verdict) -> Verdict { min(self, cap) }
}

/// How a product handles one of the person's nuances.
public struct NuanceFit: Sendable, Equatable {
    public enum Handling: String, Sendable, Equatable {
        case suited, workable, conflicts, noEvidence
    }

    public var nuance: Nuance
    public var handling: Handling
    /// Plain words: the research note, or the app's own formula rule.
    public var note: String
    public var sourceUrls: [String]
}

/// What the catalogue knows about a range of shades matched to skin depth (foundation, skin tint, powder,
/// concealer), and how much of it is near this person.
public struct ShadeRange: Sendable, Equatable {
    /// Shades the catalogue has for this product (research lists a few per product, not the whole range).
    public var known: Int
    /// Of those, how many are near the person's skin; nil when none has a known colour.
    public var nearYours: Int?
    /// From research about the full range.
    public var total: Int?
    public var forDeepSkin: Int?
    /// Plain words, e.g. "This range has 2 shades near yours."
    public var summary: String
}

/// How much a lip product shows, stated for every lip product.
public struct LipOpacityNote: Sendable, Equatable {
    public var coverage: Coverage
    /// 0...1: the share of the swatch colour over the lip colour. An estimate from the coverage.
    public var opacity: Double
    public var statement: String
    /// Set when it likely won't show as swatched on this person's lips.
    public var warning: String?
}

public struct YourNude: Sendable, Equatable {
    /// The person's own lower-lip colour (the upper lip is often shadowed or, when two-tone, deeper).
    public var color: LabColor
    /// In words with the hex.
    public var description: String
    public var note: String
}

public struct Recommendation: Sendable, Equatable, Identifiable {
    public var product: CatalogueProduct
    /// The best shade for this person. Nil when there isn't one to suggest: nothing near their shade, or no
    /// colours known to choose by. A match is never forced.
    public var shade: CatalogueShade?
    /// Other shades of the product worth a look, best first (at most two).
    public var otherShades: [CatalogueShade]
    public var verdict: Verdict
    /// How far to trust the colour fit.
    public var confidence: Confidence
    /// Plain-language reasons, most important first. Colours are always named in words with the hex.
    public var reasons: [String]
    /// One per nuance of the person's that applies where this product is worn.
    public var nuanceFits: [NuanceFit]
    /// What the on-device colour check found about `shade`.
    public var findings: Set<ShadeFinding>
    /// What wearers or retailers report about `shade`.
    public var reportedFlags: [FlagNote]
    /// For products matched to skin depth.
    public var range: ShadeRange?
    /// For every lip product.
    public var lipOpacity: LipOpacityNote?
    /// `shade` is close to the person's own lip colour.
    public var isYourNude: Bool
    /// Price and places to buy in the person's market.
    public var offer: Offer?
    public var judgement: ShadeJudgement?

    public var id: String { product.id }
}

public struct MatchResult: Sendable, Equatable {
    /// Best first. Products whose range doesn't make the person's shade are kept, last, with verdict `.skip`.
    public var recommendations: [Recommendation]
    /// Lips only; nil when the lips weren't measured.
    public var yourNude: YourNude?
    /// About the list as a whole: depth not confirmed, undertone unclear, lips not measured, nothing found.
    public var notes: [String]
}

/// Matches a person against the downloaded catalogue, entirely on the device. Deterministic: the same
/// catalogue and profile give the same list in the same order, whatever order the catalogue arrived in.
public struct CatalogueMatcher: Sendable {
    public var judge: ShadeJudge

    public init(configuration: RecsJudgementConfiguration = RecsJudgementConfiguration()) {
        judge = ShadeJudge(configuration: configuration)
    }

    public func match(
        _ products: [CatalogueProduct], for profile: MatchProfile, category: MakeupCategory, market: Market
    ) -> MatchResult {
        let candidates = products.filter {
            $0.category == category && $0.productType.category == category && !$0.stale && $0.offer(in: market) != nil
        }
        let recommendations = candidates.compactMap { recommend($0, for: profile, market: market) }
            .sorted(by: Self.ranksBefore)
        var notes: [String] = []
        if recommendations.isEmpty {
            notes.append("The catalogue doesn't have anything in this category for your market yet.")
        }
        if !profile.depthConfirmed {
            notes.append(
                "Your depth is still the photo's estimate (\(profile.depth.name)), so shades a step lighter or deeper are included and nothing is rated above good. Confirm your depth for a closer match.")
        }
        if profile.undertone == nil {
            notes.append("Your undertone wasn't clear from the photo, so the app compared depth only, not warm or cool.")
        }
        var nude: YourNude?
        if category == .lips {
            if let lips = profile.lips {
                let text = ColorNamer.describe(lips.lower)
                nude = YourNude(
                    color: lips.lower, description: text,
                    note: "Your nude is close to your own lip colour, \(text). Shades near it look like your lips, a little more even.")
            } else {
                notes.append("Your lips weren't measured, so the app can't suggest your nude or show how sheer shades will look on you.")
            }
        }
        return MatchResult(recommendations: recommendations, yourNude: nude, notes: notes)
    }

    // MARK: One product

    private struct ShadeFit {
        var shade: CatalogueShade
        var judgement: ShadeJudgement?
        var verdict: Verdict
        var confidence: Confidence
        var reasons: [String]
        var reportedFlags: [FlagNote]
        var isYourNude: Bool
        /// Lower is closer; only compared between shades of one product.
        var distance: Double
    }

    private func recommend(_ product: CatalogueProduct, for profile: MatchProfile, market: Market) -> Recommendation? {
        let shades = product.shades.filter { !$0.stale }.sorted { $0.id < $1.id }
        guard !shades.isEmpty else { return nil }
        // The recommendation carries the product as matched, so its output never depends on input order.
        var product = product
        product.shades = shades
        let mode = JudgementMode(product.productType)
        var fits = shades.map { fit($0, of: product, mode: mode, profile: profile) }.sorted(by: Self.fitsBefore)

        var range: ShadeRange?
        var productVerdictCap = Verdict.great
        var productReasons: [String] = []
        if mode.matchesSkinDepth {
            let judged = fits.filter { $0.judgement != nil }
            let near = judged.filter { $0.verdict != .skip }
            let unknown = fits.count - judged.count
            let summary = shadeRange(product, known: fits.count, near: judged.isEmpty ? nil : near.count, profile: profile)
            range = summary
            fits = near
            if !near.isEmpty {
                productReasons.append(summary.summary)
            } else if judged.isEmpty {
                productVerdictCap = .caution
                productReasons.append(
                    "No colours are known for this range's shades, so the app can't tell which is yours. Check a swatch in person if you can.")
            } else if unknown > 0 {
                productVerdictCap = .caution
                productReasons.append(
                    "None of the shades with a known colour are near yours, and \(unknown) more \(unknown == 1 ? "has" : "have") no colour listed, so check those in person.")
            } else {
                productVerdictCap = .skip
                productReasons.append(summary.summary)
            }
        }

        let best = fits.first
        let nuanceFits = self.nuanceFits(product, profile: profile)
        var verdict = (best?.verdict ?? .caution).capped(at: productVerdictCap)
        if nuanceFits.contains(where: { $0.handling == .conflicts }) { verdict = verdict.capped(at: .caution) }
        if !profile.depthConfirmed { verdict = verdict.capped(at: .good) }

        var confidence = best?.confidence ?? .low
        var reasons = nuanceFits.filter { $0.handling == .conflicts }.map(\.note) + productReasons
        reasons += best?.reasons ?? []
        reasons += deepSkinReasons(product, profile: profile, confidence: &confidence)
        if !profile.depthConfirmed { confidence = confidence.lowered }

        var lipOpacity: LipOpacityNote?
        if mode == .lips {
            let note = opacityNote(product, judgement: best?.judgement, flags: best?.reportedFlags ?? [], profile: profile)
            // Only the unmeasured-lips warning can come without a caution already on the shade: it's a likely
            // miss the app couldn't check, so not "great".
            if note.warning != nil { verdict = verdict.capped(at: .good) }
            lipOpacity = note
        }

        return Recommendation(
            product: product, shade: best?.shade,
            otherShades: Array(fits.dropFirst().filter { $0.verdict != .skip }.prefix(2).map(\.shade)),
            verdict: verdict, confidence: confidence, reasons: Self.unique(reasons), nuanceFits: nuanceFits,
            findings: best?.judgement?.findings ?? [], reportedFlags: best?.reportedFlags ?? [], range: range,
            lipOpacity: lipOpacity, isYourNude: best?.isYourNude ?? false, offer: product.offer(in: market),
            judgement: best?.judgement)
    }

    private func fit(_ shade: CatalogueShade, of product: CatalogueProduct, mode: JudgementMode, profile: MatchProfile) -> ShadeFit {
        let cfg = judge.configuration
        let judgement = judge.judge(shade, of: product, for: profile)
        var verdict = Verdict.great
        var confidence = shade.shadeColor.confidence == .unknown ? .low : shade.shadeColor.confidence
        var reasons: [String] = []
        var distance = 0.0

        if mode == .notJudged {
            verdict = .good
        } else if let judgement {
            let found = judgement.findings
            if mode.matchesSkinDepth, !found.isDisjoint(with: [.tooLight, .tooDark]) {
                verdict = .skip
            }
            let cautions: Set<ShadeFinding> =
                switch mode {
                case .complexion, .concealer, .bronzer: [.ashyRisk, .mayNotShow, .tooLight, .runsWarm, .runsCool]
                case .blush, .onSkin: [.ashyRisk, .mayNotShow]
                case .lips: [.ashyRisk, .sheerOnDeepLips]
                case .corrector: [.ashyRisk, .correctorColourOff]
                case .notJudged: []
                }
            if !found.isDisjoint(with: cautions) { verdict = verdict.capped(at: .caution) }
            // A coral or blue-pink lean against the undertone is a matter of taste: noted, not a caution.
            if !found.isDisjoint(with: [.runsWarm, .runsCool]) { verdict = verdict.capped(at: .good) }
            reasons += judgement.notes
            distance = mode.matchesSkinDepth ? judgement.metrics.deltaE : 0
            // Only depth was checked, so the fit is less certain.
            if profile.undertone == nil {
                confidence = confidence.lowered
                verdict = verdict.capped(at: .good)
            }
        } else {
            verdict = .good
            confidence = .low
            reasons.append(
                "No colour is known for this shade, so the app couldn't check it against your skin. Try a swatch before buying if you can.")
        }
        // A colour known only with low confidence isn't enough for "great".
        if confidence == .low { verdict = verdict.capped(at: .good) }

        let reported = shade.flags.filter { applies($0.flag, profile: profile) }.sorted { $0.flag.rawValue < $1.flag.rawValue }
        for report in reported {
            verdict = verdict.capped(at: .caution)
            reasons.append("Wearers report: \(report.note)")
            // The colour check could decide this flag and saw nothing: one of the two is off, so trust the fit less.
            if let judgement, judgement.evaluated.contains(report.flag),
                !judgement.findings.contains(where: { $0.flag == report.flag })
            {
                confidence = confidence.lowered
            }
        }

        var isYourNude = false
        if mode == .lips, let lips = profile.lips, let color = judgement?.shade,
            color.distance(to: lips.lower) <= cfg.nudeMatchDeltaE
        {
            isYourNude = true
            reasons.append("Close to your nude: your own lip colour is \(ColorNamer.describe(lips.lower)).")
        }

        return ShadeFit(
            shade: shade, judgement: judgement, verdict: verdict, confidence: confidence, reasons: reasons,
            reportedFlags: reported, isYourNude: isYourNude, distance: distance)
    }

    /// Whether a wearer report about a shade bears on this person. "Too light" or "too dark" says nothing
    /// without knowing who said it; a sheer-on-deep-lips report needs deep skin or lips deeper than the skin.
    private func applies(_ flag: ProductFlag, profile: MatchProfile) -> Bool {
        switch flag {
        case .runsWarm, .runsCool, .ashyRisk, .whiteCast: true
        case .sheerOnDeepLips:
            profile.depth >= .deep || profile.lips.map { $0.lower.l < profile.skin.l } == true
        case .tooLight, .tooDark, .unknown: false
        }
    }

    private func shadeRange(_ product: CatalogueProduct, known: Int, near: Int?, profile: MatchProfile) -> ShadeRange {
        let info = product.rangeInfo
        let summary: String
        if let near, near > 0 {
            summary = near == 1 ? "This range has 1 shade near yours." : "This range has \(near) shades near yours."
        } else if near == 0 {
            let knowsWholeRange = info.shadeCount.map { known >= $0 } ?? false
            let noDeepShades = profile.depth >= .deep && info.deepShadeCount == 0
            if knowsWholeRange || noDeepShades {
                summary = "This range doesn't make your shade."
            } else {
                summary = "This range doesn't seem to make your shade: none of the \(known) shades the app knows are near yours."
            }
        } else {
            summary = "The app doesn't know the colours of this range's shades yet."
        }
        var extra = ""
        if let total = info.shadeCount {
            extra = info.deepShadeCount.map { " It has \(total) shades in all, \($0) for deep to ultra deep skin." }
                ?? " It has \(total) shades in all."
        }
        return ShadeRange(
            known: known, nearYours: near, total: info.shadeCount, forDeepSkin: info.deepShadeCount,
            summary: summary + extra)
    }

    private func deepSkinReasons(_ product: CatalogueProduct, profile: MatchProfile, confidence: inout Confidence) -> [String] {
        guard profile.depth >= .deep else { return [] }
        let summary = product.deepSkin.summary
        switch product.deepSkin.evidence {
        case .wearerReports:
            return summary.map { ["Wearers with deeper skin: \($0)"] } ?? []
        case .brandClaim:
            return summary.map { ["The brand says: \($0)"] } ?? []
        case .noEvidence, .unknown:
            confidence = min(confidence, .medium)
            return ["No reports yet from wearers with deeper skin."]
        }
    }

    private func opacityNote(
        _ product: CatalogueProduct, judgement: ShadeJudgement?, flags: [FlagNote], profile: MatchProfile
    ) -> LipOpacityNote {
        let f = product.formula
        let opacity = judge.lipOpacity(type: product.productType, finish: f.finish, coverage: f.coverage)
        let statement: String =
            switch f.coverage {
            case .sheer: "Sheer: mostly shows your own lip colour, with a wash of this shade."
            case .light: "Light coverage: your own lip colour shows through."
            case .medium: "Medium coverage: mostly the shade, with a little of your lip colour."
            case .full: "Full coverage: close to the swatch."
            case .buildable: "Buildable: sheer in one layer, more opaque in more."
            case .unknown:
                switch product.productType {
                case .lipLiner: "Coverage not stated; liners are usually opaque."
                case .lipGloss, .lipBalm: "Coverage not stated; glosses and balms are usually sheer."
                default: f.finish == .glossy ? "Coverage not stated; glossy formulas are usually sheer." : "Coverage not stated, so how much it shows is a guess."
                }
            }
        var warning: String?
        if let judgement, judgement.findings.contains(.sheerOnDeepLips),
            let onLip = [judgement.lips?.onUpperLip, judgement.lips?.onLowerLip].compactMap(\.self)
                .max(by: { $0.distance(to: judgement.shade) < $1.distance(to: judgement.shade) })
        {
            warning = "Likely won't show as swatched: on your lips expect something closer to \(ColorNamer.describe(onLip))."
        } else if let report = flags.first(where: { $0.flag == .sheerOnDeepLips }) {
            warning = "Likely won't show as swatched on deeper lips. Wearers report: \(report.note)"
        } else if profile.lips == nil, opacity <= judge.configuration.sheerOpacityMax, profile.depth >= .deep {
            warning = "Sheer shades often barely show on deeper lips; your lips weren't measured, so try it on first if you can."
        }
        return LipOpacityNote(coverage: f.coverage, opacity: opacity, statement: statement, warning: warning)
    }

    private func nuanceFits(_ product: CatalogueProduct, profile: MatchProfile) -> [NuanceFit] {
        let areas = NuanceRules.areas(for: product.productType)
        let ruleConflicts = NuanceRules.conflicts(for: product, nuances: profile.nuances)
        var out: [NuanceFit] = []
        for nuance in profile.nuances where nuance.kind != .other && nuance.applies(to: areas) {
            if let rule = ruleConflicts.first(where: { $0.nuance == nuance }) {
                out.append(NuanceFit(nuance: nuance, handling: .conflicts, note: rule.reason, sourceUrls: []))
            } else if let research = product.nuanceNotes.first(where: { $0.kind == nuance.kind }) {
                let handling: NuanceFit.Handling =
                    switch research.handling {
                    case .suited: .suited
                    case .workable: .workable
                    case .conflicts: .conflicts
                    case .noEvidence, .unknown: .noEvidence
                    }
                out.append(NuanceFit(nuance: nuance, handling: handling, note: research.note, sourceUrls: research.sourceUrls))
            } else {
                out.append(NuanceFit(
                    nuance: nuance, handling: .noEvidence,
                    note: "No research yet on how it works with \(nuance.kind.label).", sourceUrls: []))
            }
        }
        return out
    }

    // MARK: Order

    private static func fitsBefore(_ a: ShadeFit, _ b: ShadeFit) -> Bool {
        if a.verdict != b.verdict { return a.verdict > b.verdict }
        if a.confidence != b.confidence { return a.confidence > b.confidence }
        if a.distance != b.distance { return a.distance < b.distance }
        return a.shade.id < b.shade.id
    }

    static func ranksBefore(_ a: Recommendation, _ b: Recommendation) -> Bool {
        if a.verdict != b.verdict { return a.verdict > b.verdict }
        if a.confidence != b.confidence { return a.confidence > b.confidence }
        let da = a.judgement.map(\.metrics.deltaE) ?? .infinity
        let db = b.judgement.map(\.metrics.deltaE) ?? .infinity
        if a.range != nil, b.range != nil, da != db { return da < db }
        return a.product.id < b.product.id
    }

    static func unique(_ texts: [String]) -> [String] {
        var seen = Set<String>()
        return texts.filter { seen.insert($0).inserted }
    }
}
