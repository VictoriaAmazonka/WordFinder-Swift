import SwiftUI

/// Bottom sheet chrome from the out-of-hints mockup: `surface` background, top radius 32,
/// custom grabber (40×5, radius 3, `borderStrong`, 12 pt from the top, 22 pt above content),
/// horizontal padding 24, height fitted to the content. The system dims the screen behind it.
extension View {
    func wfSheet<SheetContent: View>(isPresented: Binding<Bool>,
                                     onDismiss: (() -> Void)? = nil,
                                     @ViewBuilder content: @escaping () -> SheetContent) -> some View {
        sheet(isPresented: isPresented, onDismiss: onDismiss) {
            BottomSheetContainer(content: content)
        }
    }

    func wfSheet<Item: Identifiable, SheetContent: View>(item: Binding<Item?>,
                                                         onDismiss: (() -> Void)? = nil,
                                                         @ViewBuilder content: @escaping (Item) -> SheetContent) -> some View {
        sheet(item: item, onDismiss: onDismiss) { item in
            BottomSheetContainer { content(item) }
        }
    }
}

/// Sheet body with grabber, padding and fitted detent. Usable directly inside a custom `.sheet`.
struct BottomSheetContainer<Content: View>: View {
    @ViewBuilder var content: () -> Content
    @State private var contentHeight: CGFloat = 400
    @State private var bottomInset: CGFloat = 0

    var body: some View {
        VStack(spacing: 0) {
            Capsule()
                .fill(Ink.borderStrong)
                .frame(width: 40, height: 5)
                .padding(.top, 12)
                .padding(.bottom, 22)
                .accessibilityHidden(true)
            content()
        }
        .padding(.horizontal, Ink.Space.screenFocused)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity)
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.height
        } action: { newHeight in
            contentHeight = newHeight
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.safeAreaInsets.bottom
        } action: { inset in
            bottomInset = inset
        }
        .foregroundStyle(Ink.text)
        .presentationDetents([.height(contentHeight)])
        .fittedFormSheet()
        .presentationDragIndicator(.hidden)
        .presentationCornerRadius(Ink.Radius.sheet)
        .presentationBackground(Ink.surface)
    }
}

private extension View {
    /// iPad shows sheets as centered forms, which ignore detents: this fits the form to the content's height.
    @ViewBuilder
    func fittedFormSheet() -> some View {
        if #available(iOS 18, *) {
            presentationSizing(.form.fitted(horizontal: false, vertical: true))
        } else {
            self
        }
    }
}
