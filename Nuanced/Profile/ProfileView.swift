import FaceScan
import SwiftUI

/// "Here's what we see": depth and undertone as estimates, confirmed with one tap.
struct ProfileView: View {
    let journey: JourneyModel
    let onNext: () -> Void
    let onRetake: () -> Void

    @ScaledMetric(relativeTo: .largeTitle) private var swatchSize: CGFloat = 112
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    var body: some View {
        Group {
            if let reading = journey.reading {
                content(reading)
            } else if let failure = journey.profileFailure {
                failureView(failure)
            }
        }
        .themedScreen()
        .navigationTitle("Your profile")
        .navigationBarTitleDisplayMode(.inline)
        .acknowledgementToast(journey.toast)
    }

    private func content(_ reading: ProfileReading) -> some View {
        let depth = journey.depth ?? reading.depth
        return ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Here's what we see")
                        .font(Theme.Typography.subheadlineEmphasis)
                        .foregroundStyle(.secondary)
                    HStack(alignment: .center, spacing: 20) {
                        Swatch(lab: reading.skin, cornerRadius: swatchSize / 2)
                            .frame(width: min(swatchSize, 160), height: min(swatchSize, 160))
                            .scaleEffect(appeared || reduceMotion ? 1 : 0.85)
                            .opacity(appeared ? 1 : 0)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("\(ProfileWording.depthName(depth)) skin")
                                .font(Theme.Typography.display)
                                .contentTransition(.opacity)
                                .accessibilityAddTraits(.isHeader)
                            Text("\(ColourName.skin(reading.skin).sentenceCased) · \(reading.skin.hex)")
                                .font(Theme.Typography.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Text("From your photo, so it's an estimate. Phone cameras often misread skin, deeper skin especially. Does this look like you?")
                        .foregroundStyle(.secondary)
                        .lineSpacing(Theme.Typography.lineSpacing)
                    if let note = reading.depthNote {
                        NoteRow(symbol: "sun.min", title: "About this photo", text: note)
                    }
                }

                undertoneCard(reading)

                if let colouring = reading.colouring {
                    NoteRow(symbol: "circle.lefthalf.filled", title: colouring, text: "How strong the colour in your skin is, which guides how soft or bright shades should be.")
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
        }
        .bottomAction {
            VStack(spacing: 10) {
                Button { choose(.asSeen) } label: {
                    PrimaryLabel(title: "That's me")
                }
                .primaryButtonStyle()
                HStack(spacing: 10) {
                    stepButton(.lighter, reading)
                    stepButton(.deeper, reading)
                }
            }
        }
        .onAppear {
            withAnimation(Theme.Motion.settle(reduceMotion)) { appeared = true }
        }
    }

    private func stepButton(_ choice: DepthChoice, _ reading: ProfileReading) -> some View {
        Button { choose(choice) } label: {
            Text(ProfileWording.stepLabel(choice, for: reading))
                .font(Theme.Typography.subheadlineEmphasis)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
        .controlSize(.large)
    }

    @ViewBuilder
    private func undertoneCard(_ reading: ProfileReading) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Undertone")
                .font(Theme.Typography.subheadlineEmphasis)
                .foregroundStyle(.secondary)
            switch reading.undertone {
            case .stated(let name, let explanation):
                Text(name).font(Theme.Typography.title2)
                Text(explanation).foregroundStyle(.secondary)
                if journey.state.undertoneAgreed == false {
                    Label(
                        journey.state.undertoneSetAsideBefore
                            ? "Last time you told us the undertone we saw wasn't yours, so we're still leaving it out."
                            : "We won't use this undertone.",
                        systemImage: "checkmark.circle"
                    )
                    .font(Theme.Typography.subheadline)
                    .foregroundStyle(.secondary)
                    Button("This one is me") { journey.setUndertone(agreed: true) }
                        .font(Theme.Typography.subheadlineEmphasis)
                } else {
                    Button("Not sure this is me") { journey.setUndertone(agreed: false) }
                        .font(Theme.Typography.subheadlineEmphasis)
                }
            case .unclear(let reason):
                Text("Unclear in this photo").font(Theme.Typography.title2)
                Text("\(reason) We won't guess, because a wrong undertone leads to wrong shades.")
                    .foregroundStyle(.secondary)
                Button("Retake in soft daylight", action: onRetake)
                    .font(Theme.Typography.subheadlineEmphasis)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .softCard(radius: Theme.Radius.inner)
    }

    private func choose(_ choice: DepthChoice) {
        // The depth answer only: the undertone changes only when they answer it.
        journey.confirmDepth(choice)
        onNext()
    }

    private func failureView(_ failure: (title: String, message: String)) -> some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "photo")
                .font(.largeTitle)
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            Text(failure.title).font(Theme.Typography.title2).multilineTextAlignment(.center)
            Text(failure.message).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Spacer()
        }
        .padding(.horizontal, 32)
        .frame(maxWidth: .infinity)
        .bottomAction {
            Button(action: onRetake) { PrimaryLabel(title: "Scan again") }
                .primaryButtonStyle()
        }
    }
}
