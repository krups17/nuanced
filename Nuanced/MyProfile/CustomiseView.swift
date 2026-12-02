import SwiftUI

/// "Make it mine": nickname, picture, theme and sticker, with the header previewed live above.
struct CustomiseView: View {
    let model: AppModel
    let profile: PersonalProfile

    @Environment(\.dismiss) private var dismiss
    @State private var nickname: String
    @State private var appearance: ProfileAppearance
    @State private var usePhoto: Bool
    @State private var photo: CGImage?

    init(model: AppModel, profile: PersonalProfile) {
        self.model = model
        self.profile = profile
        _nickname = State(initialValue: profile.nickname)
        _appearance = State(initialValue: profile.appearance)
        _usePhoto = State(initialValue: profile.keepsPhoto)
    }

    var body: some View {
        var preview = profile
        preview.nickname = nickname
        return NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    ProfileHeader(profile: preview, avatar: usePhoto ? photo : nil, appearance: appearance)
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel("Preview")

                    section("My name") {
                        TextField("A nickname (optional)", text: $nickname)
                            .textContentType(.nickname)
                            .submitLabel(.done)
                            .padding(12)
                            .background(Theme.Palette.neutral, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }

                    section("My picture") {
                        if model.canUsePhoto {
                            Picker("My picture", selection: $usePhoto) {
                                Text("My initials").tag(false)
                                Text("My photo").tag(true)
                            }
                            .pickerStyle(.segmented)
                            Text(usePhoto ? "A small copy is saved on this phone only." : "No photo is saved; switching to initials deletes any saved one.")
                                .font(Theme.Typography.footnote)
                                .foregroundStyle(.secondary)
                        } else {
                            Text("Your initials for now. After your next scan, you can keep that photo as your picture.")
                                .font(Theme.Typography.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }

                    section("My colour") {
                        HStack(spacing: 12) {
                            ForEach(ProfileTheme.allCases) { theme in
                                ThemeChoice(theme: theme, isSelected: appearance.theme == theme) {
                                    appearance.theme = theme
                                }
                            }
                        }
                    }

                    section("My sticker") {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 64), spacing: 12)], spacing: 12) {
                            ForEach(ProfileSticker.allCases) { sticker in
                                StickerChoice(sticker: sticker, isSelected: appearance.sticker == sticker) {
                                    appearance.sticker = sticker
                                }
                            }
                        }
                    }
                }
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .themedScreen()
            .navigationTitle("Make it mine")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        model.customise(nickname: nickname, appearance: appearance, usePhoto: usePhoto)
                        dismiss()
                    }
                }
            }
        }
        .tint(Theme.Palette.accent)
        .task { photo = model.photoPreview() }
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(Theme.Typography.headline)
                .accessibilityAddTraits(.isHeader)
            content()
        }
    }
}

/// A pastel to pick, named so it isn't chosen by colour alone.
private struct ThemeChoice: View {
    let theme: ProfileTheme
    let isSelected: Bool
    let action: () -> Void
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 44

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Circle()
                    .fill(theme.color)
                    .frame(width: min(size, 64), height: min(size, 64))
                    .overlay(Circle().strokeBorder(Theme.Palette.hairline, lineWidth: 1))
                    .overlay {
                        if isSelected {
                            Circle().strokeBorder(Theme.Palette.accent, lineWidth: 3).padding(-5)
                            Image(systemName: "checkmark").font(Theme.Typography.headline).foregroundStyle(Theme.Palette.ink)
                        }
                    }
                Text(theme.name)
                    .font(Theme.Typography.caption)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(theme.name)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct StickerChoice: View {
    let sticker: ProfileSticker
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: sticker.symbol ?? "circle.slash")
                    .font(Theme.Typography.title3)
                    .foregroundStyle(Theme.Palette.accent)
                    .frame(width: 52, height: 52)
                    .background(isSelected ? Theme.Palette.blush : Theme.Palette.neutral, in: Circle())
                    .overlay {
                        if isSelected { Circle().strokeBorder(Theme.Palette.accent, lineWidth: 2) }
                    }
                    .accessibilityHidden(true)
                Text(sticker.name).font(Theme.Typography.caption)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(sticker.name)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
