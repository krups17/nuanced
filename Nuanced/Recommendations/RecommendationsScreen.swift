import Recs
import SwiftUI
import ToneProfile

/// Products matched to the person's colours and nuances, on this phone. Pushed from the profile home.
struct RecommendationsScreen: View {
    @State private var model: RecommendationsModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let defaults: UserDefaults

    /// The country they chose, kept between visits.
    static let marketKey = "recommendations.market"

    init(
        profile: PersonalProfile, category: MakeupCategory = .lips, setup: CatalogueSetup = .shared,
        defaults: UserDefaults = .standard
    ) {
        self.defaults = defaults
        let chosen = defaults.string(forKey: Self.marketKey).flatMap(Market.init(rawValue:))
        let model = RecommendationsModel(profile: profile, market: chosen ?? .from(region: Locale.current.region), setup: setup)
        model.category = category
        _model = State(initialValue: model)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                if model.isSample { SampleBanner() }
                CategoryPicker(selection: $model.category)
                content
                    .animation(Theme.Motion.gentle(reduceMotion), value: model.state)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
        }
        .scrollBounceBehavior(.basedOnSize)
        .navigationTitle("My recommendations")
        .navigationBarTitleDisplayMode(.inline)
        .themedScreen()
        .task(id: model.request) { await model.load() }
        .onChange(of: model.market) { _, market in
            defaults.set(market.rawValue, forKey: Self.marketKey)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Picked for you")
                .font(Theme.Typography.title)
                .accessibilityAddTraits(.isHeader)
            Text("Matched on this phone to your colours and the things makeup should know about you. Your profile never leaves it.")
                .font(Theme.Typography.subheadline)
                .foregroundStyle(.secondary)
                .lineSpacing(Theme.Typography.lineSpacing)
            Menu {
                Picker("Shopping in", selection: $model.market) {
                    ForEach(Market.allCases, id: \.self) { market in
                        Text(RecsWording.countryName(market)).tag(market)
                    }
                }
            } label: {
                Label("Shopping in \(RecsWording.countryName(model.market))", systemImage: "mappin.and.ellipse")
                    .font(Theme.Typography.subheadlineEmphasis)
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .accessibilityHint("Changes which country's products and prices are shown")
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .loading:
            HStack(spacing: 14) {
                ProgressView()
                Text("Matching products to your colours…")
                    .font(Theme.Typography.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .softCard(radius: Theme.Radius.inner)
            .accessibilityElement(children: .combine)
        case .needsScan:
            StateCard(
                symbol: "camera",
                title: "A new scan will help",
                text: "Your latest scan doesn't have a skin colour reading, so there's nothing to match products to yet. Scanning again in soft daylight usually gets one."
            )
        case .unavailable:
            StateCard(
                symbol: "wifi.slash",
                title: "Can't load products right now",
                text: "There's no saved copy on this phone yet, and the catalogue couldn't be reached. Check your connection and try again.",
                action: ("Try again", model.retry)
            )
        case .loaded(let loaded):
            LoadedRecommendations(loaded: loaded, isSample: model.isSample)
        }
    }
}

private struct LoadedRecommendations: View {
    let loaded: RecommendationsModel.Loaded
    let isSample: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text(RecsWording.scope(loaded.category))
                .font(Theme.Typography.footnote)
                .foregroundStyle(.secondary)
            if loaded.isStale {
                StateCard(symbol: "clock.arrow.circlepath", title: "Saved products", text: RecsWording.stale(since: loaded.downloadedAt))
            }
            if let nude = loaded.result.yourNude {
                YourNudeCard(nude: nude)
            }
            if !loaded.notes.isEmpty {
                NotesCard(notes: loaded.notes)
            }
            if loaded.nothingSuitable {
                let words = RecsWording.nothingSuitable(loaded)
                StateCard(symbol: "heart.text.square", title: words.title, text: words.text)
            }
            ForEach(loaded.suggestions) { recommendation in
                RecommendationCard(recommendation: recommendation, isSample: isSample)
            }
            if !loaded.gaps.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Ranges that miss your shade")
                        .font(Theme.Typography.title3)
                        .accessibilityAddTraits(.isHeader)
                    Text("Shown so you know where not to look. A missing shade is the brand's gap, not yours.")
                        .font(Theme.Typography.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(.top, 8)
                ForEach(loaded.gaps) { recommendation in
                    RecommendationCard(recommendation: recommendation, isSample: isSample)
                }
            }
        }
    }
}

/// Says plainly that these products aren't real yet.
private struct SampleBanner: View {
    var body: some View {
        NoteRow(
            symbol: "testtube.2",
            title: "Sample products",
            text: "These are made-up products that show how matching works. Real ones will appear here once the live catalogue is switched on. Prices and shops are examples, and nothing links out."
        )
        .padding(16)
        .softCard(radius: Theme.Radius.inner, fill: Theme.Palette.lilac)
    }
}

private struct CategoryPicker: View {
    @Binding var selection: MakeupCategory

    var body: some View {
        FlowLayout(spacing: 8) {
            ForEach(MakeupCategory.allCases, id: \.self) { category in
                let selected = category == selection
                Button { selection = category } label: {
                    Label(RecsWording.title(category), systemImage: symbol(category))
                        .font(Theme.Typography.subheadlineEmphasis)
                        .foregroundStyle(selected ? Theme.Palette.accentLabel : Theme.Palette.ink)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(selected ? Theme.Palette.accent : Theme.Palette.surface, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .sensoryFeedback(.selection, trigger: selection)
    }

    private func symbol(_ category: MakeupCategory) -> String {
        switch category {
        case .lips: "mouth"
        case .foundationConcealer: "drop.halffull"
        case .blushBronzer: "sun.max"
        case .eyes: "eye"
        }
    }
}

/// An icon, a title and a sentence on a soft card, with an optional action.
private struct StateCard: View {
    let symbol: String
    let title: String
    let text: String
    var action: (title: String, run: () -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            NoteRow(symbol: symbol, title: title, text: text)
            if let action {
                Button(action: action.run) {
                    Label(action.title, systemImage: "arrow.clockwise")
                        .font(Theme.Typography.subheadlineEmphasis)
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .softCard(radius: Theme.Radius.inner)
    }
}

/// What the matcher wants them to know about the list as a whole.
private struct NotesCard: View {
    let notes: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("About these matches")
                .font(Theme.Typography.headline)
                .accessibilityAddTraits(.isHeader)
            ForEach(notes, id: \.self) { note in
                Label {
                    Text(note)
                        .font(Theme.Typography.subheadline)
                        .lineSpacing(Theme.Typography.lineSpacing)
                } icon: {
                    Image(systemName: "info.circle").foregroundStyle(.tint)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .softCard(radius: Theme.Radius.inner)
    }
}

/// Their own lip colour, the shade lips products are compared with.
private struct YourNudeCard: View {
    let nude: YourNude
    @ScaledMetric(relativeTo: .headline) private var size: CGFloat = 52

    var body: some View {
        AdaptiveRow {
            MattedSwatch(lab: nude.color, size: min(size, 88), round: true)
            VStack(alignment: .leading, spacing: 4) {
                Label("Your nude", systemImage: "heart.fill")
                    .font(Theme.Typography.headline)
                Text(nude.note)
                    .font(Theme.Typography.subheadline)
                    .foregroundStyle(.secondary)
                    .lineSpacing(Theme.Typography.lineSpacing)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(16)
        .softCard(radius: Theme.Radius.inner, fill: Theme.Palette.neutral)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Your nude")
        .accessibilityValue(nude.note)
    }
}

#if DEBUG
#Preview {
    if let outcome = PreviewSamples.outcome {
        let profile = PersonalProfile(
            now: .now,
            scan: ScanRecord(date: .now, result: outcome.result, colourProfile: try? ToneProfiler().profile(outcome.result)))
        NavigationStack { RecommendationsScreen(profile: profile) }
    }
}
#endif
