import SwiftUI

/// Full paywall: benefits, localized price, restore. Replaces the MAUI inline "Buy premium version" block.
struct PaywallView: View {
    let source: PaywallSource

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var proWords = 0

    var body: some View {
        let store = app.store
        ZStack {
            ScreenBackground()
            ScrollView {
                VStack(spacing: 24) {
                    hero
                        .padding(.top, 40)

                    VStack(spacing: 8) {
                        Text(L10n.paywallTitle)
                            .font(.system(size: 28, weight: .bold))
                            .foregroundStyle(Color.wfText)
                        Text(L10n.paywallSubtitle)
                            .font(.system(size: 18))
                            .foregroundStyle(Color.wfText.opacity(0.85))
                    }
                    .multilineTextAlignment(.center)

                    VStack(alignment: .leading, spacing: 14) {
                        if proWords > 0 { benefit(L10n.paywallBenefitWords(proWords)) }
                        benefit(L10n.paywallBenefitHints)
                        benefit(L10n.paywallBenefitFuture)
                        benefit(L10n.paywallBenefitOnce)
                        benefit(L10n.paywallBenefitFamily)
                    }
                    .padding(20)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.wfCard, in: RoundedRectangle(cornerRadius: 20, style: .continuous))

                    VStack(spacing: 12) {
                        if store.isPro {
                            Label(L10n.premiumActive, systemImage: "checkmark.seal.fill")
                                .font(.system(size: 18, weight: .medium))
                                .foregroundStyle(Color.wfPrimary)
                        } else {
                            Button {
                                app.feedback.tap()
                                Task { await store.purchase(source: source) }
                            } label: {
                                ZStack {
                                    Text(store.displayPrice.map(L10n.buy(price:)) ?? L10n.buyPremium)
                                        .opacity(store.isWorking ? 0 : 1)
                                    if store.isWorking { ProgressView().tint(.white) }
                                }
                                .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(MenuButtonStyle(color: .wfAccentStrong, width: nil))
                            .disabled(store.isWorking)

                            if store.product == nil, !store.isWorking {
                                Text(L10n.priceUnavailable)
                                    .font(.footnote)
                                    .foregroundStyle(Color.wfText.opacity(0.7))
                            }
                            RestoreButton()
                        }
                    }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 32)
                .frame(maxWidth: 500)
                .frame(maxWidth: .infinity)
            }
        }
        .overlay(alignment: .topTrailing) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 28))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(Color.wfPrimary)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel(L10n.close)
            .padding(12)
        }
        .task {
            app.analytics.track(.paywallShown(source: source))
            proWords = app.repository?.countProWords() ?? 0
            app.store.clearStatus()
            await app.store.loadProduct()
        }
        .onChange(of: store.isPro) { _, isPro in
            guard isPro else { return }
            app.feedback.success()
            Task {
                try? await Task.sleep(for: .seconds(1.2))
                dismiss()
            }
        }
    }

    private var hero: some View {
        HStack(spacing: 8) {
            ForEach(Array(["W", "O", "R", "D"].enumerated()), id: \.offset) { index, letter in
                TileFace(letter: letter, isChecked: index.isMultiple(of: 2), size: 56)
                    .rotationEffect(.degrees(index.isMultiple(of: 2) ? -4 : 4))
            }
        }
        .accessibilityHidden(true)
    }

    private func benefit(_ text: String) -> some View {
        Label {
            Text(text)
                .font(.system(size: 17))
                .foregroundStyle(Color.wfText)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(Color.wfAccentStrong)
        }
    }
}
