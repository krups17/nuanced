import FaceScan
import Recs
import SwiftUI

/// One product: the shade as a swatch with its name and hex, the verdict in words, why, how it handles each
/// of their nuances, the formula, the range, and where to buy. Caution and skip are shown as plainly as a
/// great match.
struct RecommendationCard: View {
    let recommendation: Recommendation
    let isSample: Bool

    var body: some View {
        let r = recommendation
        VStack(alignment: .leading, spacing: 16) {
            heading
            FlowLayout(spacing: 8) {
                VerdictBadge(verdict: r.verdict)
                if r.isYourNude { NudeBadge() }
            }
            Text(RecsWording.confidence(r.confidence))
                .font(Theme.Typography.footnote)
                .foregroundStyle(.secondary)

            if let shade = r.shade {
                ShadeRow(shade: shade, title: "Your shade")
            } else {
                NoShadeRow()
            }
            if !r.otherShades.isEmpty {
                OtherShades(shades: r.otherShades)
            }
            if let range = r.range {
                RangeLine(range: range, isGap: r.verdict == .skip)
            }
            if let opacity = r.lipOpacity {
                OpacityBlock(note: opacity)
            }
            let reasons = RecsWording.reasons(r)
            if !reasons.isEmpty {
                CardSection(title: "Why") {
                    ForEach(reasons, id: \.self) { reason in
                        Bullet(text: reason)
                    }
                }
            }
            if !r.nuanceFits.isEmpty {
                CardSection(title: "With your nuances") {
                    ForEach(Array(r.nuanceFits.enumerated()), id: \.offset) { _, fit in
                        NuanceFitRow(fit: fit)
                    }
                }
            }
            let formula = RecsWording.formula(r.product)
            if !formula.isEmpty {
                CardSection(title: "Formula") {
                    ForEach(formula, id: \.label) { row in
                        FormulaRow(label: row.label, value: row.value)
                    }
                }
            }
            BuyBlock(offer: r.offer, isSample: isSample)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .softCard(fill: Theme.Palette.neutral)
        .overlay {
            if r.isYourNude {
                RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                    .strokeBorder(Theme.Palette.accent, lineWidth: 2)
            }
        }
        .accessibilityElement(children: .contain)
    }

    private var heading: some View {
        let product = recommendation.product
        let price = RecsWording.price(recommendation.offer)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(product.brand)
                    .font(Theme.Typography.subheadline)
                    .foregroundStyle(.secondary)
                if isSample {
                    Text("Sample")
                        .font(Theme.Typography.captionEmphasis)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Theme.Palette.lilac, in: Capsule())
                }
            }
            Text(product.productName)
                .font(Theme.Typography.title3)
                .accessibilityAddTraits(.isHeader)
            Text([RecsWording.productType(product.productType), price].compactMap(\.self).joined(separator: " · "))
                .font(Theme.Typography.footnote)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The verdict as an icon and words on a pastel fill; the words carry the meaning.
private struct VerdictBadge: View {
    let verdict: Verdict

    var body: some View {
        let words = RecsWording.verdict(verdict)
        Label(words.title, systemImage: words.symbol)
            .font(Theme.Typography.subheadlineEmphasis)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(fill, in: Capsule())
            .accessibilityLabel("Verdict: \(words.title)")
    }

    private var fill: Color {
        switch verdict {
        case .great: Theme.Palette.blush
        case .good: Theme.Palette.peach
        case .caution: Theme.Palette.lilac
        case .skip: Theme.Palette.surface
        }
    }
}

private struct NudeBadge: View {
    var body: some View {
        Label("Your nude", systemImage: "heart.fill")
            .font(Theme.Typography.subheadlineEmphasis)
            .foregroundStyle(Theme.Palette.accentLabel)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Theme.Palette.accent, in: Capsule())
            .accessibilityLabel("Close to your nude")
    }
}

/// A swatch on a light cream mat, so the colour reads true in dark mode too.
struct MattedSwatch: View {
    let lab: LabColor
    let size: CGFloat
    var round = false

    var body: some View {
        let radius = round ? size / 2 : Theme.Radius.swatch * size / 56
        Swatch(lab: lab, cornerRadius: radius)
            .frame(width: size, height: size)
            .padding(5)
            .background(Theme.Palette.neutral, in: RoundedRectangle(cornerRadius: radius + 5, style: .continuous))
            .environment(\.colorScheme, .light)
            .accessibilityHidden(true)
    }
}

/// The suggested shade: swatch, the shade's name, its colour in words, and its hex.
private struct ShadeRow: View {
    let shade: CatalogueShade
    let title: String
    @ScaledMetric(relativeTo: .headline) private var size: CGFloat = 56

    var body: some View {
        let colourName = RecsWording.colourName(shade)
        AdaptiveRow(spacing: 14) {
            if let lab = RecsWording.colour(shade) {
                MattedSwatch(lab: lab, size: min(size, 96))
            } else {
                UnknownSwatch(size: min(size, 96))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Theme.Typography.footnote).foregroundStyle(.secondary)
                Text(shade.shadeName).font(Theme.Typography.headline)
                if let colourName {
                    Text(colourName.sentenceCased).font(Theme.Typography.subheadline)
                }
                Text(shade.shadeColor.hex ?? "No colour listed")
                    .font(.subheadline.monospaced())
                    .foregroundStyle(.secondary)
                if let method = RecsWording.method(shade.shadeColor.method) {
                    Text(method).font(Theme.Typography.caption).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title): \(shade.shadeName)")
        .accessibilityValue(RecsWording.spokenColour(shade))
    }
}

/// No colour known: a dashed chip with a question mark, never an empty swatch that looks like a colour.
private struct UnknownSwatch: View {
    let size: CGFloat

    var body: some View {
        Circle()
            .strokeBorder(.secondary, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
            .overlay(Image(systemName: "questionmark").font(Theme.Typography.headline).foregroundStyle(.secondary))
            .frame(width: size, height: size)
            .padding(5)
            .accessibilityHidden(true)
    }
}

private struct NoShadeRow: View {
    @ScaledMetric(relativeTo: .headline) private var size: CGFloat = 56

    var body: some View {
        AdaptiveRow(spacing: 14) {
            UnknownSwatch(size: min(size, 96))
            VStack(alignment: .leading, spacing: 2) {
                Text("No shade to suggest").font(Theme.Typography.headline)
                Text("The reasons below say why.").font(Theme.Typography.subheadline).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct OtherShades: View {
    let shades: [CatalogueShade]
    @ScaledMetric(relativeTo: .footnote) private var size: CGFloat = 30

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Also worth a look").font(Theme.Typography.footnoteEmphasis)
            ForEach(shades) { shade in
                HStack(spacing: 10) {
                    if let lab = RecsWording.colour(shade) {
                        MattedSwatch(lab: lab, size: min(size, 60), round: true)
                    } else {
                        UnknownSwatch(size: min(size, 60))
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        Text(shade.shadeName).font(Theme.Typography.subheadlineEmphasis)
                        Text([RecsWording.colourName(shade)?.sentenceCased, shade.shadeColor.hex].compactMap(\.self).joined(separator: " · "))
                            .font(Theme.Typography.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Also worth a look: \(shade.shadeName)")
                .accessibilityValue(RecsWording.spokenColour(shade))
            }
        }
    }
}

/// How much of the range is near them; a missing shade is named as the brand's gap.
private struct RangeLine: View {
    let range: ShadeRange
    let isGap: Bool

    var body: some View {
        NoteRow(
            symbol: "square.stack.3d.up",
            title: "The range",
            text: range.summary + (isGap ? " That's a gap in the brand's range, not something about you." : "")
        )
    }
}

/// How much a lip product shows, and a plain warning when it likely won't show as swatched.
private struct OpacityBlock: View {
    let note: LipOpacityNote

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            NoteRow(symbol: "drop.halffull", title: "How much it shows", text: note.statement)
            if let warning = note.warning {
                NoteRow(symbol: "exclamationmark.circle", title: "On your lips", text: warning)
                    .padding(12)
                    .background(Theme.Palette.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
    }
}

private struct CardSection<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(Theme.Typography.headline)
                .accessibilityAddTraits(.isHeader)
            content
        }
    }
}

private struct Bullet: View {
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: "circle.fill")
                .font(.system(size: 6))
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            Text(text)
                .font(Theme.Typography.subheadline)
                .lineSpacing(Theme.Typography.lineSpacing)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct NuanceFitRow: View {
    let fit: NuanceFit
    @ScaledMetric(relativeTo: .subheadline) private var iconWidth: CGFloat = 22

    var body: some View {
        let handling = RecsWording.handling(fit.handling)
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: handling.symbol)
                .foregroundStyle(.tint)
                .frame(width: iconWidth)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(RecsWording.nuance(fit.nuance)).font(Theme.Typography.subheadlineEmphasis)
                Text(handling.title).font(Theme.Typography.footnoteEmphasis)
                if let note = RecsWording.note(fit) {
                    Text(note)
                        .font(Theme.Typography.footnote)
                        .foregroundStyle(.secondary)
                        .lineSpacing(Theme.Typography.lineSpacing)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct FormulaRow: View {
    let label: String
    let value: String
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .subheadline) private var labelWidth: CGFloat = 104

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
        layout {
            Text(label)
                .font(Theme.Typography.subheadlineEmphasis)
                .frame(minWidth: typeSize.isAccessibilitySize ? nil : labelWidth, alignment: .leading)
            Text(value)
                .font(Theme.Typography.subheadline)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Price and shops in their country. Sample products have nothing to buy, so their links never open.
private struct BuyBlock: View {
    let offer: Offer?
    let isSample: Bool

    var body: some View {
        if let offer {
            CardSection(title: "Where to buy") {
                if isSample {
                    Text("Sample product, so there's nothing to buy and the shop links are switched off.")
                        .font(Theme.Typography.footnote)
                        .foregroundStyle(.secondary)
                }
                if offer.buyLinks.isEmpty {
                    Text("No shop links yet.")
                        .font(Theme.Typography.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    FlowLayout(spacing: 8) {
                        ForEach(offer.buyLinks, id: \.url) { link in
                            if !isSample, let url = RecsWording.buyURL(link) {
                                Link(destination: url) {
                                    Label(link.store, systemImage: "bag")
                                        .font(Theme.Typography.subheadlineEmphasis)
                                }
                                .buttonStyle(.bordered)
                                .buttonBorderShape(.capsule)
                                .accessibilityHint("Opens the shop's page")
                            } else {
                                Label(link.store, systemImage: "bag")
                                    .font(Theme.Typography.subheadlineEmphasis)
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .overlay(Capsule().strokeBorder(Theme.Palette.hairline))
                                    .accessibilityLabel("\(link.store), link switched off")
                            }
                        }
                    }
                }
            }
        }
    }
}
