/// Every threshold the on-device matching uses.
///
/// All values are **provisional**: chosen from colour-science reasoning and a few worked examples, not
/// validated against real shades on real skin. Every rule compares a shade with *this person's* skin or
/// lips, with the same tolerances at every depth; none treats lower lightness as worse.
public struct RecsJudgementConfiguration: Sendable, Equatable {
    // MARK: Foundation, skin tint, powder, concealer

    /// Provisional. A shade within this many L* of the skin matches its depth.
    public var complexionLightnessTolerance: Double = 4
    /// Provisional. A concealer may be up to this much lighter (L*) than the skin before it reads too light.
    public var concealerMaxLighter: Double = 8
    /// Provisional. While the person hasn't confirmed their depth, shades this many L* further either way
    /// still count as near (the photo's depth can be a step off).
    public var unconfirmedDepthExtraTolerance: Double = 4
    /// Provisional. A shade more saturated than the skin by more than this (C*ab), at a similar or redder
    /// hue, runs warm: brassy orange or red.
    public var warmChromaExcess: Double = 6
    /// Provisional. Hue differences (degrees) beyond this lean yellower (warm) or pinker (cool) than the skin.
    public var hueTolerance: Double = 10
    /// Provisional. A shade this many degrees pinker than the skin reads pink (cool) even when it is also
    /// more saturated; between `hueTolerance` and this, extra saturation reads as brassy red (warm).
    public var pinkHueShift: Double = 25
    /// Provisional. Below this saturation, C*/(L*+16), a hue angle is too unstable to compare. Measured
    /// against lightness rather than as raw C*ab: typical skin saturation is about 0.28–0.33 from very deep
    /// to light (ToneProfile's reference), so this is about a third of typical at every depth instead of
    /// switching off more often for deep skin, whose C*ab is naturally smaller.
    public var minSaturationForHue: Double = 0.1
    /// Provisional. A shade greyer than the skin by more than this (C*ab) risks looking ashy.
    public var ashyChromaDeficit: Double = 6

    // MARK: Colour worn on top of skin (blush, eyeshadow, nude lips, correctors)

    /// Provisional. A shade this much lighter (L*) than the skin …
    public var chalkyLightnessExcess: Double = 15
    /// Provisional. … and no more saturated, as C*/(L*+16) relative to the skin's, sits on top and looks
    /// chalky. Saturation relative to lightness, so a vivid light shade isn't caught, only a whitish one.
    public var chalkyMaxSaturationRatio: Double = 1.0
    /// Provisional. ΔE*ab from the skin below this may barely show.
    public var minVisibleDeltaE: Double = 10

    // MARK: Bronzer

    /// Provisional. A bronzer within this many L* of the skin (or lighter) won't read as bronzer.
    public var bronzerMinDepth: Double = 2
    /// Provisional. Bronzer is expected to be warmer than skin; beyond this extra C*ab it runs orange.
    public var bronzerWarmChromaExcess: Double = 12

    // MARK: Undertone leaning (blush, lips)

    /// Provisional. Only shades at least this saturated (C*ab) lean coral or blue-pink; a muted brown nude
    /// shares coral's hue angle without looking coral.
    public var undertoneLeanMinChroma: Double = 25
    /// Provisional. Hue angles (degrees) that read coral, peach or orange.
    public var warmHues: ClosedRange<Double> = 45...80
    /// Provisional. Hue angles at or above this, or below `coolHueEnd`, read blue-pink, fuchsia or mauve.
    public var coolHueStart: Double = 320
    public var coolHueEnd: Double = 5

    // MARK: Lips

    /// Provisional. How much of the lip colour a formula covers, by coverage.
    public var lipOpacity: [Coverage: Double] = [
        .sheer: 0.35, .light: 0.5, .medium: 0.7, .full: 0.9, .buildable: 0.6, .unknown: 0.7,
    ]
    /// Provisional. Glosses and balms of unknown coverage.
    public var glossOpacity: Double = 0.4
    /// Provisional. At or below this opacity a lip product counts as sheer.
    public var sheerOpacityMax: Double = 0.5
    /// Provisional. A sheer product whose colour on the lip is this far (ΔE*ab) from its swatch shows
    /// mostly as the person's own lip colour.
    public var sheerShiftDeltaE: Double = 12
    /// Provisional. Upper and lower lip results further apart than this still look two-tone.
    public var twoToneVisibleDeltaE: Double = 6
    /// Provisional. A lip shade within this ΔE*ab of the person's own lip colour counts as their nude.
    public var nudeMatchDeltaE: Double = 12

    // MARK: Colour correctors

    /// Provisional. A corrector less saturated than this can't do much correcting.
    public var correctorMinChroma: Double = 15

    public init() {}
}
