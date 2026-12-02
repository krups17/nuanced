import FaceScan
import SwiftUI

/// Draws drapes as fabric: the true colour, soft folds falling from the shoulders, a rolled top edge
/// and a little sheen, all with gradients over the colour. The folds fade out towards the neckline so
/// the colour right under the chin reads evenly. Metal drapes are lamé: the same folds, much shinier.
enum ClothPainter {
    /// One fold, in face units across from the midline: where it starts at the drape's top edge and
    /// where it reaches the bottom, how wide it is, and whether it catches the light or falls in shade.
    private struct Fold {
        let top: CGFloat
        let bottom: CGFloat
        let width: CGFloat
        let catchesLight: Bool
    }

    private static let folds: [Fold] = [
        Fold(top: -0.55, bottom: -0.95, width: 0.3, catchesLight: false),
        Fold(top: -0.95, bottom: -1.6, width: 0.28, catchesLight: true),
        Fold(top: -1.35, bottom: -2.3, width: 0.45, catchesLight: false),
        Fold(top: -2.3, bottom: -3.6, width: 0.4, catchesLight: true),
        Fold(top: 0.35, bottom: 0.55, width: 0.22, catchesLight: true),
        Fold(top: 0.75, bottom: 1.35, width: 0.38, catchesLight: false),
        Fold(top: 1.5, bottom: 2.5, width: 0.36, catchesLight: true),
        Fold(top: 2.05, bottom: 3.3, width: 0.5, catchesLight: false),
    ]

    /// Paints one drape into `context`, inside `outline`, in the context's current coordinates.
    static func paint(_ context: GraphicsContext, outline: Path, layout: DrapeLayout, swatch: DrapeSwatch, metallic: Bool, backSide: Bool = false) {
        var ctx = context
        ctx.clip(to: outline)
        let u = layout.unit
        let area = Path(CGRect(x: -400, y: -400, width: layout.viewSize.width + 800, height: layout.viewSize.height + 800))
        ctx.fill(outline, with: .color(Color(lab: swatch.lab)))
        if backSide { ctx.fill(outline, with: .color(.black.opacity(0.12))) }

        // Light from above: a touch lighter over the shoulders, deeper towards the hem.
        ctx.fill(area, with: .linearGradient(
            Gradient(stops: [
                .init(color: .white.opacity(metallic ? 0.2 : 0.06), location: 0),
                .init(color: .clear, location: 0.3),
                .init(color: .black.opacity(metallic ? 0.25 : 0.12), location: 1),
            ]),
            startPoint: CGPoint(x: 0, y: layout.chinY), endPoint: CGPoint(x: 0, y: layout.viewSize.height + 60)
        ))

        ctx.drawLayer { folded in
            folded.clipToLayer { mask in
                mask.fill(area, with: .linearGradient(
                    Gradient(colors: [.clear, .black]),
                    startPoint: CGPoint(x: 0, y: layout.chinY + 0.1 * u), endPoint: CGPoint(x: 0, y: layout.chinY + 1.2 * u)
                ))
            }
            for fold in folds { paint(fold, in: folded, layout: layout, metallic: metallic) }
            if metallic { paintLameSheen(in: folded, layout: layout) }
        }

        // The rolled top edge: a fine catch of light on the edge, a soft shade just under it.
        var edge = Path()
        edge.addLines(layout.topEdge)
        ctx.drawLayer { rim in
            rim.addFilter(.blur(radius: max(1.5, 0.03 * u)))
            rim.stroke(edge.offsetBy(dx: 0, dy: 0.07 * u), with: .color(.black.opacity(metallic ? 0.3 : 0.16)), lineWidth: 0.09 * u)
        }
        ctx.stroke(edge.offsetBy(dx: 0, dy: 0.8), with: .color(.white.opacity(metallic ? 0.55 : 0.28)), lineWidth: 1.2)
    }

    private static func paint(_ fold: Fold, in ctx: GraphicsContext, layout: DrapeLayout, metallic: Bool) {
        let u = layout.unit
        let topX = layout.centerX + fold.top * u
        let top = CGPoint(x: topX, y: layout.edgeY(at: topX))
        let bottom = CGPoint(x: layout.centerX + fold.bottom * u, y: layout.viewSize.height + 80)
        let length = max(hypot(bottom.x - top.x, bottom.y - top.y), 1)
        let across = CGVector(dx: -(bottom.y - top.y) / length, dy: (bottom.x - top.x) / length)
        let w = fold.width * u
        var band = Path()
        band.addLines([
            CGPoint(x: top.x - across.dx * w, y: top.y - across.dy * w),
            CGPoint(x: top.x + across.dx * w, y: top.y + across.dy * w),
            CGPoint(x: bottom.x + across.dx * w * 1.6, y: bottom.y + across.dy * w * 1.6),
            CGPoint(x: bottom.x - across.dx * w * 1.6, y: bottom.y - across.dy * w * 1.6),
        ])
        band.closeSubpath()
        let mid = CGPoint(x: (top.x + bottom.x) / 2, y: (top.y + bottom.y) / 2)
        let reach = w * 1.3
        let strength = fold.catchesLight ? (metallic ? 0.5 : 0.11) : (metallic ? 0.4 : 0.15)
        let tone: Color = fold.catchesLight ? .white : .black
        ctx.fill(band, with: .linearGradient(
            Gradient(stops: [
                .init(color: tone.opacity(0), location: 0),
                .init(color: tone.opacity(strength), location: 0.5),
                .init(color: tone.opacity(0), location: 1),
            ]),
            startPoint: CGPoint(x: mid.x - across.dx * reach, y: mid.y - across.dy * reach),
            endPoint: CGPoint(x: mid.x + across.dx * reach, y: mid.y + across.dy * reach)
        ))
    }

    /// Lamé catches the light in fine diagonal streaks.
    private static func paintLameSheen(in ctx: GraphicsContext, layout: DrapeLayout) {
        let u = layout.unit
        for (offset, width, strength) in [(-1.6, 0.18, 0.35), (-0.4, 0.1, 0.25), (1.1, 0.22, 0.4), (2.4, 0.12, 0.3)] as [(CGFloat, CGFloat, Double)] {
            let start = CGPoint(x: layout.centerX + offset * u, y: layout.chinY)
            let end = CGPoint(x: start.x + 1.2 * u, y: layout.viewSize.height + 80)
            var streak = Path()
            streak.move(to: start)
            streak.addLine(to: end)
            ctx.stroke(streak, with: .linearGradient(
                Gradient(colors: [.white.opacity(strength), .white.opacity(0)]), startPoint: start, endPoint: end
            ), lineWidth: width * u)
        }
    }

    /// A metal's shine: deep shade, the metal, a bright catch of light, and back.
    static func metalShading(_ lab: LabColor) -> Gradient {
        let shade = Color(lab: LabColor(l: lab.l * 0.55, a: lab.a * 0.9, b: lab.b * 0.9))
        let light = Color(lab: LabColor(l: min(lab.l + 24, 98), a: lab.a * 0.55, b: lab.b * 0.55))
        let base = Color(lab: lab)
        return Gradient(stops: [
            .init(color: shade, location: 0), .init(color: base, location: 0.3), .init(color: light, location: 0.48),
            .init(color: base, location: 0.62), .init(color: shade, location: 1),
        ])
    }

    /// A fine chain lying on the drape with a small drop pendant.
    static func paintNecklace(_ ctx: GraphicsContext, layout: DrapeLayout, metal: DrapeSwatch) {
        let (chain, pendant) = layout.necklace
        let u = layout.unit
        let bounds = chain.boundingRect.insetBy(dx: -u * 0.2, dy: -u * 0.2)
        let shine = GraphicsContext.Shading.linearGradient(
            metalShading(metal.lab), startPoint: CGPoint(x: bounds.minX, y: bounds.minY), endPoint: CGPoint(x: bounds.maxX, y: bounds.maxY)
        )
        ctx.stroke(chain, with: .color(.black.opacity(0.35)), lineWidth: max(2.4, 0.05 * u))
        ctx.stroke(chain, with: shine, lineWidth: max(1.4, 0.03 * u))
        let r = 0.09 * u
        var drop = Path()
        drop.move(to: CGPoint(x: pendant.x, y: pendant.y))
        drop.addQuadCurve(to: CGPoint(x: pendant.x, y: pendant.y + 2.6 * r), control: CGPoint(x: pendant.x - 1.6 * r, y: pendant.y + 1.6 * r))
        drop.addQuadCurve(to: CGPoint(x: pendant.x, y: pendant.y), control: CGPoint(x: pendant.x + 1.6 * r, y: pendant.y + 1.6 * r))
        ctx.fill(drop, with: .color(.black.opacity(0.35)))
        ctx.fill(drop.offsetBy(dx: 0, dy: -0.6), with: .linearGradient(
            metalShading(metal.lab), startPoint: CGPoint(x: pendant.x - r, y: pendant.y), endPoint: CGPoint(x: pendant.x + r, y: pendant.y + 2.6 * r)
        ))
    }
}
