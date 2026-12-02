import FaceScan
import SwiftUI

struct ResultsView: View {
    let outcome: ScanOutcome
    let onScanAgain: () -> Void
    var onContinue: () -> Void = {}

    @State private var showsOutlines = true

    var body: some View {
        let result = outcome.result
        let tips = ScanAdvice.retakeTips(for: result.issues)
        let outlines = MeasuredAreas.outlines(for: result)

        List {
            Section {
                ScanPhotoView(outcome: outcome, showsOutlines: $showsOutlines)
                    .listRowInsets(EdgeInsets())
            } footer: {
                if let footer = ResultsCopy.photoFooter(outlines) { Text(footer) }
            }
            .themedRows()

            if !tips.isEmpty {
                Section {
                    ForEach(tips) { tip in
                        NoteRow(symbol: tip.symbol, title: tip.title, text: tip.advice)
                    }
                } header: {
                    Text("For a more accurate scan")
                } footer: {
                    if let footer = ResultsCopy.retakeFooter(outlines) { Text(footer) }
                }
                .themedRows()
            }

            skinSection(result).themedRows()
            lipsSection(result).themedRows()

            Section("Eyes") {
                if let eyes = result.eyes {
                    SwatchRow(title: nil, spokenTitle: "Eyes", reading: eyes.iris)
                } else {
                    UnmeasuredRow(spokenTitle: "Eyes", reason: UnmeasuredReason.eyes(issues: result.issues))
                }
            }
            .themedRows()

            Section {
                if let hair = result.hair {
                    SwatchRow(title: nil, spokenTitle: "Hair", reading: hair.color)
                } else {
                    UnmeasuredRow(spokenTitle: "Hair", reason: UnmeasuredReason.hair(issues: result.issues))
                }
            } header: {
                Text("Hair")
            } footer: {
                if result.hair?.source == .estimate {
                    Text("Measured just above your forehead. A hat or head covering there would be read as hair.")
                }
            }
            .themedRows()
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .themedScreen()
        .navigationTitle("Your colours")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(action: onScanAgain) {
                    Label("Scan again", systemImage: "arrow.counterclockwise")
                }
            }
        }
        .bottomAction {
            Button(action: onContinue) {
                PrimaryLabel(title: "Continue to your profile")
            }
            .primaryButtonStyle()
        }
    }

    private func skinSection(_ result: FaceScanResult) -> some View {
        Section {
            if let skin = result.skin {
                SwatchRow(title: nil, spokenTitle: "Skin", reading: skin.combined, name: ColourName.skin)
                DisclosureGroup("By area") {
                    ForEach(skin.regions, id: \.region) { area in
                        SkinAreaRow(area: area)
                    }
                }
            } else {
                UnmeasuredRow(spokenTitle: "Skin", reason: UnmeasuredReason.skin(issues: result.issues))
            }
        } header: {
            Text("Skin")
        } footer: {
            if let skin = result.skin {
                Text(ResultsCopy.skinFooter(skin))
            }
        }
    }

    private func lipsSection(_ result: FaceScanResult) -> some View {
        Section("Lips") {
            if let lips = result.lips {
                SwatchRow(
                    title: "Upper lip", spokenTitle: "Upper lip", reading: lips.upper,
                    note: ResultsCopy.lipNote(lips.upper.lab, comparedWith: lips.lower.lab, otherLip: "lower lip"),
                    name: ColourName.lips
                )
                SwatchRow(
                    title: "Lower lip", spokenTitle: "Lower lip", reading: lips.lower,
                    note: ResultsCopy.lipNote(lips.lower.lab, comparedWith: lips.upper.lab, otherLip: "upper lip"),
                    name: ColourName.lips
                )
                if lips.isTwoTone {
                    NoteRow(
                        symbol: "circle.lefthalf.filled",
                        title: "Two-tone lips",
                        text: "Your upper lip is a deeper, browner shade than your lower lip. This is common, so both shades are shown."
                    )
                }
            } else {
                UnmeasuredRow(spokenTitle: "Lips", reason: UnmeasuredReason.lips(issues: result.issues))
            }
        }
    }
}

private struct SkinAreaRow: View {
    let area: SkinRegionReading

    @ScaledMetric(relativeTo: .subheadline) private var swatchSize: CGFloat = 30

    var body: some View {
        let name = ResultsCopy.areaName(area.region)
        AdaptiveRow(spacing: 12) {
            Group {
                if let reading = area.reading {
                    Swatch(lab: reading.lab, cornerRadius: min(swatchSize, 72) / 2)
                } else {
                    Circle()
                        .strokeBorder(.secondary, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                }
            }
            .frame(width: min(swatchSize, 72), height: min(swatchSize, 72))
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(Theme.Typography.subheadlineEmphasis)
                if let reading = area.reading {
                    Text("\(ColourName.skin(reading.lab).sentenceCased) · \(reading.hex)")
                        .font(Theme.Typography.footnote)
                        .foregroundStyle(.secondary)
                    if !area.isIncluded {
                        Label("Not counted in your skin colour", systemImage: "minus.circle")
                            .font(Theme.Typography.footnote)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Text("Not enough clear skin to measure")
                        .font(Theme.Typography.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue(ResultsCopy.spokenArea(area))
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        if let outcome = PreviewSamples.outcome {
            ResultsView(outcome: outcome, onScanAgain: {})
        } else {
            Text("Preview Content/SampleScan.json didn't decode. Regenerate it with the facescan CLI.")
        }
    }
}
#endif
