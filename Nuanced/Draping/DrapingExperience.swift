import FaceScan
import SwiftUI
import ToneProfile

/// The draping: a guided, full-screen colour analysis on their own photo, ending in their season.
///
/// Push it after the profile step and save the result:
///
///     DrapingExperience(photo: outcome.image, scan: outcome.result, profile: profile,
///                       confirmedDepth: journey.state.depth?.level, savesToProfile: hasProfile) { result in
///         // result.verdict (season), result.palette, result.choices
///     }
///
/// It hides the navigation bar and has its own back control: back from the first step dismisses it.
/// A draping left part-way is kept (`DrapingProgressStore`), so coming back to the same scan resumes
/// it; finishing clears it, and `DrapingProgressStore.deleteEverything()` clears it from a profile delete.
///
/// `onFinish` is only called with a season. When there's none to name, the reveal invites them to drape
/// again, and `onContinueWithoutSeason` (when given) lets them carry on without saving one.
struct DrapingExperience: View {
    private let onFinish: (DrapingResult) -> Void
    private let onContinueWithoutSeason: (() -> Void)?
    private let progressStore: DrapingProgressStore?
    private let savesToProfile: Bool
    @State private var model: DrapingModel
    /// The tallest the panel has been.
    @State private var panelHeight: CGFloat = 0
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    /// - Parameter savesToProfile: Whether finishing saves the season to their profile right away
    ///   (someone who already has one). The reveal's button then says "Save to my profile"; otherwise
    ///   "Continue", as the season is saved with the profile later in the journey.
    /// - Parameter onContinueWithoutSeason: When the draping ends with no season to name: moves on
    ///   without one. Nothing is saved. `nil` leaves only "Drape again" and back.
    init(
        photo: CGImage, scan: FaceScanResult, profile: PersonalColorProfile, confirmedDepth: DepthLevel? = nil,
        savesToProfile: Bool = false, onContinueWithoutSeason: (() -> Void)? = nil, onFinish: @escaping (DrapingResult) -> Void
    ) {
        let script = DrapingScript.forPerson(profile, confirmedDepth: confirmedDepth)
        self.init(
            model: DrapingModel(script: script, photo: photo, scan: scan), progressStore: .standard,
            savesToProfile: savesToProfile, onContinueWithoutSeason: onContinueWithoutSeason, onFinish: onFinish
        )
    }

    /// With a model made elsewhere: previews, screenshots and tests, which pass no store so nothing
    /// saved replaces the state they set up, and nothing is kept.
    init(
        model: DrapingModel, progressStore: DrapingProgressStore?, savesToProfile: Bool = false,
        onContinueWithoutSeason: (() -> Void)? = nil, onFinish: @escaping (DrapingResult) -> Void
    ) {
        _model = State(initialValue: model)
        self.progressStore = progressStore
        self.savesToProfile = savesToProfile
        self.onContinueWithoutSeason = onContinueWithoutSeason
        self.onFinish = onFinish
    }

    var body: some View {
        let carryOn: (() -> Void)? = onContinueWithoutSeason == nil ? nil : { continueWithoutSeason() }
        return ZStack {
            if model.sequence.isRevealed {
                SeasonRevealView(
                    model: model, savesToProfile: savesToProfile, onFinish: finish, onBack: { _ = model.back() },
                    onDrapeAgain: { model.drapeAgain() }, onCarryOn: carryOn
                )
                .transition(.opacity)
            } else {
                drapeScreen
                    .transition(.opacity)
            }
        }
        .animation(Theme.Motion.gentle(reduceMotion), value: model.sequence.isRevealed)
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            model.reduceMotion = reduceMotion
            model.voiceOver = voiceOver
            model.resume(progressStore?.load())
            model.start()
        }
        .onDisappear { model.stop() }
        .onChange(of: model.sequence) { progressStore?.save(model.progress) }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { model.dragCancelled() }
        }
        .onChange(of: reduceMotion) { model.reduceMotion = $1 }
        .onChange(of: voiceOver) { model.voiceOver = $1 }
        .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.6), trigger: model.flips)
        .sensoryFeedback(.success, trigger: model.delights)
        .sensoryFeedback(.selection, trigger: model.picks)
    }

    private func finish() {
        guard let result = model.result else { return }
        progressStore?.clear()
        onFinish(result)
    }

    private func continueWithoutSeason() {
        progressStore?.clear()
        onContinueWithoutSeason?()
    }

    private var drapeScreen: some View {
        GeometryReader { geometry in
            ZStack {
                // The face stays put, like a client sitting still: room is kept for the tallest panel
                // so far (and about half the screen from the start), so the photo never re-frames
                // when a line or a row of buttons comes and goes.
                DrapeStage(
                    model: model,
                    insets: EdgeInsets(
                        top: geometry.safeAreaInsets.top + 60, leading: 12,
                        bottom: geometry.safeAreaInsets.bottom + max(panelHeight, geometry.size.height * 0.5) + 16, trailing: 12
                    )
                )
                .ignoresSafeArea()
                VStack(spacing: 0) {
                    topBar
                    Spacer(minLength: 0)
                    DrapingPanel(model: model, maxHeight: geometry.size.height * 0.55)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { panelHeight = max(panelHeight, $0) }
                        .padding(.horizontal, 12)
                        .padding(.bottom, 8)
                }
            }
        }
        .themedText()
    }

    private var topBar: some View {
        HStack {
            Button {
                if !model.back() { dismiss() }
            } label: {
                Image(systemName: "chevron.backward")
                    .font(Theme.Typography.headline)
                    .frame(width: 44, height: 44)
                    .background(.regularMaterial, in: Circle())
            }
            .accessibilityLabel("Back")
            Spacer()
            Button(action: model.skip) {
                Text("Skip")
                    .font(Theme.Typography.headline)
                    .padding(.horizontal, 18)
                    .frame(minHeight: 44)
                    .background(.regularMaterial, in: Capsule())
            }
            .accessibilityHint("Moves on without choosing.")
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.Palette.ink)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .padding(.horizontal, 16)
        .padding(.top, 4)
    }
}

/// The words and controls under the photo, on plain cream so the drape colours read true.
private struct DrapingPanel: View {
    let model: DrapingModel
    let maxHeight: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The words' natural height, and the drape's name with the controls under them.
    @State private var wordsHeight: CGFloat = 0
    @State private var pinnedHeight: CGFloat = 0

    private static let padding: CGFloat = 20
    private static let spacing: CGFloat = 12

    /// Only the words scroll when text is large, within what's left of `maxHeight` (always room for a
    /// few lines); the drape's name and the controls always stay in view, even if that makes the panel
    /// taller than `maxHeight`.
    var body: some View {
        let stage = model.sequence.stage
        let room = max(maxHeight - pinnedHeight - 2 * Self.padding - Self.spacing, 96)
        VStack(alignment: .leading, spacing: Self.spacing) {
            ScrollView {
                words(stage)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { wordsHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: min(wordsHeight, room))
            // When the words run on, they fade out at the bottom so it's clear there's more to scroll.
            .mask {
                LinearGradient(
                    stops: [.init(color: .black, location: 0), .init(color: .black, location: wordsHeight > room ? 0.8 : 1), .init(color: wordsHeight > room ? .clear : .black, location: 1)],
                    startPoint: .top, endPoint: .bottom
                )
            }
            VStack(alignment: .leading, spacing: Self.spacing) {
                if let cloth = model.topCloth, let step = model.step {
                    DrapeNameTag(
                        swatch: cloth.swatch, isMetal: step.isMetal,
                        position: step.cloths.count > 1 ? "\(model.sequence.topPosition) of \(step.cloths.count)" : nil,
                        isChosen: model.sequence.choice?.id == cloth.id
                    )
                }
                controls(stage)
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { pinnedHeight = $0 }
        }
        .padding(Self.padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .background(Theme.Palette.background, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .shadow(color: .black.opacity(0.18), radius: 20, y: 6)
        .animation(Theme.Motion.gentle(reduceMotion), value: title(stage))
    }

    private func words(_ stage: DrapingSequence.Stage) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(DrapingCopy.eyebrow(stage, dimension: model.step?.dimension))
                .font(Theme.Typography.footnoteEmphasis)
                .foregroundStyle(.secondary)
            Text(title(stage))
                .font(Theme.Typography.title3)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .id(title(stage))
                .transition(.opacity)
            if let detail = detail(stage) {
                Text(detail)
                    .font(Theme.Typography.subheadline)
                    .foregroundStyle(.secondary)
                    .lineSpacing(Theme.Typography.lineSpacing)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let feedback = model.feedback, stage != .opener {
                FeedbackRow(text: model.line ?? DrapingCopy.feedback(feedback))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The app asks in its own voice; what each round compares is in the eyebrow and the detail.
    private func title(_ stage: DrapingSequence.Stage) -> String {
        switch stage {
        case .opener: model.line ?? DrapingCopy.openerIntro
        case .round: DrapingCopy.roundQuestion
        case .metals: DrapingCopy.metalQuestion
        case .reveal: ""
        }
    }

    private func detail(_ stage: DrapingSequence.Stage) -> String? {
        switch stage {
        case .opener, .reveal: nil
        case .round, .metals: model.feedback == nil ? model.step?.teaches : nil
        }
    }

    @ViewBuilder
    private func controls(_ stage: DrapingSequence.Stage) -> some View {
        let sequence = model.sequence
        if stage == .opener && !model.openerHandedOver {
            EmptyView()
        } else {
            VStack(spacing: 10) {
                AdaptiveRow(spacing: 10) {
                    Button(action: model.putBack) {
                        DrapeButtonLabel(title: "Put back", systemImage: "arrow.uturn.backward")
                    }
                    .disabled(!sequence.canPutBack)
                    .accessibilityHint("Lays the last cloth back on top, to compare.")
                    Button(action: model.flip) {
                        DrapeButtonLabel(title: "Next cloth", systemImage: "hand.draw")
                    }
                    .disabled(!sequence.canLift)
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                // Kept side by side at the largest text sizes, so the photo keeps its room; tapping or
                // swiping the cloth (or VoiceOver's adjustable action) does the same.
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                primary(stage)
            }
        }
    }

    @ViewBuilder
    private func primary(_ stage: DrapingSequence.Stage) -> some View {
        let sequence = model.sequence
        if stage == .opener {
            Button(action: model.next) { PrimaryLabel(title: "Continue") }
                .primaryButtonStyle()
        } else if let choice = sequence.choice {
            if choice.id != sequence.top?.id {
                Button(action: model.choose) {
                    DrapeButtonLabel(title: "Pick this one instead", systemImage: "sparkle")
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
            }
            Button(action: model.next) { PrimaryLabel(title: "Next") }
                .primaryButtonStyle()
        } else {
            Button(action: model.choose) { PrimaryLabel(title: "This one", systemImage: "sparkles") }
                .primaryButtonStyle()
                .accessibilityHint("Picks the cloth on top.")
        }
    }
}

/// The drape on top, by name and hex, so nothing depends on seeing the colour.
private struct DrapeNameTag: View {
    let swatch: DrapeSwatch
    let isMetal: Bool
    let position: String?
    let isChosen: Bool

    @ScaledMetric(relativeTo: .headline) private var size: CGFloat = 34

    var body: some View {
        let side = min(size, 60)
        AdaptiveRow(spacing: 12) {
            HStack(spacing: 12) {
                Circle()
                    .fill(isMetal ? AnyShapeStyle(LinearGradient(gradient: ClothPainter.metalShading(swatch.lab), startPoint: .topLeading, endPoint: .bottomTrailing)) : AnyShapeStyle(Color(lab: swatch.lab)))
                    .overlay(Circle().strokeBorder(Theme.Palette.hairline, lineWidth: 1))
                    .frame(width: side, height: side)
                VStack(alignment: .leading, spacing: 1) {
                    Text(swatch.name.sentenceCased).font(Theme.Typography.headline)
                    Text(swatch.hex).font(.subheadline.monospaced()).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                if isChosen {
                    Label("Your pick", systemImage: "checkmark.circle.fill")
                        .font(Theme.Typography.footnoteEmphasis)
                        .foregroundStyle(Theme.Palette.accent)
                }
                if let position {
                    Text(position).font(Theme.Typography.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .padding(12)
        .background(Theme.Palette.neutral, in: RoundedRectangle(cornerRadius: Theme.Radius.inner, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("On top")
        .accessibilityValue(
            DrapingCopy.spoken(swatch) + (position.map { ". \($0)" } ?? "") + (isChosen ? ". Your pick" : "")
        )
    }
}

private struct FeedbackRow: View {
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(text, systemImage: "sparkles")
                .font(Theme.Typography.headline)
                .foregroundStyle(Theme.Palette.ink)
            Text(DrapingCopy.choiceWins)
                .font(Theme.Typography.footnote)
                .foregroundStyle(.secondary)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}

/// A bordered button's label in the theme's type, matching `PrimaryLabel`.
struct DrapeButtonLabel: View {
    let title: LocalizedStringKey
    var systemImage: String?

    var body: some View {
        Group {
            if let systemImage {
                Label(title, systemImage: systemImage)
            } else {
                Text(title)
            }
        }
        .font(Theme.Typography.headline)
        .foregroundStyle(Theme.Palette.accent)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 4)
    }
}
