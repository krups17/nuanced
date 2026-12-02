import FaceScan
import SwiftUI

/// Places the scan's photo in a view so the face fits inside `visible` (the part not covered by
/// controls), and maps the scan's pixel coordinates to view points.
nonisolated struct FaceProjection: Equatable, Sendable {
    /// Where the face must fit, in view points.
    let visible: CGRect
    /// View points per scan pixel.
    let scale: CGFloat
    /// Where scan pixel (0, 0) lands.
    let origin: CGPoint
    /// The scan's image size, in pixels.
    let imageSize: CGSize
    let viewSize: CGSize

    init(result: FaceScanResult, viewSize: CGSize, insets: EdgeInsets) {
        self.viewSize = viewSize
        visible = CGRect(
            x: insets.leading, y: insets.top,
            width: max(1, viewSize.width - insets.leading - insets.trailing),
            height: max(1, viewSize.height - insets.top - insets.bottom)
        )
        imageSize = CGSize(width: max(result.imageWidth, 1), height: max(result.imageHeight, 1))
        let face = result.regions.filter { $0.kind != .leftEyeWhite && $0.kind != .rightEyeWhite }
        let crop = MeasuredAreas.crop(
            around: face.map { MeasuredAreas.Outline(region: $0, isExcluded: false) },
            imageSize: imageSize, aspect: visible.width / visible.height, margin: 0.12
        )
        let fit = min(visible.width / crop.width, visible.height / crop.height)
        // Fill the whole view when that only enlarges the face a little; otherwise keep it all visible.
        let cover = max(viewSize.width / imageSize.width, viewSize.height / imageSize.height)
        let scale = max(fit, min(cover, fit * 1.15))
        self.scale = scale

        var origin = CGPoint(x: visible.midX - crop.midX * scale, y: visible.midY - crop.midY * scale)
        let drawn = CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
        // Slide the photo to leave no empty edge where it's big enough to cover the view.
        if drawn.width >= viewSize.width { origin.x = min(0, max(viewSize.width - drawn.width, origin.x)) }
        if drawn.height >= viewSize.height { origin.y = min(0, max(viewSize.height - drawn.height, origin.y)) }
        self.origin = origin
    }

    var imageFrame: CGRect {
        CGRect(origin: origin, size: CGSize(width: imageSize.width * scale, height: imageSize.height * scale))
    }

    func point(_ p: CGPoint) -> CGPoint {
        CGPoint(x: p.x * scale + origin.x, y: p.y * scale + origin.y)
    }

    func rect(_ r: CGRect) -> CGRect {
        CGRect(origin: point(r.origin), size: CGSize(width: r.width * scale, height: r.height * scale))
    }

    static func bounds(_ points: [CGPoint]) -> CGRect? {
        guard let first = points.first else { return nil }
        return points.dropFirst().reduce(CGRect(origin: first, size: .zero)) { $0.union(CGRect(origin: $1, size: .zero)) }
    }

    /// Where each touchable area sits, in view points. The first point is where its label goes, chosen so
    /// labels spread outwards; areas whose regions weren't found are left out.
    func anchors(for result: FaceScanResult) -> [FaceArea: [CGPoint]] {
        func box(_ kinds: RegionKind...) -> CGRect? {
            Self.bounds(result.regions.filter { kinds.contains($0.kind) }.flatMap(\.outline)).map(rect)
        }
        var anchors: [FaceArea: [CGPoint]] = [:]
        if let forehead = box(.forehead) { anchors[.forehead] = [CGPoint(x: forehead.midX, y: forehead.midY)] }
        // Labelled point first. Under-eyes and around-mouth are labelled on the left of the face and
        // cheeks on the right, so the three labels on each side never stack on top of each other.
        let cheeks = [box(.rightCheek), box(.leftCheek)].compactMap { $0 }
        if !cheeks.isEmpty { anchors[.cheeks] = cheeks.map { CGPoint(x: $0.midX, y: $0.midY) } }
        let eyes = [box(.leftEyeWhite, .leftIris), box(.rightEyeWhite, .rightIris)].compactMap { $0 }
        if !eyes.isEmpty {
            anchors[.underEyes] = eyes.map { CGPoint(x: $0.midX, y: $0.maxY + max($0.height, $0.width * 0.3)) }
        }
        if let lips = box(.upperLip, .lowerLip) {
            anchors[.lips] = [CGPoint(x: lips.midX, y: lips.midY)]
            anchors[.aroundMouth] = [
                CGPoint(x: lips.minX - lips.width * 0.1, y: lips.maxY + max(lips.height * 0.6, 18)),
                CGPoint(x: lips.maxX + lips.width * 0.1, y: lips.maxY + max(lips.height * 0.6, 18)),
            ]
        }
        return anchors
    }
}

/// The person's own photo, filling the view, with chosen regions softly lit and the rest dimmed.
struct FaceCanvas<Overlay: View>: View {
    let outcome: ScanOutcome
    var spotlight: [RegionKind] = []
    /// The edges covered by controls; the face is fitted inside what's left.
    var insets = EdgeInsets()
    /// How much the unlit parts are dimmed; 0 shows the plain photo.
    var dimming: Double = 0.5
    @ViewBuilder var overlay: (FaceProjection) -> Overlay

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geometry in
            let projection = FaceProjection(result: outcome.result, viewSize: geometry.size, insets: insets)
            let frame = projection.imageFrame
            ZStack(alignment: .topLeading) {
                Color.black
                Image(decorative: outcome.image, scale: 1)
                    .resizable()
                    .frame(width: frame.width, height: frame.height)
                    .offset(x: frame.minX, y: frame.minY)
                Spotlight(shapes: spotlightShapes(projection), dimming: spotlight.isEmpty ? dimming * 0.6 : dimming)
                    .id(spotlight.map(\.rawValue).joined())
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 1.04)))
                overlay(projection)
                    .frame(width: geometry.size.width, height: geometry.size.height)
            }
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
            .clipped()
            .animation(Theme.Motion.gentle(reduceMotion), value: spotlight)
        }
        .accessibilityHidden(Overlay.self == EmptyView.self)
    }

    /// A soft ellipse around each region (irises are tiny, so every spot gets a minimum size). Both lips
    /// share one.
    private func spotlightShapes(_ projection: FaceProjection) -> [CGRect] {
        let lips: Set<RegionKind> = [.upperLip, .lowerLip]
        let regions = outcome.result.regions.filter { spotlight.contains($0.kind) }
        let lipGroup = regions.filter { lips.contains($0.kind) }
        let groups = (lipGroup.isEmpty ? [] : [lipGroup]) + regions.filter { !lips.contains($0.kind) }.map { [$0] }
        return groups.compactMap { group in
            FaceProjection.bounds(group.flatMap(\.outline)).map { box in
                let r = projection.rect(box)
                let pad = max(18, max(r.width, r.height) * 0.25)
                return r.insetBy(dx: -pad, dy: -pad)
            }
        }
    }
}

private struct Spotlight: View {
    let shapes: [CGRect]
    let dimming: Double

    var body: some View {
        ZStack(alignment: .topLeading) {
            Rectangle()
                .fill(.black.opacity(dimming))
                .mask {
                    ZStack(alignment: .topLeading) {
                        Rectangle()
                        ForEach(shapes.indices, id: \.self) { index in
                            Ellipse()
                                .frame(width: shapes[index].width, height: shapes[index].height)
                                .position(x: shapes[index].midX, y: shapes[index].midY)
                                .blur(radius: 14)
                                .blendMode(.destinationOut)
                        }
                    }
                    .compositingGroup()
                }
            ForEach(shapes.indices, id: \.self) { index in
                Ellipse()
                    .stroke(.white.opacity(0.75), lineWidth: 1.5)
                    .frame(width: shapes[index].width, height: shapes[index].height)
                    .position(x: shapes[index].midX, y: shapes[index].midY)
                    .shadow(color: .white.opacity(0.5), radius: 6)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

extension FaceCanvas where Overlay == EmptyView {
    init(outcome: ScanOutcome, spotlight: [RegionKind] = [], insets: EdgeInsets = EdgeInsets(), dimming: Double = 0.5) {
        self.init(outcome: outcome, spotlight: spotlight, insets: insets, dimming: dimming) { _ in EmptyView() }
    }
}

/// The latest acknowledgement, sliding in at the top of a journey screen.
struct AcknowledgementToast: ViewModifier {
    let text: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.overlay(alignment: .top) {
            if let text {
                Label(text, systemImage: "checkmark.circle.fill")
                    .font(Theme.Typography.subheadlineEmphasis)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .photoCard(radius: Theme.Radius.inner)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
                    .accessibilityHidden(true) // Announced when it appears; see JourneyModel.show.
            }
        }
        .animation(Theme.Motion.settle(reduceMotion), value: text)
    }
}

extension View {
    func acknowledgementToast(_ text: String?) -> some View {
        modifier(AcknowledgementToast(text: text))
    }

    /// Reports this view's height, for fitting the face above or below it.
    func measuringHeight(_ height: Binding<CGFloat>) -> some View {
        onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height.wrappedValue = $0 }
    }
}
