import SwiftUI
import UIKit

/// The person's light touches on their profile: a pastel theme and a small sticker. Saved with the
/// profile; an unknown value (from a newer version) falls back to the default instead of failing.
nonisolated struct ProfileAppearance: Codable, Equatable, Sendable {
    var theme: ProfileTheme = .blush
    var sticker: ProfileSticker = .sparkles

    init(theme: ProfileTheme = .blush, sticker: ProfileSticker = .sparkles) {
        self.theme = theme
        self.sticker = sticker
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        theme = (try? c.decode(ProfileTheme.self, forKey: .theme)) ?? .blush
        sticker = (try? c.decode(ProfileSticker.self, forKey: .sticker)) ?? .sparkles
    }
}

/// Header colours. Each is a pastel in light mode and a dusky shade in dark mode; the deep ink text
/// keeps at least 4.5:1 on every one (checked in tests against the asset colours).
nonisolated enum ProfileTheme: String, Codable, CaseIterable, Identifiable, Sendable {
    case blush, peach, lilac, butter, mint

    var id: String { rawValue }

    var name: String {
        switch self {
        case .blush: "Milky pink"
        case .peach: "Peach"
        case .lilac: "Lilac"
        case .butter: "Butter"
        case .mint: "Mint"
        }
    }

    /// sRGB hex, light then dark.
    var hex: (light: String, dark: String) {
        switch self {
        case .blush: ("F9DDE3", "5C3446")
        case .peach: ("FCE1CF", "5E3D33")
        case .lilac: ("E9E0F5", "43375A")
        case .butter: ("FBF0C9", "4C4128")
        case .mint: ("DDF1E6", "2F4A3E")
        }
    }

    var color: Color { Color(uiColor) }

    var uiColor: UIColor {
        let (light, dark) = hex
        return UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) }
    }
}

/// A small decoration for the avatar. Drawn with SF Symbols and hidden from VoiceOver.
nonisolated enum ProfileSticker: String, Codable, CaseIterable, Identifiable, Sendable {
    case sparkles, heart, star, flower, moon, none

    var id: String { rawValue }

    var name: String {
        switch self {
        case .sparkles: "Sparkles"
        case .heart: "Heart"
        case .star: "Star"
        case .flower: "Flower"
        case .moon: "Moon"
        case .none: "None"
        }
    }

    var symbol: String? {
        switch self {
        case .sparkles: "sparkles"
        case .heart: "heart.fill"
        case .star: "star.fill"
        case .flower: "camera.macro"
        case .moon: "moon.stars.fill"
        case .none: nil
        }
    }
}

extension UIColor {
    /// `RRGGBB`; black if it isn't valid hex.
    nonisolated convenience init(hex: String) {
        let value = UInt32(hex, radix: 16) ?? 0
        self.init(
            red: CGFloat((value >> 16) & 0xFF) / 255,
            green: CGFloat((value >> 8) & 0xFF) / 255,
            blue: CGFloat(value & 0xFF) / 255,
            alpha: 1
        )
    }
}
