import SwiftUI

/// Game over (GameOver.dc.html): close, "New best" badge, big score, stats, Premium upsell, Share + Play again.
struct GameOverView: View {
    let result: GameResult

    @Environment(AppModel.self) private var app
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var wordsNotAnswered = 0
    @State private var proWords = 0
    @State private var solvedTotal = 0
    @State private var isShowingNoWords = false
    @State private var isShowingPaywall = false
    @State private var celebrate = false

    var body: some View {
        let isPro = app.store.isPro
        ZStack {
            Ink.background.ignoresSafeArea()

            VStack(spacing: 0) {
                HStack {
                    Spacer()
                    IconCircleButton(systemImage: "xmark", accessibilityLabel: L10n.mainMenu, iconWeight: .bold) {
                        app.feedback.tap()
                        router.popToRoot()
                    }
                }
                .frame(height: 44)

                ScrollView {
                    VStack(spacing: 0) {
                        scoreSection
                        stats
                            .padding(.top, 26)
                        if !isPro {
                            upsell
                                .padding(.top, 22)
                        }
                    }
                    .padding(.bottom, 16)
                }
                .scrollBounceBehavior(.basedOnSize)

                buttons
                    .padding(.top, 8)
                    .padding(.bottom, 10)
            }
            .padding(.horizontal, Ink.Space.screenFocused)
            .frame(maxWidth: 500)
        }
        .onSwipeBack { router.popToRoot() }
        .onAppear(perform: refresh)
        .onChange(of: isPro) { refresh() }
        .task {
            guard result.isRecord else { return }
            app.feedback.success()
            withWFAnimation(Motion.stamp, reduceMotion: reduceMotion) { celebrate = true }
        }
        .sheet(isPresented: $isShowingPaywall) {
            PaywallView(source: .gameOver)
        }
        .wfSheet(isPresented: $isShowingNoWords) {
            NoWordsLeftSheet(isPro: isPro) {
                app.feedback.tap()
                isShowingNoWords = false
            }
        }
    }

    // MARK: - Sections

    private var scoreSection: some View {
        VStack(spacing: 0) {
            if result.isRecord {
                Chip(L10n.gameNewBest, systemImage: "star.fill", style: .newBest)
                    .wfScale(celebrate ? 1 : 0.4)
                    .opacity(celebrate ? 1 : 0)
                    .padding(.bottom, 14)
            }
            Text("\(result.score)")
                .textStyle(.scoreHuge)
                .foregroundStyle(Ink.text)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            Text(subtitle)
                .textStyle(TypeStyle(family: .manrope, size: 16, weight: .medium, relativeTo: .callout))
                .foregroundStyle(Ink.textMuted)
                .multilineTextAlignment(.center)
                .padding(.top, 6)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private var stats: some View {
        HStack(spacing: 10) {
            StatTile(value: "\(result.bestScore)", caption: L10n.gameOverBestScore)
            StatTile(value: lengthValue, caption: L10n.gameOverLength)
            StatTile(value: "\(solvedTotal)", caption: L10n.gameOverSolvedTotal, valueColor: Ink.success)
        }
    }

    private var upsell: some View {
        Button {
            app.feedback.tap()
            isShowingPaywall = true
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "crown.fill")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(Ink.gold)
                    .accessibilityHidden(true)
                Text("\(Text(L10n.gameOverUpsellLead).font(.manrope(14, weight: .heavy, relativeTo: .callout))) \(L10n.gameOverUpsellBody(freeLeft: wordsNotAnswered, premiumWords: proWords))")
                    .textStyle(.callout)
                    .lineSpacing(2)
                    .foregroundStyle(Ink.text)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Ink.gold)
                    .accessibilityHidden(true)
            }
            .padding(CardStyle.premiumBanner.padding)
            .cardBackground(.premiumBanner)
        }
        .buttonStyle(.pressScale)
    }

    private var buttons: some View {
        HStack(spacing: 10) {
            // Share card arrives with the Daily Challenge (Phase 7): shown in place, disabled, with "Soon".
            Button(L10n.gameOverShare) {}
                .buttonStyle(SecondaryButtonStyle(systemImage: "square.and.arrow.up", size: .large,
                                                  fill: Ink.surface, textStyle: .button))
                .frame(width: 120)
                .disabled(true)
                .overlay(alignment: .topTrailing) {
                    Chip(L10n.gameSoon, style: .muted)
                        .scaleEffect(0.8)
                        .offset(x: 8, y: -10)
                        .accessibilityHidden(true)
                }
                .accessibilityValue(L10n.gameSoon)

            Button(L10n.gameOverPlayAgain) {
                app.feedback.tap()
                router.startGame(result.mode)
            }
            .buttonStyle(.primary(size: .large))
        }
    }

    // MARK: - Data

    private var subtitle: String {
        let found = switch result.mode {
        case .freeplay: L10n.gameOverFoundFreeplay
        case .timed(let minutes): L10n.gameOverFoundTimed(minutes: minutes)
        }
        let best: String? = if result.isRecord {
            (result.previousBest ?? 0) > 0 ? L10n.gameOverPreviousBest(result.previousBest ?? 0) : nil
        } else {
            L10n.gameOverBest(result.bestScore)
        }
        return [found, best].compactMap { $0 }.joined(separator: " · ")
    }

    private var lengthValue: String {
        switch result.mode {
        case .freeplay: "∞"
        case .timed(let minutes): L10n.gameOverMinutes(minutes)
        }
    }

    private func refresh() {
        guard let repository = app.repository else { return }
        let isPro = app.store.isPro
        wordsNotAnswered = repository.countNotAnswered(includePro: isPro)
        proWords = repository.countProWords()
        solvedTotal = repository.countAnswered(includePro: isPro)

        // Every word guessed: congratulate and start the list over (as the MAUI app did).
        if wordsNotAnswered == 0 && !isShowingNoWords {
            if !isPro { app.analytics.track(.freeWordsExhausted) }
            isShowingNoWords = true
            repository.resetAnswered()
            _ = repository.resetPlayed()
            wordsNotAnswered = repository.countNotAnswered(includePro: isPro)
        }
    }
}

/// "Congratulations" sheet shown when every available word has been guessed.
private struct NoWordsLeftSheet: View {
    let isPro: Bool
    let onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(L10n.congratulations)
                .textStyle(.title)
                .foregroundStyle(Ink.text)
                .accessibilityAddTraits(.isHeader)
            Text(isPro ? L10n.noWordsPremium : L10n.noWordsFree)
                .textStyle(.callout)
                .foregroundStyle(Ink.textMuted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)
            Button(L10n.dismiss, action: onDismiss)
                .buttonStyle(.primary)
                .padding(.top, 22)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, 8)
    }
}
