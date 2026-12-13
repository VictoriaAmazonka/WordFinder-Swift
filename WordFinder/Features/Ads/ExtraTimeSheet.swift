import SwiftUI

/// "+30 s" offer (Phase 8), shown in `.wfSheet` when a timed game runs out of time within 10 words of the
/// player's best and a rewarded ad is loaded. Built like the Out-of-hints sheet (icon tile, title, subtitle),
/// with the video as the primary action. The game stays paused (`GameEngine.isAwaitingExtraTime`) until the
/// player watches (the reward callback adds the time) or closes the sheet (the game ends).
struct ExtraTimeSheet: View {
    let score: Int
    let best: Int
    /// The rewarded video's reward callback: add the time. Called only from the SDK callback.
    let onExtraTime: () -> Void
    /// Close the sheet (after the video, or to see the results).
    let onClose: () -> Void

    @Environment(AppModel.self) private var app
    @State private var isWatching = false

    var body: some View {
        VStack(spacing: 0) {
            header
            Button {
                app.feedback.tap()
                isWatching = true
                app.ads.showRewarded(.extraTime, onReward: onExtraTime) { _ in
                    isWatching = false
                    onClose()
                }
            } label: {
                Text(L10n.adsExtraTimeWatch(AdPolicy.extraTimeSeconds))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .buttonStyle(.primary(systemImage: "play.rectangle"))
            .disabled(isWatching)
            .padding(.top, 22)

            Text(L10n.adsExtraTimeNote)
                .textStyle(.footnoteRegular)
                .foregroundStyle(Ink.textSubtle)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
                .padding(.top, 10)

            Button(L10n.adsExtraTimeSeeResults) {
                app.feedback.tap()
                onClose()
            }
            .buttonStyle(SheetTextButtonStyle())
            .disabled(isWatching)
            .padding(.top, 6)
        }
        .padding(.bottom, 4)
        .onAppear { app.ads.offerShown(.rewarded, .extraTime) }
    }

    private var header: some View {
        HStack(spacing: 14) {
            Image(systemName: "timer")
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(Ink.ember)
                .frame(width: 56, height: 56)
                .background(Ink.emberBackground, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.adsExtraTimeTitle)
                    .textStyle(.title)
                    .foregroundStyle(Ink.text)
                    .accessibilityAddTraits(.isHeader)
                Text(score >= best ? L10n.adsExtraTimeTied(best: best) : L10n.adsExtraTimeBehind(best: best, score: score))
                    .textStyle(TypeStyle(family: .manrope, size: 14, weight: .medium, relativeTo: .callout))
                    .foregroundStyle(Ink.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }
}
