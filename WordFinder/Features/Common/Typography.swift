import CoreText
import SwiftUI
import UIKit

/// Bundled fonts (Unbounded for headings/tiles/numbers, Manrope for UI) and the text styles of the mockups.
///
/// The fonts ship as variable files (`wght` axis) in `Resources/Fonts`. Until they are bundled,
/// every helper falls back to the system font, so screens work either way.
enum Typography {
    enum Family: String, Sendable {
        case unbounded = "Unbounded"
        case manrope = "Manrope"
    }

    /// Registers every .ttf/.otf in the bundle (root and `Fonts/`) for this process. Idempotent.
    static func registerFonts() {
        _ = registration
    }

    /// True when the family's font file was found and registered.
    static func isAvailable(_ family: Family) -> Bool {
        availableFamilies.contains(family.rawValue)
    }

    private static let registration: Void = {
        var urls: [URL] = []
        for ext in ["ttf", "otf"] {
            for subdirectory in [nil, "Fonts"] as [String?] {
                urls += Bundle.main.urls(forResourcesWithExtension: ext, subdirectory: subdirectory) ?? []
            }
        }
        var seen = Set<String>()
        for url in urls where seen.insert(url.lastPathComponent).inserted {
            var error: Unmanaged<CFError>?
            // Fails harmlessly if the font is already registered.
            _ = CTFontManagerRegisterFontsForURL(url as CFURL, .process, &error)
        }
    }()

    private static let availableFamilies: Set<String> = {
        registerFonts()
        return Set([Family.unbounded, .manrope].map(\.rawValue).filter { !UIFont.fontNames(forFamilyName: $0).isEmpty })
    }()

    /// `wght` axis tag ('wght' as a four-char code).
    private static let weightAxis = 2003265652

    /// A UIFont of the family at `size` with the given weight, unscaled.
    static func uiFont(_ family: Family, size: CGFloat, weight: Font.Weight) -> UIFont {
        if isAvailable(family) {
            let variation = UIFontDescriptor.AttributeName(rawValue: kCTFontVariationAttribute as String)
            let descriptor = UIFontDescriptor(fontAttributes: [
                .family: family.rawValue,
                variation: [weightAxis: weight.numericValue],
            ])
            return UIFont(descriptor: descriptor, size: size)
        }
        // Fallback before the font files are bundled.
        switch family {
        case .unbounded:
            let base = UIFont.systemFont(ofSize: size, weight: weight.fallbackHeavier.uiWeight)
            let rounded = base.fontDescriptor.withDesign(.rounded) ?? base.fontDescriptor
            return UIFont(descriptor: rounded, size: size)
        case .manrope:
            return UIFont.systemFont(ofSize: size, weight: weight.uiWeight)
        }
    }

    /// Point size scaled for a Dynamic Type size, relative to a text style.
    static func scaledSize(_ size: CGFloat, relativeTo style: UIFont.TextStyle, dynamicTypeSize: DynamicTypeSize? = nil) -> CGFloat {
        let metrics = UIFontMetrics(forTextStyle: style)
        if let dynamicTypeSize {
            let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(dynamicTypeSize))
            return metrics.scaledValue(for: size, compatibleWith: traits)
        }
        return metrics.scaledValue(for: size)
    }
}

extension Font {
    /// Unbounded (headings, tiles, numbers). Scaled for Dynamic Type at call time unless `relativeTo` is nil.
    static func unbounded(_ size: CGFloat, weight: Font.Weight = .bold, relativeTo style: UIFont.TextStyle? = .title2) -> Font {
        let scaled = style.map { Typography.scaledSize(size, relativeTo: $0) } ?? size
        return Font(Typography.uiFont(.unbounded, size: scaled, weight: weight))
    }

    /// Manrope (UI text). Scaled for Dynamic Type at call time unless `relativeTo` is nil.
    static func manrope(_ size: CGFloat, weight: Font.Weight = .medium, relativeTo style: UIFont.TextStyle? = .body) -> Font {
        let scaled = style.map { Typography.scaledSize(size, relativeTo: $0) } ?? size
        return Font(Typography.uiFont(.manrope, size: scaled, weight: weight))
    }

    /// Font for a semantic text style at the current Dynamic Type size (no tracking/case; use `.textStyle(_:)` for those).
    static func wf(_ style: TypeStyle) -> Font {
        style.family == .unbounded
            ? .unbounded(style.size, weight: style.weight, relativeTo: style.relativeTo)
            : .manrope(style.size, weight: style.weight, relativeTo: style.relativeTo)
    }
}

// MARK: - Semantic text styles (from the mockups)

/// One text style of the design: family, size, weight, tracking, case.
struct TypeStyle: Sendable, Equatable {
    var family: Typography.Family
    var size: CGFloat
    var weight: Font.Weight
    var tracking: CGFloat = 0
    var uppercase = false
    /// Line spacing in points (CSS line-height minus font size); 0 = font default.
    var lineSpacing: CGFloat = 0
    /// Text style to scale with for Dynamic Type; nil = fixed size (tiles, huge score).
    var relativeTo: UIFont.TextStyle? = .body

    /// The same style at another size (the game on iPad).
    func scaled(by scale: CGFloat) -> TypeStyle {
        var style = self
        style.size *= scale
        style.tracking *= scale
        style.lineSpacing *= scale
        return style
    }

    // Unbounded
    /// "WordFinder" logo on Home: 22/800, tracking −0.5.
    static let logo = TypeStyle(family: .unbounded, size: 22, weight: .heavy, tracking: -0.5, relativeTo: .title2)
    /// "WordFinder" in the Home header (Play redesign): 22/700, tracking −0.02 em.
    static let homeLogo = TypeStyle(family: .unbounded, size: 22, weight: .bold, tracking: -0.44, relativeTo: .title2)
    /// Mode name on the Home quick-play card ("Classic"): 28/700, tracking −0.02 em.
    static let modeTitle = TypeStyle(family: .unbounded, size: 28, weight: .bold, tracking: -0.56, relativeTo: .title1)
    /// Tab screen title ("Daily", "My words", "Me"): 22/700.
    static let screenTitle = TypeStyle(family: .unbounded, size: 22, weight: .bold, relativeTo: .title2)
    /// Pushed screen / sheet title ("Set up a game", "No hints left"): 20/700.
    static let title = TypeStyle(family: .unbounded, size: 20, weight: .bold, relativeTo: .title3)
    /// Hero card headline ("5 words. Same for everyone."): 24/700, line-height 1.15.
    static let hero = TypeStyle(family: .unbounded, size: 24, weight: .bold, lineSpacing: 3.6, relativeTo: .title1)
    /// Paywall headline ("Everything. Forever."): 30/800, tracking −0.5, line-height 1.1.
    static let paywallTitle = TypeStyle(family: .unbounded, size: 30, weight: .heavy, tracking: -0.5, lineSpacing: 3, relativeTo: .largeTitle)
    /// Game over score: 96/800, tracking −3, fixed size.
    static let scoreHuge = TypeStyle(family: .unbounded, size: 96, weight: .heavy, tracking: -3, relativeTo: nil)
    /// Share card numbers ("4/5", "1:42"): 30/800.
    static let statLarge = TypeStyle(family: .unbounded, size: 30, weight: .heavy, relativeTo: .title1)
    /// Stat tile number, timer: 20/700.
    static let stat = TypeStyle(family: .unbounded, size: 20, weight: .bold, relativeTo: .title3)
    /// Premium card title ("Premium · Founder"): 17/700.
    static let cardTitle = TypeStyle(family: .unbounded, size: 17, weight: .bold, relativeTo: .headline)
    /// Word in a list ("LINGUIST"): 16/700, tracking 0.5.
    static let listWord = TypeStyle(family: .unbounded, size: 16, weight: .bold, tracking: 0.5, relativeTo: .headline)
    /// Share card brand line: 16/800.
    static let brandSmall = TypeStyle(family: .unbounded, size: 16, weight: .heavy, relativeTo: .headline)
    /// Letter on a 60 pt tile: 22/700, fixed (tiles scale with their own size).
    static let tileLetter = TypeStyle(family: .unbounded, size: 22, weight: .bold, relativeTo: nil)
    /// Paywall decorative tile letter: 22/800, fixed.
    static let tileLetterHeavy = TypeStyle(family: .unbounded, size: 22, weight: .heavy, relativeTo: nil)
    /// Letter in an answer slot: 19/700, fixed.
    static let slotLetter = TypeStyle(family: .unbounded, size: 19, weight: .bold, relativeTo: nil)

    // Manrope
    /// Clue on the Game screen: 22/700, line-height 1.3.
    static let clue = TypeStyle(family: .manrope, size: 22, weight: .bold, lineSpacing: 6.6, relativeTo: .title2)
    /// Large button label: 17/800.
    static let buttonLarge = TypeStyle(family: .manrope, size: 17, weight: .heavy, relativeTo: .headline)
    /// Paywall buy button label: 18/800.
    static let buttonHuge = TypeStyle(family: .manrope, size: 18, weight: .heavy, relativeTo: .headline)
    /// Game control / Share button label: 16/800.
    static let button = TypeStyle(family: .manrope, size: 16, weight: .heavy, relativeTo: .headline)
    /// Secondary / ghost button label: 15/700.
    static let buttonSmall = TypeStyle(family: .manrope, size: 15, weight: .bold, relativeTo: .subheadline)
    /// Section header ("Quick play"): 17/800.
    static let section = TypeStyle(family: .manrope, size: 17, weight: .heavy, relativeTo: .headline)
    /// Home section header ("Quick play"): 20/800.
    static let sectionLarge = TypeStyle(family: .manrope, size: 20, weight: .heavy, relativeTo: .title3)
    /// Home mode row title ("Zen"): 18/800.
    static let modeRowTitle = TypeStyle(family: .manrope, size: 18, weight: .heavy, relativeTo: .headline)
    /// Home Daily row title ("Daily challenge #16"): 16/700.
    static let dailyRowTitle = TypeStyle(family: .manrope, size: 16, weight: .bold, relativeTo: .headline)
    /// Minutes on a Classic time button ("2", "5", "10"): 24/800.
    static let minutes = TypeStyle(family: .manrope, size: 24, weight: .heavy, relativeTo: .title2)
    /// Letter on the Home preview board: 14/700, fixed.
    static let previewLetter = TypeStyle(family: .manrope, size: 14, weight: .bold, relativeTo: nil)
    /// Small section header ("Words this round", "This week", "Archive"): 15/800.
    static let sectionSmall = TypeStyle(family: .manrope, size: 15, weight: .heavy, relativeTo: .subheadline)
    /// Uppercase muted group label ("DIFFICULTY", "BEST SCORES"): 13/800, tracking 1.
    static let groupLabel = TypeStyle(family: .manrope, size: 13, weight: .heavy, tracking: 1, uppercase: true, relativeTo: .footnote)
    /// Uppercase overline ("DAILY CHALLENGE · #312", "WORDFINDER PREMIUM"): 12/800, tracking 1.4.
    static let overline = TypeStyle(family: .manrope, size: 12, weight: .heavy, tracking: 1.4, uppercase: true, relativeTo: .caption1)
    /// Uppercase chip label ("PROFESSIONS · MEDIUM"): 12/800, tracking 1.2.
    static let chipLabel = TypeStyle(family: .manrope, size: 12, weight: .heavy, tracking: 1.2, uppercase: true, relativeTo: .caption1)
    /// Card title / settings row label / list title: 15/700.
    static let rowTitle = TypeStyle(family: .manrope, size: 15, weight: .bold, relativeTo: .body)
    /// Body text: 15/600 (paywall subtitle, feature list).
    static let body = TypeStyle(family: .manrope, size: 15, weight: .semibold, relativeTo: .body)
    /// Callout: 14/500 (hero subtitle, clue in a list, descriptions).
    static let callout = TypeStyle(family: .manrope, size: 14, weight: .medium, relativeTo: .callout)
    /// Regular text on Home cards (mode descriptions): 14/400, line-height 20.
    static let calloutRegular = TypeStyle(family: .manrope, size: 14, weight: .regular, lineSpacing: 0.9, relativeTo: .callout)
    /// Home header link ("Categories & difficulty"): 14/600.
    static let link = TypeStyle(family: .manrope, size: 14, weight: .semibold, relativeTo: .callout)
    /// Countdown in the Home Daily row: 13/400.
    static let footnoteLight = TypeStyle(family: .manrope, size: 13, weight: .regular, relativeTo: .footnote)
    /// Emphasized callout: 14/700 (links, "142 / 200 free words").
    static let calloutStrong = TypeStyle(family: .manrope, size: 14, weight: .bold, relativeTo: .callout)
    /// Footnote: 13/700 (paywall links, trailing labels).
    static let footnote = TypeStyle(family: .manrope, size: 13, weight: .bold, relativeTo: .footnote)
    /// Heavy callout: 14/800 (gold "Premium" lock label, archive result).
    static let calloutHeavy = TypeStyle(family: .manrope, size: 14, weight: .heavy, relativeTo: .callout)
    /// Heavy footnote: 13/800 ("−5 s" chip, hint count, "Unlock 2,500+ →", small action chips).
    static let footnoteHeavy = TypeStyle(family: .manrope, size: 13, weight: .heavy, relativeTo: .footnote)
    /// Uppercase badge: 13/800, tracking 1.2 ("NEW BEST").
    static let badge = TypeStyle(family: .manrope, size: 13, weight: .heavy, tracking: 1.2, uppercase: true, relativeTo: .footnote)
    /// Streak count in the Home chip: 15/800.
    static let streak = TypeStyle(family: .manrope, size: 15, weight: .heavy, relativeTo: .subheadline)
    /// Score chip in the Game header: 16/800.
    static let scoreChip = TypeStyle(family: .manrope, size: 16, weight: .heavy, relativeTo: .headline)
    /// Search field text: 15/600.
    static let field = TypeStyle(family: .manrope, size: 15, weight: .semibold, relativeTo: .body)
    /// Paywall table body: 14/700 (row titles); values use `calloutHeavy`/`callout`.
    static let tableRow = TypeStyle(family: .manrope, size: 14, weight: .bold, relativeTo: .callout)
    /// Paywall table header: 12/800, tracking 1, uppercase.
    static let tableHeader = TypeStyle(family: .manrope, size: 12, weight: .heavy, tracking: 1, uppercase: true, relativeTo: .caption1)
    /// Timer in the Game header: Unbounded 20/700 (use with `.monospacedDigit()`).
    static let timer = TypeStyle(family: .unbounded, size: 20, weight: .bold, relativeTo: .title3)
    /// Footnote regular: 13/500 (helper lines, "One payment. No subscription.").
    static let footnoteRegular = TypeStyle(family: .manrope, size: 13, weight: .medium, relativeTo: .footnote)
    /// Caption: 12/500 (stat captions, card subtitles).
    static let caption = TypeStyle(family: .manrope, size: 12, weight: .medium, relativeTo: .caption1)
    /// Emphasized caption: 12/700 (week day letters, share card captions).
    static let captionStrong = TypeStyle(family: .manrope, size: 12, weight: .bold, relativeTo: .caption1)
    /// Tab bar label: 12/700, selected or not.
    static let tabLabel = TypeStyle(family: .manrope, size: 12, weight: .bold, relativeTo: .caption2)
}

extension View {
    /// Applies a semantic text style (font scaled for the environment's Dynamic Type size, tracking, case, line spacing).
    func textStyle(_ style: TypeStyle) -> some View {
        modifier(TextStyleModifier(style: style))
    }
}

private struct TextStyleModifier: ViewModifier {
    let style: TypeStyle
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    func body(content: Content) -> some View {
        let size = style.relativeTo.map { Typography.scaledSize(style.size, relativeTo: $0, dynamicTypeSize: dynamicTypeSize) } ?? style.size
        content
            .font(Font(Typography.uiFont(style.family, size: size, weight: style.weight)))
            .tracking(style.tracking)
            .textCase(style.uppercase ? .uppercase : nil)
            .lineSpacing(style.lineSpacing)
    }
}

// MARK: - Weight helpers

extension Font.Weight {
    /// CSS-style numeric weight (100…900) for the `wght` axis.
    var numericValue: CGFloat {
        switch self {
        case .ultraLight: 200
        case .thin: 100
        case .light: 300
        case .medium: 500
        case .semibold: 600
        case .bold: 700
        case .heavy: 800
        case .black: 900
        default: 400
        }
    }

    var uiWeight: UIFont.Weight {
        switch self {
        case .ultraLight: .ultraLight
        case .thin: .thin
        case .light: .light
        case .medium: .medium
        case .semibold: .semibold
        case .bold: .bold
        case .heavy: .heavy
        case .black: .black
        default: .regular
        }
    }

    /// One step heavier, so the rounded system fallback reads closer to Unbounded.
    fileprivate var fallbackHeavier: Font.Weight {
        switch self {
        case .medium: .semibold
        case .semibold: .bold
        case .bold: .heavy
        case .heavy, .black: .black
        default: self
        }
    }
}
