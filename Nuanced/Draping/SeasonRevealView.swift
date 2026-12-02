import Accessibility
import SwiftUI

/// The end of the draping: a held beat, then their season as the hero, then their palette
/// assembling underneath. Finishing hands everything back; sharing renders a card without their face
/// unless they ask for it. When there's no season to name, it says so and invites them to drape again,
/// and nothing is handed back.
struct SeasonRevealView: View {
    let model: DrapingModel
    /// Whether finishing saves to their profile now; otherwise the journey carries on and saves later.
    let savesToProfile: Bool
    let onFinish: () -> Void
    let onBack: () -> Void
    /// With no season: the rounds again.
    let onDrapeAgain: () -> Void
    /// With no season: on without one, saving nothing. `nil` hides the button.
    let onCarryOn: (() -> Void)?

    /// 0 the beat, 1 the season, 2 its tagline, 3 the photo's guess, then one section at a time.
    @State private var phase = 0
    @State private var includesPhoto = false
    @State private var card: UIImage?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    private static let sectionCount = 7
    private static let lastPhase = 3 + sectionCount

    var body: some View {
        if let result = model.result {
            seasonReveal(result)
        } else {
            noSeason
        }
    }

    private func seasonReveal(_ result: DrapingResult) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                header(result)
                if phase >= 3 {
                    Text(DrapingCopy.photoGuess(predicted: model.script.predicted?.season, verdict: result.verdict, compared: model.sequence.comparedAxes))
                        .font(Theme.Typography.subheadline)
                        .foregroundStyle(.secondary)
                        .lineSpacing(Theme.Typography.lineSpacing)
                        .fixedSize(horizontal: false, vertical: true)
                        .transition(appear)
                }
                sections(result.palette)
                if phase >= Self.lastPhase {
                    share(result)
                        .transition(appear)
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 8)
            .padding(.bottom, 24)
            .animation(reduceMotion ? .easeInOut(duration: 0.35) : .spring(duration: 0.6, bounce: 0.2), value: phase)
        }
        .safeAreaInset(edge: .top) { topBar(showsAll: phase < Self.lastPhase) }
        .bottomAction {
            Button(action: onFinish) {
                if savesToProfile {
                    PrimaryLabel(title: "Save to my profile", systemImage: "heart")
                } else {
                    PrimaryLabel(title: "Continue")
                }
            }
            .primaryButtonStyle()
        }
        .themedScreen()
        .task { await reveal(result) }
        .task(id: includesPhoto) { renderCard(result) }
    }

    /// No season to name: said warmly, with the rounds one tap away. Nothing is saved from here.
    private var noSeason: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(DrapingCopy.noSeasonTitle)
                    .font(Theme.Typography.title)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text(DrapingCopy.noSeasonBody)
                    .font(Theme.Typography.body)
                    .foregroundStyle(.secondary)
                    .lineSpacing(Theme.Typography.lineSpacing)
                    .fixedSize(horizontal: false, vertical: true)
                if let onCarryOn {
                    Button(action: onCarryOn) {
                        DrapeButtonLabel(title: LocalizedStringKey(DrapingCopy.carryOnWithoutSeason))
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .controlSize(.large)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 24)
            .padding(.top, 60)
            .padding(.bottom, 24)
        }
        .safeAreaInset(edge: .top) { topBar(showsAll: false) }
        .bottomAction {
            Button(action: onDrapeAgain) {
                PrimaryLabel(title: LocalizedStringKey(DrapingCopy.drapeAgain), systemImage: "sparkles")
            }
            .primaryButtonStyle()
        }
        .themedScreen()
        .task {
            AccessibilityNotification.Announcement("\(DrapingCopy.noSeasonTitle). \(DrapingCopy.noSeasonBody)").post()
        }
    }

    private var appear: AnyTransition {
        reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 16)).combined(with: .scale(scale: 0.97, anchor: .top))
    }

    private func topBar(showsAll: Bool) -> some View {
        HStack {
            Button(action: onBack) {
                Image(systemName: "chevron.backward")
                    .font(Theme.Typography.headline)
                    .frame(width: 44, height: 44)
                    .background(Theme.Palette.surface, in: Circle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.Palette.ink)
            .accessibilityLabel("Back to the last cloths")
            Spacer()
            if showsAll {
                Button("Show all") { phase = Self.lastPhase }
                    .font(Theme.Typography.subheadlineEmphasis)
                    .foregroundStyle(Theme.Palette.accent)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 4)
        .background(Theme.Palette.background)
    }

    /// Paced like an analyst's reveal: a beat, the name, then the rest.
    private func reveal(_ result: DrapingResult) async {
        guard phase == 0 else { return }
        AccessibilityNotification.Announcement(DrapingCopy.revealBeat).post()
        try? await Task.sleep(for: .seconds(1.6))
        guard !Task.isCancelled else { return }
        phase = 1
        AccessibilityNotification.Announcement(DrapingCopy.revealAnnouncement(result.verdict, tagline: result.palette.tagline)).post()
        for next in 2...Self.lastPhase where phase < next {
            try? await Task.sleep(for: .seconds(next == 2 ? 0.9 : 0.4))
            guard !Task.isCancelled, phase < next else { return }
            phase = next
        }
    }

    @ViewBuilder
    private func header(_ result: DrapingResult) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if phase == 0 {
                Text(DrapingCopy.revealBeat)
                    .font(Theme.Typography.title2)
                    .foregroundStyle(.secondary)
                    .padding(.top, 60)
                    .transition(.opacity)
            } else {
                Text(DrapingCopy.revealEyebrow)
                    .font(Theme.Typography.subheadlineEmphasis)
                    .foregroundStyle(.secondary)
                SeasonName(headline: DrapingCopy.seasonHeadline(result.verdict.season, basis: result.verdict.basis), reduceMotion: reduceMotion)
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.8).combined(with: .opacity))
                if phase >= 2 {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(result.palette.tagline)
                            .font(Theme.Typography.lead)
                            .fixedSize(horizontal: false, vertical: true)
                        if let runnerUp = result.verdict.runnerUp {
                            Text(DrapingCopy.runnerUp(runnerUp))
                                .font(Theme.Typography.bodyEmphasis)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .transition(appear)
                    ColourRibbon(swatches: result.palette.mainColors)
                        .transition(appear)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func sections(_ palette: DrapedPalette) -> some View {
        let groups: [(String, [DrapeSwatch], String?)] = [
            (DrapingCopy.mainTitle, palette.mainColors, palette.headline),
            (DrapingCopy.neutralsTitle, palette.neutrals, nil),
            (DrapingCopy.accentsTitle, palette.accents, nil),
        ]
        ForEach(Array(groups.enumerated()), id: \.offset) { index, group in
            if phase >= 4 + index {
                SwatchSection(title: group.0, note: group.2, swatches: group.1, typeSize: typeSize)
                    .transition(appear)
            }
        }
        if phase >= 7 {
            MetalSection(metal: palette.bestMetal, note: palette.metalNote)
                .transition(appear)
        }
        if phase >= 8 {
            SwatchSection(title: DrapingCopy.lipsTitle, note: nil, swatches: palette.lipFamilies, typeSize: typeSize)
                .transition(appear)
            SwatchSection(title: DrapingCopy.blushTitle, note: nil, swatches: palette.blushFamilies, typeSize: typeSize)
                .transition(appear)
        }
        if phase >= 9 {
            SwatchSection(title: DrapingCopy.skipTitle, note: DrapingCopy.skipNote, swatches: palette.avoid, typeSize: typeSize, small: true)
                .transition(appear)
        }
    }

    private func share(_ result: DrapingResult) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Share your palette")
                .font(Theme.Typography.title3)
                .accessibilityAddTraits(.isHeader)
            Toggle(isOn: $includesPhoto) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Include my photo").font(Theme.Typography.bodyEmphasis)
                    Text("Off by default: the card shows only your season and colours.")
                        .font(Theme.Typography.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .tint(Theme.Palette.accent)
            if let card {
                Image(uiImage: card)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: 260)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.inner, style: .continuous))
                    .shadow(color: Theme.Palette.ink.opacity(0.12), radius: 12, y: 6)
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel(includesPhoto ? "Your palette card, with your photo" : "Your palette card, without your photo")
                ShareLink(
                    item: Image(uiImage: card),
                    preview: SharePreview(DrapingCopy.shareTitle, image: Image(uiImage: card))
                ) {
                    DrapeButtonLabel(title: "Share my palette card", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
            }
        }
        .padding(20)
        .softCard(fill: Theme.Palette.neutral)
    }

    private func renderCard(_ result: DrapingResult) {
        let content = PaletteCardContent(
            result: result, faceCrop: PaletteCardContent.faceCrop(photo: model.photo, scan: model.scan), includesPhoto: includesPhoto
        )
        card = PaletteCardRenderer.render(content)
    }
}

/// The season's name, big and soft, with a few sparkles that settle around it.
private struct SeasonName: View {
    let headline: String
    let reduceMotion: Bool
    @State private var settled = false

    var body: some View {
        Text(headline)
            .font(Theme.Typography.display)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
            .overlay(alignment: .topTrailing) {
                Image(systemName: "sparkles")
                    .font(Theme.Typography.title2)
                    .foregroundStyle(Theme.Palette.accent)
                    .scaleEffect(settled || reduceMotion ? 1 : 0.3)
                    .rotationEffect(.degrees(settled || reduceMotion ? 0 : -40))
                    .opacity(settled ? 1 : 0)
                    .offset(x: 18, y: -16)
                    .accessibilityHidden(true)
            }
            .onAppear {
                withAnimation(reduceMotion ? .easeInOut(duration: 0.3) : .spring(duration: 0.7, bounce: 0.45).delay(0.15)) { settled = true }
            }
    }
}

/// Their main colours as overlapping dots, a quick taste before the full palette.
private struct ColourRibbon: View {
    let swatches: [DrapeSwatch]
    @ScaledMetric(relativeTo: .title) private var size: CGFloat = 40

    var body: some View {
        HStack(spacing: -size * 0.28) {
            ForEach(swatches) { swatch in
                Circle()
                    .fill(Color(lab: swatch.lab))
                    .overlay(Circle().strokeBorder(Theme.Palette.background, lineWidth: 2))
                    .frame(width: min(size, 64), height: min(size, 64))
            }
        }
        .accessibilityHidden(true)
    }
}

/// A titled group of colours, each with its name and hex.
private struct SwatchSection: View {
    let title: String
    let note: String?
    let swatches: [DrapeSwatch]
    let typeSize: DynamicTypeSize
    var small = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(Theme.Typography.title3)
                .accessibilityAddTraits(.isHeader)
            if let note {
                Text(note)
                    .font(Theme.Typography.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            let minimum: CGFloat = typeSize.isAccessibilitySize ? 400 : (small ? 92 : 100)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: minimum), spacing: 12, alignment: .top)], alignment: .leading, spacing: 14) {
                ForEach(swatches) { swatch in
                    SwatchTile(swatch: swatch, small: small, horizontal: typeSize.isAccessibilitySize)
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .softCard(fill: Theme.Palette.neutral)
    }
}

private struct SwatchTile: View {
    let swatch: DrapeSwatch
    let small: Bool
    let horizontal: Bool

    @ScaledMetric(relativeTo: .headline) private var chip: CGFloat = 56

    var body: some View {
        let side = min(small ? chip * 0.75 : chip, 88)
        let layout = horizontal ? AnyLayout(HStackLayout(spacing: 12)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
        layout {
            RoundedRectangle(cornerRadius: Theme.Radius.swatch * 0.7, style: .continuous)
                .fill(Color(lab: swatch.lab))
                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.swatch * 0.7, style: .continuous).strokeBorder(Theme.Palette.hairline, lineWidth: 1))
                .frame(width: horizontal ? side : nil, height: side)
                .frame(maxWidth: horizontal ? side : .infinity)
            VStack(alignment: .leading, spacing: 1) {
                Text(swatch.name.sentenceCased)
                    .font(small ? Theme.Typography.footnoteEmphasis : Theme.Typography.subheadlineEmphasis)
                    .fixedSize(horizontal: false, vertical: true)
                Text(swatch.hex)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(DrapingCopy.spoken(swatch))
    }
}

private struct MetalSection: View {
    let metal: DrapeSwatch
    let note: String

    @ScaledMetric(relativeTo: .headline) private var size: CGFloat = 64

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            Circle()
                .fill(LinearGradient(gradient: ClothPainter.metalShading(metal.lab), startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(Circle().strokeBorder(.black.opacity(0.25), lineWidth: 1))
                .frame(width: min(size, 96), height: min(size, 96))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(DrapingCopy.metalTitle)
                    .font(Theme.Typography.subheadlineEmphasis)
                    .foregroundStyle(.secondary)
                Text(metal.name.sentenceCased).font(Theme.Typography.title3)
                Text(metal.hex).font(.subheadline.monospaced()).foregroundStyle(.secondary)
                Text(note)
                    .font(Theme.Typography.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(18)
        .softCard(fill: Theme.Palette.neutral)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(DrapingCopy.metalTitle)
        .accessibilityValue("\(DrapingCopy.spoken(metal)). \(note)")
    }
}
