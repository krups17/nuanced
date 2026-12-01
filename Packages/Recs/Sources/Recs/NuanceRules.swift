/// A stated nuance that a product's formula works against, in plain, neutral words.
public struct NuanceConflict: Sendable, Equatable {
    public var nuance: Nuance
    public var reason: String
}

/// Simple formula-versus-nuance rules. Each is a known tension (a thick concealer and fine lines, shimmer
/// and texture…), not a measurement. Wording rule: a nuance is a feature to plan around, never a flaw, and
/// nothing reads as a diagnosis.
public enum NuanceRules {
    static let complexionAreas: Set<NuanceArea> = [.underEye, .cheeks, .aroundMouth, .forehead]
    static let concealerAreas: Set<NuanceArea> = [.underEye, .aroundMouth, .cheeks]
    static let cheekAreas: Set<NuanceArea> = [.cheeks, .forehead]
    static let eyeAreas: Set<NuanceArea> = [.underEye]
    static let lipAreas: Set<NuanceArea> = [.lips, .aroundMouth]

    public static func conflicts(for product: Product, nuances: [Nuance]) -> [NuanceConflict] {
        nuances.compactMap { n in
            reason(product, n).map { NuanceConflict(nuance: n, reason: $0) }
        }
    }

    /// Where this product is worn; a nuance with no area, or "overall", applies everywhere.
    static func areas(for type: ProductType) -> Set<NuanceArea> {
        switch type {
        case .concealer, .colorCorrector: concealerAreas
        case .foundation, .skinTint, .powder: complexionAreas
        case .blush, .bronzer: cheekAreas
        case .eyeshadow, .eyeliner, .mascara, .brow: eyeAreas
        case .lipstick, .liquidLipstick, .lipGloss, .lipTint, .lipBalm, .lipLiner: lipAreas
        case .unknown: []
        }
    }

    private static func reason(_ p: Product, _ n: Nuance) -> String? {
        guard n.applies(to: areas(for: p.productType)) else { return nil }
        let f = p.formula
        let type = p.productType
        let isLip = type.category == .lips
        let isComplexion = type.category == .foundationConcealer
        let place = n.area.map { " \($0.label)" } ?? ""

        switch n.kind {
        case .fineLines where isComplexion:
            if f.consistency == .thick {
                return "Described as thick. Thicker formulas can settle into fine lines\(place); a thin, flexible, hydrating formula usually sits better there."
            }
            if f.settlesIntoLines == .yes {
                return "Reviewers say it settles into lines, so it may gather in fine lines\(place). A thinner layer, or a more flexible formula, tends to sit better."
            }
            if f.hydration == .drying {
                return "Described as drying, which can make fine lines\(place) more noticeable as it sets. A hydrating formula usually moves better with the skin."
            }
        case .fineLines where isLip && type != .lipLiner:
            if f.settlesIntoLines == .yes || (f.finish == .glossy && f.consistency == .thin) {
                return "Thin, slippery formulas can travel into fine lines around the mouth. A liner around the edge helps keep the colour in place."
            }
        case .dryness where isComplexion:
            if f.hydration == .drying || (type == .powder && f.hydration != .hydrating) {
                return "Described as \(type == .powder ? "a powder" : "drying"), which can cling to dry areas\(place). A hydrating or cream formula tends to feel and look more comfortable."
            }
        case .dryness where isLip:
            if f.hydration == .drying || (type == .liquidLipstick && f.finish == .matte && f.hydration != .hydrating) {
                return "Matte and long-wearing formulas can feel tight and cling to dry areas on the lips. A hydrating formula, or a balm underneath, tends to be more comfortable."
            }
        case .dryness where type == .eyeshadow:
            if f.finish == .matte && f.hydration == .drying {
                return "Described as drying, which can cling to dry areas on the eyelids. A cream or hydrating formula tends to sit more smoothly."
            }
        case .visiblePores, .textureOrScarring:
            if isLip { return nil }
            if f.emphasisesTexture == .yes {
                return "Reviewers say it makes texture more visible. If you'd rather texture stay low-key, look for a satin or soft-matte finish."
            }
            if f.finish == .shimmer || f.finish == .metallic {
                return "Shimmer catches the light on texture and makes it more visible. If you'd rather it stay low-key, a satin or matte finish keeps the focus on the colour."
            }
        case .underEyeDarkness where type == .concealer:
            if f.coverage == .sheer {
                return "Sheer coverage may not even out under-eye darkness on its own. A corrector underneath, or a fuller coverage, helps."
            }
        case .twoToneLips where isLip:
            // A liner of unknown coverage is assumed opaque; a liner stated as sheer is treated as sheer.
            if f.coverage == .sheer || (f.coverage == .unknown && (f.finish == .glossy || type == .lipGloss || type == .lipBalm)) {
                return "Sheer, so the difference between your two lips will still show. If you'd like them to match, pair it with a liner or wear it over a more opaque colour."
            }
        default:
            break
        }
        return nil
    }
}
