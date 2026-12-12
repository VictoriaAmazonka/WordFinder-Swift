import SwiftUI

/// Height and corner radius of a filled button (mockup metrics).
enum ButtonSize: Sendable {
    /// 52 pt, radius 16 (Home hero "Play today's challenge", sheet buttons, Daily "Share result").
    case regular
    /// 54 pt, radius 16 (Premium button inside the out-of-hints card).
    case medium
    /// 56 pt, radius 18 (Game controls, Game over buttons, Categories "Start").
    case large
    /// 64 pt, radius 20 (Paywall buy button; label can be two lines).
    case huge

    var height: CGFloat {
        switch self {
        case .regular: 52
        case .medium: 54
        case .large: 56
        case .huge: 64
        }
    }

    var radius: CGFloat {
        switch self {
        case .regular, .medium: Ink.Radius.button
        case .large: Ink.Radius.buttonLarge
        case .huge: Ink.Radius.buttonHuge
        }
    }
}

/// Shared body of all filled/outlined button styles.
private struct FilledButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let fill: Color
    let foreground: Color
    var border: Color? = nil
    var borderWidth: CGFloat = 0
    let size: ButtonSize
    let textStyle: TypeStyle
    let systemImage: String?
    var trailingSystemImage: String? = nil
    var iconSize: CGFloat = 18
    var fullWidth = true

    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size.radius, style: .continuous)
        HStack(spacing: 8) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: iconSize, weight: .bold))
                    .accessibilityHidden(true)
            }
            configuration.label
                .textStyle(textStyle)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
            if let trailingSystemImage {
                Image(systemName: trailingSystemImage)
                    .font(.system(size: iconSize, weight: .bold))
                    .accessibilityHidden(true)
            }
        }
        .foregroundStyle(foreground)
        .padding(.horizontal, 16)
        .frame(maxWidth: fullWidth ? .infinity : nil)
        .frame(minHeight: size.height)
        .background(fill, in: shape)
        .overlay {
            if let border {
                shape.strokeBorder(border, lineWidth: borderWidth)
            }
        }
        .contentShape(shape)
        .opacity(isEnabled ? 1 : 0.4)
        .modifier(PressFeedback(isPressed: configuration.isPressed))
    }
}

/// Ember primary action: 52 pt, radius 16, Manrope 17/800 on-ember text, optional leading SF Symbol.
struct PrimaryButtonStyle: ButtonStyle {
    var systemImage: String? = nil
    var size: ButtonSize = .regular
    var textStyle: TypeStyle = .buttonLarge
    var fullWidth = true

    func makeBody(configuration: Configuration) -> some View {
        FilledButtonBody(configuration: configuration, fill: Ink.ember, foreground: Ink.onEmber,
                         size: size, textStyle: textStyle, systemImage: systemImage, fullWidth: fullWidth)
    }
}

/// Gold Premium action (Premium only): 54 pt, radius 16, 17/800 on-gold text. Use `.huge` (64 pt) on the paywall.
struct PremiumButtonStyle: ButtonStyle {
    var systemImage: String? = nil
    var size: ButtonSize = .medium
    var textStyle: TypeStyle = .buttonLarge
    var fullWidth = true

    func makeBody(configuration: Configuration) -> some View {
        FilledButtonBody(configuration: configuration, fill: Ink.gold, foreground: Ink.onGold,
                         size: size, textStyle: textStyle, systemImage: systemImage, fullWidth: fullWidth)
    }
}

/// Neutral surface button. In a sheet: `surfaceRaised`, 52 pt, 15/700 ("Watch a short video").
/// On a screen: `fill: Ink.surface, size: .large, textStyle: .button` ("Share" on Game over).
struct SecondaryButtonStyle: ButtonStyle {
    var systemImage: String? = nil
    var size: ButtonSize = .regular
    var fill: Color = Ink.surfaceRaised
    var textStyle: TypeStyle = .buttonSmall
    var fullWidth = true

    func makeBody(configuration: Configuration) -> some View {
        FilledButtonBody(configuration: configuration, fill: fill, foreground: Ink.text,
                         size: size, textStyle: textStyle, systemImage: systemImage, fullWidth: fullWidth)
    }
}

/// Outlined button: 2 pt `borderStrong` outline, 56 pt, radius 18, 16/800 ("Skip" on Game; icon trails).
struct OutlineButtonStyle: ButtonStyle {
    var trailingSystemImage: String? = nil
    var size: ButtonSize = .large
    var textStyle: TypeStyle = .button
    var fullWidth = true

    func makeBody(configuration: Configuration) -> some View {
        FilledButtonBody(configuration: configuration, fill: .clear, foreground: Ink.text,
                         border: Ink.borderStrong, borderWidth: 2,
                         size: size, textStyle: textStyle, systemImage: nil,
                         trailingSystemImage: trailingSystemImage, fullWidth: fullWidth)
    }
}

/// Teal help button (hints only): teal on `tealBackground`, 56 pt, radius 18, 16/800 ("Hint").
/// Put a `Chip(…, style: .count)` in the label for the remaining-hints badge.
struct HintButtonStyle: ButtonStyle {
    var systemImage: String? = "lightbulb"
    var size: ButtonSize = .large
    var fullWidth = true

    func makeBody(configuration: Configuration) -> some View {
        FilledButtonBody(configuration: configuration, fill: Ink.tealBackground, foreground: Ink.teal,
                         size: size, textStyle: .button, systemImage: systemImage, iconSize: 20, fullWidth: fullWidth)
    }
}

/// Text-only button with a 44 pt touch target ("Keep trying without a hint", "Restore purchase").
/// Default: muted 15/700. Pass `color: Ink.teal` for a teal link.
struct GhostButtonStyle: ButtonStyle {
    var color: Color = Ink.textMuted
    var textStyle: TypeStyle = .buttonSmall
    var fullWidth = true

    func makeBody(configuration: Configuration) -> some View {
        GhostBody(configuration: configuration, color: color, textStyle: textStyle, fullWidth: fullWidth)
    }

    private struct GhostBody: View {
        let configuration: ButtonStyleConfiguration
        let color: Color
        let textStyle: TypeStyle
        let fullWidth: Bool
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .textStyle(textStyle)
                .foregroundStyle(color)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 10)
                .frame(maxWidth: fullWidth ? .infinity : nil)
                .frame(minHeight: Ink.Size.minTouch)
                .contentShape(Rectangle())
                .opacity(isEnabled ? (configuration.isPressed ? 0.6 : 1) : 0.4)
        }
    }
}

/// Inline teal link (e.g. "Categories & difficulty" in a section header): 14/700, no padding,
/// lighter teal while pressed. Keep a 44 pt tap area with surrounding layout.
struct TextLinkButtonStyle: ButtonStyle {
    var color: Color = Ink.teal
    var pressedColor: Color = Ink.tealPressed
    var textStyle: TypeStyle = .calloutStrong

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .textStyle(textStyle)
            .foregroundStyle(configuration.isPressed ? pressedColor : color)
            .frame(minHeight: Ink.Size.minTouch)
            .contentShape(Rectangle())
    }
}

extension ButtonStyle where Self == PrimaryButtonStyle {
    static var primary: PrimaryButtonStyle { PrimaryButtonStyle() }
    static func primary(systemImage: String? = nil, size: ButtonSize = .regular) -> PrimaryButtonStyle {
        PrimaryButtonStyle(systemImage: systemImage, size: size)
    }
}

extension ButtonStyle where Self == PremiumButtonStyle {
    static var premium: PremiumButtonStyle { PremiumButtonStyle() }
    static func premium(systemImage: String? = nil, size: ButtonSize = .medium) -> PremiumButtonStyle {
        PremiumButtonStyle(systemImage: systemImage, size: size)
    }
}

extension ButtonStyle where Self == SecondaryButtonStyle {
    static var secondary: SecondaryButtonStyle { SecondaryButtonStyle() }
    static func secondary(systemImage: String? = nil, size: ButtonSize = .regular, fill: Color = Ink.surfaceRaised) -> SecondaryButtonStyle {
        SecondaryButtonStyle(systemImage: systemImage, size: size, fill: fill, textStyle: size == .regular ? .buttonSmall : .button)
    }
}

extension ButtonStyle where Self == OutlineButtonStyle {
    static var outline: OutlineButtonStyle { OutlineButtonStyle() }
    static func outline(trailingSystemImage: String?) -> OutlineButtonStyle {
        OutlineButtonStyle(trailingSystemImage: trailingSystemImage)
    }
}

extension ButtonStyle where Self == HintButtonStyle {
    static var hint: HintButtonStyle { HintButtonStyle() }
}

extension ButtonStyle where Self == GhostButtonStyle {
    static var ghost: GhostButtonStyle { GhostButtonStyle() }
}

extension ButtonStyle where Self == TextLinkButtonStyle {
    static var textLink: TextLinkButtonStyle { TextLinkButtonStyle() }
}

/// Round (or rounded-square) surface icon button: 44 pt circle, `surface` fill, SF Symbol in `textSecondary`.
/// Use `shape: .rounded(18), size: 56, iconSize: 22` for the Game "Clear" button.
struct IconCircleButton: View {
    enum IconShape: Sendable, Equatable {
        case circle
        case rounded(CGFloat)
    }

    let systemImage: String
    let accessibilityLabel: String
    var size: CGFloat = Ink.Size.iconButton
    var iconSize: CGFloat = 20
    var iconWeight: Font.Weight = .semibold
    var tint: Color = Ink.textSecondary
    var fill: Color = Ink.surface
    var shape: IconShape = .circle
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: iconSize, weight: iconWeight))
                .foregroundStyle(tint)
                .frame(width: size, height: size)
                .background(fill, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        }
        .buttonStyle(PressScaleButtonStyle())
        .accessibilityLabel(Text(accessibilityLabel))
    }

    private var radius: CGFloat {
        switch shape {
        case .circle: size / 2
        case .rounded(let r): r
        }
    }
}

/// Plain button style that only adds the shared press feedback (scale 0.97, Reduce Motion aware).
struct PressScaleButtonStyle: ButtonStyle {
    var scale: CGFloat = 0.97

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.modifier(PressFeedback(isPressed: configuration.isPressed, scale: scale))
    }
}

extension ButtonStyle where Self == PressScaleButtonStyle {
    static var pressScale: PressScaleButtonStyle { PressScaleButtonStyle() }
}
