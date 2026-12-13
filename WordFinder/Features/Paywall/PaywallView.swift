import SwiftUI

/// Full paywall (mockup `Paywall.dc.html`): gold "BUY ONCE" tiles, title, Free vs Premium table
/// with the app's real limits, localized price, buy / restore / terms / privacy.
/// One non-consumable purchase only: no subscriptions, no packs.
struct PaywallView: View {
    let source: PaywallSource

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    @State private var freeWords = 0
    @State private var totalWords = 0
    @State private var freeCategories = 0
    @State private var totalCategories = 0
    @State private var isLoadingPrice = true
    @State private var hasLoggedShown = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                PaywallTilesHeader()
                    .padding(.top, 4)

                title
                    .padding(.top, 20)

                Text(L10n.paywallLead)
                    .textStyle(TypeStyle(family: .manrope, size: 15, weight: .medium, lineSpacing: 1, relativeTo: .body))
                    .foregroundStyle(Ink.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 6)

                PaywallComparisonTable(rows: rows)
                    .padding(.top, 18)
            }
            .padding(.horizontal, Ink.Space.screenFocused)
            .padding(.bottom, 16)
            .frame(maxWidth: 500)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            footer
                .padding(.horizontal, Ink.Space.screenFocused)
                .frame(maxWidth: 500)
                .frame(maxWidth: .infinity)
                .background(Ink.background)
        }
        .background(Ink.background.ignoresSafeArea())
        .overlay(alignment: .topTrailing) {
            IconCircleButton(systemImage: "xmark", accessibilityLabel: L10n.close,
                             iconSize: 18, iconWeight: .bold) {
                dismiss()
            }
            .padding(.trailing, Ink.Space.screen)
            .padding(.top, 4)
        }
        .task {
            // Exactly one `paywall_shown` per presentation (`.task` can rerun if the view reappears).
            if !hasLoggedShown {
                hasLoggedShown = true
                app.analytics.track(.paywallShown(source: source))
                app.paywallTriggers.didShow(source)
            }
            if let repository = app.repository {
                freeWords = repository.countWords(includePro: false)
                totalWords = repository.countWords(includePro: true)
                freeCategories = repository.freeCategoryIds().count
                totalCategories = repository.categorySummaries(includePro: true).count
            }
            app.store.clearStatus()
            await app.store.loadProduct()
            isLoadingPrice = false
        }
        .onChange(of: app.store.isPro) { _, isPro in
            guard isPro else { return }
            app.feedback.success()
            Task {
                try? await Task.sleep(for: .seconds(1.2))
                dismiss()
            }
        }
    }

    // MARK: - Title

    private var title: some View {
        Text("\(Text(L10n.paywallTitleLine1))\n\(Text(L10n.paywallTitleLine2).foregroundStyle(Ink.gold))")
            .textStyle(.paywallTitle)
            .foregroundStyle(Ink.text)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }

    // MARK: - Table rows (true values only)

    /// Mockup order. Real values only: word counts from the database, hint limits from `HintPolicy`.
    /// Premium features of later phases keep their row (they are part of what the one payment buys)
    /// but show "Soon" instead of a checkmark until they ship.
    private var rows: [PaywallComparisonTable.Row] {
        var rows: [PaywallComparisonTable.Row] = []
        if totalWords > 0 {
            rows.append(.init(title: L10n.paywallRowWords,
                              free: .text(freeWords.formatted()),
                              premium: .strong(totalWords.formatted())))
        }
        rows.append(.init(title: L10n.paywallRowHints,
                          free: .text(L10n.paywallHintsPerDay(HintPolicy.freeDailyLimit)),
                          premium: .strong(L10n.paywallUnlimited)))
        rows.append(.init(title: L10n.paywallRowHintsPerWord,
                          free: .text(HintPolicy.freePerWord.formatted()),
                          premium: .strong(HintPolicy.proPerWord.formatted())))
        // Phase 5: category choice, Hard mode and other grid sizes.
        if totalCategories > 0 {
            rows.append(.init(title: L10n.paywallRowCategories,
                              free: .text(freeCategories.formatted()),
                              premium: .strong(L10n.categoriesPaywallAll(totalCategories))))
        }
        rows.append(.init(title: L10n.paywallRowHardModes, free: .none, premium: .check))
        // Phases 7 and 10.
        rows.append(.init(title: L10n.paywallRowDailyArchive, free: .none, premium: .soon))
        // True today and after ads arrive (Phase 8): Premium never sees or loads an ad.
        rows.append(.init(title: L10n.paywallRowNoAds, free: .none, premium: .check))
        // Single payment: everything added later is included at no extra cost.
        rows.append(.init(title: L10n.paywallRowFuture, free: .none, premium: .gold(L10n.paywallFutureIncluded)))
        return rows
    }

    // MARK: - Footer

    private var footer: some View {
        let store = app.store
        let priceUnavailable = store.product == nil && !isLoadingPrice && !store.isWorking
        return VStack(spacing: 0) {
            if store.isPro {
                Label(L10n.premiumActive, systemImage: "checkmark.seal.fill")
                    .textStyle(.buttonLarge)
                    .foregroundStyle(Ink.gold)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: ButtonSize.huge.height)
                    .cardBackground(.premiumBanner)
                    .padding(.top, 12)
            } else {
                Text(priceUnavailable ? L10n.priceUnavailable : L10n.paywallPriceNote)
                    .textStyle(.footnoteRegular)
                    .foregroundStyle(priceUnavailable ? Ink.textMuted : Ink.goldMuted)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 12)
                    .padding(.bottom, 12)

                Button {
                    app.feedback.tap()
                    Task { await store.purchase(source: source) }
                } label: {
                    buyLabel
                }
                .buttonStyle(PremiumButtonStyle(size: .huge, textStyle: .buttonHuge))
                .paywallShimmer(isActive: !store.isWorking, cornerRadius: ButtonSize.huge.radius)
                .disabled(store.isWorking)
            }

            links
                .padding(.top, 10)

            if let message = StatusMessage(store.status) {
                Text(message.text)
                    .textStyle(.footnote)
                    .foregroundStyle(message.isError ? Ink.emberSoft : Ink.goldMuted)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, 8)
            }
        }
    }

    private var buyLabel: some View {
        let store = app.store
        return ZStack {
            VStack(spacing: 0) {
                if let price = store.displayPrice {
                    Text(L10n.unlockPremium(price: price))
                } else if isLoadingPrice {
                    HStack(spacing: 8) {
                        Text(L10n.unlockPremium)
                        ProgressView()
                            .controlSize(.small)
                            .tint(Ink.onGold)
                            .accessibilityLabel(L10n.paywallLoadingPrice)
                    }
                } else {
                    Text(L10n.unlockPremium)
                }
                Text(L10n.paywallBuySubtitle)
                    .textStyle(.captionStrong)
                    .opacity(0.75)
            }
            .opacity(store.isWorking ? 0 : 1)

            if store.isWorking {
                ProgressView().tint(Ink.onGold)
            }
        }
    }

    private var links: some View {
        let store = app.store
        let style = GhostButtonStyle(color: Ink.textSecondary, textStyle: .footnote, fullWidth: false)
        return HStack(spacing: 4) {
            Button(L10n.restorePurchase) {
                app.feedback.tap()
                Task { await store.restore() }
            }
            .buttonStyle(style)
            .disabled(store.isWorking)

            Button(L10n.paywallTerms) { openURL(PaywallLinks.terms) }
                .buttonStyle(style)
                .accessibilityAddTraits(.isLink)

            Button(L10n.paywallPrivacy) { openURL(PaywallLinks.privacyPolicy) }
                .buttonStyle(style)
                .accessibilityAddTraits(.isLink)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .frame(maxWidth: .infinity)
    }
}

/// Legal links shown on the paywall.
enum PaywallLinks {
    /// Apple's standard EULA (the app has no custom terms).
    static let terms = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
    /// Privacy policy. TODO: replace with the app's own privacy policy page once it is published
    /// (it must match the App Store Connect "Privacy Policy URL").
    static let privacyPolicy = URL(string: "https://www.apple.com/legal/privacy/")!
}

// MARK: - Header tiles

/// Gold "BUY" over ember "ONCE" letter tiles, 44 pt, radius 12, gap 6; second row indented by one tile.
/// The tiles assemble one by one on appear with a selection haptic each (`Motion+Paywall`);
/// with Reduce Motion they fade in together with a single haptic.
private struct PaywallTilesHeader: View {
    private let size: CGFloat = 44
    private let gap: CGFloat = 6

    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isAssembled = false

    var body: some View {
        let top = Array(L10n.paywallTilesTop)
        let bottom = Array(L10n.paywallTilesBottom)
        VStack(alignment: .leading, spacing: gap) {
            row(top, startIndex: 0, fill: Ink.gold, foreground: Ink.onGold)
            row(bottom, startIndex: top.count, fill: Ink.ember, foreground: Ink.onEmber)
                .padding(.leading, size + gap)
        }
        .accessibilityHidden(true)
        .task { await assemble(tileCount: top.count + bottom.count) }
    }

    private func row(_ letters: [Character], startIndex: Int, fill: Color, foreground: Color) -> some View {
        HStack(spacing: gap) {
            ForEach(Array(letters.enumerated()), id: \.offset) { offset, letter in
                Text(String(letter))
                    .textStyle(.tileLetterHeavy)
                    .foregroundStyle(foreground)
                    .frame(width: size, height: size)
                    .background(fill, in: RoundedRectangle(cornerRadius: Ink.Radius.tileSmall, style: .continuous))
                    .paywallAssemble(index: startIndex + offset, isAssembled: isAssembled)
            }
        }
    }

    private func assemble(tileCount: Int) async {
        guard !isAssembled else { return }
        isAssembled = true
        if reduceMotion {
            app.feedback.selectionTick()
            return
        }
        // One tick as each tile lands (about two thirds into its spring).
        var elapsed = 0.0
        for index in 0..<tileCount {
            let landing = Motion.paywallTileDelay(index: index) + 0.2
            try? await Task.sleep(for: .seconds(landing - elapsed))
            if Task.isCancelled { return }
            elapsed = landing
            app.feedback.selectionTick()
        }
    }
}

// MARK: - Comparison table

/// Free vs Premium table: label column, Free 62 pt, Premium 88 pt on a gold card column (radius 14),
/// 1 pt `surfaceRaised` line above each row, rows padded 9 pt vertically.
struct PaywallComparisonTable: View {
    enum Cell {
        /// Muted value (Free column).
        case text(String)
        /// Bold value (Premium column).
        case strong(String)
        /// Bold gold value ("Free" for future words).
        case gold(String)
        /// Gold checkmark.
        case check
        /// Not included: disabled dash.
        case none
        /// Not built yet: muted "Soon" chip.
        case soon
    }

    struct Row: Identifiable {
        let title: String
        let free: Cell
        let premium: Cell
        var id: String { title }
    }

    let rows: [Row]

    private let freeWidth: CGFloat = 62
    private let premiumWidth: CGFloat = 88
    private let radius: CGFloat = 14

    var body: some View {
        VStack(spacing: 0) {
            header
            ForEach(rows) { row in
                rowView(row)
            }
        }
        .background(alignment: .trailing) {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(Ink.goldCard)
                .frame(width: premiumWidth)
        }
    }

    private var header: some View {
        HStack(spacing: 0) {
            Spacer(minLength: 0)
            Text(L10n.paywallColumnFree)
                .textStyle(.tableHeader)
                .foregroundStyle(Ink.textMuted)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(width: freeWidth)
                .padding(.bottom, 8)
            Text(L10n.paywallColumnPremium)
                .textStyle(.tableHeader)
                .foregroundStyle(Ink.gold)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(width: premiumWidth)
                .padding(.vertical, 8)
        }
        .accessibilityHidden(true)
    }

    private func rowView(_ row: Row) -> some View {
        HStack(spacing: 0) {
            Text(row.title)
                .textStyle(.tableRow)
                .foregroundStyle(Ink.text)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 9)
            cell(row.free)
                .frame(width: freeWidth)
            cell(row.premium)
                .frame(width: premiumWidth)
        }
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Ink.surfaceRaised)
                .frame(height: 1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(accessibilityText(row)))
    }

    @ViewBuilder
    private func cell(_ cell: Cell) -> some View {
        switch cell {
        case .text(let value):
            Text(value)
                .textStyle(.callout)
                .foregroundStyle(Ink.textMuted)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        case .strong(let value):
            Text(value)
                .textStyle(.calloutHeavy)
                .foregroundStyle(Ink.text)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        case .gold(let value):
            Text(value)
                .textStyle(.calloutHeavy)
                .foregroundStyle(Ink.gold)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        case .check:
            Image(systemName: "checkmark")
                .font(.system(size: 15, weight: .heavy))
                .foregroundStyle(Ink.gold)
        case .none:
            Text(verbatim: "—")
                .textStyle(.callout)
                .foregroundStyle(Ink.textDisabled)
        case .soon:
            Text(L10n.paywallSoon)
                .textStyle(.captionStrong)
                .foregroundStyle(Ink.textMuted)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Ink.surfaceRaised, in: Capsule())
        }
    }

    private func accessibilityText(_ row: Row) -> String {
        "\(row.title). \(L10n.paywallColumnFree): \(spoken(row.free)). \(L10n.paywallColumnPremium): \(spoken(row.premium))."
    }

    private func spoken(_ cell: Cell) -> String {
        switch cell {
        case .text(let value), .strong(let value), .gold(let value): value
        case .check: L10n.paywallIncluded
        case .none: L10n.paywallNotIncluded
        case .soon: L10n.paywallSoon
        }
    }
}
