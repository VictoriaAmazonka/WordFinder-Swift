import SwiftUI

/// Short explainer before the App Tracking Transparency prompt (Phase 8), shown once to free players when they
/// leave Game over after their 2nd game. One button only: it always leads to the system prompt (closing the
/// sheet does too), so it never stands in for the system's own choice.
struct TrackingExplainerSheet: View {
    let onContinue: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Image(systemName: "hand.raised")
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(Ink.textSecondary)
                .frame(width: 56, height: 56)
                .background(Ink.surfaceRaised, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .accessibilityHidden(true)

            Text(L10n.adsTrackingTitle)
                .textStyle(.title)
                .foregroundStyle(Ink.text)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .padding(.top, 16)
            Text(L10n.adsTrackingBody)
                .textStyle(.callout)
                .foregroundStyle(Ink.textMuted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)

            HStack(spacing: 8) {
                Image(systemName: "crown.fill")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Ink.gold)
                    .accessibilityHidden(true)
                Text(L10n.adsTrackingPremium)
                    .textStyle(.footnoteRegular)
                    .foregroundStyle(Ink.goldMuted)
            }
            .padding(.top, 14)

            Button(L10n.adsTrackingContinue, action: onContinue)
                .buttonStyle(.primary)
                .padding(.top, 22)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, 8)
    }
}
