import FaceScan
import SwiftUI
import UIKit

/// What goes on the shareable card: their season and palette, and their photo only when they ask.
struct PaletteCardContent {
    let season: DrapingSeason
    /// The words above the season's name: the photo's estimate is never stated as fact.
    let lead: String
    let tagline: String
    let runnerUp: DrapingSeason?
    let palette: DrapedPalette
    /// `nil` unless they chose to include their photo.
    let photo: CGImage?

    init(result: DrapingResult, faceCrop: CGImage?, includesPhoto: Bool) {
        season = result.verdict.season
        lead = DrapingCopy.cardLead(result.verdict.basis)
        tagline = result.palette.tagline
        runnerUp = result.verdict.runnerUp
        palette = result.palette
        photo = includesPhoto ? faceCrop : nil
    }

    /// A square crop around the face, like the profile avatar.
    static func faceCrop(photo: CGImage, scan: FaceScanResult) -> CGImage? {
        let kinds: [RegionKind] = [.forehead, .chin, .leftCheek, .rightCheek, .upperLip, .lowerLip]
        let face = scan.regions.filter { kinds.contains($0.kind) }
        guard !face.isEmpty else { return nil }
        let crop = MeasuredAreas.crop(
            around: face.map { MeasuredAreas.Outline(region: $0, isExcluded: false) },
            imageSize: CGSize(width: scan.imageWidth, height: scan.imageHeight), aspect: 1, margin: 0.35
        )
        let scale = CGFloat(photo.width) / max(CGFloat(scan.imageWidth), 1)
        return photo.cropping(to: CGRect(x: crop.minX * scale, y: crop.minY * scale, width: crop.width * scale, height: crop.height * scale).integral)
    }
}

/// The card itself: always light, at a fixed text size, so the image looks the same wherever it goes.
struct PaletteCardView: View {
    let content: PaletteCardContent

    static let width: CGFloat = 360

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("NUANCED")
                        .font(Theme.Typography.captionEmphasis)
                        .tracking(2)
                        .foregroundStyle(Theme.Palette.inkSecondary)
                    Text(content.lead)
                        .font(Theme.Typography.subheadline)
                        .foregroundStyle(Theme.Palette.inkSecondary)
                    Text(content.season.name)
                        .font(Theme.Typography.display)
                        .foregroundStyle(Theme.Palette.ink)
                    if let runnerUp = content.runnerUp {
                        Text(DrapingCopy.runnerUp(runnerUp))
                            .font(Theme.Typography.footnoteEmphasis)
                            .foregroundStyle(Theme.Palette.inkSecondary)
                    }
                }
                Spacer(minLength: 8)
                if let photo = content.photo {
                    Image(decorative: photo, scale: 1)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: 76, height: 76)
                        .clipShape(Circle())
                        .overlay(Circle().strokeBorder(.white, lineWidth: 3))
                }
            }
            Text(content.tagline)
                .font(Theme.Typography.subheadline)
                .foregroundStyle(Theme.Palette.ink)
                .fixedSize(horizontal: false, vertical: true)
            row("My colours", content.palette.mainColors)
            row("Neutrals", content.palette.neutrals)
            row("Accents", content.palette.accents)
            HStack(alignment: .top, spacing: 14) {
                chip(content.palette.bestMetal, title: "Metal", metal: true)
                if let lip = content.palette.lipFamilies.first { chip(lip, title: "Lips") }
                if let blush = content.palette.blushFamilies.first { chip(blush, title: "Blush") }
            }
        }
        .padding(24)
        .frame(width: Self.width, alignment: .leading)
        .background(Theme.Palette.background)
        .environment(\.colorScheme, .light)
        .environment(\.dynamicTypeSize, .large)
    }

    private func row(_ title: String, _ swatches: [DrapeSwatch]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(Theme.Typography.footnoteEmphasis)
                .foregroundStyle(Theme.Palette.inkSecondary)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .top), count: 4), alignment: .leading, spacing: 10) {
                ForEach(swatches.prefix(8)) { swatch in
                    VStack(alignment: .leading, spacing: 3) {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color(lab: swatch.lab))
                            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.Palette.hairline, lineWidth: 1))
                            .frame(height: 40)
                        Text(swatch.name.sentenceCased)
                            .font(Theme.Typography.caption2)
                            .foregroundStyle(Theme.Palette.ink)
                            .lineLimit(2)
                        Text(swatch.hex)
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundStyle(Theme.Palette.inkSecondary)
                    }
                }
            }
        }
    }

    private func chip(_ swatch: DrapeSwatch, title: String, metal: Bool = false) -> some View {
        HStack(spacing: 8) {
            Circle()
                .fill(metal ? AnyShapeStyle(LinearGradient(gradient: ClothPainter.metalShading(swatch.lab), startPoint: .topLeading, endPoint: .bottomTrailing)) : AnyShapeStyle(Color(lab: swatch.lab)))
                .overlay(Circle().strokeBorder(Theme.Palette.hairline, lineWidth: 1))
                .frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(Theme.Typography.caption2).foregroundStyle(Theme.Palette.inkSecondary)
                Text(swatch.name.sentenceCased).font(Theme.Typography.captionEmphasis).foregroundStyle(Theme.Palette.ink).lineLimit(1)
                Text(swatch.hex).font(.system(size: 9, design: .monospaced)).foregroundStyle(Theme.Palette.inkSecondary)
            }
        }
    }
}

enum PaletteCardRenderer {
    /// The card as an image at 3x, for the share sheet.
    static func render(_ content: PaletteCardContent) -> UIImage? {
        let renderer = ImageRenderer(content: PaletteCardView(content: content))
        renderer.scale = 3
        return renderer.uiImage
    }
}
