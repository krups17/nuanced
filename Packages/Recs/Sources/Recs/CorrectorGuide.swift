/// Which corrector colour usually cancels under-eye darkness, dark spots and darkness around the mouth at
/// each skin depth: pink and peach on lighter skin through orange to red on deep skin.
///
/// **Provisional**: common makeup-artist guidance, not validated. The catalogue research uses the same names
/// (`CORRECTOR_BY_DEPTH` in supabase/functions/refresh-catalogue/nuances.ts); both are tested against
/// Tests/RecsTests/Fixtures/corrector-guide.json, so change all three together.
public enum CorrectorGuide {
    public struct Family: Sendable, Equatable {
        /// Plain-language name, e.g. "orange to red-orange".
        public let name: String
        /// CIELAB hue angles (degrees) that count as this family. Lightness is checked separately: a
        /// corrector much paler than the skin reads chalky whatever its hue.
        public let hues: ClosedRange<Double>
    }

    public static func family(for depth: Depth) -> Family {
        switch depth {
        // Pink correctors sit around 5–25°, peach around 45–65°.
        case .veryFair, .fair: Family(name: "pink to peach", hues: 5...65)
        case .light, .lightMedium: Family(name: "peach", hues: 45...70)
        case .medium: Family(name: "peach to apricot", hues: 45...72)
        case .mediumDeep: Family(name: "apricot to orange", hues: 50...75)
        case .deep: Family(name: "orange", hues: 45...72)
        case .veryDeep: Family(name: "orange to red-orange", hues: 35...65)
        case .extraDeep: Family(name: "red-orange to red", hues: 20...55)
        case .ultraDeep: Family(name: "red", hues: 15...45)
        }
    }

    /// Nuances a corrector is chosen for.
    public static let nuances: Set<NuanceKind> = [.underEyeDarkness, .darkSpots, .darknessAroundMouth]
}
