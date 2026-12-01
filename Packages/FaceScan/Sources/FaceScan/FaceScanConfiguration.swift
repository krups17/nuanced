/// Every tunable threshold in one place.
///
/// All defaults are **provisional**: picked from colour-science reasoning and a handful of studio
/// portraits, not validated against labelled photos. None of them uses skin lightness as a yardstick.
public struct FaceScanConfiguration: Sendable, Equatable {
    // MARK: Face size and pose

    /// Provisional. Below this pupil-to-pupil distance (pixels) irises are only a few pixels across.
    public var minInterPupilDistance: Double = 80
    /// Provisional. Beyond this the far cheek is foreshortened and lit differently.
    public var maxYawDegrees: Double = 15
    /// Provisional.
    public var maxPitchDegrees: Double = 20

    // MARK: Sampling

    /// Provisional. A region with fewer usable pixels gets no reading.
    public var minRegionSamples: Int = 25
    /// Provisional. A pixel is an outlier when its ΔE*ab from the region's own median colour exceeds
    /// this multiple of the region's median ΔE*ab, so the cut adapts to each region's spread.
    public var outlierCutoffScale: Double = 2.5
    /// Provisional. Lower bound on that cut (ΔE*ab), so near-uniform regions keep their pixels.
    public var outlierCutoffFloor: Double = 1.5
    /// Provisional. A pixel with any channel at or above this 8-bit value is a clipped highlight.
    public var highlightClipLevel: UInt8 = 250
    /// Provisional. A pixel whose channels are all at or below this 8-bit value is a crushed shadow.
    public var shadowClipLevel: UInt8 = 4
    /// Provisional. Mask values (0...1) at or above this count as "inside".
    public var maskThreshold: Double = 0.5
    /// Provisional. Skin and lip pixels count as shine when they are lighter than the region's typical
    /// pixel and their saturation, C*/(L*+16), is more than this many standard deviations below typical.
    public var shineCutoffScale: Double = 2.0
    /// Provisional. ... or, whatever the spread, when their saturation is below this fraction of typical
    /// (teeth inside a lip band, strong shine).
    public var shineMaxRelativeSaturation: Double = 0.6
    /// Provisional. "Typical" saturation is the densest cluster holding this fraction of the region's
    /// pixels, searched within the more saturated half (so at most 0.5), so it stays on unshone skin
    /// even when sheen covers most of the region.
    public var shineReferenceFraction: Double = 0.25

    // MARK: Skin

    /// Provisional. A skin reading with less saturation than this, C*/(L*+16), means the photo has no
    /// colour (black and white or heavily desaturated). Real skin sits far above it at every depth: the
    /// fixtures range from 0.15 (fairest) to 0.39, the deepest reads 0.38, and very deep skin keeps
    /// its saturation because the measure is shading-invariant. A sepia photo has colour and passes;
    /// its tinted eye whites raise `colorCast` instead.
    public var minSkinSaturation: Double = 0.03

    /// Provisional. A skin region further than this from the most typical region is dropped from the
    /// combined reading. Measured as ΔE*ab with lightness at half weight, so shading alone rarely trips it.
    public var skinRegionDisagreementLimit: Double = 10

    // MARK: Lighting and exposure

    /// Provisional. Fraction of skin and lip pixels that may be clipped before reporting it.
    public var maxClippedFraction: Double = 0.03
    /// Provisional. Ratio of linear luminance between the brighter and darker cheek. A ratio is
    /// independent of skin depth, unlike a difference in L*. Known gap: a faint sheen on the lit cheek
    /// still raises the measured ratio a little more on very deep skin, which in simulation flags
    /// from a true ratio of about 1.48 there instead of 1.6.
    public var maxCheekLuminanceRatio: Double = 1.6
    /// Provisional. Each cheek's lightness for that ratio is this percentile of its L* after shine and
    /// outlier removal; a faint sheen only adds light, so a low percentile tracks the unshone skin.
    public var cheekLightnessPercentile: Double = 0.25
    /// Provisional. A cheek dropped from the skin reading is still compared for lighting when it looks
    /// like the other cheek in shadow: its C*/(L*+16) within this fraction of the other's (dimmed to
    /// the same luminance) ...
    public var shadowMaxSaturationChange: Double = 0.2
    /// Provisional. ... and its hue within this many degrees.
    public var shadowMaxHueDifference: Double = 10
    /// Provisional. Eye-white chroma (C*ab) above this is reported as a colour cast.
    public var maxEyeWhiteChroma: Double = 16
    /// Provisional. Eye-white L* below this is reported as underexposure.
    public var minEyeWhiteLightness: Double = 40

    // MARK: Eyes

    /// Provisional. Eye opening height / width below this counts as closed.
    public var minEyeOpenness: Double = 0.12
    /// Provisional. The eye white must be at least this much lighter (L*) than the iris, otherwise
    /// the eye is probably hidden (sunglasses, deep shadow) and isn't measured.
    public var minIrisToEyeWhiteContrast: Double = 10
    /// Provisional. Fraction of clipped pixels in the eye opening (glasses glare) that makes it unmeasurable.
    public var maxEyeGlareFraction: Double = 0.15

    // MARK: Lips

    /// Provisional. A lip reading must have at least this redness, a*/(L*+16), or the lips are reported
    /// as not measurable. Teeth filling a lip band sit at about −0.01 to 0.03 under neutral light; a
    /// strong warm cast could lift them past this.
    public var lipMinRedness: Double = 0.05

    /// Provisional. Minimum L* by which the upper lip must be darker than the lower.
    public var twoToneMinLightnessGap: Double = 3
    /// Provisional. Minimum drop in shading-invariant redness, a*/(L*+16), from lower to upper lip.
    public var twoToneMinRednessDrop: Double = 0.04
    /// Provisional. Minimum hue shift (degrees) of the upper lip towards yellow/brown.
    public var twoToneMinHueShift: Double = 8
    /// Provisional. Hue is only compared when both lips have at least this chroma.
    public var twoToneMinChromaForHue: Double = 6

    // MARK: Hair

    // A pixel counts as hair only when skin in shadow (or brighter light) couldn't look like it: it is
    // compared with the skin re-lit in linear light to the pixel's own luminance, and must be clearly
    // more neutral or a clearly different hue. Brightness alone never counts, so a shaded bald scalp
    // gives no reading (tested on six skin depths down to 0.15 of the face's light). The cost: hair
    // that is just a darker version of the skin's
    // own colour can't be told from skin in shadow and gives no reading rather than a guess. In the
    // test matrix that is brown and dark-brown hair on fair skin, brown on some medium and deep skin,
    // and auburn on every skin; black, grey and blonde hair are found on all six skin depths tested.

    /// Provisional. At most this fraction of the re-lit skin's saturation, C*/(L*+16) (black, grey,
    /// ash-brown hair) ...
    public var hairMaxRelativeSaturation: Double = 0.7
    /// Provisional. ... or at least this many degrees from its hue (blonde, grey, some browns).
    public var hairMinHueDifference: Double = 20
    /// Provisional. Fraction of the person's pixels in the hair band that must count as hair for a
    /// reading. A shaved or thinning scalp shows skin between the hairs and falls short.
    public var hairMinCoverage: Double = 0.7

    public init() {}
}
