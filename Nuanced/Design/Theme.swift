import CoreText
import SwiftUI
import UIKit

/// The app's look in one place: cream and milky pink, soft and rounded, with the person's own photo
/// and colours as the hero.
///
/// Pink is only ever a surface or a fill behind dark text; text, icons and button fills use the deep
/// berry ink and accent. Every text pairing was checked for at least 4.5:1 contrast in both modes
/// (ink, secondary ink and accent on the background, the surfaces and every pastel fill; the accent
/// label on the accent). Swatches and photos sit on the neutral cream surface, never on pink, so the
/// measured colours read true.
enum Theme {
    enum Palette {
        /// Cream; deep cocoa-plum in dark mode.
        static let background = Color("ThemeBackground")
        /// Milky pink cards and tints; dusky plum in dark mode.
        static let surface = Color("ThemeSurface")
        /// Warm cream "paper" behind swatches and photos.
        static let neutral = Color("ThemeNeutral")
        /// Text: deep cocoa-berry; cream in dark mode.
        static let ink = Color("ThemeInk")
        static let inkSecondary = Color("ThemeInkSecondary")
        /// Fills behind dark text and icons. Never used for text.
        static let blush = Color("ThemeBlush")
        static let peach = Color("ThemePeach")
        static let lilac = Color("ThemeLilac")
        /// Swatch edges and separators: there, but barely.
        static let hairline = Color("ThemeHairline")
        /// Deep berry for buttons, icons and links; milky pink in dark mode.
        static let accent = Color.accentColor
        static let accentLabel = Color.accentLabel
    }

    /// Fredoka for titles, Nunito for text: rounded and friendly, both under the SIL Open Font
    /// License (Nuanced/Fonts). Custom fonts scale with Dynamic Type through `relativeTo`. Hex codes
    /// stay in the system monospaced face so they line up and read clearly.
    enum Typography {
        static let display = title(34, .largeTitle)
        static let title = title(28, .title)
        static let title2 = title(22, .title2)
        static let title3 = Font.custom(FontName.titleMedium, size: 20, relativeTo: .title3)
        static let lead = text(20, .title3, FontName.text)
        static let headline = text(17, .headline, FontName.textBold)
        static let body = text(17, .body, FontName.text)
        static let bodyEmphasis = text(17, .body, FontName.textSemiBold)
        static let subheadline = text(15, .subheadline, FontName.text)
        static let subheadlineEmphasis = text(15, .subheadline, FontName.textBold)
        static let footnote = text(13, .footnote, FontName.text)
        static let footnoteEmphasis = text(13, .footnote, FontName.textBold)
        static let caption = text(12, .caption, FontName.text)
        static let captionEmphasis = text(12, .caption, FontName.textBold)
        static let caption2 = text(11, .caption2, FontName.text)
        /// Extra space between lines of running text.
        static let lineSpacing: CGFloat = 3

        private static func title(_ size: CGFloat, _ style: Font.TextStyle) -> Font {
            .custom(FontName.title, size: size, relativeTo: style)
        }

        private static func text(_ size: CGFloat, _ style: Font.TextStyle, _ name: String) -> Font {
            .custom(name, size: size, relativeTo: style)
        }
    }

    /// PostScript names of the bundled fonts (the static instances carry these names).
    enum FontName {
        static let title = "FredokaLight-SemiBold"
        static let titleMedium = "FredokaLight-Medium"
        static let text = "NunitoExtraLight-Regular"
        static let textSemiBold = "NunitoExtraLight-SemiBold"
        static let textBold = "NunitoExtraLight-Bold"
    }

    enum Radius {
        static let card: CGFloat = 28
        static let inner: CGFloat = 20
        static let swatch: CGFloat = 18
    }

    /// Slow, eased and never bouncy. With Reduce Motion, everything becomes a short fade.
    enum Motion {
        static func gentle(_ reduceMotion: Bool) -> Animation {
            reduceMotion ? .easeInOut(duration: 0.2) : .easeInOut(duration: 0.5)
        }

        static func settle(_ reduceMotion: Bool) -> Animation {
            reduceMotion ? .easeInOut(duration: 0.2) : .spring(duration: 0.6, bounce: 0.05)
        }
    }

    /// Registers the bundled fonts and sets the navigation titles' font and colour, once. Call it from
    /// the first view, not from `App.init`: that runs before the app has launched, and doing this there
    /// left the whole app on the system blue instead of the accent colour (iOS 27.2 Simulator).
    static func applyAppearance() {
        _ = appearanceApplied
    }

    private static let appearanceApplied: Void = {
        let fonts = Bundle.main.urls(forResourcesWithExtension: "ttf", subdirectory: nil) ?? []
        CTFontManagerRegisterFontURLs(fonts as CFArray, .process, true, nil)

        let ink = UIColor(named: "ThemeInk") ?? .label
        func font(_ name: String, _ size: CGFloat, _ style: UIFont.TextStyle) -> UIFont {
            let base = UIFont(name: name, size: size) ?? .preferredFont(forTextStyle: style)
            return UIFontMetrics(forTextStyle: style).scaledFont(for: base)
        }
        let bar = UINavigationBar.appearance()
        bar.largeTitleTextAttributes = [.font: font(FontName.title, 34, .largeTitle), .foregroundColor: ink]
        bar.titleTextAttributes = [.font: font(FontName.title, 18, .headline), .foregroundColor: ink]
    }()
}

extension View {
    /// A screen on the cream background, in the theme's text font, with ink and secondary ink as
    /// the text levels.
    func themedScreen() -> some View {
        themedText()
            .background(Theme.Palette.background.ignoresSafeArea())
    }

    func themedText() -> some View {
        font(Theme.Typography.body)
            .foregroundStyle(Theme.Palette.ink, Theme.Palette.inkSecondary, Theme.Palette.inkSecondary)
    }

    /// List rows on the cream "paper", so swatches in them read true; separators barely there.
    func themedRows() -> some View {
        listRowBackground(Theme.Palette.neutral)
            .listRowSeparatorTint(Theme.Palette.hairline)
    }

    /// A card floating over the photo: frosted so the face shows through, with the themed ink.
    func photoCard(radius: CGFloat = Theme.Radius.card) -> some View {
        themedText()
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .shadow(color: .black.opacity(0.12), radius: 20, y: 8)
    }

    /// A softly tinted card with a diffuse shadow instead of a border. Use `fill: Theme.Palette.neutral`
    /// for cards holding swatches or photos.
    func softCard(radius: CGFloat = Theme.Radius.card, fill: Color = Theme.Palette.surface) -> some View {
        background(fill, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .shadow(color: Theme.Palette.ink.opacity(0.06), radius: 18, y: 8)
    }
}
