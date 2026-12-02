import FaceScan
import SwiftUI

/// One card with the person's colours and nuances in plain words, worth keeping.
struct PortraitView: View {
    let journey: JourneyModel
    /// Saves into the profile and answers the depth question a rescan can raise.
    let model: AppModel

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var stage = 0
    @State private var nickname = ""
    @State private var keepPhoto = false
    @State private var confirmingLeave = false
    @ScaledMetric(relativeTo: .title) private var faceSize: CGFloat = 76

    private let stages = 5

    var body: some View {
        let isNew = model.profile == nil
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                card
                saveOptions(isNew: isNew)
                    .appear(stage >= stages, reduceMotion: reduceMotion)
                if let error = model.storeError {
                    NoteRow(symbol: "exclamationmark.circle", title: "Not saved", text: error)
                        .padding(16)
                        .softCard(radius: Theme.Radius.inner)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Your portrait")
        .navigationBarTitleDisplayMode(.inline)
        // Back fixes an earlier answer and "Not now" leaves unsaved; neither while the depth question is up.
        .navigationBarBackButtonHidden(model.pendingDepth != nil)
        .toolbar {
            if model.pendingDepth == nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Not now") { confirmingLeave = true }
                }
            }
        }
        .alert("Leave without saving?", isPresented: $confirmingLeave) {
            Button("Leave", role: .destructive, action: model.leaveJourney)
            Button("Keep going", role: .cancel) {}
        } message: {
            Text(model.leaveJourneyMessage)
        }
        .themedScreen()
        .bottomAction {
            Button {
                model.saveJourney(nickname: nickname, keepPhoto: keepPhoto)
            } label: {
                PrimaryLabel(title: isNew ? "Save my profile" : "Update my profile", systemImage: "heart")
            }
            .primaryButtonStyle()
        }
        .confirmationDialog(
            "Which depth is you?",
            // Both answers are plain buttons: a cancel-role button isn't shown when the dialog is a popover.
            // Tapping outside keeps the confirmed depth, a moment later so a tapped button answers first.
            isPresented: Binding(get: { model.pendingDepth != nil }, set: { presented in
                guard !presented else { return }
                Task { if model.pendingDepth != nil { model.resolvePendingDepth(replace: false) } }
            }),
            titleVisibility: .visible,
            presenting: model.pendingDepth
        ) { new in
            Button("Use \(ProfileWording.word(for: new.level))") { model.resolvePendingDepth(replace: true) }
            Button("Keep \(confirmedWord)") { model.resolvePendingDepth(replace: false) }
        } message: { new in
            Text("You told us \(confirmedWord) before. This time you chose \(ProfileWording.word(for: new.level)).")
        }
        .task { await assemble() }
    }

    private var confirmedWord: String {
        model.profile?.confirmedDepth.map { ProfileWording.word(for: $0.level) } ?? "your earlier depth"
    }

    /// A name and a photo for a new profile; on a rescan, only whether to use this photo.
    private func saveOptions(isNew: Bool) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(isNew ? "Make it yours" : "Add this scan to your profile")
                .font(Theme.Typography.title3)
                .accessibilityAddTraits(.isHeader)
            if isNew {
                VStack(alignment: .leading, spacing: 6) {
                    Text("What should we call you?").font(Theme.Typography.subheadlineEmphasis)
                    TextField("A nickname (optional)", text: $nickname)
                        .textContentType(.nickname)
                        .submitLabel(.done)
                        .padding(12)
                        .background(Theme.Palette.background, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }
            let hasPhoto = !isNew && model.profile?.keepsPhoto == true
            Toggle(isOn: $keepPhoto) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(hasPhoto ? "Use this photo as my picture" : "Keep this photo as my picture")
                        .font(Theme.Typography.bodyEmphasis)
                    Text(keepPhoto
                         ? "A small copy is saved on this phone only."
                         : hasPhoto ? "Off: your current picture stays." : "Off: your initials instead, and no photo is saved.")
                        .font(Theme.Typography.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .tint(Theme.Palette.accent)
            Label("Your profile stays on this phone. Recommendations will start from it.", systemImage: "lock")
                .font(Theme.Typography.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .softCard()
    }

    private var card: some View {
        let result = journey.outcome.result
        let nuances = journey.state.nuances
        return VStack(alignment: .leading, spacing: 22) {
            HStack(spacing: 16) {
                faceThumbnail
                VStack(alignment: .leading, spacing: 4) {
                    Text("Your colours, in detail")
                        .font(Theme.Typography.title2)
                        .accessibilityAddTraits(.isHeader)
                    if let season = journey.colourAnalysis?.seasonName {
                        Text(season)
                            .font(Theme.Typography.title3)
                            .foregroundStyle(Theme.Palette.accent)
                            .accessibilityLabel("Your season: \(season)")
                    }
                    if let profile = journey.profile, let depth = journey.depth {
                        Text(ProfileWording.portraitWords(profile, depth: depth, undertoneAgreed: journey.state.undertoneAgreed)
                            .joined(separator: " · ").sentenceCased)
                            .font(Theme.Typography.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .appear(stage >= 1, reduceMotion: reduceMotion)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 12, alignment: .top)], alignment: .leading, spacing: 16) {
                if let skin = result.skin { ColourTile(title: "Skin", reading: skin.combined, name: ColourName.skin) }
                if let lips = result.lips {
                    ColourTile(
                        title: "Upper lip", reading: lips.upper, name: ColourName.lips,
                        note: ResultsCopy.lipNote(lips.upper.lab, comparedWith: lips.lower.lab, otherLip: "lower lip")
                    )
                    ColourTile(
                        title: "Lower lip", reading: lips.lower, name: ColourName.lips,
                        note: ResultsCopy.lipNote(lips.lower.lab, comparedWith: lips.upper.lab, otherLip: "upper lip")
                    )
                }
                if let eyes = result.eyes { ColourTile(title: "Eyes", reading: eyes.iris) }
                if let hair = result.hair { ColourTile(title: "Hair", reading: hair.color) }
            }
            .appear(stage >= 2, reduceMotion: reduceMotion)

            if !nuances.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Your nuances")
                        .font(Theme.Typography.headline)
                    ForEach(nuances, id: \.identity) { nuance in
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.tint)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(NuanceCatalog.portraitLine(for: nuance))
                                Text(nuance.source == .scan ? "Seen in your photo, confirmed by you" : "You told us")
                                    .font(Theme.Typography.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .appear(stage >= 3, reduceMotion: reduceMotion)
            }

            if let words = journey.state.trimmedOwnWords {
                VStack(alignment: .leading, spacing: 6) {
                    Text("In your words")
                        .font(Theme.Typography.headline)
                    Text("\u{201C}\(words)\u{201D}")
                        .font(Theme.Typography.bodyEmphasis)
                }
                .appear(stage >= 4, reduceMotion: reduceMotion)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .softCard(radius: Theme.Radius.card, fill: Theme.Palette.neutral)
    }

    /// The face, cropped square from forehead to chin.
    @ViewBuilder
    private var faceThumbnail: some View {
        let result = journey.outcome.result
        let face = result.regions.filter { [.forehead, .chin, .leftCheek, .rightCheek, .upperLip, .lowerLip].contains($0.kind) }
        let crop = MeasuredAreas.crop(
            around: face.map { MeasuredAreas.Outline(region: $0, isExcluded: false) },
            imageSize: CGSize(width: result.imageWidth, height: result.imageHeight), aspect: 1, margin: 0.25
        )
        let toImage = CGFloat(journey.outcome.image.width) / max(CGFloat(result.imageWidth), 1)
        let imageCrop = CGRect(x: crop.minX * toImage, y: crop.minY * toImage, width: crop.width * toImage, height: crop.height * toImage).integral
        if let image = journey.outcome.image.cropping(to: imageCrop) {
            Image(decorative: image, scale: 1)
                .resizable()
                .scaledToFill()
                .frame(width: min(faceSize, 120), height: min(faceSize, 120))
                .clipShape(Circle())
                .overlay(Circle().strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
        }
    }

    private func assemble() async {
        guard !reduceMotion else {
            stage = stages
            return
        }
        for next in 1...stages {
            // Cancelled when the screen goes away; stop rather than keep animating.
            guard (try? await Task.sleep(for: .milliseconds(140))) != nil else { return }
            withAnimation(Theme.Motion.settle(false)) { stage = next }
        }
    }
}

private struct ColourTile: View {
    let title: String
    let reading: ColorReading
    var name: (LabColor) -> String = ColourName.describe
    /// Tells two same-named colours apart, as on the results screen.
    var note: String?

    var body: some View {
        let name = name(reading.lab)
        VStack(alignment: .leading, spacing: 6) {
            Swatch(lab: reading.lab, cornerRadius: 14)
                .frame(height: 56)
            Text(title).font(Theme.Typography.captionEmphasis)
            Text(name.sentenceCased).font(Theme.Typography.caption).foregroundStyle(.secondary)
            Text(reading.hex).font(.caption2.monospaced()).foregroundStyle(.secondary)
            if let note {
                Text(note).font(Theme.Typography.caption2).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue("\(name), hex \(ColourName.spokenHex(reading.hex))" + (note.map { ". \($0)" } ?? ""))
    }
}

private extension View {
    /// Rises into place when `visible` turns true; only fades with Reduce Motion.
    func appear(_ visible: Bool, reduceMotion: Bool) -> some View {
        opacity(visible ? 1 : 0)
            .offset(y: visible || reduceMotion ? 0 : 14)
    }
}
