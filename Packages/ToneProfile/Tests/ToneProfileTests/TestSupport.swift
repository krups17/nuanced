import FaceScan
import Foundation

/// `color` with its a* and b* multiplied, lightness unchanged: more or less of a red or yellow pigment.
func scaled(_ color: LabColor, a: Double = 1, b: Double = 1) -> LabColor {
    LabColor(l: color.l, a: color.a * a, b: color.b * b)
}

/// A skin colour given by lightness, hue angle and C*/(L*+16).
func skinColor(lightness l: Double, hueDegrees h: Double, saturation s: Double) -> LabColor {
    let k = l + 16, r = h * .pi / 180
    return LabColor(l: l, a: s * k * cos(r), b: s * k * sin(r))
}

/// The same surface under `factor` times the light: in CIELAB's cube-root range L*+16, a* and b* all
/// scale by the cube root of the factor.
func exposed(_ color: LabColor, by factor: Double) -> LabColor {
    let k = cbrt(factor)
    return LabColor(l: (color.l + 16) * k - 16, a: color.a * k, b: color.b * k)
}
