import FaceScan
import SwiftUI

/// The scanned photo, cropped to the face, with the measured areas outlined.
struct ScanPhotoView: View {
    let outcome: ScanOutcome
    @Binding var showsOutlines: Bool

    static let aspect: CGFloat = 4 / 3

    var body: some View {
        let result = outcome.result
        let outlines = MeasuredAreas.outlines(for: result)
        // Regions are in the scanned image's pixels; it is the same image shown here, but scale
        // anyway so a resized copy would still line up.
        let resultSize = CGSize(width: result.imageWidth, height: result.imageHeight)
        let crop = MeasuredAreas.crop(around: outlines, imageSize: resultSize, aspect: Self.aspect)
        let toImage = CGFloat(outcome.image.width) / max(resultSize.width, 1)
        let imageCrop = CGRect(
            x: crop.minX * toImage, y: crop.minY * toImage, width: crop.width * toImage, height: crop.height * toImage
        ).integral
        let cropped = outcome.image.cropping(to: imageCrop) ?? outcome.image

        let outlined = showsOutlines && !outlines.isEmpty
        Image(cropped, scale: 1, label: Text(MeasuredAreas.spokenSummary(outlines, showingOutlines: showsOutlines)))
            .resizable()
            .aspectRatio(crop.width / crop.height, contentMode: .fit)
            .overlay {
                if outlined {
                    OutlineLayer(outlines: outlines, crop: crop)
                        .transition(.opacity)
                }
            }
            .overlay(alignment: .topTrailing) {
                if !outlines.isEmpty { outlineToggle }
            }
    }

    private var outlineToggle: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.2)) { showsOutlines.toggle() }
        } label: {
            Text(showsOutlines ? "Hide outlines" : "Show outlines")
                .font(Theme.Typography.footnoteEmphasis)
                .foregroundStyle(Theme.Palette.ink)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(.regularMaterial, in: Capsule())
        }
        .buttonStyle(.borderless)
        .tint(.primary)
        // Capped so it can't grow over the outlines it controls; VoiceOver still reads it.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .padding(12)
    }
}

/// Every outline is white over a soft dark edge, so it shows on any skin tone and any background.
/// Areas left out of the skin colour are dashed; the footer says so in words.
private struct OutlineLayer: View {
    let outlines: [MeasuredAreas.Outline]
    let crop: CGRect

    var body: some View {
        Canvas { context, size in
            let sx = size.width / crop.width, sy = size.height / crop.height
            for outline in outlines {
                var path = Path()
                path.addLines(outline.region.outline.map { CGPoint(x: ($0.x - crop.minX) * sx, y: ($0.y - crop.minY) * sy) })
                path.closeSubpath()
                let dash: [CGFloat] = outline.isExcluded ? [5, 4] : []
                context.stroke(path, with: .color(.black.opacity(0.4)), style: StrokeStyle(lineWidth: 4, lineJoin: .round, dash: dash))
                context.stroke(path, with: .color(.white), style: StrokeStyle(lineWidth: 2, lineJoin: .round, dash: dash))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
