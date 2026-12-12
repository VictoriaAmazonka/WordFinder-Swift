import SwiftUI
import UIKit

/// Colors from the MAUI `Colors.xaml`.
extension Color {
    static let wfPrimary = Color(hex: 0x5C97AE)
    static let wfAccent = Color(hex: 0xF1A176)
    static let wfAccentStrong = Color(hex: 0xED8952)
    static let wfText = Color(light: 0x385E6E, dark: 0xFFFFFF)
    static let wfCard = Color(light: 0xFFFFFF, dark: 0x222222)
    static let wfBackground = Color(light: 0xFCF9F1, dark: 0x222222)

    init(hex: UInt32) {
        self.init(uiColor: UIColor(hex: hex))
    }

    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { traits in
            UIColor(hex: traits.userInterfaceStyle == .dark ? dark : light)
        })
    }
}

private extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: 1)
    }
}

/// The illustrated background used on every screen.
struct ScreenBackground: View {
    var body: some View {
        // The image sits in an overlay so its fill size never widens the screen's layout.
        Color.wfBackground
            .overlay {
                Image("Background")
                    .resizable()
                    .scaledToFill()
            }
            .clipped()
            .ignoresSafeArea()
    }
}

/// Wide rounded button (MAUI `MenuButtonStyle`).
struct MenuButtonStyle: ButtonStyle {
    var color: Color = .wfPrimary
    var width: CGFloat? = 220

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 17, weight: .medium))
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(width: width)
            .frame(minHeight: 44)
            .background(color, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .opacity(configuration.isPressed ? 0.8 : 1)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == MenuButtonStyle {
    static var menu: MenuButtonStyle { MenuButtonStyle() }
    static var menuAccent: MenuButtonStyle { MenuButtonStyle(color: .wfAccent) }
}

/// Top-left back chevron used on every pushed screen.
struct BackButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "chevron.left")
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(Color.wfPrimary)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(L10n.back)
    }
}

extension View {
    func headline() -> some View {
        font(.system(size: 32)).foregroundStyle(Color.wfText).multilineTextAlignment(.center)
    }

    func normalLabel() -> some View {
        font(.system(size: 18)).foregroundStyle(Color.wfText)
    }

    /// Centered card over a dimmed screen, like the MAUI popups.
    func popup<Content: View>(isPresented: Bool, onDismiss: (() -> Void)? = nil, @ViewBuilder content: () -> Content) -> some View {
        overlay {
            if isPresented {
                ZStack {
                    Color.black.opacity(0.35)
                        .ignoresSafeArea()
                        .onTapGesture { onDismiss?() }
                    content()
                        .padding(24)
                        .frame(maxWidth: 360)
                        .background(Color.wfCard, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .shadow(color: .black.opacity(0.15), radius: 16, y: 6)
                        .padding(24)
                        .transition(.scale(scale: 0.9).combined(with: .opacity))
                }
                .accessibilityAddTraits(.isModal)
            }
        }
        .animation(.spring(duration: 0.25), value: isPresented)
    }
}
