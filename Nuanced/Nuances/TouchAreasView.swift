import SwiftUI

/// Touching a part of the face asks about just that part. Everything here is optional.
struct TouchAreasView: View {
    let journey: JourneyModel
    let onNext: () -> Void

    @State private var openArea: FaceArea?
    @State private var controlsHeight: CGFloat = 220
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geometry in
            VStack {
                Spacer(minLength: 0)
                controls
                    .measuringHeight($controlsHeight)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                // Behind the controls, so taps on the face reach the pins.
                FaceCanvas(
                    outcome: journey.outcome,
                    insets: EdgeInsets(
                        top: geometry.safeAreaInsets.top + 24, leading: 32,
                        bottom: geometry.safeAreaInsets.bottom + controlsHeight + 24, trailing: 32
                    ),
                    dimming: 0.35
                ) { projection in
                    pins(projection)
                }
                .ignoresSafeArea()
            }
        }
        .navigationTitle("Tell us more")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .sheet(item: $openArea) { area in
            AreaCard(area: area, journey: journey) { openArea = nil }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
    }

    private var hasAnswers: Bool {
        FaceArea.allCases.contains { journey.state.selectedCount(in: $0) > 0 }
    }

    private var controls: some View {
        VStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Touch your face to tell us more")
                    .font(Theme.Typography.title3)
                    .accessibilityAddTraits(.isHeader)
                Text("Tap anywhere makeup behaves differently on you. Only what you touch is asked about.")
                    .font(Theme.Typography.subheadline)
                    .foregroundStyle(.secondary)
                    .lineSpacing(Theme.Typography.lineSpacing)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button { openArea = .overall } label: {
                Label(
                    FaceArea.overall.name,
                    systemImage: journey.state.selectedCount(in: .overall) > 0 ? "checkmark.circle.fill" : "face.dashed"
                )
                .font(Theme.Typography.subheadlineEmphasis)
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            Button(action: onNext) {
                PrimaryLabel(title: hasAnswers ? "Next" : "Skip for now")
            }
            .primaryButtonStyle()
        }
        .padding(20)
        .photoCard()
    }

    /// One labelled pin per area, plus small dots where an area has a second spot (the other eye or
    /// cheek). Each sits in its own full-size layer: an overlay can't change the layer's size, so one
    /// pin's label can never shift the others. Clear layers don't take taps.
    private func pins(_ projection: FaceProjection) -> some View {
        let anchors = projection.anchors(for: journey.outcome.result)
        let halfDot = PulseDot.size / 2
        return ZStack {
            ForEach(FaceArea.allCases.filter { anchors[$0] != nil }) { area in
                let points = anchors[area] ?? []
                ForEach(points.indices.dropFirst(), id: \.self) { index in
                    Color.clear.overlay(alignment: .topLeading) {
                        PulseDot(reduceMotion: reduceMotion)
                            .offset(x: points[index].x - halfDot, y: points[index].y - halfDot)
                    }
                    .accessibilityHidden(true)
                }
                if let first = points.first {
                    Color.clear.overlay(alignment: .topLeading) { pin(area, at: first) }
                }
            }
        }
        .frame(width: projection.viewSize.width, height: projection.viewSize.height)
    }

    /// The dot sits on the anchor with the label beside it. Sides are chosen so neighbouring labels
    /// don't meet: the anchors put under-eyes and around-mouth on the left of the face, cheeks on the
    /// right (see `FaceProjection.anchors`).
    private func pin(_ area: FaceArea, at point: CGPoint) -> some View {
        let count = journey.state.selectedCount(in: area)
        let halfDot = PulseDot.size / 2
        let labelOnLeft = area == .underEyes || area == .aroundMouth
        return Button { openArea = area } label: {
            HStack(spacing: 6) {
                if !labelOnLeft { PulseDot(reduceMotion: reduceMotion) }
                HStack(spacing: 4) {
                    if count > 0 { Image(systemName: "checkmark.circle.fill") }
                    Text(area.name)
                }
                .font(Theme.Typography.footnoteEmphasis)
                .foregroundStyle(Theme.Palette.ink)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(.regularMaterial, in: Capsule())
                if labelOnLeft { PulseDot(reduceMotion: reduceMotion) }
            }
        }
        .buttonStyle(.plain)
        // Labels on a photo stay small enough to keep clear of each other; VoiceOver reads each pin.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .fixedSize()
        // The dot's centre is the point lined up with the layer's top-leading corner.
        .alignmentGuide(.leading) { d in labelOnLeft ? d[.trailing] - halfDot : d[.leading] + halfDot }
        .alignmentGuide(.top) { d in d.height / 2 }
        .offset(x: point.x, y: point.y)
        .accessibilityLabel(area.name)
        .accessibilityValue(count > 0 ? "\(count) chosen" : "")
        .accessibilityHint("Tell us about this area")
    }
}

private struct PulseDot: View {
    static let size: CGFloat = 22

    let reduceMotion: Bool
    @State private var pulsing = false

    var body: some View {
        ZStack {
            Circle()
                .fill(.white.opacity(0.35))
                .frame(width: Self.size, height: Self.size)
                .scaleEffect(pulsing ? 1.25 : 0.8)
                .opacity(pulsing ? 0 : 1)
                // Scoped to the halo: a repeating animation started with withAnimation would also
                // catch the dot's own move into place and keep sliding it back and forth.
                .animation(reduceMotion ? nil : .easeOut(duration: 1.6).repeatForever(autoreverses: false), value: pulsing)
            Circle()
                .fill(.white)
                .overlay(Circle().strokeBorder(.tint, lineWidth: 3))
                .frame(width: 14, height: 14)
        }
        .frame(width: Self.size, height: Self.size)
        .onAppear {
            guard !reduceMotion else { return }
            pulsing = true
        }
    }
}

/// The card that slides up for one area: two or three plainly worded options, each acknowledged in place.
private struct AreaCard: View {
    let area: FaceArea
    let journey: JourneyModel
    let onDone: () -> Void

    @ScaledMetric(relativeTo: .body) private var illustrationSize: CGFloat = 44
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Tap any that sound like you, or none.")
                        .foregroundStyle(.secondary)
                        .padding(.bottom, 4)
                    ForEach(area.options) { option in
                        row(option)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
            }
            .themedScreen()
            .navigationTitle(area.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", action: onDone)
                }
            }
        }
    }

    private func row(_ option: NuanceOption) -> some View {
        let selected = journey.state.isSelected(option)
        return Button {
            withAnimation(Theme.Motion.settle(reduceMotion)) { _ = journey.toggle(option) }
        } label: {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: option.symbol)
                    .font(.title3)
                    .foregroundStyle(.tint)
                    .frame(width: illustrationSize, height: illustrationSize)
                    .background(Theme.Palette.blush, in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 6) {
                    Text(option.label)
                        .font(Theme.Typography.bodyEmphasis)
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                    if selected {
                        Text(option.acknowledgement)
                            .font(Theme.Typography.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.leading)
                            .transition(.opacity)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(selected ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                    .accessibilityHidden(true)
            }
            .padding(14)
            .softCard(radius: Theme.Radius.inner)
            .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.inner, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityValue(selected ? option.acknowledgement : "")
    }
}
