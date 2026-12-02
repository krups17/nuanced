import FaceScan
import Foundation
import Recs
import ToneProfile

/// Words and symbols for what the matcher returns. Every verdict and handling has words as well as an icon,
/// so nothing depends on colour or shape alone.
nonisolated enum RecsWording {
    static func title(_ category: MakeupCategory) -> String {
        switch category {
        case .lips: "Lips"
        case .foundationConcealer: "Foundation & concealer"
        case .blushBronzer: "Blush & bronzer"
        case .eyes: "Eyes"
        }
    }

    /// What the category covers.
    static func scope(_ category: MakeupCategory) -> String {
        switch category {
        case .lips: "Lipsticks, tints, glosses and liners"
        case .foundationConcealer: "Foundation, skin tint, powder, concealer and colour correctors"
        case .blushBronzer: "Blush and bronzer"
        case .eyes: "Eyeshadow, eyeliner, mascara and brows"
        }
    }

    /// Within a sentence: "for Canada", "for the US".
    static func market(_ market: Market) -> String {
        switch market {
        case .canada: "Canada"
        case .unitedStates: "the US"
        }
    }

    /// On its own, as in the country picker.
    static func countryName(_ market: Market) -> String {
        switch market {
        case .canada: "Canada"
        case .unitedStates: "United States"
        }
    }

    static func verdict(_ verdict: Verdict) -> (title: String, symbol: String) {
        switch verdict {
        case .great: ("Great match", "checkmark.seal.fill")
        case .good: ("Good match", "hand.thumbsup.fill")
        case .caution: ("Check before buying", "exclamationmark.triangle.fill")
        case .skip: ("This range misses your shade", "xmark.circle.fill")
        }
    }

    static func confidence(_ confidence: Recs.Confidence) -> String {
        switch confidence {
        case .high: "High confidence in the colour"
        case .medium: "Medium confidence in the colour"
        case .low, .unknown: "Low confidence in the colour"
        }
    }

    static func handling(_ handling: NuanceFit.Handling) -> (title: String, symbol: String) {
        switch handling {
        case .suited: ("Suits this", "checkmark.circle.fill")
        case .workable: ("Works with care", "circle.lefthalf.filled")
        case .conflicts: ("Works against this", "exclamationmark.triangle.fill")
        case .noEvidence: ("No research yet", "questionmark.circle")
        }
    }

    /// The nuance as the profile words it.
    static func nuance(_ nuance: Recs.Nuance) -> String {
        NuanceCatalog.portraitLine(for: Nuanced.Nuance(nuance))
    }

    /// The fit's note under its handling, or `nil` for the matcher's stand-in when there's no research: the
    /// handling already says so, and the stand-in names the nuance in Recs's vocabulary ("uneven tone").
    static func note(_ fit: NuanceFit) -> String? {
        if fit.handling == .noEvidence, fit.note == "No research yet on how it works with \(fit.nuance.kind.label)." {
            return nil
        }
        return fit.note
    }

    /// The reasons, less the range summary that the card already shows as "The range".
    static func reasons(_ recommendation: Recommendation) -> [String] {
        guard let range = recommendation.range else { return recommendation.reasons }
        return recommendation.reasons.filter { $0 != range.summary }
    }

    /// "Colour corrector", not the catalogue's "color corrector".
    static func productType(_ type: ProductType) -> String {
        switch type {
        case .lipstick: "Lipstick"
        case .liquidLipstick: "Liquid lipstick"
        case .lipGloss: "Lip gloss"
        case .lipTint: "Lip tint"
        case .lipBalm: "Lip balm"
        case .lipLiner: "Lip liner"
        case .foundation: "Foundation"
        case .skinTint: "Skin tint"
        case .concealer: "Concealer"
        case .colorCorrector: "Colour corrector"
        case .powder: "Powder"
        case .blush: "Blush"
        case .bronzer: "Bronzer"
        case .eyeshadow: "Eyeshadow"
        case .eyeliner: "Eyeliner"
        case .mascara: "Mascara"
        case .brow: "Brow"
        case .unknown: "Makeup"
        }
    }

    /// Finish, coverage, consistency, texture, feel and wear, leaving out what research didn't find.
    static func formula(_ product: CatalogueProduct) -> [(label: String, value: String)] {
        let f = product.formula
        let w = product.wear
        var rows: [(String, String)] = []
        if f.finish != .unknown { rows.append(("Finish", f.finish.rawValue.firstCapital)) }
        if f.coverage != .unknown { rows.append(("Coverage", f.coverage.rawValue.firstCapital)) }
        if f.consistency != .unknown { rows.append(("Consistency", f.consistency.rawValue.firstCapital)) }
        if let texture = f.texture?.trimmed { rows.append(("Texture", texture.firstCapital)) }
        switch f.hydration {
        case .hydrating: rows.append(("Feel", "Hydrating"))
        case .neutral: rows.append(("Feel", "Neither drying nor hydrating"))
        case .drying: rows.append(("Feel", "Drying"))
        case .unknown: break
        }
        if let wear = w.wearTime?.trimmed { rows.append(("Wear", wear.firstCapital)) }
        if w.transfer != .unknown { rows.append(("Transfer", w.transfer.rawValue.firstCapital)) }
        switch w.oxidation {
        case .doesNotOxidize: rows.append(("Oxidising", "Doesn't change colour"))
        case .slight: rows.append(("Oxidising", "Can turn slightly deeper or warmer"))
        case .noticeable: rows.append(("Oxidising", "Often turns deeper or warmer"))
        case .unknown: break
        }
        return rows
    }

    /// The shade's colour from its hex; `nil` when research found none.
    static func colour(_ shade: CatalogueShade) -> LabColor? {
        shade.shadeColor.hex.flatMap(LabColor.init(hex:))
    }

    /// A plain name for the shade's colour: research's own, or the one the matcher's reasons use.
    static func colourName(_ shade: CatalogueShade) -> String? {
        if let name = shade.shadeColor.plainName?.trimmed { return name }
        return colour(shade).map(ColorNamer.name(for:))
    }

    /// The colour for VoiceOver: its name, and the hex spelled out.
    static func spokenColour(_ shade: CatalogueShade) -> String {
        guard let hex = shade.shadeColor.hex else { return "No colour listed" }
        return [colourName(shade), "hex \(ColourName.spokenHex(hex))"].compactMap(\.self).joined(separator: ", ")
    }

    /// Where the colour came from, so an estimate isn't mistaken for a published value.
    static func method(_ method: ShadeMethod) -> String? {
        switch method {
        case .publishedHex: "Colour from the brand's published value"
        case .estimatedFromShadeDescription: "Colour estimated from the shade's description"
        case .estimatedFromReviews: "Colour estimated from reviews"
        case .unknown: nil
        }
    }

    static func price(_ offer: Offer?) -> String? {
        guard let offer, let price = offer.price, offer.currency != .unknown else { return nil }
        return price.formatted(.currency(code: offer.currency.rawValue))
    }

    /// Only web links open, and only from the live catalogue.
    static func buyURL(_ link: BuyLink) -> URL? {
        guard let url = URL(string: link.url), url.scheme == "https", url.host() != nil else { return nil }
        return url
    }

    /// The matcher's notes about the whole list, in the app's words:
    /// - the depth is named as the profile names it (never "fair");
    /// - an undertone the person said isn't theirs is explained as their choice, not the photo's;
    /// - "nothing in this category" is left to the screen's own empty state.
    static func notes(_ notes: [String], person: MatchProfile, undertoneSetAside: Bool) -> [String] {
        notes.compactMap { note in
            if note.hasPrefix("The catalogue doesn't have anything in this category") { return nil }
            if undertoneSetAside, note.hasPrefix("Your undertone wasn't clear") {
                return "You said the undertone in your photo isn't yours, so only depth was compared, not warm or cool."
            }
            return note.replacingOccurrences(
                of: "(\(person.depth.name))", with: "(\(ProfileWording.word(for: person.depth)))")
        }
    }

    static func stale(since date: Date) -> String {
        "These are the products saved on \(date.formatted(date: .abbreviated, time: .omitted)). Newer ones couldn't be checked just now; they'll update next time you're online."
    }

    /// When the category has nothing at all, or only ranges that miss their shade.
    static func nothingSuitable(_ loaded: RecommendationsModel.Loaded) -> (title: String, text: String) {
        if loaded.result.recommendations.isEmpty {
            return ("Nothing here yet",
                    "The catalogue doesn't have anything in \(title(loaded.category)) for \(market(loaded.market)) yet. It grows as more products are researched.")
        }
        return ("No range here makes your shade yet",
                "Every range below stops short of your shade. That's a gap in what brands make, not something about you.")
    }
}

private extension String {
    nonisolated var trimmed: String? {
        let text = trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    nonisolated var firstCapital: String { prefix(1).uppercased() + dropFirst() }
}
