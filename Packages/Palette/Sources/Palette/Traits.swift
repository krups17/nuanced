import FaceScan
import Foundation
import ToneProfile

typealias DepthLevel = PersonalColorProfile.DepthLevel
typealias UndertoneFamily = PersonalColorProfile.UndertoneFamily
typealias ContrastLevel = PersonalColorProfile.ContrastLevel

/// The person as the planner sees them: from the profile (a prediction), or after their own choices.
struct Traits: Equatable {
    /// Skin L*, moved inside the confirmed depth step when the person chose a different one.
    var skinL: Double
    var depthLevel: DepthLevel
    /// The lightness the palette centres on.
    var colourDepth: Double
    /// −1 cool ... +1 warm; `nil` when the photo couldn't support an undertone and nothing was chosen.
    var temperature: Double?
    var olive: Bool
    /// −1 muted ... +1 clear; `nil` when unknown.
    var chroma: Double?
    /// The photo's soft / medium / bright reading, for the chroma round; `nil` when unknown.
    var chromaLevel: DrapeFamily?
    var contrast: ContrastLevel?
    /// L* of the lower lip, or an estimate from the skin.
    var lipL: Double

    var t: Double { temperature ?? 0 }
    var c: Double { chroma ?? 0 }
    var contrastLevel: ContrastLevel { contrast ?? .medium }

    /// The undertone family the palette is built on.
    var family: UndertoneFamily {
        if olive { return .olive }
        switch t {
        case ...(-0.75): return .cool
        case ...(-0.25): return .neutralCool
        case ..<0.25: return .neutral
        case ..<0.75: return .neutralWarm
        default: return .warm
        }
    }

    /// The temperature a palette colour stands for.
    var temperatureFamily: DrapeFamily {
        if olive { return .olive }
        return t <= -0.25 ? .cool : t >= 0.25 ? .warm : .neutral
    }

    var isSoft: Bool { c <= -0.4 }
    var isClear: Bool { c >= 0.4 }

    init(profile: PersonalColorProfile, confirmedDepth: DepthLevel?, configuration config: PaletteConfiguration) {
        let level = confirmedDepth ?? profile.depth.level
        let skinL = level == profile.depth.level
            ? profile.depth.lightness
            : Self.lightness(profile.depth.lightness, inside: level)
        self.skinL = skinL
        depthLevel = level
        colourDepth = config.colourDepthMidpoint + (skinL - config.colourDepthMidpoint) * config.colourDepthFollow
        // Lips read from the same photo as the skin, so they move with it.
        lipL = (profile.lips?.lower.l).map { $0 + skinL - profile.depth.lightness } ?? skinL - config.lipBelowSkin

        // The chroma reading comes from the same colour measurement as the undertone, so it is only used
        // when the undertone is stated.
        if profile.undertone.isStated {
            temperature = Self.temperature(of: profile.undertone.family)
            olive = profile.undertone.family == .olive
            chroma = min(max(profile.chroma.score, -1), 1)
            chromaLevel = switch profile.chroma.label {
            case .muted, .slightlyMuted: .soft
            case .balanced: .medium
            case .slightlyClear, .clear: .bright
            }
        } else {
            temperature = nil
            olive = false
            chroma = nil
            chromaLevel = nil
        }
        contrast = profile.contrast?.level
    }

    /// A season's palette for this person: the season's temperature, chroma and contrast, its value
    /// centre moved part way toward the person's own colour depth.
    ///
    /// - Parameters:
    ///   - olive: the person's undertone is olive (from the photo or their own choice); only warm-side
    ///     seasons take olive's muted, greened hues.
    ///   - contrast: the person's choice in the contrast round, which overrides the season's.
    init(season: SeasonDefinition, person: Traits, olive: Bool, contrast: ContrastLevel?, decision: SeasonDecision) {
        skinL = person.skinL
        depthLevel = person.depthLevel
        lipL = person.lipL
        temperature = season.temperature
        self.olive = olive && season.temperature > 0
        chroma = season.chroma
        chromaLevel = nil
        self.contrast = contrast ?? season.contrast
        let middle = (decision.lightValueCentre + decision.deepValueCentre) / 2
        let centre = middle - season.value * (decision.lightValueCentre - decision.deepValueCentre) / 2
        colourDepth = centre + (person.colourDepth - middle) * decision.depthPersonalisation
    }

    static func temperature(of family: UndertoneFamily) -> Double {
        switch family {
        case .cool: -1
        case .neutralCool: -0.5
        case .neutral: 0
        case .neutralWarm: 0.5
        case .warm: 1
        case .olive: 0.5
        }
    }

    /// The temperature a colour of this family stands for; `nil` for non-temperature families.
    static func temperature(of family: DrapeFamily) -> Double? {
        switch family {
        case .cool: -1
        case .neutral: 0
        case .warm: 1
        case .olive: 0.5
        default: nil
        }
    }

    /// `l` moved into the L* range of `level`, one unit inside the nearest edge (as Recs does for a
    /// confirmed depth), using ToneProfile's default depth boundaries.
    static func lightness(_ l: Double, inside level: DepthLevel) -> Double {
        let boundaries = ToneProfileConfiguration().depthBoundaries
        guard let i = DepthLevel.allCases.firstIndex(of: level) else { return l }
        let upper = i == 0 ? Double.infinity : boundaries[i - 1]
        let lower = i >= boundaries.count ? -Double.infinity : boundaries[i]
        let inset = min(1, (upper - lower) / 4)
        if l >= upper { return upper - inset }
        if l < lower { return lower + inset }
        return l
    }
}

extension PaletteConfiguration {
    func spread(_ traits: Traits) -> Double { lightnessSpread[traits.contrastLevel] }

    func chromaFactor(_ traits: Traits) -> Double {
        exp(chromaResponse * traits.c) * (traits.olive ? oliveChromaFactor : 1)
    }
}
