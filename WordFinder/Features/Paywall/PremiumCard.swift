import SwiftUI

/// The Premium offer card (gold card tokens, like the out-of-hints Premium card in the mockups):
/// crown overline, message, gold "Unlock Premium · price" button, single-payment note, restore.
/// Opens the full paywall.
struct PremiumCard: View {
    let message: String
    let source: PaywallSource

    @Environment(AppModel.self) private var app
    @State private var isShowingPaywall = false

    var body: some View {
        let store = app.store
        VStack(alignment: .leading, spacing: 0) {
            Label {
                Text(L10n.paywallTitle)
            } icon: {
                Image(systemName: "crown.fill")
                    .font(.system(size: 14, weight: .bold))
            }
            .labelStyle(PremiumOverlineLabelStyle())
            .textStyle(TypeStyle(family: .manrope, size: 12, weight: .heavy, tracking: 1.3, uppercase: true, relativeTo: .caption1))
            .foregroundStyle(Ink.gold)
            .accessibilityAddTraits(.isHeader)

            Text(message)
                .textStyle(.body)
                .foregroundStyle(Ink.text)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 14)
                .padding(.bottom, 16)

            Button(store.displayPrice.map(L10n.unlockPremium(price:)) ?? L10n.unlockPremium) {
                app.feedback.tap()
                isShowingPaywall = true
            }
            .buttonStyle(.premium)

            Text(L10n.paywallCardNote)
                .textStyle(.footnoteRegular)
                .foregroundStyle(Ink.goldMuted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.top, 10)

            RestoreButton()
                .padding(.top, 2)
        }
        .padding(18)
        .frame(maxWidth: 500)
        .cardBackground(.premium)
        .sheet(isPresented: $isShowingPaywall) {
            PaywallView(source: source)
        }
    }
}

/// Icon and title side by side with an 8 pt gap.
private struct PremiumOverlineLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 8) {
            configuration.icon
            configuration.title
        }
    }
}

/// "Restore purchase" text button with its result underneath.
struct RestoreButton: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let store = app.store
        VStack(spacing: 2) {
            Button(L10n.restorePurchase) {
                app.feedback.tap()
                Task { await store.restore() }
            }
            .buttonStyle(GhostButtonStyle(color: Ink.textMuted, textStyle: .calloutStrong))
            .disabled(store.isWorking)

            if let message = StatusMessage(store.status) {
                Text(message.text)
                    .textStyle(.footnote)
                    .foregroundStyle(message.isError ? Ink.emberSoft : Ink.textSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

struct StatusMessage {
    let text: String
    let isError: Bool

    init?(_ status: StoreService.Status) {
        switch status {
        case .idle, .loading, .purchasing: return nil
        case .pending: (text, isError) = (L10n.purchasePending, false)
        case .succeeded: (text, isError) = (L10n.purchaseThanks, false)
        case .restored: (text, isError) = (L10n.restoreSuccess, false)
        case .nothingToRestore: (text, isError) = (L10n.restoreNotFound, true)
        case .failed(let reason): (text, isError) = (L10n.purchaseFailed(reason), true)
        }
    }
}
