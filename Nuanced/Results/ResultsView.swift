import FaceScan
import SwiftUI

struct ResultsView: View {
    let outcome: ScanOutcome
    let onScanAgain: () -> Void

    @State private var showsOutlines = true

    var body: some View {
        let result = outcome.result
        let tips = ScanAdvice.retakeTips(for: result.issues)

        List {
            Section {
                ScanPhotoView(outcome: outcome, showsOutlines: $showsOutlines)
                    .listRowInsets(EdgeInsets())
            } footer: {
                Text(ResultsCopy.photoFooter(MeasuredAreas.outlines(for: result)))
            }

            if !tips.isEmpty {
                Section {
                    ForEach(tips) { tip in
                        NoteRow(symbol: tip.symbol, title: tip.title, text: tip.advice)
                    }
                } header: {
                    Text("For a more accurate scan")
                } footer: {
                    Text("These colours may be a little off until you scan again.")
                }
            }

            skinSection(result)
            lipsSection(result)

            Section("Eyes") {
                if let eyes = result.eyes {
                    SwatchRow(title: nil, spokenTitle: "Eyes", reading: eyes.iris)
                } else {
                    UnmeasuredRow(spokenTitle: "Eyes", reason: UnmeasuredReason.eyes(issues: result.issues))
                }
            }

            Section {
                if let hair = result.hair {
                    SwatchRow(title: nil, spokenTitle: "Hair", reading: hair.color)
                } else {
                    UnmeasuredRow(spokenTitle: "Hair", reason: UnmeasuredReason.hair)
                }
            } header: {
                Text("Hair")
            } footer: {
                if result.hair?.source == .estimate {
                    Text("Measured just above your forehead. A hat or head covering there would be read as hair.")
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Your colours")
        .navigationBarTitleDisplayMode(.large)
        .bottomAction {
            Button(action: onScanAgain) {
                PrimaryLabel(title: "Scan again", systemImage: "arrow.counterclockwise")
            }
            .primaryButtonStyle()
        }
    }

    private func skinSection(_ result: FaceScanResult) -> some View {
        Section {
            if let skin = result.skin {
                SwatchRow(title: nil, spokenTitle: "Skin", reading: skin.combined)
                DisclosureGroup("By area") {
                    ForEach(skin.regions, id: \.region) { area in
                        SkinAreaRow(area: area)
                    }
                }
            } else {
                UnmeasuredRow(spokenTitle: "Skin", reason: UnmeasuredReason.skin)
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
                    note: ResultsCopy.lipNote(lips.upper.lab, comparedWith: lips.lower.lab, otherLip: "lower lip")
                )
                SwatchRow(
                    title: "Lower lip", spokenTitle: "Lower lip", reading: lips.lower,
                    note: ResultsCopy.lipNote(lips.lower.lab, comparedWith: lips.upper.lab, otherLip: "upper lip")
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
                    Swatch(lab: reading.lab, cornerRadius: 8)
                } else {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(.secondary, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                }
            }
            .frame(width: min(swatchSize, 72), height: min(swatchSize, 72))
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.subheadline.weight(.semibold))
                if let reading = area.reading {
                    Text("\(ColourName.describe(reading.lab).sentenceCased) · \(reading.hex)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    if !area.isIncluded {
                        Label("Not counted in your skin colour", systemImage: "minus.circle")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Text("Not enough clear skin to measure")
                        .font(.footnote)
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
