import FaceScan

/// A personal colour profile: continuous scores with plain-language labels, plus how far to trust them.
///
/// From a photo, depth and undertone are estimates for the user to confirm: phone photos misread skin,
/// deep skin especially. Comparisons within the same photo (lips against skin, skin against hair and
/// eyes) are more trustworthy.
public struct PersonalColorProfile: Codable, Sendable, Equatable {
    /// The measured skin colour.
    public var skin: LabColor
    /// Typical skin at the same depth, which undertone, redness and chroma are judged against.
    public var typicalSkin: LabColor
    public var depth: Depth
    /// Cool (pinker) ↔ warm (yellower): hue relative to typical at this L*, independent of how saturated
    /// the photo is.
    public var undertone: Undertone
    /// Olive ↔ rosy: redness relative to typical at this L*. A secondary reading: it rises and falls with the
    /// photo's overall saturation, so use `oliveLean` rather than this alone to call skin olive.
    public var redness: Redness
    /// Olive as the summary uses it: see `OliveLean`. `.olive` exactly when `undertone.family` is `.olive`.
    public var oliveLean: OliveLean
    public var chroma: Chroma
    /// `nil` when neither hair nor eyes were measured; never guessed.
    public var contrast: Contrast?
    /// `nil` when the lips weren't measured.
    public var lips: Lips?
    public var confidence: Confidence
    public var caveats: [Caveat]
    /// A short description for the user, e.g. "Deep skin with a neutral-warm undertone and a slight olive
    /// lean; soft, muted colouring; high contrast with your hair and eyes. The depth and undertone are
    /// estimates from this photo; please confirm them."
    public var summary: String
}

extension PersonalColorProfile {
    public struct Depth: Codable, Sendable, Equatable {
        /// Skin L*.
        public var lightness: Double
        /// 0 (lightest) to 10 (deepest), continuous and piecewise linear in L*: step k covers k ..< k+1, so
        /// `level` is its whole part (10 counts as the last step).
        public var score: Double
        public var level: DepthLevel
        /// The steps either side, for asking "is this right, or one lighter or deeper?". `nil` only at very
        /// fair and ultra deep, which are open-ended (everything above or below their boundary), so the app can
        /// still offer "or lighter" / "or deeper" there and keep the same step.
        public var lighter: DepthLevel?
        public var deeper: DepthLevel?
    }

    /// Ten steps, with boundaries in `ToneProfileConfiguration.depthBoundaries`: narrow at the light end,
    /// where photo readings bunch, and four distinct steps from L* 44 down. Not ITA, which mixes in b* (so
    /// undertone would move depth) and has only two categories below tan.
    public enum DepthLevel: String, Codable, Sendable, CaseIterable, Comparable {
        case veryFair, fair, light, lightMedium, medium, mediumDeep, deep, veryDeep, extraDeep, ultraDeep

        public var name: String {
            switch self {
            case .veryFair: "very fair"
            case .fair: "fair"
            case .light: "light"
            case .lightMedium: "light-medium"
            case .medium: "medium"
            case .mediumDeep: "medium-deep"
            case .deep: "deep"
            case .veryDeep: "very deep"
            case .extraDeep: "extra deep"
            case .ultraDeep: "ultra deep"
            }
        }

        public static func < (lhs: Self, rhs: Self) -> Bool { lhs.index < rhs.index }

        var index: Int { Self.allCases.firstIndex(of: self) ?? 0 }
        func offset(by steps: Int) -> Self? {
            let i = index + steps
            return Self.allCases.indices.contains(i) ? Self.allCases[i] : nil
        }
    }

    public struct Undertone: Codable, Sendable, Equatable {
        /// The undertone as the user sees it: cool, neutral or warm (with in-between steps), or olive. Choose
        /// shades and wording from this. Olive is its own family, never "warm" as well. Only shown when
        /// `isStated`.
        public var family: UndertoneFamily
        /// Not for wording or shade choice; use `family`. (hue − typical hue at this L*) /
        /// `undertoneUnitDegrees`: negative is pinker, positive yellower, 0 typical. Less red (olive skin)
        /// also turns the hue yellower, so this reads olive skin as warm.
        public var hueScore: Double
        /// Not for wording or shade choice; use `family`. `hueScore` graded.
        public var hueLabel: UndertoneLabel
        /// `false` when the photo can't support an undertone (colour confidence low, or washed out); the
        /// summary then says "undertone unclear" and doesn't name the family or an olive lean.
        public var isStated: Bool
        /// b*/(L*+16) as a fraction of typical at this L*. Like `redness`, this moves with overall saturation.
        public var yellownessRatio: Double
        /// Skin hue angle and the typical hue at this L*, in degrees, for comparing products in the same terms.
        public var hueDegrees: Double
        public var typicalHueDegrees: Double

        init(
            family: UndertoneFamily, hueScore: Double, hueLabel: UndertoneLabel, isStated: Bool,
            yellownessRatio: Double, hueDegrees: Double, typicalHueDegrees: Double
        ) {
            self.family = family
            self.hueScore = hueScore
            self.hueLabel = hueLabel
            self.isStated = isStated
            self.yellownessRatio = yellownessRatio
            self.hueDegrees = hueDegrees
            self.typicalHueDegrees = typicalHueDegrees
        }

        private enum CodingKeys: String, CodingKey {
            case family, hueScore, hueLabel, isStated, yellownessRatio, hueDegrees, typicalHueDegrees
        }

        /// Names these fields had before `hueScore` and `hueLabel`.
        private enum EarlierKeys: String, CodingKey { case score, label }

        /// Also reads profiles saved with the earlier names `score` and `label`.
        public init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            let earlier = try decoder.container(keyedBy: EarlierKeys.self)
            family = try c.decode(UndertoneFamily.self, forKey: .family)
            hueScore = try c.decodeIfPresent(Double.self, forKey: .hueScore) ?? earlier.decode(Double.self, forKey: .score)
            hueLabel = try c.decodeIfPresent(UndertoneLabel.self, forKey: .hueLabel)
                ?? earlier.decode(UndertoneLabel.self, forKey: .label)
            isStated = try c.decode(Bool.self, forKey: .isStated)
            yellownessRatio = try c.decode(Double.self, forKey: .yellownessRatio)
            hueDegrees = try c.decode(Double.self, forKey: .hueDegrees)
            typicalHueDegrees = try c.decode(Double.self, forKey: .typicalHueDegrees)
        }
    }

    public enum UndertoneLabel: String, Codable, Sendable, CaseIterable, Comparable {
        case cool, neutralCool, neutral, neutralWarm, warm

        public var name: String {
            switch self {
            case .cool: "cool"
            case .neutralCool: "neutral-cool"
            case .neutral: "neutral"
            case .neutralWarm: "neutral-warm"
            case .warm: "warm"
            }
        }

        public static func < (lhs: Self, rhs: Self) -> Bool {
            (allCases.firstIndex(of: lhs) ?? 0) < (allCases.firstIndex(of: rhs) ?? 0)
        }
    }

    public enum UndertoneFamily: String, Codable, Sendable, CaseIterable {
        case cool, neutralCool, neutral, neutralWarm, warm, olive

        public var name: String {
            switch self {
            case .cool: "cool"
            case .neutralCool: "neutral-cool"
            case .neutral: "neutral"
            case .neutralWarm: "neutral-warm"
            case .warm: "warm"
            case .olive: "olive"
            }
        }

        init(_ label: UndertoneLabel) {
            switch label {
            case .cool: self = .cool
            case .neutralCool: self = .neutralCool
            case .neutral: self = .neutral
            case .neutralWarm: self = .neutralWarm
            case .warm: self = .warm
            }
        }
    }

    public struct Redness: Codable, Sendable, Equatable {
        /// Negative is olive (less red than typical for this L*), positive rosy; ±1 is clearly olive or rosy.
        /// Scaling a* and b* together (a more or less saturated photo) moves this as much as it moves chroma.
        public var score: Double
        public var label: RednessLabel
        /// a*/(L*+16) as a fraction of typical at this L*.
        public var rednessRatio: Double
    }

    /// Olive skin looks greenish or greyish: a yellower hue than typical that comes with less red and soft
    /// colouring. Less red with vivid colouring is a strongly yellow skin, reported as warm; less red at a
    /// neutral or pinker hue is just a less saturated or greyish-pink photo, never olive.
    public enum OliveLean: String, Codable, Sendable, CaseIterable {
        /// Hue below neutral-warm, redness not below typical, colouring vivid, or the undertone not stated.
        case none
        /// Hue at least neutral-warm, redness below typical, colouring not vivid, but not all of `.olive`:
        /// the family stays hue-based, "with a slight olive lean".
        case slight
        /// Hue at least neutral-warm, redness clearly olive and colouring at least slightly soft: the family
        /// is `.olive`.
        case olive
    }

    public enum RednessLabel: String, Codable, Sendable, CaseIterable, Comparable {
        case olive, slightlyOlive, balanced, slightlyRosy, rosy

        public var name: String {
            switch self {
            case .olive: "olive"
            case .slightlyOlive: "slightly olive"
            case .balanced: "balanced"
            case .slightlyRosy: "slightly rosy"
            case .rosy: "rosy"
            }
        }

        public static func < (lhs: Self, rhs: Self) -> Bool {
            (allCases.firstIndex(of: lhs) ?? 0) < (allCases.firstIndex(of: rhs) ?? 0)
        }
    }

    public struct Chroma: Codable, Sendable, Equatable {
        /// Negative is muted, positive clear, 0 typical for this depth; ±1 is clearly muted or clear.
        public var score: Double
        public var label: ChromaLabel
        /// C*/(L*+16) as a fraction of typical at this L*.
        public var saturationRatio: Double
    }

    public enum ChromaLabel: String, Codable, Sendable, CaseIterable {
        case muted, slightlyMuted, balanced, slightlyClear, clear

        public var name: String {
            switch self {
            case .muted: "muted"
            case .slightlyMuted: "slightly muted"
            case .balanced: "neither muted nor clear"
            case .slightlyClear: "slightly clear"
            case .clear: "clear"
            }
        }
    }

    public struct Contrast: Codable, Sendable, Equatable {
        /// Weighted (geometric) mean of the feature ratios below; 1 means no contrast.
        public var ratio: Double
        public var level: ContrastLevel
        /// (L*+16) of the lighter over the darker of skin and hair; `nil` when hair wasn't measured.
        public var skinToHair: Double?
        /// The same for skin and iris; `nil` when the eyes weren't measured.
        public var skinToEyes: Double?
    }

    public enum ContrastLevel: String, Codable, Sendable, CaseIterable {
        case low, medium, high
    }

    public struct Lips: Codable, Sendable, Equatable {
        public var upper: LabColor
        public var lower: LabColor
        /// (skin L*+16) / (lower lip L*+16): above 1 the lips are deeper than the skin. The lower lip is used
        /// because the upper is usually shadowed (and, when two-tone, also pigmented).
        public var depthRatio: Double
        public var depth: LipDepth
        /// Lower-lip hue minus skin hue, in degrees. Negative is redder or pinker than the skin.
        public var hueShift: Double
        public var color: LipColor
        public var isTwoTone: Bool
        /// What two-tone lips mean for lip colour, in one sentence; `nil` when they aren't two-tone.
        public var twoToneNote: String?
    }

    public enum LipDepth: String, Codable, Sendable, CaseIterable {
        case lighter, similar, slightlyDeeper, deeper, muchDeeper

        public var name: String {
            switch self {
            case .lighter: "lighter than your skin"
            case .similar: "about as deep as your skin"
            case .slightlyDeeper: "slightly deeper than your skin"
            case .deeper: "deeper than your skin"
            case .muchDeeper: "much deeper than your skin"
            }
        }
    }

    public enum LipColor: String, Codable, Sendable, CaseIterable {
        /// Negative b*: a violet or blue-red lip.
        case bluer
        case muchRedder, redder, similar, browner

        public var name: String {
            switch self {
            case .bluer: "cooler and bluer than your skin"
            case .muchRedder: "much redder than your skin"
            case .redder: "redder than your skin"
            case .similar: "close to your skin's own hue"
            case .browner: "browner than your skin"
            }
        }
    }

    /// How usable the photo was for each part of the profile: photo quality and missing readings only.
    /// It says nothing about how accurate the colour model is, which hasn't been validated. The one
    /// exception is depth from an ordinary photo, which is capped at
    /// `ToneProfileConfiguration.photoDepthConfidenceCap` until the depth scale is calibrated.
    public struct Confidence: Codable, Sendable, Equatable {
        public var depth: Rating
        /// Undertone, redness and chroma.
        public var color: Rating
        /// `nil` when there is no contrast reading.
        public var contrast: Rating?
        /// The lower of depth and colour confidence from the photo alone: without the depth cap or the
        /// out-of-reference penalty, which are limits of the model. Low means it's worth a retake.
        public var photoQuality: Rating
    }

    public struct Rating: Codable, Sendable, Equatable {
        /// 0...1.
        public var value: Double
        public var level: ConfidenceLevel
    }

    public enum ConfidenceLevel: String, Codable, Sendable, CaseIterable {
        case low, medium, high
    }

    /// A reason to trust part of the profile less, or a reading that's missing.
    public enum Caveat: String, Codable, Sendable, CaseIterable {
        case colorCast
        case washedOut
        case lightingNotChecked
        case unevenLighting
        case underexposed
        case clippedHighlights
        case clippedShadows
        case partialSkin
        case outsideReference
        case headTurned
        case faceTooSmall
        case multipleFaces
        case hairEstimated
        case hairNotMeasured
        case eyesNotMeasured
        case lipsNotMeasured

        public var message: String {
            switch self {
            case .colorCast:
                "The photo has a colour cast, so undertone, redness and chroma can't be trusted. Retake it in daylight away from coloured light."
            case .washedOut:
                "The colours in this photo look washed out, so undertone and redness can't be judged. Retake it in soft daylight."
            case .lightingNotChecked:
                "The photo's lighting couldn't be checked for a colour cast or darkness (that needs the whites of the eyes clearly visible), so undertone and depth are less certain."
            case .unevenLighting:
                "One side of your face is lit more than the other, so depth and undertone are less certain."
            case .underexposed:
                "The photo is dark, so your skin may read deeper than it is."
            case .clippedHighlights:
                "Part of the photo is blown out to white, so depth and colour are less certain."
            case .clippedShadows:
                "Part of the photo is lost in shadow, so depth and colour are less certain."
            case .partialSkin:
                "Only part of the face's skin could be measured, so the reading is less certain."
            case .outsideReference:
                "The colour model doesn't cover skin this light or this deep yet, so the undertone is less certain."
            case .headTurned:
                "Your head is turned, so the two sides of your face are lit differently."
            case .faceTooSmall:
                "Your face is small in the photo, so fewer pixels were measured."
            case .multipleFaces:
                "There's more than one face in the photo; check the right one was measured."
            case .hairEstimated:
                "Hair colour was estimated from around your head; a hat or head covering would be read as hair."
            case .hairNotMeasured:
                "Hair wasn't measured (it may be very short, covered, or close to your skin colour)."
            case .eyesNotMeasured:
                "Your eyes couldn't be measured."
            case .lipsNotMeasured:
                "Your lips couldn't be measured."
            }
        }

        /// Completes "undertone unclear because …" when this caveat is why colour confidence is low.
        var colorReason: String? {
            switch self {
            case .colorCast: "the photo has a colour cast"
            case .washedOut: "the photo's colours look washed out"
            case .lightingNotChecked: "the photo's lighting couldn't be checked"
            case .unevenLighting: "the lighting is uneven"
            case .underexposed: "the photo is too dark"
            case .clippedHighlights: "part of the photo is blown out"
            case .clippedShadows: "part of the photo is lost in shadow"
            case .partialSkin: "only part of the skin was measured"
            case .outsideReference: "the colour model doesn't cover this depth yet"
            case .headTurned: "the head is turned"
            case .faceTooSmall: "the face is small in the photo"
            case .multipleFaces: "there's more than one face"
            case .hairEstimated, .hairNotMeasured, .eyesNotMeasured, .lipsNotMeasured: nil
            }
        }

        init?(_ issue: QualityIssue) {
            switch issue {
            // FaceScan reports no colour readings at all then; this only matters for direct input.
            case .noColor: self = .washedOut
            case .colorCast: self = .colorCast
            case .unevenLighting: self = .unevenLighting
            case .underexposed: self = .underexposed
            case .clippedHighlights: self = .clippedHighlights
            case .clippedShadows: self = .clippedShadows
            case .headTurned: self = .headTurned
            case .faceTooSmall: self = .faceTooSmall
            case .multipleFaces: self = .multipleFaces
            // Reported from what's actually missing in the input instead.
            case .skinNotMeasurable, .eyesNotMeasurable, .lipsNotMeasurable: return nil
            }
        }
    }
}
