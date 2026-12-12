import SwiftUI

/// The Premium offer shown at the bottom of Settings, Best score and Game over.
/// Now shows the price and opens the full paywall.
struct PremiumCard: View {
    let message: String
    let source: PaywallSource

    @Environment(AppModel.self) private var app
    @State private var isShowingPaywall = false

    var body: some View {
        let store = app.store
        VStack(spacing: 16) {
            Text(message)
                .normalLabel()
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            Button(store.displayPrice.map(L10n.unlockPremium(price:)) ?? L10n.unlockPremium) {
                app.feedback.tap()
                isShowingPaywall = true
            }
            .buttonStyle(MenuButtonStyle(color: .wfAccent, width: nil))

            RestoreButton()
        }
        .padding(20)
        .frame(maxWidth: 500)
        .background(Color.wfCard, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .sheet(isPresented: $isShowingPaywall) {
            PaywallView(source: source)
        }
    }
}

/// "Restore purchase" link with its result underneath.
struct RestoreButton: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let store = app.store
        VStack(spacing: 6) {
            Button {
                app.feedback.tap()
                Task { await store.restore() }
            } label: {
                Text(L10n.restorePurchase)
                    .underline()
                    .normalLabel()
            }
            .disabled(store.isWorking)

            if let message = StatusMessage(store.status) {
                Text(message.text)
                    .font(.footnote)
                    .foregroundStyle(message.isError ? Color.wfAccentStrong : Color.wfText)
                    .multilineTextAlignment(.center)
            }
        }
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
