import FaceScan
import ToneProfile

/// The person, as the matcher sees them. Build it from ToneProfile with `init(profile:confirmedDepth:nuances:)`.
/// Nothing in it leaves the device.
public struct MatchProfile: Sendable, Equatable {
    public struct Lips: Sendable, Equatable {
        public var upper: LabColor
        public var lower: LabColor

        public init(upper: LabColor, lower: LabColor) {
            self.upper = upper
            self.lower = lower
        }
    }

    /// The skin colour shades are compared with.
    public var skin: LabColor
    public var depth: Depth
    /// False while `depth` is the photo's estimate; the matcher then also accepts shades a step either side,
    /// never rates anything above good, and says the match is provisional.
    public var depthConfirmed: Bool
    /// Nil when the photo couldn't support an undertone. Nothing is then said about undertone, and the checks
    /// that rely on the photo's colour (warm, cool, ashy) are skipped; depth is still checked.
    public var undertone: UndertoneFamily?
    /// Nil when the lips weren't measured.
    public var lips: Lips?
    public var nuances: [Nuance]

    public init(
        skin: LabColor, depth: Depth, depthConfirmed: Bool, undertone: UndertoneFamily?, lips: Lips? = nil,
        nuances: [Nuance] = []
    ) {
        self.skin = skin
        self.depth = depth
        self.depthConfirmed = depthConfirmed
        self.undertone = undertone
        self.lips = lips
        self.nuances = nuances
    }

    /// From a ToneProfile profile.
    ///
    /// - Parameters:
    ///   - confirmedDepth: the step the person confirmed: the photo's estimate, or `profile.depth.lighter` /
    ///     `.deeper`. Nil while they haven't confirmed. When it differs from the photo's step, the skin's
    ///     lightness is moved just inside that step (hue and chroma stay as measured), so shades are judged
    ///     against the depth the person chose.
    ///   - nuances: what the person told the app, plus any scan detectors. Two-tone lips from the scan are
    ///     added here when the profile found them.
    ///   - configuration: must be the one that produced `profile`, for its depth boundaries.
    public init(
        profile: PersonalColorProfile, confirmedDepth: Depth?, nuances: [Nuance] = [],
        configuration: ToneProfileConfiguration = ToneProfileConfiguration()
    ) {
        let depth = confirmedDepth ?? profile.depth.level
        var skin = profile.skin
        if depth != profile.depth.level {
            skin.l = Self.lightness(skin.l, inside: depth, boundaries: configuration.depthBoundaries)
        }
        var nuances = nuances
        if profile.lips?.isTwoTone == true, !nuances.contains(where: { $0.kind == .twoToneLips }) {
            nuances.append(Nuance(kind: .twoToneLips, area: .lips, source: .scan))
        }
        self.init(
            skin: skin, depth: depth, depthConfirmed: confirmedDepth != nil,
            undertone: profile.undertone.isStated ? profile.undertone.family : nil,
            lips: profile.lips.map { Lips(upper: $0.upper, lower: $0.lower) }, nuances: nuances)
    }

    public var hasTwoToneLips: Bool { nuances.contains { $0.kind == .twoToneLips } }

    /// The steps either side; nil past either end.
    public var lighter: Depth? { Self.step(depth, by: -1) }
    public var deeper: Depth? { Self.step(depth, by: 1) }

    static func step(_ depth: Depth, by offset: Int) -> Depth? {
        guard let i = Depth.allCases.firstIndex(of: depth) else { return nil }
        let j = i + offset
        return Depth.allCases.indices.contains(j) ? Depth.allCases[j] : nil
    }

    /// `l` moved into the L* range of `depth` (boundaries run from lightest to deepest), one unit inside the
    /// nearest edge; unchanged if already inside.
    static func lightness(_ l: Double, inside depth: Depth, boundaries: [Double]) -> Double {
        guard let i = Depth.allCases.firstIndex(of: depth) else { return l }
        let upper = i == 0 ? Double.infinity : boundaries[i - 1]
        let lower = i >= boundaries.count ? -Double.infinity : boundaries[i]
        let inset = min(1, (upper - lower) / 4)
        if l >= upper { return upper - inset }
        if l < lower { return lower + inset }
        return l
    }
}
