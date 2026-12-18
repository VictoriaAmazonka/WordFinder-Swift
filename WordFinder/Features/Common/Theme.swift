import SwiftUI
import UIKit

// MARK: - "Ink & Ember" design tokens
//
// Dark-first: every token is a fixed dark value taken from the mockups (1 CSS px = 1 pt).
// A light theme is a later phase; when it lands, only the values here change.

/// Namespace for all design tokens: `Ink.background`, `Ink.Radius.card`, `Ink.Space.screen`…
enum Ink {
    // MARK: Surfaces
    /// Screen background.
    static let background = Color(hex: 0x0E1621)
    /// Cards, list rows, icon buttons, segmented-picker track, bottom sheets.
    static let surface = Color(hex: 0x172231)
    /// Letter tiles, secondary buttons inside sheets, small neutral chips, timer-bar track.
    static let surfaceRaised = Color(hex: 0x1F2D3F)
    /// Hero card on Home (Daily challenge).
    static let surfaceHero = Color(hex: 0x1A2738)
    /// Neutral fills on top of a Home card: preview-board tiles, the Daily "Play" pill.
    static let surfaceTile = Color(hex: 0x24354A)
    /// Locked (Premium) category tile.
    static let surfaceLocked = Color(hex: 0x141E2A)
    /// Tab bar background.
    static let tabBar = Color(hex: 0x111B27)
    /// Tab bar top border and separators between rows inside a card.
    static let separator = Color(hex: 0x22303F)
    /// Card outlines (hero card).
    static let border = Color(hex: 0x2A3A4F)
    /// Progress tracks, empty answer-slot outline.
    static let track = Color(hex: 0x2F4058)
    /// Strong outline: Skip button border, sheet grabber, empty day dot (dashed).
    static let borderStrong = Color(hex: 0x3A4B62)
    /// Bottom inner shadow under an idle letter tile.
    static let tileShadow = Color(hex: 0x16212F)
    /// Unsolved dashes of the compact Daily row on Home.
    static let dash = Color(hex: 0x3A4E69)
    /// Dim layer behind a bottom sheet: rgba(5, 9, 14, 0.55).
    static let scrim = Color(hex: 0x05090E).opacity(0.55)

    // MARK: Text
    /// Primary text and icons. Also the selected segment background.
    static let text = Color(hex: 0xF2F5F8)
    /// Muted text: captions, secondary labels, inactive tab.
    static let textMuted = Color(hex: 0x9AABBF)
    /// Secondary text/icons: icons in round buttons, clue text in lists, unselected segment text.
    static let textSecondary = Color(hex: 0xC9D4E0)
    /// Subtle helper text (Game footer "Tap or swipe…").
    static let textSubtle = Color(hex: 0x8597AC)
    /// Disabled / "not included" dash in the paywall table.
    static let textDisabled = Color(hex: 0x66788E)
    /// Dark text on light fills (selected segment, filled answer slot, hint count badge).
    static let textOnLight = Color(hex: 0x0E1621)

    // MARK: Ember (action)
    /// Primary buttons, selected tiles, active tab, streak flame.
    static let ember = Color(hex: 0xFF8F5E)
    /// Text/icons on ember.
    static let onEmber = Color(hex: 0x1A0E08)
    /// Soft ember text (streak count, overline on hero, "to review"); also the last selected tile.
    static let emberSoft = Color(hex: 0xFFB18E)
    /// Ember chip / soft card background (streak chip, "−5 s", missed word, selected category).
    static let emberBackground = Color(hex: 0x2A1C17)

    // MARK: Teal (help: hints only)
    static let teal = Color(hex: 0x5CC6D6)
    static let tealBackground = Color(hex: 0x14303A)
    /// Link hover/pressed color.
    static let tealPressed = Color(hex: 0x8FDCE7)

    // MARK: Gold (Premium only, never elsewhere)
    static let gold = Color(hex: 0xFFC857)
    static let onGold = Color(hex: 0x1F1604)
    /// Premium card background.
    static let goldCard = Color(hex: 0x221D14)
    /// Premium card border.
    static let goldBorder = Color(hex: 0x5C4A22)
    /// Inset row inside a Premium card ("240 new words added…").
    static let goldInset = Color(hex: 0x2E2616)
    /// Muted gold text ("One payment. No subscription.", Premium card subtitles).
    static let goldMuted = Color(hex: 0xC2AE84)
    /// Locked category caption ("80 words").
    static let goldDim = Color(hex: 0xA99868)
    /// Locked category dashed border.
    static let goldLockedBorder = Color(hex: 0x4A4026)

    // MARK: Success
    static let success = Color(hex: 0x5BD69B)
    static let successBackground = Color(hex: 0x133227)
    /// Text on a solved (green) tile or slot.
    static let onSuccess = Color(hex: 0x0B2016)

    // MARK: Share card (light card rendered for sharing, Daily screen)
    enum Share {
        static let background = Color(hex: 0xF2F5F8)
        static let text = Color(hex: 0x0E1621)
        static let textMuted = Color(hex: 0x4A5A6E)
        static let ember = Color(hex: 0xE0662F)
        static let solved = Color(hex: 0x2FAE72)
        static let hinted = Color(hex: 0x3AA3B5)
        static let empty = Color(hex: 0xD8DEE6)
    }

    // MARK: Confetti (Game over)
    static let confetti: [Color] = [ember, teal, gold, success, text]

    // MARK: Radii
    enum Radius {
        /// Letter tile (60 pt).
        static let tile: CGFloat = 16
        /// Small decorative tiles (paywall "BUY ONCE", 44 pt).
        static let tileSmall: CGFloat = 12
        /// Answer slot (34×44).
        static let slot: CGFloat = 10
        /// Primary/secondary 52 pt buttons.
        static let button: CGFloat = 16
        /// 56 pt buttons (Game controls, Game over, Start).
        static let buttonLarge: CGFloat = 18
        /// 64 pt paywall buy button.
        static let buttonHuge: CGFloat = 20
        /// Standard card / quick-play tile / settings group.
        static let card: CGFloat = 20
        /// Premium card, small stat card.
        static let cardLarge: CGFloat = 24
        /// Hero card, share card.
        static let cardHero: CGFloat = 28
        /// Category tile, segmented picker track, archive row.
        static let row: CGFloat = 16
        /// Segmented picker selected segment.
        static let segment: CGFloat = 12
        /// Bottom sheet top corners.
        static let sheet: CGFloat = 32
    }

    // MARK: Spacing
    enum Space {
        /// Horizontal screen padding on tab screens (Home, Daily, Words, Me, Categories).
        static let screen: CGFloat = 20
        /// Horizontal screen padding on focused screens (Game, Game over, Paywall, sheets).
        static let screenFocused: CGFloat = 24
        /// Gap between grid cells of cards.
        static let gridGap: CGFloat = 10
        /// Gap between letter tiles.
        static let tileGap: CGFloat = 8
        /// Gap between answer slots.
        static let slotGap: CGFloat = 6
    }

    // MARK: Sizes
    enum Size {
        static let minTouch: CGFloat = 44
        static let iconButton: CGFloat = 44
        static let button: CGFloat = 52
        static let buttonLarge: CGFloat = 56
        static let tabBarHeight: CGFloat = 83
        static let tile: CGFloat = 60
        static let slotWidth: CGFloat = 34
        static let slotHeight: CGFloat = 44
        static let settingsRow: CGFloat = 48
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(uiColor: UIColor(hex: hex))
    }

    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { traits in
            UIColor(hex: traits.userInterfaceStyle == .dark ? dark : light)
        })
    }
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: 1)
    }
}
