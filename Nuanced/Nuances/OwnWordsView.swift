import SwiftUI

/// One open question, with tappable examples. Only the examples become nuances; the text is kept as written.
struct OwnWordsView: View {
    let journey: JourneyModel
    let onNext: () -> Void

    @FocusState private var editing: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        @Bindable var journey = journey
        let chosen = NuanceCatalog.chips.filter(journey.state.isSelected)
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("In your own words")
                        .font(Theme.Typography.subheadlineEmphasis)
                        .foregroundStyle(.secondary)
                    Text("What does makeup never get right for you?")
                        .font(Theme.Typography.title)
                        .accessibilityAddTraits(.isHeader)
                }

                TextField("Say it however you like", text: $journey.state.ownWords, axis: .vertical)
                    .lineLimit(3...8)
                    .focused($editing)
                    .padding(16)
                    .softCard(radius: Theme.Radius.inner, fill: Theme.Palette.neutral)
                    .accessibilityLabel("What makeup never gets right for you")

                VStack(alignment: .leading, spacing: 12) {
                    Text("Or tap any that ring true")
                        .font(Theme.Typography.subheadlineEmphasis)
                        .foregroundStyle(.secondary)
                    FlowLayout(spacing: 8) {
                        ForEach(NuanceCatalog.chips) { chip in
                            chipButton(chip)
                        }
                    }
                }

                if !chosen.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(chosen) { chip in
                            Label(chip.acknowledgement, systemImage: "checkmark.circle.fill")
                                .font(Theme.Typography.subheadline)
                                .transition(.opacity)
                        }
                    }
                }

                Text(journey.state.editsSavedWords
                     ? "These are your words from last time, ready to change. What's here when you save replaces them, exactly as written. Nothing reads or interprets them yet."
                     : "Your words are saved exactly as you wrote them. Nothing reads or interprets them yet.")
                    .font(Theme.Typography.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
        }
        .scrollDismissesKeyboard(.interactively)
        .toolbar {
            // No Spacer here: a spacer in the keyboard bar logs SwiftUI frame warnings.
            ToolbarItem(placement: .keyboard) {
                Button("Done") { editing = false }
            }
        }
        .themedScreen()
        .navigationTitle("Your words")
        .navigationBarTitleDisplayMode(.inline)
        .bottomAction {
            Button {
                editing = false
                onNext()
            } label: {
                PrimaryLabel(title: "See your portrait")
            }
            .primaryButtonStyle()
        }
        .animation(Theme.Motion.settle(reduceMotion), value: chosen.map(\.id))
    }

    private func chipButton(_ chip: NuanceOption) -> some View {
        let selected = journey.state.isSelected(chip)
        return Button { _ = journey.toggle(chip) } label: {
            HStack(spacing: 6) {
                if selected { Image(systemName: "checkmark") }
                Text(chip.label)
            }
            .font(Theme.Typography.subheadlineEmphasis)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .foregroundStyle(selected ? Theme.Palette.accentLabel : Theme.Palette.ink)
            .background(selected ? Theme.Palette.accent : Theme.Palette.blush, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Lays children out in rows, wrapping when a row is full.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        // An unspecified or infinite width means "as wide as you like": report the widest row, never
        // the proposal, so the size stays finite.
        let available = proposal.width.flatMap { $0.isFinite ? $0 : nil }
        let rows = arrange(subviews, width: available ?? .infinity)
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: available ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(subviews, width: bounds.width) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(width: min(size.width, bounds.width), height: size.height))
                x += min(size.width, bounds.width) + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> [Row] {
        var rows: [Row] = []
        var row = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(ProposedViewSize(width: width, height: nil))
            let itemWidth = min(size.width, width)
            if !row.indices.isEmpty, row.width + spacing + itemWidth > width {
                rows.append(row)
                row = Row()
            }
            row.width += (row.indices.isEmpty ? 0 : spacing) + itemWidth
            row.height = max(row.height, size.height)
            row.indices.append(index)
        }
        if !row.indices.isEmpty { rows.append(row) }
        return rows
    }
}
