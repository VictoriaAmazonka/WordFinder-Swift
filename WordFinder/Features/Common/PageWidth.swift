import SwiftUI

extension Ink {
    /// Widest content on iPad and in large windows; narrower screens use their full width.
    enum Width {
        /// Tab pages, Categories and the tab bar's items, with their side padding.
        static let page: CGFloat = 680
        /// Game over confetti: stays around the score.
        static let confetti: CGFloat = 560
    }
}

extension View {
    /// Keeps a page readable on wide screens: at most `Ink.Width.page`, centered. Put it on the content of a
    /// `ScrollView`, so the whole width still scrolls.
    func pageWidth() -> some View {
        frame(maxWidth: Ink.Width.page)
            .frame(maxWidth: .infinity)
    }

    /// Moves a header past the window buttons that iPadOS 26 draws in the top corner of a resized window. `maxWidth`
    /// and `padding` are those of the centered column the header starts in. No change on iPhone and in full screen.
    func avoidsWindowControls(maxWidth: CGFloat = Ink.Width.page, padding: CGFloat = Ink.Space.screen) -> some View {
        modifier(WindowControlsAvoidance(maxWidth: maxWidth, padding: padding))
    }

    /// Measures the window for `avoidsWindowControls`. Once, at the root of the app.
    func readsWindowControls() -> some View {
        modifier(WindowControlsReader())
    }
}

/// The window's width and how far its buttons reach in from the leading edge (0 without buttons).
nonisolated struct WindowControls: Equatable {
    var windowWidth: CGFloat = 0
    var reach: CGFloat = 0

    /// How far a header must move when its column is at most `maxWidth` wide, centered, with `padding` inside.
    func offset(maxWidth: CGFloat, padding: CGFloat) -> CGFloat {
        guard reach > 0 else { return 0 }
        return max(0, reach - max(0, windowWidth - maxWidth) / 2 - padding)
    }
}

extension EnvironmentValues {
    @Entry var windowControls = WindowControls()
}

private struct WindowControlsAvoidance: ViewModifier {
    let maxWidth: CGFloat
    let padding: CGFloat
    @Environment(\.windowControls) private var controls

    func body(content: Content) -> some View {
        content.padding(.leading, controls.offset(maxWidth: maxWidth, padding: padding))
    }
}

private struct WindowControlsReader: ViewModifier {
    @State private var controls = WindowControls()

    func body(content: Content) -> some View {
        content
            .environment(\.windowControls, controls)
            .onGeometryChange(for: WindowControls.self) { proxy in
                guard #available(iOS 26, *) else { return WindowControls() }
                return WindowControls(windowWidth: proxy.size.width, reach: proxy.containerCornerInsets.topLeading.width)
            } action: { controls = $0 }
    }
}
