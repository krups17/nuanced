import FaceScan
import SwiftUI

extension Color {
    init(lab: LabColor) {
        let c = lab.sRGBComponents
        func clamp(_ v: Double) -> Double { min(max(v, 0), 1) }
        self.init(.sRGB, red: clamp(c.red), green: clamp(c.green), blue: clamp(c.blue))
    }
}

extension String {
    var sentenceCased: String { prefix(1).uppercased() + dropFirst() }
}

/// The label for a screen's one prominent action. The text colour comes from the asset catalog
/// because the dark-mode accent is light, and white text on it would be hard to read.
/// Nonisolated because `PhotosPicker` builds its label outside the main actor.
nonisolated struct PrimaryLabel: View {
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
        .font(.headline)
        .foregroundStyle(Color.accentLabel)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 4)
    }
}

extension View {
    func primaryButtonStyle() -> some View {
        buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
    }

    /// Pins the screen's primary action to the bottom, over scrolling content.
    @ViewBuilder
    func bottomAction(@ViewBuilder _ action: () -> some View) -> some View {
        if #available(iOS 26, *) {
            safeAreaBar(edge: .bottom) {
                action().padding(.horizontal, 20).padding(.bottom, 8)
            }
        } else {
            safeAreaInset(edge: .bottom) {
                action().padding(.horizontal, 20).padding(.vertical, 12).background(.bar)
            }
        }
    }
}

/// A colour chip with a hairline edge, so pale colours still read against a white background.
struct Swatch: View {
    let lab: LabColor
    var cornerRadius: CGFloat = 12

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        shape
            .fill(Color(lab: lab))
            .overlay(shape.strokeBorder(Color.primary.opacity(0.15), lineWidth: 1))
            .accessibilityHidden(true)
    }
}

/// Side by side normally; stacked at accessibility text sizes so names aren't squeezed.
struct AdaptiveRow<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    var spacing: CGFloat = 16
    @ViewBuilder let content: Content

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(alignment: .center, spacing: spacing))
        layout { content }
    }
}

/// One measured colour: swatch, plain-language name and hex. Never relies on the swatch alone.
struct SwatchRow: View {
    /// Shown above the name; `nil` when the section header already says what this is.
    let title: String?
    /// What VoiceOver calls this colour, e.g. "Skin".
    let spokenTitle: String
    let reading: ColorReading
    /// A short comparison shown after the hex, e.g. "Deeper than your lower lip".
    var note: String?
    var swatchSize: CGFloat = 52

    @ScaledMetric(relativeTo: .headline) private var scale: CGFloat = 1

    var body: some View {
        let name = ColourName.describe(reading.lab)
        AdaptiveRow {
            Swatch(lab: reading.lab)
                .frame(width: min(swatchSize * scale, 96), height: min(swatchSize * scale, 96))
            VStack(alignment: .leading, spacing: 2) {
                if let title {
                    Text(title).font(.subheadline).foregroundStyle(.secondary)
                }
                Text(name.sentenceCased).font(.headline)
                Text(reading.hex).font(.subheadline.monospaced()).foregroundStyle(.secondary)
                if let note {
                    Text(note).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenTitle)
        .accessibilityValue("\(name), hex \(ColourName.spokenHex(reading.hex))" + (note.map { ". \($0)" } ?? ""))
    }
}

/// A feature with no reading: an empty, dashed chip and the reason in words.
struct UnmeasuredRow: View {
    let spokenTitle: String
    let reason: String
    var swatchSize: CGFloat = 52

    @ScaledMetric(relativeTo: .headline) private var scale: CGFloat = 1

    var body: some View {
        AdaptiveRow {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(.secondary, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                .overlay(Image(systemName: "questionmark").font(.headline).foregroundStyle(.secondary))
                .frame(width: min(swatchSize * scale, 96), height: min(swatchSize * scale, 96))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Couldn't measure").font(.headline)
                Text(reason).font(.subheadline).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenTitle)
        .accessibilityValue("Couldn't measure. \(reason)")
    }
}

/// An icon, a short title and a sentence: tips, notes and explanations.
struct NoteRow: View {
    let symbol: String
    let title: String
    let text: String

    /// A fixed width keeps every title on one left edge whatever the symbol's shape.
    @ScaledMetric(relativeTo: .headline) private var iconWidth: CGFloat = 26

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Image(systemName: symbol)
                .symbolRenderingMode(.monochrome)
                .font(.headline)
                .foregroundStyle(.tint)
                .frame(width: iconWidth)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(text).font(.subheadline).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}
