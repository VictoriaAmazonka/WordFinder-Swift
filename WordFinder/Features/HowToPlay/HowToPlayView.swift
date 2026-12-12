import SwiftUI

/// Three-page tutorial shown before the first game. Port of `HowToPlayPopup`.
struct HowToPlayView: View {
    let onClose: () -> Void
    @State private var page = 0

    private var pages: [(title: String, text: String, image: String)] {
        [
            (L10n.howToPlay, L10n.howToPlay1, "HowToTap"),
            (L10n.getAHint, L10n.howToPlay2, "HowToHint"),
            (L10n.skipTheWord, L10n.howToPlay3, "HowToNext"),
        ]
    }

    var body: some View {
        let current = pages[page]
        VStack(spacing: 16) {
            Text(current.title)
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(Color.wfText)
            Text(current.text)
                .normalLabel()
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Image(current.image)
                .resizable()
                .scaledToFit()
                .frame(maxHeight: 220)
                .accessibilityHidden(true)
            if page < pages.count - 1 {
                Button(L10n.next) {
                    withAnimation { page += 1 }
                }
                .buttonStyle(.menu)
            } else {
                Button(L10n.play, action: onClose)
                    .buttonStyle(.menuAccent)
            }
        }
        .id(page)
        .transition(.opacity)
    }
}
