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

    /// Provisional. Skin *and* lips with less saturation than this, C*/(L*+16), mean the photo has no
    /// colour (black and white or heavily desaturated); grey skin with coloured lips is reported as a
    /// colour cast instead (very pale skin under a cool light). Real skin sits far above it at every depth: the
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
    /// The pigmentation checks use it for the forehead, chin and lower cheeks too.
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

    // MARK: Pigmentation
    //
    // Under-eyes and the skin around the mouth, each compared with the cheeks. The biggest risk is
    // calling a shadow pigment, so a site counts only when every check below passes, and an area is
    // reported only when all its sites count. What one photo still can't rule out: a structural hollow
    // under flat light, overhead light on a naturally deeper forehead, makeup, beauty filters and phone
    // HDR. Every number here comes from fair-to-medium skin in studio photos and six smiling studio
    // portraits; there is no data for very deep skin, and none of these has been checked against
    // what people see in the mirror. Depth ratios are relative to the photo's own tone curve (a
    // contrastier rendering raises them), so they aren't comparable across photos or skin depths.

    /// Provisional. Below this pupil-to-pupil distance (pixels) the under-eye band starts a few pixels
    /// below a lid line that is itself uncertain by 2 to 4 pixels, and JPEG chroma bleeds in from the
    /// lashes and lips. App captures (2048 px) give about 200 to 300.
    public var pigmentationMinInterPupilDistance: Double = 160
    /// Provisional. Tighter than `maxYawDegrees`: the fixed patches slide off on the far side.
    public var pigmentationMaxYawDegrees: Double = 10
    /// Provisional. A chin-down selfie from above shades the eyes; the fixtures read 1.8 to 11.1.
    public var pigmentationMaxPitchDegrees: Double = 12
    /// Provisional. Tighter than `maxCheekLuminanceRatio`. The fixtures read 1.19 to 1.43.
    public var pigmentationMaxCheekLuminanceRatio: Double = 1.3
    /// Provisional. Forehead luminance over the brighter cheek's; above it the light comes from above
    /// (ceiling lights shade the eye sockets). The 1.29 "ordinary" figure in the literature was taken
    /// under ceiling light; the studio fixtures read 0.82 to 1.12. A naturally deeper forehead hides
    /// top light from this check, so `pigmentationMaxCheekTopToBottomLuminanceRatio` backs it up.
    public var pigmentationMaxForeheadToCheekLuminanceRatio: Double = 1.2
    /// Provisional. Top third of a cheek over its bottom third (the larger of the two cheeks): a
    /// second light-from-above cue that doesn't depend on forehead pigment.
    public var pigmentationMaxCheekTopToBottomLuminanceRatio: Double = 1.3
    /// Provisional. Mouth width over pupil distance above this means a smile, which lifts the cheeks
    /// into the lower lids and deepens the folds beside the mouth. A resting mouth reads about 0.8;
    /// the smiling fixtures read 1.00 to 1.14.
    public var pigmentationMaxMouthWidth: Double = 0.95
    /// Provisional. ... or the mouth corners sitting above the middle of the lip opening by more than
    /// this fraction of the mouth width (also a smile).
    public var pigmentationMaxCornerLift: Double = 0.05
    /// Provisional. Height of the inner lip opening over mouth width; above it the mouth is open,
    /// which folds and shades the skin beside it. A closed painted mouth reads 0.05.
    public var pigmentationMaxLipOpening: Double = 0.10

    /// Provisional. A site with fewer usable pixels is too small to say anything about.
    public var pigmentationMinSamples: Int = 300
    /// Provisional. Fewer pixels than this fraction surviving outlier removal means a mixed patch
    /// (lid crease, lash shadow, frame rim). Sites get no shine removal, which would favour their
    /// darker part.
    public var pigmentationMinKeptFraction: Double = 0.8
    /// Provisional. A site pixel this far below the reference's saturation, C*/(L*+16), at its own
    /// luminance is neutral (lashes, frames, hair). Painted blue-violet skin reads 0.85 to 1.05.
    public var pigmentationNeutralPixelMaxRelativeSaturation: Double = 0.6
    /// Provisional. More neutral pixels than this fraction means something covers the site.
    public var pigmentationMaxNeutralFraction: Double = 0.15
    /// Provisional. More mouth-site pixels than this fraction closer in colour to the lips than to the
    /// cheek (both at the pixel's own luminance) means the lips bleed into the site. Fuller lips reach
    /// past Vision's outer lip line, so without this they would read deeper and redder.
    public var pigmentationMaxLipLikeFraction: Double = 0.10
    /// Provisional. A site is patchy when the log of its 90th-to-10th percentile luminance ratio is
    /// more than this multiple of its reference cheek's. Relative to the cheek because sensor noise
    /// alone spreads deep skin more than fair skin; a site in half the light shows about 1.3 times
    /// the cheek's spread from the same noise.
    public var pigmentationMaxSpreadToReference: Double = 2.0
    /// Provisional. ... but a site whose 90th-to-10th percentile luminance ratio is below this is
    /// never patchy (8-bit rounding).
    public var pigmentationSpreadAllowance: Double = 1.15
    /// Provisional. A reference cheek whose 75th-to-25th percentile luminance ratio exceeds this isn't
    /// even enough to compare with (sheen, a shadow edge). Portrait-1's lit, shiny cheek reads 1.62.
    public var pigmentationMaxReferenceUniformity: Double = 1.35
    /// Provisional. The site's depth ratio must also exceed this multiple of that cheek ratio, so it
    /// is deeper than the cheek's own variation explains.
    public var pigmentationMinDepthToReferenceUniformity: Double = 1.5

    /// Provisional. Reference cheek luminance over the site's 75th-percentile luminance. Below this the
    /// under-eyes aren't reported. In clinic photos the middle under-eye zone reads 1.39 (mean), 1.67
    /// (+1 SD) and 2.0 (+2 SD) with no visible darkness, and 1.78 on average with it (PMC6927230), so
    /// this asks for about the top 2% of ordinary faces.
    public var underEyeMinDepthRatio: Double = 2.0
    /// Provisional. The same for the skin around the mouth. Chin against upper cheek is 1.39 (mean),
    /// 1.73 (+1 SD) and 2.2 (+2 SD) in photos under ceiling light, a higher bar than the eye.
    public var aroundMouthMinDepthRatio: Double = 2.2
    /// Provisional. The site must also be this much deeper than the skin on its other side (forehead
    /// for the under-eyes, chin for the mouth), so it isn't just partway along a smooth gradient.
    public var pigmentationMinFarDepthRatio: Double = 1.15
    /// Provisional. Each mouth site must also be this much deeper than the lower cheek beside the
    /// mouth, outside the smile fold, so jaw-wide beard shadow or lower-face shading doesn't count.
    public var pigmentationMinControlDepthRatio: Double = 1.3
    /// Provisional. A mouth site less saturated than this fraction of the re-lit cheek is skin mixed
    /// with something neutral (hair shadow). A 15 to 30% neutral mix on deep skin reads 0.63 to 0.81.
    /// Known under-report: on very deep skin, surface reflection can make real extra pigment read
    /// greyer too.
    public var aroundMouthMinSaturationRatio: Double = 0.9

    /// Provisional. Camera-rendered skin gets more saturated as it gets darker, towards brown: on the
    /// fixtures the darker cheek shifts 0.3 to 0.4 in a*/(L*+16), b*/(L*+16) per natural-log unit of
    /// luminance ratio against the lighter one. So the expected colour of a plain shadow is measured
    /// from the photo itself: from the two cheeks when their luminance ratio reaches this, and from
    /// the lightest against the darkest quarter of the cheek pixels when that does. With neither, no
    /// site counts, because a shadow can't be told apart.
    public var pigmentationMinSlopeLuminanceRatio: Double = 1.1
    /// Provisional. A site counts only when its colour shift differs from what that slope predicts
    /// for a shadow of its depth by more than this (and by more than the two slope estimates
    /// disagree). 8-bit rounding alone moves a pure shadow by up to 0.031; literature pigment
    /// pairs read 0.06 to 0.10.
    public var pigmentationMinShadingResidual: Double = 0.06
    /// Provisional. A colour shift beyond this is not the same skin (painted layers reach 0.18).
    public var pigmentationMaxChromaShift: Double = 0.25
    /// Provisional. Sheen on the cheek adds the same absolute amount of near-white light at every skin
    /// depth, a large share on deep skin, so it raises the cheek's luminance and greys its colour, which
    /// mimics a deeper, browner site. Up to this much neutral light (in units of white, linear) is
    /// removed from the reference to best match the site's colour, and the depth and shading checks
    /// are run again. One photo can't separate brown pigment from shadow plus sheen on deep skin: a
    /// layer that is a 2.1 depth ratio on every skin matches 0.5% of white on #3B2219 and 1.4% on
    /// #6E4630 (5% on #B07A5C, 39% on #F2D6C9), so such findings are withheld on deep skin. That is
    /// a known under-report, chosen over asking deep-skinned people about an ordinary eye hollow.
    public var pigmentationMaxReferenceSheen: Double = 0.012
    /// Provisional. The two sides that must agree (both under-eyes, both mouth corners) may differ in
    /// depth ratio by at most this factor; beyond it the area is withheld.
    public var pigmentationMaxSideDisagreement: Double = 1.25
    /// Provisional. `high` confidence needs the cheeks lit within this ratio ...
    public var pigmentationHighConfidenceMaxCheekRatio: Double = 1.15
    /// Provisional. ... and the forehead not reading deeper than the cheeks by more than this, because
    /// a naturally deeper forehead (common on deep skin) hides light from above.
    public var pigmentationHighConfidenceMinForeheadToCheekRatio: Double = 0.9

    /// Provisional. Glasses without a matte: more than this fraction of the strip across the nose
    /// bridge, between the inner eye corners, unlike skin (a frame's bridge) ...
    public var pigmentationMaxBridgeNonSkinFraction: Double = 0.15
    /// Provisional. ... or a strip of the under-eye band darker than both strips beside it by this
    /// luminance ratio (a thin rim) withholds the under-eyes.
    public var pigmentationMaxRowDip: Double = 1.25

    /// Provisional. Off: the lean (brown or red) isn't reported until it has been checked against
    /// labelled photos. On fixture under-eyes it reversed with the shading baseline, and a literature
    /// "pigmented" point sits 3.5° from the brown/red boundary. Blue-violet is never reported: in
    /// practice it means cool fill light or smudged liner.
    public var pigmentationReportsLean: Bool = false
    /// Provisional. A lean needs the shift beyond the shading baseline to be at least this big ...
    public var pigmentationLeanMinResidual: Double = 0.08
    /// Provisional. ... and its angle (0° = redder, +90° = yellower) within this of 0° for red ...
    public var pigmentationLeanRedMaxAngle: Double = 15
    /// Provisional. ... or between these for brown, leaving 15° empty between the sectors ...
    public var pigmentationLeanBrownMinAngle: Double = 30
    public var pigmentationLeanBrownMaxAngle: Double = 105
    /// Provisional. ... with both sides within this many degrees of each other ...
    public var pigmentationLeanMaxSideAngle: Double = 30
    /// Provisional. ... and the same lean with this much neutral light (lens flare, a raised black
    /// level; units of white, linear) removed from site and reference. A floor this size hides more
    /// of a pigment layer on deep skin than on fair skin and can turn brown into red there.
    public var pigmentationFlareFloor: Double = 0.005

    public init() {}
}
