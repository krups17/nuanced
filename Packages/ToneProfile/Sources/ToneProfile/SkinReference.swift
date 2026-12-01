import FaceScan
import Foundation

extension ToneProfileConfiguration {
    /// The typical facial skin colour at a given L*. Undertone, redness and chroma are judged against this,
    /// never against a fixed hue or yellowness.
    ///
    /// **Why a reference.** All skin is red-yellow (a* > 0, b* > 0, hue roughly 35–70°), so a fixed rule on
    /// absolute hue or yellowness, such as `(r + g) − 2b` on raw RGB, calls nearly everyone warm. Darker skin
    /// also has lower C* in CIELAB simply because it is darker. So each reading is compared with what is
    /// typical at its own L*.
    ///
    /// **Coordinates.** Hue angle, redness a*/(L*+16) and saturation C*/(L*+16). In CIELAB's cube-root
    /// range, more or less light scales L*+16, a* and b* by the same factor, so none of these change with
    /// exposure (FaceScan's lip redness uses the same ratio). Exposure still moves L*, and so which reference
    /// is used: between L* 85 and 65 the typical hue changes by up to 0.5° per L*, so each L* of exposure
    /// error there moves the undertone score by up to about 0.07.
    ///
    /// **Shape: first principles, in the direction published instrument data show.**
    /// - With little melanin (the lightest skin), the red of blood in the dermis shows most, so the reference
    ///   is pinker (lower hue) and less saturated at high L*.
    /// - Melanin absorbs more strongly the shorter the wavelength (Jacques 2013, "Optical properties of
    ///   biological tissues: a review", Phys. Med. Biol. 58:R37), so more of it removes blue faster than
    ///   red, and the reference gets yellower and more saturated as L* falls. Spectrophotometer studies show
    ///   the same direction: b* rises as L* falls from very light to intermediate and tanned skin (Chardon,
    ///   Cretois & Hourseau 1991, "Skin colour typology and suntanning pathways", Int. J. Cosmet. Sci.
    ///   13:191, the paper that introduced ITA).
    /// - Below some L*, melanin dominates and hue stops changing. Saturation eases off there because surface
    ///   reflection (a few per cent of the light, close to colourless) is a growing share of what a dark
    ///   surface returns, and camera tone curves compress shadows. Instrument surveys may also show lower b*
    ///   and C* for the darkest skin, but no reliable figures were to hand when this was written, so none are
    ///   used.
    ///
    /// **Where the ramp sits was chosen by eye.** The hue ramp (45° at L* 85 to 57° at L* 50, flat below)
    /// was placed by looking at FaceScan's six portrait fixtures; nothing was fitted, and six photos can't
    /// say where it belongs. Its placement matters: against the plateau hue instead, portrait 2 (L* 72.2)
    /// would read −0.86 rather than −0.02, portrait 3 (L* 68.9) −0.36 rather than 0.29, and portrait 4
    /// (L* 77.0) −1.48 (cool) rather than −0.34. No published table was copied either,
    /// and photos read lighter than instrument data, so the instrument trend gives the direction, not the L*.
    /// Most fixtures also come out redder than typical, so the redness anchors may be low for photos.
    /// Confidence in the anchors is low. Moving the plateau hue (L* 50 and below) by 5° shifts every reading
    /// there by about 0.7 undertone units and 0.6 redness units. To calibrate, take labelled photos and set
    /// each anchor to the median hue and C*/(L*+16) of its L* band.
    ///
    /// Between anchors, hue and saturation are linear in L*; beyond the ends they are held at the end values
    /// (and the profile says so).
    ///
    /// - Throws: `ToneProfileError.invalidConfiguration` for unusable anchors, `.invalidInput` for a
    ///   non-finite lightness.
    public func typicalSkin(atLightness lightness: Double) throws -> LabColor {
        guard lightness.isFinite else { throw ToneProfileError.invalidInput("lightness must be finite") }
        return try ReferenceCurve(referenceAnchors).typicalSkin(atLightness: lightness)
    }

    /// ln(value / typical), with `value` floored at `componentFloor` of typical.
    func logRatio(_ value: Double, to typical: Double) -> Double {
        log(max(value, typical * componentFloor) / typical)
    }
}

/// The reference anchors, checked and sorted.
struct ReferenceCurve {
    private let first: ReferenceAnchor
    private let last: ReferenceAnchor
    private let segments: [(ReferenceAnchor, ReferenceAnchor)]

    init(_ anchors: [ReferenceAnchor]) throws {
        let sorted = anchors.sorted { $0.lightness < $1.lightness }
        guard let first = sorted.first, let last = sorted.last else {
            throw ToneProfileError.invalidConfiguration("referenceAnchors is empty")
        }
        for anchor in sorted {
            guard anchor.lightness.isFinite, anchor.hueDegrees > 0, anchor.hueDegrees < 90,
                  anchor.saturation > 0, anchor.saturation <= 1
            else {
                throw ToneProfileError.invalidConfiguration(
                    "reference anchor at L* \(anchor.lightness) needs a hue strictly between 0 and 90 and a saturation in 0 (exclusive) ... 1"
                )
            }
        }
        if let (a, _) = zip(sorted, sorted.dropFirst()).first(where: { $0.lightness == $1.lightness }) {
            throw ToneProfileError.invalidConfiguration("two reference anchors at L* \(a.lightness)")
        }
        self.first = first
        self.last = last
        segments = Array(zip(sorted, sorted.dropFirst()))
    }

    func contains(_ lightness: Double) -> Bool { lightness >= first.lightness && lightness <= last.lightness }

    func typicalSkin(atLightness lightness: Double) -> LabColor {
        var hue = first.hueDegrees, saturation = first.saturation
        if lightness >= last.lightness {
            (hue, saturation) = (last.hueDegrees, last.saturation)
        } else if let (lo, hi) = segments.first(where: { $0.0.lightness <= lightness && lightness < $0.1.lightness }) {
            let t = (lightness - lo.lightness) / (hi.lightness - lo.lightness)
            hue = lo.hueDegrees + t * (hi.hueDegrees - lo.hueDegrees)
            saturation = lo.saturation + t * (hi.saturation - lo.saturation)
        }
        let k = Chromaticity.scale(lightness), radians = hue * .pi / 180
        return LabColor(l: lightness, a: saturation * k * cos(radians), b: saturation * k * sin(radians))
    }
}

/// Exposure-invariant colour coordinates (see `typicalSkin(atLightness:)`).
struct Chromaticity {
    var redness: Double
    var yellowness: Double
    var saturation: Double { (redness * redness + yellowness * yellowness).squareRoot() }

    init(_ color: LabColor) {
        let k = Self.scale(color.l)
        redness = color.a / k
        yellowness = color.b / k
    }

    static func scale(_ lightness: Double) -> Double { max(lightness, 0) + 16 }
}

/// a − b in degrees, wrapped to −180...180.
func hueDifference(_ a: Double, _ b: Double) -> Double {
    let d = (a - b).truncatingRemainder(dividingBy: 360)
    return d > 180 ? d - 360 : d <= -180 ? d + 360 : d
}

/// (L*+16) of the lighter colour over that of the darker: 1 means equally light. Exposure-invariant like
/// the other ratios here, so a brighter or darker photo of the same person gives the same contrast.
func lightnessRatio(_ p: LabColor, _ q: LabColor) -> Double {
    let a = Chromaticity.scale(p.l), b = Chromaticity.scale(q.l)
    return max(a, b) / min(a, b)
}
