import SwiftUI

/// Three-page tutorial shown before the first game. Port of `HowToPlayPopup`.
/// Content only: the presenter supplies the card (surface, radius 24, padding 24).
struct HowToPlayView: View {
    let onClose: () -> Void
    @State private var page = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
            VStack(spacing: 16) {
                Text(current.title)
                    .textStyle(.title)
                    .foregroundStyle(Ink.text)
                    .accessibilityAddTraits(.isHeader)
                Text(current.text)
                    .textStyle(.body)
                    .foregroundStyle(Ink.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Image(current.image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: 220)
                    .clipShape(RoundedRectangle(cornerRadius: Ink.Radius.tile, style: .continuous))
                    .accessibilityHidden(true)
            }
            .multilineTextAlignment(.center)
            .id(page)
            .transition(.opacity)

            pageDots

            if page < pages.count - 1 {
                Button(L10n.next) {
                    withWFAnimation(Motion.fade, reduceMotion: reduceMotion) { page += 1 }
                }
                .buttonStyle(.secondary)
            } else {
                Button(L10n.play, action: onClose)
                    .buttonStyle(.primary(systemImage: "play.fill"))
            }
        }
    }

    private var pageDots: some View {
        HStack(spacing: 6) {
            ForEach(pages.indices, id: \.self) { index in
                Capsule()
                    .fill(index == page ? Ink.ember : Ink.track)
                    .frame(width: index == page ? 20 : 8, height: 8)
            }
        }
        .accessibilityElement()
        .accessibilityValue(Text(verbatim: "\(page + 1) / \(pages.count)"))
    }
}
