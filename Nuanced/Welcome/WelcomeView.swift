import SwiftUI

struct WelcomeView: View {
    let onStart: () -> Void

    var body: some View {
        // Centred in the space above the button when it fits; scrolls when it doesn't.
        GeometryReader { geometry in
            ScrollView {
                VStack(alignment: .leading, spacing: 40) {
                    VStack(alignment: .leading, spacing: 20) {
                        ToneMark()
                        VStack(alignment: .leading, spacing: 8) {
                            Text(AppInfo.name)
                                .font(Theme.Typography.display)
                                .accessibilityAddTraits(.isHeader)
                            Text("Colour analysis and makeup recs that get the details right.")
                                .font(Theme.Typography.lead)
                                .foregroundStyle(.secondary)
                                .lineSpacing(Theme.Typography.lineSpacing)
                        }
                    }
                    VStack(alignment: .leading, spacing: 28) {
                        FeatureRow(
                            symbol: "camera",
                            title: "One photo",
                            text: "Take a selfie in soft, even light, or choose one you already have."
                        )
                        FeatureRow(
                            symbol: "eyedropper",
                            title: "Measured for you",
                            text: "Your skin, lip, eye and hair colours are found automatically. No tapping on your photo."
                        )
                        FeatureRow(
                            symbol: "lock",
                            title: "Stays on your iPhone",
                            text: "Your photo is analysed on this device and never uploaded."
                        )
                    }
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 24)
                .frame(maxWidth: .infinity, minHeight: geometry.size.height, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .bottomAction {
            Button(action: onStart) {
                PrimaryLabel(title: "Get started")
            }
            .primaryButtonStyle()
        }
        .themedScreen()
        .toolbar(.hidden, for: .navigationBar)
    }
}

private struct FeatureRow: View {
    let symbol: String
    let title: String
    let text: String

    @ScaledMetric(relativeTo: .title2) private var iconWidth: CGFloat = 32

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(.tint)
                .frame(width: iconWidth)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(Theme.Typography.headline)
                Text(text)
                    .font(Theme.Typography.subheadline)
                    .foregroundStyle(.secondary)
                    .lineSpacing(Theme.Typography.lineSpacing)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Three overlapping skin tones, fair to deep: a quiet sign that every tone is measured with the
/// same care. Decorative only.
private struct ToneMark: View {
    private let tones: [Color] = [
        Color(.sRGB, red: 0.95, green: 0.83, blue: 0.76),
        Color(.sRGB, red: 0.79, green: 0.56, blue: 0.41),
        Color(.sRGB, red: 0.48, green: 0.29, blue: 0.20),
    ]

    @ScaledMetric(relativeTo: .largeTitle) private var size: CGFloat = 44

    var body: some View {
        HStack(spacing: -size * 0.3) {
            ForEach(tones.indices, id: \.self) { index in
                Circle()
                    .fill(tones[index])
                    .overlay(Circle().strokeBorder(Theme.Palette.background, lineWidth: 3))
                    .frame(width: size, height: size)
            }
        }
        .accessibilityHidden(true)
    }
}

#Preview {
    NavigationStack {
        WelcomeView(onStart: {})
    }
}
