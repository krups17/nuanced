import FaceScan
import Foundation

/// Something the on-device colour check noticed about a shade, for this person.
public enum ShadeFinding: String, Codable, Sendable, CaseIterable {
    case runsWarm, runsCool, ashyRisk, tooLight, tooDark, sheerOnDeepLips
    /// Close enough to the skin that it may barely show.
    case mayNotShow
    /// A corrector outside the colour family usually used at this depth, or too muted to correct.
    case correctorColourOff

    /// The model flag that says the same thing, if there is one.
    var flag: ProductFlag? {
        switch self {
        case .runsWarm: .runsWarm
        case .runsCool: .runsCool
        case .ashyRisk: .ashyRisk
        case .tooLight: .tooLight
        case .tooDark: .tooDark
        case .sheerOnDeepLips: .sheerOnDeepLips
        case .mayNotShow, .correctorColourOff: nil
        }
    }
}

/// How each kind of product is checked.
enum JudgementMode: Equatable {
    case complexion, concealer, corrector, blush, bronzer, onSkin, lips
    case notJudged

    init(_ type: ProductType) {
        switch type {
        case .foundation, .skinTint, .powder: self = .complexion
        case .concealer: self = .concealer
        case .colorCorrector: self = .corrector
        case .blush: self = .blush
        case .bronzer: self = .bronzer
        case .eyeshadow, .eyeliner: self = .onSkin
        case .lipstick, .liquidLipstick, .lipGloss, .lipTint, .lipBalm, .lipLiner: self = .lips
        case .mascara, .brow, .unknown: self = .notJudged
        }
    }

    /// Model flags this mode can confirm or contradict, when it has what it needs (see `evaluated`).
    var checkableFlags: Set<ProductFlag> {
        switch self {
        case .complexion, .concealer: [.runsWarm, .runsCool, .ashyRisk, .tooLight, .tooDark]
        case .corrector, .onSkin: [.ashyRisk]
        case .blush: [.runsWarm, .runsCool, .ashyRisk]
        case .bronzer: [.runsWarm, .ashyRisk, .tooLight]
        case .lips: [.runsWarm, .runsCool, .ashyRisk, .sheerOnDeepLips]
        case .notJudged: []
        }
    }
}

public struct ShadeMetrics: Sendable, Equatable {
    /// Shade L* minus skin L*.
    public var lightness: Double
    /// Shade C*ab minus skin C*ab.
    public var chroma: Double
    /// Shade hue minus skin hue (degrees, −180…180); nil when either is too grey to have a reliable hue.
    public var hue: Double?
    /// ΔE*ab between shade and skin.
    public var deltaE: Double
}

/// How a lip shade is expected to look on each lip, as a translucent layer over the lip colour.
public struct LipReadout: Sendable, Equatable {
    public var opacity: Double
    public var onUpperLip: LabColor?
    public var onLowerLip: LabColor?
    /// Nil unless the person has two-tone lips and both lips were measured.
    public var twoToneStillVisible: Bool?
}

public struct ShadeJudgement: Sendable, Equatable {
    public var shade: LabColor
    public var findings: Set<ShadeFinding>
    /// The flags this check could actually decide, either way. A flag missing from here (no lip colour to
    /// layer over, too grey a colour to compare hues, no stated undertone) is "can't tell", not "no".
    public var evaluated: Set<ProductFlag>
    public var metrics: ShadeMetrics
    public var lips: LipReadout?
    /// Plain-language notes, colours always named in words with the hex.
    public var notes: [String]
}

/// Judges a product's shade against the person's own colours, independently of what the model said.
public struct ShadeJudge: Sendable {
    public var configuration: RecsJudgementConfiguration

    public init(configuration: RecsJudgementConfiguration = RecsJudgementConfiguration()) {
        self.configuration = configuration
    }

    /// Nil when the product has no shade hex, or is a type that isn't judged by colour (mascara, brow).
    public func judge(_ product: Product, for request: RecRequest) -> ShadeJudgement? {
        guard let hex = product.shadeColor.hex, let shade = LabColor(hex: hex) else { return nil }
        return judge(
            shade: shade, type: product.productType, finish: product.formula.finish,
            coverage: product.formula.coverage, for: request)
    }

    public func judge(
        shade: LabColor, type: ProductType, finish: Finish = .unknown, coverage: Coverage = .unknown,
        for request: RecRequest
    ) -> ShadeJudgement? {
        let mode = JudgementMode(type)
        guard mode != .notJudged else { return nil }
        let cfg = configuration
        let skin = request.skinLab
        let hueReliable = min(Self.saturation(shade), Self.saturation(skin)) >= cfg.minSaturationForHue
        let metrics = ShadeMetrics(
            lightness: shade.l - skin.l,
            chroma: shade.chroma - skin.chroma,
            hue: hueReliable ? Self.hueDifference(shade, skin) : nil,
            deltaE: shade.distance(to: skin))
        var findings = Set<ShadeFinding>()
        var evaluated = Set<ProductFlag>()
        var notes: [String] = []
        var lips: LipReadout?
        let shadeText = ColorNamer.describe(shade)
        let skinText = "your skin (\(ColorNamer.describeSkin(skin)))"

        switch mode {
        case .complexion, .concealer:
            evaluated.formUnion([.tooLight, .tooDark, .ashyRisk])
            let maxLighter = mode == .concealer ? cfg.concealerMaxLighter : cfg.complexionLightnessTolerance
            if metrics.lightness > maxLighter { findings.insert(.tooLight) }
            if metrics.lightness < -cfg.complexionLightnessTolerance { findings.insert(.tooDark) }
            if metrics.chroma < -cfg.ashyChromaDeficit { findings.insert(.ashyRisk) }
            // Warm or cool needs a trustworthy hue: extra saturation alone could be orange or pink.
            if let dh = metrics.hue {
                evaluated.formUnion([.runsWarm, .runsCool])
                if let lean = warmthLean(hueShift: dh, chromaShift: metrics.chroma) { findings.insert(lean) }
            }

        case .corrector:
            evaluated.insert(.ashyRisk)
            let family = CorrectorGuide.family(for: request.depth)
            if shade.chroma < cfg.correctorMinChroma || !family.hues.contains(shade.hueDegrees) {
                findings.insert(.correctorColourOff)
            }
            if isChalky(shade, on: skin) { findings.insert(.ashyRisk) }
            if !findings.isEmpty {
                notes.append(
                    "For \(request.depth.name) skin, \(family.name) correctors are the usual starting point; this one looks like \(shadeText). This is a rough guide, so check how it looks on you.")
            }

        case .blush, .onSkin:
            evaluated.insert(.ashyRisk)
            if isChalky(shade, on: skin) { findings.insert(.ashyRisk) }
            if metrics.deltaE < cfg.minVisibleDeltaE { findings.insert(.mayNotShow) }
            if mode == .blush, let lean = undertoneLean(shade, request) {
                evaluated.formUnion([.runsWarm, .runsCool])
                findings.formUnion(lean)
            }

        case .bronzer:
            evaluated.formUnion([.tooLight, .ashyRisk, .runsWarm])
            if metrics.lightness > 0 {
                findings.formUnion([.tooLight, .ashyRisk])
            } else if metrics.lightness > -cfg.bronzerMinDepth {
                findings.insert(.mayNotShow)
            }
            if metrics.chroma > cfg.bronzerWarmChromaExcess { findings.insert(.runsWarm) }
            if metrics.chroma < -cfg.ashyChromaDeficit { findings.insert(.ashyRisk) }

        case .lips:
            evaluated.insert(.ashyRisk)
            if isChalky(shade, on: skin) { findings.insert(.ashyRisk) }
            if let lean = undertoneLean(shade, request) {
                evaluated.formUnion([.runsWarm, .runsCool])
                findings.formUnion(lean)
            }
            let readout = lipReadout(shade: shade, type: type, finish: finish, coverage: coverage, request: request)
            lips = readout
            let results = [readout.onUpperLip, readout.onLowerLip].compactMap(\.self)
            // Whether a sheer colour shows as its swatch depends on the lip under it: no lip reading, no verdict.
            if !results.isEmpty { evaluated.insert(.sheerOnDeepLips) }
            if readout.opacity <= cfg.sheerOpacityMax,
                let furthest = results.max(by: { $0.distance(to: shade) < $1.distance(to: shade) }),
                furthest.distance(to: shade) > cfg.sheerShiftDeltaE
            {
                findings.insert(.sheerOnDeepLips)
                notes.append(
                    "It's sheer, so on your lips it will look closer to \(ColorNamer.describe(furthest)) than to the swatch, \(shadeText).")
            }
            if let visible = readout.twoToneStillVisible, let upper = readout.onUpperLip, let lower = readout.onLowerLip {
                notes.append(visible ? twoToneNote(upper: upper, lower: lower) : "It should look about the same on both lips, around \(ColorNamer.describe(lower)).")
            }

        case .notJudged:
            return nil
        }

        notes.insert(
            contentsOf: findings.sorted { $0.rawValue < $1.rawValue }.compactMap {
                note(for: $0, mode: mode, shadeText: shadeText, skinText: skinText)
            }, at: 0)
        return ShadeJudgement(
            shade: shade, findings: findings, evaluated: evaluated, metrics: metrics, lips: lips, notes: notes)
    }

    // MARK: Rules

    /// Warm or cool against the skin, from the direction of the hue shift as well as the extra saturation:
    /// much pinker reads cool even when more saturated; redder and more saturated reads brassy (warm);
    /// yellower reads warm; more saturated at the same hue reads orange (warm).
    func warmthLean(hueShift dh: Double, chromaShift dc: Double) -> ShadeFinding? {
        let cfg = configuration
        if dh <= -cfg.pinkHueShift { return .runsCool }
        if dh < -cfg.hueTolerance { return dc > cfg.warmChromaExcess ? .runsWarm : .runsCool }
        if dh > cfg.hueTolerance { return dc > -cfg.ashyChromaDeficit ? .runsWarm : nil }
        return dc > cfg.warmChromaExcess ? .runsWarm : nil
    }

    /// Much lighter than the skin and no more saturated for its lightness: sits on top as a whitish film.
    func isChalky(_ shade: LabColor, on skin: LabColor) -> Bool {
        let cfg = configuration
        return shade.l - skin.l > cfg.chalkyLightnessExcess
            && Self.saturation(shade) <= Self.saturation(skin) * cfg.chalkyMaxSaturationRatio
    }

    /// Coral/orange shades against a clearly cool undertone, blue-pinks against a clearly warm one. Nil when
    /// there's no undertone to compare with; an empty set when there is and nothing leans against it.
    func undertoneLean(_ shade: LabColor, _ request: RecRequest) -> Set<ShadeFinding>? {
        let cfg = configuration
        guard let undertone = request.undertoneScore else { return nil }
        guard shade.chroma >= cfg.undertoneLeanMinChroma else { return [] }
        let h = shade.hueDegrees
        if undertone <= -cfg.undertoneStrength, cfg.warmHues.contains(h) { return [.runsWarm] }
        if undertone >= cfg.undertoneStrength, h >= cfg.coolHueStart || h < cfg.coolHueEnd { return [.runsCool] }
        return []
    }

    func lipReadout(
        shade: LabColor, type: ProductType, finish: Finish, coverage: Coverage, request: RecRequest
    ) -> LipReadout {
        let cfg = configuration
        let opacity: Double =
            if coverage == .unknown && type == .lipLiner {
                // Liners are usually opaque; a stated coverage wins.
                cfg.lipOpacity[.full] ?? 0.9
            } else if coverage == .unknown && (finish == .glossy || type == .lipGloss || type == .lipBalm) {
                cfg.glossOpacity
            } else {
                cfg.lipOpacity[coverage] ?? 0.7
            }
        let upper = request.upperLipLab.map { Self.layer(shade, over: $0, opacity: opacity) }
        let lower = request.lowerLipLab.map { Self.layer(shade, over: $0, opacity: opacity) }
        var stillVisible: Bool?
        if request.hasTwoToneLips, let upper, let lower {
            stillVisible = upper.distance(to: lower) > cfg.twoToneVisibleDeltaE
        }
        return LipReadout(opacity: opacity, onUpperLip: upper, onLowerLip: lower, twoToneStillVisible: stillVisible)
    }

    // MARK: Wording

    /// Names whichever lip actually comes out deeper; the upper lip often is, but not always.
    private func twoToneNote(upper: LabColor, lower: LabColor) -> String {
        let (deeper, lighter) = upper.l <= lower.l ? ("upper", "lower") : ("lower", "upper")
        return "Your \(deeper) lip will still look deeper than your \(lighter) lip with this: about \(ColorNamer.describe(upper)) on the upper lip and \(ColorNamer.describe(lower)) on the lower. If you'd like them to match, a lip liner or a more opaque formula on the \(deeper) lip evens them out."
    }

    private func note(for finding: ShadeFinding, mode: JudgementMode, shadeText: String, skinText: String) -> String? {
        switch finding {
        case .runsWarm:
            switch mode {
            case .blush, .lips: "\(shadeText) leans coral or orange, which can look warm against your cooler undertone."
            default: "\(shadeText) looks more orange or red than \(skinText), so it may run warm on you."
            }
        case .runsCool:
            switch mode {
            case .blush, .lips: "\(shadeText) leans blue-pink, which can look cool against your warmer undertone."
            default: "\(shadeText) leans pinker than \(skinText), so it may look cool or pink on you."
            }
        case .ashyRisk:
            switch mode {
            case .complexion, .concealer, .bronzer:
                "\(shadeText) looks greyer or paler than \(skinText), so it may look ashy."
            default:
                "\(shadeText) is much lighter and paler than \(skinText), so it may sit on top and look chalky or ashy."
            }
        case .tooLight: "\(shadeText) looks lighter than \(skinText); a deeper shade may match better."
        case .tooDark: "\(shadeText) looks deeper than \(skinText); a lighter shade may match better."
        case .mayNotShow: "\(shadeText) is close to \(skinText), so it may barely show."
        case .sheerOnDeepLips, .correctorColourOff: nil // described with their own context above
        }
    }

    // MARK: Colour maths

    /// C*/(L*+16): chroma relative to lightness, so a shade's "whiteness" can be compared across depths.
    static func saturation(_ c: LabColor) -> Double { c.chroma / (c.l + 16) }

    static func hueDifference(_ a: LabColor, _ b: LabColor) -> Double {
        var d = a.hueDegrees - b.hueDegrees
        if d > 180 { d -= 360 }
        if d <= -180 { d += 360 }
        return d
    }

    /// A translucent layer of `top` over `base`, mixed in linear light (how light actually combines),
    /// not in Lab.
    static func layer(_ top: LabColor, over base: LabColor, opacity: Double) -> LabColor {
        func linear(_ v: Double) -> Double {
            let v = min(max(v, 0), 1)
            return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        func encode(_ v: Double) -> Double {
            v <= 0.0031308 ? v * 12.92 : 1.055 * pow(v, 1 / 2.4) - 0.055
        }
        let t = top.sRGBComponents, b = base.sRGBComponents
        func mix(_ x: Double, _ y: Double) -> Double { encode(opacity * linear(x) + (1 - opacity) * linear(y)) }
        return LabColor(sRGBRed: mix(t.red, b.red), green: mix(t.green, b.green), blue: mix(t.blue, b.blue))
    }
}
