import Foundation

/// Raw upper-vs-lower lip differences, exposed so later recommendation logic can use them directly.
public struct LipDifference: Codable, Sendable, Equatable {
    /// lower L* − upper L*. Positive when the upper lip is darker.
    public var lightness: Double
    /// upper a* − lower a*.
    public var a: Double
    /// upper b* − lower b*.
    public var b: Double
    /// ΔE*ab between the lips.
    public var deltaE: Double
    /// upper hue − lower hue in degrees (−180...180). Positive when the upper lip is more yellow/brown.
    public var hueShift: Double
    /// Drop in a*/(L*+16) from lower to upper lip. Dimming the light scales L*+16 and a* by the same
    /// factor, so a shadow alone leaves this near zero; extra pigment on the upper lip makes it positive.
    public var rednessDrop: Double

    public init(upper: LabColor, lower: LabColor) {
        lightness = lower.l - upper.l
        a = upper.a - lower.a
        b = upper.b - lower.b
        deltaE = upper.distance(to: lower)
        hueShift = upper.hueDifference(from: lower)
        rednessDrop = lower.a / (lower.l + 16) - upper.a / (upper.l + 16)
    }
}

extension LipReading {
    /// Two-tone lips: the upper lip is darker *and* chromatically browner than the lower.
    ///
    /// Overhead light makes most people's upper lip darker, so a lightness gap alone never counts.
    /// The chromatic part uses shading-invariant measures (hue angle and a*/(L*+16)), which a pure
    /// change in illumination leaves unchanged.
    public static func isTwoTone(
        upper: LabColor, lower: LabColor, configuration: FaceScanConfiguration = FaceScanConfiguration()
    ) -> Bool {
        let d = LipDifference(upper: upper, lower: lower)
        guard d.lightness >= configuration.twoToneMinLightnessGap else { return false }
        if d.rednessDrop >= configuration.twoToneMinRednessDrop { return true }
        let hueReliable = min(upper.chroma, lower.chroma) >= configuration.twoToneMinChromaForHue
        return hueReliable && d.hueShift >= configuration.twoToneMinHueShift
    }
}
