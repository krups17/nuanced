import FaceScan
import SwiftUI
import UIKit

/// The person's own place in the app: their season and palette, the things makeup should know about
/// them, what their photo measured, and their scans. Home after the first save.
struct ProfileHomeView: View {
    let model: AppModel
    let profile: PersonalProfile
    /// The entry point for recommendations: when set, the recommendations card offers a button that
    /// calls it (push the recommendations screen for `profile`). `nil` keeps the "coming soon" card.
    var onOpenRecommendations: (() -> Void)?
    /// The entry point for draping from home ("Redo my draping", or "Find my season" before the first
    /// time); it should end in `model.saveColourAnalysis(_:)`. `nil` hides the button.
    var onStartDraping: (() -> Void)?

    @State private var stage = 0
    @State private var customising = false
    @State private var editingNuances = false
    @State private var confirmingDelete = false
    @State private var savedNote: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let stages = 6

    var body: some View {
        let changes = profile.changes
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                ProfileHeader(profile: profile, avatar: model.avatar, appearance: profile.appearance) {
                    customising = true
                }
                .appear(stage >= 1, reduceMotion)

                if let error = model.storeError {
                    NoteRow(symbol: "exclamationmark.circle", title: "Something went wrong", text: error)
                        .padding(16)
                        .softCard(radius: Theme.Radius.inner)
                }

                if profile.colourAnalysis != nil || onStartDraping != nil {
                    MyPaletteCard(analysis: profile.colourAnalysis, onDrape: onStartDraping)
                        .appear(stage >= 2, reduceMotion)
                }
                MyNuancesCard(profile: profile, changes: changes, onEdit: { editingNuances = true }) { id in
                    withAnimation(Theme.Motion.settle(reduceMotion)) {
                        model.updateProfile { $0.removeNuance(id: id) }
                    }
                }
                .appear(stage >= 3, reduceMotion)
                RecommendationsCard(onOpen: onOpenRecommendations)
                    .appear(stage >= 4, reduceMotion)
                MyColoursCard(profile: profile, changes: changes)
                    .appear(stage >= 5, reduceMotion)
                MyScansCard(profile: profile)
                    .appear(stage >= 6, reduceMotion)

                Button(role: .destructive) { confirmingDelete = true } label: {
                    Label("Delete my profile and photo", systemImage: "trash")
                        .font(Theme.Typography.subheadlineEmphasis)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .tint(Theme.Palette.accent)
                .padding(.top, 8)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
        }
        .scrollBounceBehavior(.basedOnSize)
        .bottomAction {
            Button(action: model.begin) {
                PrimaryLabel(title: "Scan again", systemImage: "camera")
            }
            .primaryButtonStyle()
        }
        .themedScreen()
        .toolbar(.hidden, for: .navigationBar)
        .acknowledgementToast(savedNote)
        .sheet(isPresented: $customising) {
            CustomiseView(model: model, profile: profile)
        }
        .sheet(isPresented: $editingNuances) {
            EditNuancesView(model: model, profile: profile)
        }
        .confirmationDialog("Delete your profile and photo?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete everything", role: .destructive, action: model.deleteProfile)
        } message: {
            Text("Your colours, nuances, scans and any saved photo will be removed from this phone. This can't be undone.")
        }
        .task { await assemble() }
    }

    private func assemble() async {
        if model.justSaved {
            model.justSaved = false
            savedNote = profile.history.isEmpty ? "Your profile is ready" : "Your profile is up to date"
            AccessibilityNotification.Announcement(savedNote ?? "").post()
        }
        if reduceMotion {
            stage = stages
        } else {
            for next in 1...stages {
                guard (try? await Task.sleep(for: .milliseconds(120))) != nil else { return }
                withAnimation(Theme.Motion.settle(false)) { stage = next }
            }
        }
        guard savedNote != nil, (try? await Task.sleep(for: .seconds(3))) != nil else { return }
        savedNote = nil
    }
}

/// Name, avatar and sticker on their chosen pastel.
struct ProfileHeader: View {
    let profile: PersonalProfile
    let avatar: CGImage?
    let appearance: ProfileAppearance
    var onCustomise: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center, spacing: 16) {
                AvatarView(profile: profile, avatar: avatar, sticker: appearance.sticker)
                VStack(alignment: .leading, spacing: 4) {
                    Text(profile.displayName)
                        .font(Theme.Typography.display)
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                        .accessibilityAddTraits(.isHeader)
                    if let season = profile.colourAnalysis?.seasonName {
                        Text(season)
                            .font(Theme.Typography.title2)
                            .foregroundStyle(Theme.Palette.accent)
                            .accessibilityLabel("My season: \(season)")
                    } else {
                        Text("My colours, my nuances, all in one place.")
                            .font(Theme.Typography.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            if let onCustomise {
                Button(action: onCustomise) {
                    Label("Make it mine", systemImage: "paintpalette")
                        .font(Theme.Typography.subheadlineEmphasis)
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .softCard(fill: appearance.theme.color)
    }
}

/// Their kept photo, or their initials on cream, with their sticker.
struct AvatarView: View {
    let profile: PersonalProfile
    let avatar: CGImage?
    let sticker: ProfileSticker
    @ScaledMetric(relativeTo: .largeTitle) private var size: CGFloat = 84

    var body: some View {
        let side = min(size, 140)
        ZStack(alignment: .bottomTrailing) {
            Group {
                if let avatar {
                    Image(avatar, scale: 1, label: Text("My photo"))
                        .resizable()
                        .scaledToFill()
                } else {
                    Text(profile.initials)
                        .font(Theme.Typography.title)
                        .foregroundStyle(Theme.Palette.accent)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Theme.Palette.background)
                        .accessibilityHidden(true)
                }
            }
            .frame(width: side, height: side)
            .clipShape(Circle())
            .overlay(Circle().strokeBorder(Theme.Palette.background, lineWidth: 3))

            if let symbol = sticker.symbol {
                Image(systemName: symbol)
                    .font(Theme.Typography.headline)
                    .foregroundStyle(Theme.Palette.accent)
                    .padding(7)
                    .background(Theme.Palette.background, in: Circle())
                    .accessibilityHidden(true)
            }
        }
    }
}

private struct MyColoursCard: View {
    let profile: PersonalProfile
    let changes: ProfileChanges

    var body: some View {
        let scan = profile.latest
        let items: [(ProfileChanges.Colour, String, LabColor?, (LabColor) -> String)] = [
            (.skin, "Skin", scan.skin, ColourName.skin),
            (.upperLip, "Upper lip", scan.upperLip, ColourName.lips),
            (.lowerLip, "Lower lip", scan.lowerLip, ColourName.lips),
            (.eyes, "Eyes", scan.eyes, ColourName.describe),
            (.hair, "Hair", scan.hair, ColourName.describe),
        ]
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("What my photo measured")
                    .font(Theme.Typography.title2)
                    .accessibilityAddTraits(.isHeader)
                if let colourProfile = scan.colourProfile, let depth = profile.depth {
                    Text(ProfileWording.portraitWords(colourProfile, depth: depth, undertoneAgreed: profile.undertoneAgreed)
                        .joined(separator: " · ").sentenceCased)
                        .font(Theme.Typography.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 12, alignment: .top)], alignment: .leading, spacing: 16) {
                ForEach(items, id: \.0) { kind, title, lab, name in
                    if let lab {
                        ColourDot(title: title, lab: lab, name: name(lab), isNew: changes.changedColours.contains(kind))
                    }
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .softCard(fill: Theme.Palette.neutral)
    }
}

/// Their season's palette from draping, or an invitation to drape when there isn't one yet.
private struct MyPaletteCard: View {
    let analysis: ColourAnalysisRecord?
    let onDrape: (() -> Void)?

    private static let groups: [(PaletteSwatch.Role, String)] = [
        (.main, "My colours to wear"), (.neutral, "My neutrals"), (.accent, "My accents"),
        (.lip, "Lip colours"), (.blush, "Blush colours"), (.metal, "My metal"), (.avoid, "Colours to skip"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("My palette")
                .font(Theme.Typography.title2)
                .accessibilityAddTraits(.isHeader)
            if let analysis {
                VStack(alignment: .leading, spacing: 4) {
                    Text([analysis.seasonName, analysis.metalName.map { "best in \($0.lowercased())" }].compactMap(\.self).joined(separator: " · "))
                        .font(Theme.Typography.headline)
                    if let runnerUp = analysis.runnerUpName {
                        Text("A close second: \(runnerUp)")
                            .font(Theme.Typography.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Text(analysis.sourceLine(dated: analysis.date.formatted(date: .abbreviated, time: .omitted)))
                        .font(Theme.Typography.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(Self.groups, id: \.0) { role, title in
                    let swatches = analysis.palette.filter { $0.role == role }
                    if !swatches.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(title).font(Theme.Typography.subheadlineEmphasis)
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 10, alignment: .top)], alignment: .leading, spacing: 12) {
                                ForEach(Array(swatches.enumerated()), id: \.offset) { _, swatch in
                                    PaletteDot(swatch: swatch)
                                }
                            }
                        }
                    }
                }
            } else {
                Text("Drape fabric colours under your face, one after another, to find which of twelve seasons is yours.")
                    .foregroundStyle(.secondary)
                    .lineSpacing(Theme.Typography.lineSpacing)
            }
            if let onDrape {
                VStack(alignment: .leading, spacing: 6) {
                    Button(action: onDrape) {
                        Label(analysis == nil ? "Find my season" : "Redo my draping", systemImage: "sparkles")
                            .font(Theme.Typography.subheadlineEmphasis)
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    Text("Starts with a new photo.")
                        .font(Theme.Typography.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .softCard(fill: Theme.Palette.neutral)
    }
}

/// A palette colour with its name and hex.
private struct PaletteDot: View {
    let swatch: PaletteSwatch
    @ScaledMetric(relativeTo: .headline) private var size: CGFloat = 44

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Circle()
                .fill(Color(uiColor: UIColor(hex: String(swatch.hex.drop { $0 == "#" }))))
                .overlay(Circle().strokeBorder(Theme.Palette.hairline, lineWidth: 1))
                .frame(width: min(size, 72), height: min(size, 72))
            Text(swatch.name.sentenceCased).font(Theme.Typography.caption)
            Text(swatch.hex.uppercased()).font(.caption2.monospaced()).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(swatch.name)
        .accessibilityValue("hex \(ColourName.spokenHex(swatch.hex))")
    }
}

/// One colour: a round swatch with its name and hex, never the swatch alone.
private struct ColourDot: View {
    let title: String
    let lab: LabColor
    let name: String
    let isNew: Bool
    @ScaledMetric(relativeTo: .headline) private var size: CGFloat = 60

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Swatch(lab: lab, cornerRadius: min(size, 96) / 2)
                .frame(width: min(size, 96), height: min(size, 96))
                .overlay(alignment: .topTrailing) { if isNew { NewBadge().offset(x: 10, y: -6) } }
            Text(title).font(Theme.Typography.captionEmphasis)
            Text(name.sentenceCased).font(Theme.Typography.caption).foregroundStyle(.secondary)
            Text(lab.hex).font(.caption2.monospaced()).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue("\(name), hex \(ColourName.spokenHex(lab.hex))" + (isNew ? ". Changed since your last scan" : ""))
    }
}

/// Marks what changed since the last scan, in words.
private struct NewBadge: View {
    var body: some View {
        Text("New")
            .font(Theme.Typography.captionEmphasis)
            .foregroundStyle(Theme.Palette.accentLabel)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Theme.Palette.accent, in: Capsule())
            .accessibilityHidden(true)
    }
}

private struct MyNuancesCard: View {
    let profile: PersonalProfile
    let changes: ProfileChanges
    let onEdit: () -> Void
    let onRemove: (SavedNuance.ID) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Things makeup should know about me")
                .font(Theme.Typography.title2)
                .accessibilityAddTraits(.isHeader)
            if profile.nuances.isEmpty && profile.ownWords == nil {
                Text("Nothing yet. Add anything makeup tends to get wrong for you.")
                    .foregroundStyle(.secondary)
            }
            ForEach(profile.nuances) { saved in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Image(systemName: "heart.fill")
                        .foregroundStyle(Theme.Palette.accent)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(NuanceCatalog.portraitLine(for: saved.nuance))
                            if changes.newNuances.contains(saved.id) { NewBadge() }
                        }
                        Text(saved.nuance.source == .scan ? "Seen in my photo, confirmed by me" : "I told you")
                            .font(Theme.Typography.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Button { onRemove(saved.id) } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Remove \(NuanceCatalog.portraitLine(for: saved.nuance))")
                }
                .accessibilityElement(children: .contain)
            }
            if let words = profile.ownWords {
                VStack(alignment: .leading, spacing: 4) {
                    Text("In my words").font(Theme.Typography.headline)
                    Text("\u{201C}\(words)\u{201D}")
                }
            }
            Button(action: onEdit) {
                Label("Add or change", systemImage: "plus.circle")
                    .font(Theme.Typography.subheadlineEmphasis)
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .softCard()
    }
}

private struct MyScansCard: View {
    let profile: PersonalProfile

    var body: some View {
        let scans = [profile.latest] + profile.history
        VStack(alignment: .leading, spacing: 14) {
            Text("My scans")
                .font(Theme.Typography.title2)
                .accessibilityAddTraits(.isHeader)
            ForEach(Array(scans.enumerated()), id: \.offset) { index, scan in
                HStack(spacing: 12) {
                    if let skin = scan.skin {
                        Swatch(lab: skin, cornerRadius: 14).frame(width: 28, height: 28)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(scan.date.formatted(date: .abbreviated, time: .omitted))
                            .font(Theme.Typography.headline)
                        if let skin = scan.skin {
                            Text("\(ColourName.skin(skin).sentenceCased) · \(skin.hex)")
                                .font(Theme.Typography.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 0)
                    if index == 0 {
                        Text("Latest")
                            .font(Theme.Typography.captionEmphasis)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Theme.Palette.blush, in: Capsule())
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .softCard(fill: Theme.Palette.neutral)
    }
}

private struct RecommendationsCard: View {
    let onOpen: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("My recommendations", systemImage: "sparkles")
                .font(Theme.Typography.title3)
                .accessibilityAddTraits(.isHeader)
            if let onOpen {
                Text("Picked for everything above, with why each one suits you.")
                    .foregroundStyle(.secondary)
                    .lineSpacing(Theme.Typography.lineSpacing)
                Button(action: onOpen) {
                    PrimaryLabel(title: "See my recommendations", systemImage: "arrow.right")
                }
                .primaryButtonStyle()
            } else {
                Text("Coming soon. They'll be picked for everything above, and you'll see why each one suits you.")
                    .foregroundStyle(.secondary)
                    .lineSpacing(Theme.Typography.lineSpacing)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .softCard(fill: Theme.Palette.lilac)
    }
}

private extension View {
    /// Rises into place; only fades with Reduce Motion.
    func appear(_ visible: Bool, _ reduceMotion: Bool) -> some View {
        opacity(visible ? 1 : 0)
            .offset(y: visible || reduceMotion ? 0 : 16)
    }
}
