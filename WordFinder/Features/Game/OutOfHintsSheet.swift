import SwiftUI

/// Out-of-hints sheet (OutOfHints.dc.html), shown inside `.wfSheet` (the container draws the
/// grabber, `surface` background, top radius and side padding). GameView presents it when the free
/// daily hints are used up and logs `paywall_shown`; this view only offers Premium or "keep trying".
/// The "Watch a short video for +1 hint" button stays hidden until rewarded ads ship (Phase 8).
struct OutOfHintsSheet: View {
    /// Close the sheet and keep playing without a hint (also called after a successful purchase).
    let onKeepTrying: () -> Void

    @Environment(AppModel.self) private var app

    @State private var totalWords: Int?

    var body: some View {
        let store = app.store
        VStack(spacing: 0) {
            header
            premiumCard(store)
                .padding(.top, 22)
            Button(L10n.outOfHintsKeepTrying) {
                app.feedback.tap()
                onKeepTrying()
            }
            .buttonStyle(KeepTryingButtonStyle())
            .padding(.top, 10)
        }
        .padding(.bottom, 4)
        .task {
            store.clearStatus()
            totalWords = app.repository?.countWords(includePro: true)
            await store.loadProduct()
        }
        .onChange(of: store.isPro) { _, isPro in
            // Purchase finished here or later (Ask to Buy approved): close and let the player use hints.
            if isPro { onKeepTrying() }
        }
    }

    // MARK: - Sections

    private var header: some View {
        HStack(spacing: 14) {
            Image(systemName: "lightbulb.slash")
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(Ink.teal)
                .frame(width: 56, height: 56)
                .background(Ink.tealBackground, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.outOfHintsTitle)
                    .textStyle(.title)
                    .foregroundStyle(Ink.text)
                    .accessibilityAddTraits(.isHeader)
                Text(L10n.outOfHintsSubtitle(HintPolicy.freeDailyLimit))
                    .textStyle(TypeStyle(family: .manrope, size: 14, weight: .medium, relativeTo: .callout))
                    .foregroundStyle(Ink.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }

    private func premiumCard(_ store: StoreService) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "crown.fill")
                    .font(.system(size: 14, weight: .bold))
                    .accessibilityHidden(true)
                Text(L10n.outOfHintsPremium)
                    .textStyle(TypeStyle(family: .manrope, size: 12, weight: .heavy, tracking: 1.3, uppercase: true, relativeTo: .caption1))
            }
            .foregroundStyle(Ink.gold)
            .accessibilityAddTraits(.isHeader)

            VStack(alignment: .leading, spacing: 10) {
                benefit(L10n.outOfHintsBenefitHints(perWord: HintPolicy.proPerWord))
                benefit(L10n.outOfHintsBenefitEasierClue, isSoon: true)
                benefit(wordsBenefit)
            }
            .padding(.top, 14)
            .padding(.bottom, 16)

            Button {
                app.feedback.tap()
                Task { await store.purchase(source: .outOfHints) }
            } label: {
                if store.isWorking {
                    ProgressView()
                        .tint(Ink.onGold)
                        .accessibilityLabel(L10n.outOfHintsPurchasing)
                } else if let price = store.displayPrice {
                    Text(L10n.outOfHintsUnlock(price: price))
                } else {
                    Text(L10n.outOfHintsUnlockNoPrice)
                }
            }
            .buttonStyle(.premium(size: .medium))
            .disabled(store.isWorking)

            statusNote(store)
        }
        .padding(CardStyle.premium.padding)
        .cardBackground(.premium)
    }

    private func benefit(_ text: String, isSoon: Bool = false) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark")
                .font(.system(size: 14, weight: .heavy))
                .foregroundStyle(Ink.gold)
                .frame(width: 18)
                .accessibilityHidden(true)
            Text(text)
                .textStyle(.body)
                .foregroundStyle(Ink.text)
                .fixedSize(horizontal: false, vertical: true)
            if isSoon {
                Chip(L10n.outOfHintsSoon, style: .action)
                    .accessibilityLabel(L10n.outOfHintsSoon)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var wordsBenefit: String {
        guard let totalWords, totalWords > 0 else { return L10n.outOfHintsBenefitAllWords }
        return L10n.outOfHintsBenefitWords(totalWords.formatted())
    }

    @ViewBuilder
    private func statusNote(_ store: StoreService) -> some View {
        let text: String = switch store.status {
        case .pending: L10n.outOfHintsPending
        case .failed(let message): message
        default: L10n.outOfHintsNote
        }
        Text(text)
            .textStyle(.footnoteRegular)
            .foregroundStyle(Ink.goldMuted)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
            .padding(.top, 10)
    }
}

/// Plain muted text button, 44 pt tall ("Keep trying without a hint").
private struct KeepTryingButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .textStyle(.buttonSmall)
            .foregroundStyle(Ink.textMuted)
            .frame(maxWidth: .infinity, minHeight: Ink.Size.minTouch)
            .contentShape(Rectangle())
            .modifier(PressFeedback(isPressed: configuration.isPressed))
    }
}
