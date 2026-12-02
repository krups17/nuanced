import SwiftUI

/// The person's own photo with one noticed item at a time lit on the face.
struct NoticedView: View {
    let journey: JourneyModel
    let onNext: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var cardHeight: CGFloat = 320

    var body: some View {
        let steps = journey.state.steps
        GeometryReader { geometry in
            VStack {
                Spacer(minLength: 0)
                card(steps)
                    .measuringHeight($cardHeight)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                FaceCanvas(
                    outcome: journey.outcome,
                    spotlight: steps.current?.regions ?? [],
                    insets: EdgeInsets(
                        top: geometry.safeAreaInsets.top + 16, leading: 24,
                        bottom: geometry.safeAreaInsets.bottom + cardHeight + 24, trailing: 24
                    )
                )
                .ignoresSafeArea()
            }
        }
        .navigationTitle("What we noticed")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .toolbar {
            if !steps.isFinished {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Skip") {
                        journey.skipNoticed()
                        onNext()
                    }
                }
            }
        }
        .acknowledgementToast(journey.toast)
    }

    @ViewBuilder
    private func card(_ steps: NoticedSteps) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if let item = steps.current {
                Text("What we noticed · \(steps.position)")
                    .font(Theme.Typography.footnoteEmphasis)
                    .foregroundStyle(.secondary)
                Text(item.headline)
                    .font(Theme.Typography.title2)
                    .accessibilityAddTraits(.isHeader)
                Text(item.sentence)
                    .lineSpacing(Theme.Typography.lineSpacing)
                    .fixedSize(horizontal: false, vertical: true)
                AdaptiveRow(spacing: 10) {
                    Button { answer(true) } label: { PrimaryLabel(title: "That's me") }
                        .primaryButtonStyle()
                    Button { answer(false) } label: {
                        Text("Not quite").font(Theme.Typography.headline).frame(maxWidth: .infinity).padding(.vertical, 4)
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .controlSize(.large)
                }
                .padding(.top, 4)
            } else {
                Text(steps.items.isEmpty ? "Nothing stood out in this photo" : "That's everything we noticed")
                    .font(Theme.Typography.title2)
                Text(steps.items.isEmpty
                     ? "That's fine: you know your face best. Show us anything we should know next."
                     : "Next, show us anything the photo can't.")
                Button(action: onNext) { PrimaryLabel(title: "Next") }
                    .primaryButtonStyle()
                    .padding(.top, 4)
            }
        }
        .id(steps.current?.id.rawValue ?? "done")
        .transition(reduceMotion ? .opacity : .asymmetric(
            insertion: .move(edge: .trailing).combined(with: .opacity),
            removal: .move(edge: .leading).combined(with: .opacity)
        ))
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .photoCard()
    }

    private func answer(_ agrees: Bool) {
        withAnimation(Theme.Motion.settle(reduceMotion)) {
            journey.answerNoticed(agrees: agrees)
        }
    }
}
