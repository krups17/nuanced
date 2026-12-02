import FaceScan
import SwiftUI

/// The person's own photo, untouched, with a stack of drapes tucked under the chin. The top drape is
/// lifted by a corner and drawn away (by their finger, a tap, or the guided opener) to show the next.
struct DrapeStage: View {
    let model: DrapingModel
    /// The edges covered by controls; the head and the top of the drape are fitted inside what's left.
    let insets: EdgeInsets

    /// Resets whether the drag ends or is cancelled; `onEnded` only runs for the first.
    @GestureState private var dragging = false

    var body: some View {
        GeometryReader { geometry in
            let layout = DrapeLayout(anchors: model.anchors, viewSize: geometry.size, insets: insets)
            ZStack(alignment: .topLeading) {
                Theme.Palette.neutral
                Image(decorative: model.photo, scale: 1)
                    .resizable()
                    .frame(width: layout.imageFrame.width, height: layout.imageFrame.height)
                    .offset(x: layout.imageFrame.minX, y: layout.imageFrame.minY)
                TimelineView(.animation(paused: !model.isMoving)) { timeline in
                    let frame = model.frame(at: timeline.date)
                    ZStack(alignment: .topLeading) {
                        DrapeStackCanvas(frame: frame, layout: layout, metallic: model.step?.isMetal ?? false, reduceMotion: model.reduceMotion)
                        if model.step?.isMetal == true, let metal = model.topCloth?.swatch {
                            Earrings(layout: layout, metal: metal)
                                .id(metal.id)
                                .transition(.opacity.combined(with: .scale(scale: 0.85)))
                        }
                        DelightLayer(layout: layout, start: model.delightStart, now: timeline.date, reduceMotion: model.reduceMotion)
                    }
                    .animation(.easeOut(duration: 0.25), value: model.topCloth?.id)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
            .clipped()
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 8)
                    .updating($dragging) { _, state, _ in state = true }
                    .onChanged { model.dragChanged($0.translation) }
                    .onEnded { model.dragEnded(translation: $0.translation, predicted: $0.predictedEndTranslation, velocity: $0.velocity) }
            )
            .onChange(of: dragging) { _, isDragging in
                // A released drag has already been let go by `onEnded`; a cancelled one never is. Waiting
                // a turn means a release is never mistaken for a cancel, whichever SwiftUI reports first.
                guard !isDragging else { return }
                Task { model.dragCancelled() }
            }
            .onTapGesture { model.flip() }
            .onAppear { model.layout = layout }
            .onChange(of: layout) { _, new in model.layout = new }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityValue(accessibilityValue)
        .accessibilityHint("Swipe up or down to change the cloth.")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: model.flip()
            case .decrement: model.putBack()
            @unknown default: break
            }
        }
    }

    private var accessibilityLabel: String {
        guard let cloth = model.topCloth else { return "Your photo" }
        let kind = model.step?.isMetal == true ? "cloth with matching earrings and a necklace" : "cloth"
        return "Your photo with a \(DrapingCopy.capitalised(cloth.swatch.name)) \(kind) under your chin"
    }

    private var accessibilityValue: String {
        guard let cloth = model.topCloth, let step = model.step else { return "" }
        let count = step.cloths.count
        return "\(DrapingCopy.spoken(cloth.swatch)). \(model.sequence.topPosition) of \(count)"
    }
}

/// The whole stack in one canvas: the drapes underneath fanned a little so their edges peek out at the
/// shoulders, each casting a thin shade on the one below, and the top one flat, being peeled, or (Reduce
/// Motion) sliding and fading.
private struct DrapeStackCanvas: View {
    let frame: DrapeStackFrame
    let layout: DrapeLayout
    let metallic: Bool
    let reduceMotion: Bool

    /// Degrees each place in the stack is turned about the neckline, alternating sides.
    private static let fan: [CGFloat] = [0, 1.6, -2.6, 3.4, -4.2]

    var body: some View {
        Canvas { context, size in
            let outline = layout.outline
            var stack = context
            if reduceMotion {
                stack.opacity = 1 - frame.layOn
            } else {
                stack.translateBy(x: 0, y: frame.layOn * (size.height - layout.chinY + 80))
            }
            let layers = frame.layers
            for (index, layer) in layers.enumerated().reversed() {
                var ctx = stack
                ctx.opacity *= layer.opacity
                ctx.concatenate(fanTransform(layer.depth))
                let isTop = index == 0
                if !isTop {
                    paintLayer(ctx, layer: layer, outline: outline)
                    continue
                }
                paintTop(ctx, layer: layer, outline: outline, beneath: layers.count > 1)
            }
        }
        .allowsHitTesting(false)
    }

    private func fanTransform(_ depth: CGFloat) -> CGAffineTransform {
        guard depth > 0.001 else { return .identity }
        let lower = min(Int(depth), Self.fan.count - 2)
        let t = depth - CGFloat(lower)
        let degrees = Self.fan[lower] + (Self.fan[lower + 1] - Self.fan[lower]) * t
        let pivot = layout.neckPoint
        return CGAffineTransform(translationX: pivot.x, y: pivot.y + depth * 2.5)
            .rotated(by: degrees * .pi / 180)
            .translatedBy(x: -pivot.x, y: -pivot.y)
    }

    private func paintLayer(_ ctx: GraphicsContext, layer: DrapeStackFrame.Layer, outline: Path) {
        ClothPainter.paint(ctx, outline: outline, layout: layout, swatch: layer.cloth.swatch, metallic: metallic)
        if metallic { ClothPainter.paintNecklace(ctx, layout: layout, metal: layer.cloth.swatch) }
        // A thin shade where this drape's edge lies on the one below.
        var shade = ctx
        shade.addFilter(.blur(radius: 2.5))
        var edge = Path()
        edge.addLines(layout.topEdge)
        shade.stroke(edge.offsetBy(dx: 0, dy: -1), with: .color(.black.opacity(0.22)), lineWidth: 3)
    }

    private func paintTop(_ ctx: GraphicsContext, layer: DrapeStackFrame.Layer, outline: Path, beneath: Bool) {
        let swatch = layer.cloth.swatch
        switch frame.top {
        case .resting:
            paintLayer(ctx, layer: layer, outline: outline)
        case .fade(let side, let amount):
            var faded = ctx
            faded.opacity *= 1 - amount
            faded.translateBy(x: (side == .trailing ? -1 : 1) * amount * 40, y: 0)
            paintLayer(faded, layer: layer, outline: outline)
        case .peel(let pull):
            let corner = layout.corner(pull.side)
            guard let fold = ClothFold(corner: corner, pull: pull.offset, viewWidth: layout.viewSize.width) else {
                paintLayer(ctx, layer: layer, outline: outline)
                return
            }
            let u = layout.unit
            let kept = fold.halfPlane(kept: true)
            let lifted = fold.halfPlane(kept: false)
            let flap = outline.applying(fold.flapTransform)

            // What still lies flat.
            var flat = ctx
            flat.clip(to: kept)
            ClothPainter.paint(flat, outline: outline, layout: layout, swatch: swatch, metallic: metallic)
            if metallic { ClothPainter.paintNecklace(flat, layout: layout, metal: swatch) }

            // The curl's shade on the drape just uncovered, along the crease.
            var curl = ctx
            curl.clip(to: outline)
            curl.clip(to: lifted)
            curl.fill(lifted, with: .linearGradient(
                Gradient(colors: [.black.opacity(beneath ? 0.42 : 0), .black.opacity(0)]),
                startPoint: fold.point(along: 0), endPoint: fold.point(along: -0.4 * u)
            ))

            // The lifted part's soft shadow, travelling underneath it. Only on fabric, never on skin.
            var shadow = ctx
            shadow.clip(to: outline)
            shadow.drawLayer { layer in
                layer.addFilter(.blur(radius: 0.14 * u))
                layer.clip(to: kept)
                layer.fill(flap.offsetBy(dx: fold.normal.dx * 0.08 * u, dy: fold.normal.dy * 0.08 * u + 0.06 * u), with: .color(.black.opacity(0.32)))
            }

            // The turned-over part, back side up.
            var back = ctx
            back.clip(to: kept)
            back.concatenate(fold.flapTransform)
            ClothPainter.paint(back, outline: outline, layout: layout, swatch: swatch, metallic: metallic, backSide: true)

            // Its roll, over the first face unit from the crease: deep shade where it turns, a bright
            // catch of light on the curve, then the back of the cloth evening out.
            var roll = ctx
            roll.clip(to: kept)
            roll.clip(to: flap)
            roll.fill(kept, with: .linearGradient(
                Gradient(stops: [
                    .init(color: .black.opacity(0.4), location: 0),
                    .init(color: .black.opacity(0.18), location: 0.05),
                    .init(color: .white.opacity(metallic ? 0.5 : 0.32), location: 0.13),
                    .init(color: .white.opacity(0), location: 0.4),
                    .init(color: .black.opacity(0.08), location: 1),
                ]),
                startPoint: fold.point(along: 0), endPoint: fold.point(along: 1.2 * u)
            ))
            // The rolled edge itself catches the light.
            var crease = Path()
            let along = CGVector(dx: -fold.normal.dy, dy: fold.normal.dx)
            crease.move(to: CGPoint(x: fold.mid.x - along.dx * 4000, y: fold.mid.y - along.dy * 4000))
            crease.addLine(to: CGPoint(x: fold.mid.x + along.dx * 4000, y: fold.mid.y + along.dy * 4000))
            roll.stroke(crease.offsetBy(dx: fold.normal.dx * 1.5, dy: fold.normal.dy * 1.5), with: .color(.white.opacity(0.45)), lineWidth: 1.2)
        }
    }
}

/// Earrings at the earlobes in the top drape's metal: a stud and a small drop, edged so they read
/// against any skin or hair.
private struct Earrings: View {
    let layout: DrapeLayout
    let metal: DrapeSwatch

    var body: some View {
        Canvas { context, _ in
            let r = 0.075 * layout.unit
            for lobe in [layout.leftEarlobe, layout.rightEarlobe] {
                let stud = Path(ellipseIn: CGRect(x: lobe.x - r, y: lobe.y - r, width: 2 * r, height: 2 * r))
                var drop = Path()
                let top = CGPoint(x: lobe.x, y: lobe.y + r * 0.8)
                drop.move(to: top)
                drop.addQuadCurve(to: CGPoint(x: lobe.x, y: top.y + 3.2 * r), control: CGPoint(x: lobe.x - 1.9 * r, y: top.y + 2.2 * r))
                drop.addQuadCurve(to: top, control: CGPoint(x: lobe.x + 1.9 * r, y: top.y + 2.2 * r))
                for shape in [stud, drop] {
                    context.stroke(shape, with: .color(.black.opacity(0.45)), lineWidth: 1.5)
                    let box = shape.boundingRect
                    context.fill(shape, with: .linearGradient(
                        ClothPainter.metalShading(metal.lab), startPoint: CGPoint(x: box.minX, y: box.minY), endPoint: CGPoint(x: box.maxX, y: box.maxY)
                    ))
                }
                let glint = CGRect(x: lobe.x - r * 0.45, y: lobe.y - r * 0.55, width: r * 0.5, height: r * 0.4)
                context.fill(Path(ellipseIn: glint), with: .color(.white.opacity(0.8)))
            }
        }
        .allowsHitTesting(false)
    }
}

/// A moment of delight that stays off the person: the drape catches the light (a soft sheen sweeping
/// across the fabric) and sparkles twinkle on it, plus beside the head where there's room well clear
/// of face, ears and hair. Reduce Motion keeps only a faint, still sheen that fades in and out.
private struct DelightLayer: View {
    let layout: DrapeLayout
    let start: Date?
    let now: Date
    let reduceMotion: Bool

    var body: some View {
        if let start {
            let t = now.timeIntervalSince(start)
            if t >= 0 && t < DelightTiming.duration {
                Canvas { context, size in
                    draw(&context, size: size, t: t)
                }
                .allowsHitTesting(false)
            }
        }
    }

    private func draw(_ context: inout GraphicsContext, size: CGSize, t: Double) {
        let u = layout.unit
        let progress = min(t / DelightTiming.duration, 1)
        let area = Path(CGRect(origin: .zero, size: size))
        var sheen = context
        sheen.clip(to: layout.outline)
        if reduceMotion {
            sheen.fill(area, with: .color(.white.opacity(0.08 * sin(.pi * progress))))
            return
        }
        let x = -0.3 * size.width + CGFloat(progress) * 1.6 * size.width
        sheen.fill(area, with: .linearGradient(
            Gradient(colors: [.white.opacity(0), .white.opacity(0.3), .white.opacity(0)]),
            startPoint: CGPoint(x: x - 0.9 * u, y: layout.chinY), endPoint: CGPoint(x: x + 0.9 * u, y: layout.chinY + 0.6 * u)
        ))

        for sparkle in sparkles {
            let local = (t - sparkle.delay) / 0.9
            guard local > 0 && local < 1 else { continue }
            let scale = sin(.pi * local)
            let r = sparkle.size * scale
            let star = Self.star(at: sparkle.point, radius: r, turn: sparkle.turn + local * 0.6)
            var shade = context
            shade.addFilter(.blur(radius: 2))
            shade.fill(star, with: .color(.black.opacity(0.25 * scale)))
            context.fill(star, with: .color(.white.opacity(0.95 * scale)))
        }
    }

    private struct Sparkle {
        let point: CGPoint
        let size: CGFloat
        let delay: Double
        let turn: Double
    }

    /// Fixed spots on the drape, and beside the head only where the view leaves room clear of the
    /// face, ears and hair.
    private var sparkles: [Sparkle] {
        let u = layout.unit
        var spots: [Sparkle] = []
        let onCloth: [(CGFloat, CGFloat)] = [(-2.3, 1.0), (-1.5, 1.45), (-0.6, 1.9), (0.9, 1.6), (1.7, 1.05), (2.6, 1.5)]
        for (index, spot) in onCloth.enumerated() {
            let point = CGPoint(x: layout.centerX + spot.0 * u, y: layout.chinY + spot.1 * u)
            guard point.y > layout.edgeY(at: point.x) + 0.15 * u else { continue }
            spots.append(Sparkle(point: point, size: (0.1 + 0.035 * CGFloat(index % 3)) * u, delay: 0.1 * Double(index), turn: Double(index) * 0.7))
        }
        let face = layout.faceBox
        let clearance = face.width / 2 + 0.7 * u
        for (index, row) in [0.25, 0.55, 0.85].enumerated() {
            for x in [layout.viewSize.width * 0.08, layout.viewSize.width * 0.92] where abs(x - layout.centerX) > clearance {
                let point = CGPoint(x: x, y: face.minY + face.height * row)
                spots.append(Sparkle(point: point, size: 0.09 * u, delay: 0.15 + 0.12 * Double(index), turn: Double(index)))
            }
        }
        return spots
    }

    /// A four-pointed sparkle.
    private static func star(at point: CGPoint, radius: CGFloat, turn: Double) -> Path {
        var path = Path()
        for i in 0..<8 {
            let a = turn + Double(i) * .pi / 4
            let r = i.isMultiple(of: 2) ? radius : radius * 0.28
            let p = CGPoint(x: point.x + cos(a) * r, y: point.y + sin(a) * r)
            if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
        }
        path.closeSubpath()
        return path
    }
}
