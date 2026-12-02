import SwiftUI

/// Add or take away the things makeup should know, by area, and rewrite their own words.
struct EditNuancesView: View {
    let model: AppModel
    let profile: PersonalProfile

    @Environment(\.dismiss) private var dismiss
    /// `Nuance.identity` of everything switched on.
    @State private var selected: Set<String>
    @State private var ownWords: String

    init(model: AppModel, profile: PersonalProfile) {
        self.model = model
        self.profile = profile
        _selected = State(initialValue: Set(profile.nuances.map(\.nuance.identity)))
        _ownWords = State(initialValue: profile.ownWords ?? "")
    }

    var body: some View {
        NavigationStack {
            List {
                let others = Self.uncatalogued(profile)
                if !others.isEmpty {
                    Section("Also saved") {
                        ForEach(others) { saved in
                            row(NuanceCatalog.portraitLine(for: saved.nuance), symbol: "heart", identity: saved.nuance.identity)
                        }
                    }
                }
                ForEach(FaceArea.allCases) { area in
                    Section(area.name) {
                        ForEach(area.options) { option in
                            row(option.label, symbol: option.symbol, identity: option.nuance.identity)
                        }
                    }
                }
                Section("Makeup never gets right for me") {
                    ForEach(Self.chips) { option in
                        row(option.label, symbol: option.symbol, identity: option.nuance.identity)
                    }
                }
                Section {
                    TextField("Anything else, in my own words", text: $ownWords, axis: .vertical)
                        .lineLimit(3...8)
                        .themedRows()
                } header: {
                    Text("In my words")
                } footer: {
                    Text("Kept exactly as you write it.")
                }
            }
            .scrollContentBackground(.hidden)
            .themedScreen()
            .navigationTitle("My nuances")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let selected = selected
                        let words = ownWords
                        model.updateProfile { $0.applyNuanceEdits(selected: selected, ownWords: words, now: .now) }
                        dismiss()
                    }
                }
            }
        }
        .tint(Theme.Palette.accent)
    }

    private func row(_ label: String, symbol: String, identity: String) -> some View {
        Toggle(isOn: Binding(
            get: { selected.contains(identity) },
            set: { if $0 { selected.insert(identity) } else { selected.remove(identity) } }
        )) {
            Label(label, systemImage: symbol)
        }
        .themedRows()
    }

    /// Example chips that aren't already listed under an area (the two-tone lips chip is).
    static let chips: [NuanceOption] = {
        let areaIdentities = Set(FaceArea.allCases.flatMap(\.options).map(\.nuance.identity))
        return NuanceCatalog.chips.filter { !areaIdentities.contains($0.nuance.identity) }
    }()

    /// Saved nuances with no option on this screen (some come from what the scan noticed).
    static func uncatalogued(_ profile: PersonalProfile) -> [SavedNuance] {
        let listed = Set(PersonalProfile.editableOptions.map(\.nuance.identity))
        return profile.nuances.filter { !listed.contains($0.nuance.identity) }
    }
}
