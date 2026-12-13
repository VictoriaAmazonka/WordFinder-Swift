import SwiftUI

/// Game over (GameOver.dc.html): close, "New best" badge, counting score, stats, words of the round,
/// Premium upsell (free players), Share + Play again. Celebration per `Motion+GameOver.swift`.
struct GameOverView: View {
    let result: GameResult

    @Environment(AppModel.self) private var app
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var wordsNotAnswered = 0
    @State private var proWords = 0
    @State private var isShowingNoWords = false

    // Celebration state
    @State private var hasCelebrated = false
    @State private var displayedScore: Double = 0
    @State private var isScoreVisible = false
    @State private var isRevealed = false
    @State private var isStamped = false
    @State private var isConfettiBursting = false
    @State private var isWordListExpanded = false

    @State private var shareImage: Image?
    /// Phase 8: the tracking explainer, then the navigation that was waiting for it.
    @State private var isShowingTrackingExplainer = false
    @State private var pendingLeave: (() -> Void)?


    private var summary: GameOverSummary { GameOverSummary(result: result) }

    var body: some View {
        let isPro = app.store.isPro
        ZStack(alignment: .top) {
            Ink.background.ignoresSafeArea()

            if result.isRecord {
                ConfettiBurst(isBursting: isConfettiBursting)
                    .frame(height: 300)
            }

            VStack(spacing: 0) {
                HStack {
                    Spacer()
                    IconCircleButton(systemImage: "xmark", accessibilityLabel: L10n.gameOverClose, iconWeight: .bold) {
                        app.feedback.tap()
                        leave(close)
                    }
                }
                .frame(height: 44)

                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        scoreSection
                        Group {
                            stats
                                .padding(.top, 26)
                            RatingRankRow(result: result)
                                .padding(.top, 12)
                            if !result.words.isEmpty {
                                wordsSection
                                    .padding(.top, 24)
                            }
                            if !isPro {
                                upsell
                                    .padding(.top, 22)
                            }
                        }
                        .gameOverReveal(isRevealed)
                    }
                    .padding(.bottom, 16)
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollIndicators(.hidden)

                buttons
                    .padding(.top, 8)
                    .padding(.bottom, 10)
            }
            .padding(.horizontal, Ink.Space.screenFocused)
            .frame(maxWidth: 500)
        }
        .onSwipeBack { leave(close) }
        .onAppear(perform: refresh)
        .onChange(of: isPro) { refresh() }
        .task { await celebrate() }
        .task { shareImage = GameOverShareCard.render(summary) }
        .wfSheet(isPresented: $isShowingTrackingExplainer, onDismiss: {
            // The button and a swipe down both lead to the system prompt.
            Task {
                await app.ads.requestTracking()
                pendingLeave?()
                pendingLeave = nil
            }
        }) {
            TrackingExplainerSheet {
                app.feedback.tap()
                isShowingTrackingExplainer = false
            }
        }
        #if DEBUG
        .task {
            if DebugLaunch.screen == .trackingExplainer {
                try? await Task.sleep(for: .seconds(0.4))
                isShowingTrackingExplainer = true
            }
        }
        #endif
        .wfSheet(isPresented: $isShowingNoWords) {
            NoWordsLeftSheet(isPro: isPro) {
                app.feedback.tap()
                isShowingNoWords = false
            }
        }
    }

    /// Back to Home, or to My words after a review game (Phase 9).
    private func close() {
        router.popToRoot()
        if result.mode == .review { router.tab = .words }
    }

    /// Play again: the same mode; after a review game with no missed words left, the last Quick play mode.
    private var playAgainMode: GameMode {
        guard result.mode == .review, let repository = app.repository else { return result.mode }
        let left = repository.myWordCounts(language: app.settings.language, includePro: app.store.isPro).toReview
        return left > 0 ? .review : app.settings.lastMode
    }

    /// Leaving Game over is the "between games" moment (Phase 8): the tracking explainer after the 2nd game,
    /// else an interstitial when the pacing allows one; then `action` runs.
    private func leave(_ action: @escaping () -> Void) {
        guard !isShowingTrackingExplainer, !app.ads.isPresenting else { return }
        if app.ads.isTrackingExplainerDue {
            pendingLeave = action
            isShowingTrackingExplainer = true
            return
        }
        app.ads.showInterstitialIfDue(after: result.mode, completion: action)
    }

    // MARK: - Sections

    private var scoreSection: some View {
        VStack(spacing: 0) {
            if result.isRecord {
                Chip(L10n.gameOverNewBest, systemImage: "star.fill", style: .newBest)
                    .badgeStamp(isStamped)
                    .padding(.bottom, 14)
            }
            CountingNumberText(value: displayedScore)
                .textStyle(.scoreHuge)
                .foregroundStyle(Ink.text)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .opacity(isScoreVisible ? 1 : 0)
            Text(summary.subtitle)
                .textStyle(TypeStyle(family: .manrope, size: 16, weight: .medium, relativeTo: .callout))
                .foregroundStyle(Ink.textMuted)
                .multilineTextAlignment(.center)
                .padding(.top, 6)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([result.isRecord ? L10n.gameOverNewBest : nil, "\(result.score)", summary.subtitle]
            .compactMap { $0 }.joined(separator: ", "))
    }

    private var stats: some View {
        HStack(spacing: Ink.Space.gridGap) {
            StatTile(value: summary.averageValue, caption: L10n.gameOverAvgPerWord)
            StatTile(value: summary.hintsValue, caption: L10n.gameOverHintsUsed, valueColor: Ink.teal)
            StatTile(value: summary.noHintValue, caption: L10n.gameOverNoHintWords, valueColor: Ink.success)
        }
    }

    private var wordsSection: some View {
        let list = summary.wordList(expanded: isWordListExpanded)
        return VStack(alignment: .leading, spacing: 10) {
            Text(L10n.gameOverWordsThisRound)
                .textStyle(.sectionSmall)
                .foregroundStyle(Ink.text)
                .accessibilityAddTraits(.isHeader)
            ChipFlowLayout(spacing: 8) {
                ForEach(Array(list.visible.enumerated()), id: \.offset) { _, word in
                    Chip(word.word.uppercased(), style: word.isSolved ? .success : .missed)
                        .accessibilityLabel("\(word.word), \(word.isSolved ? L10n.gameOverWordSolved : L10n.gameOverWordMissed)")
                        .wfTransition(.scale(scale: 0.8).combined(with: .opacity))
                }
                if list.hiddenCount > 0 {
                    Button {
                        app.feedback.tap()
                        withWFAnimation(Motion.wordsExpand, reduceMotion: reduceMotion) { isWordListExpanded = true }
                    } label: {
                        Chip(L10n.gameOverMoreWords(list.hiddenCount), style: .muted)
                            .frame(minHeight: Ink.Size.minTouch)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.pressScale)
                    .padding(.vertical, -6) // keep the 44 pt target without breaking the 8 pt row rhythm
                    .accessibilityHint(L10n.gameOverShowAllWords)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var upsell: some View {
        Button {
            app.feedback.tap()
            router.showPaywall(source: .gameOver)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "crown.fill")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(Ink.gold)
                    .accessibilityHidden(true)
                Text("\(Text(L10n.gameOverRollLead).font(.manrope(14, weight: .heavy, relativeTo: .callout))) \(L10n.gameOverRollBody(freeLeft: wordsNotAnswered, premiumWords: proWords.formatted()))")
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
            shareButton
                .frame(width: 120)

            Button(L10n.gameOverPlayAgainButton) {
                app.feedback.tap()
                let mode = playAgainMode
                leave { router.startGame(mode) }
            }
            .buttonStyle(.primary(size: .large))
        }
    }

    @ViewBuilder
    private var shareButton: some View {
        let style = SecondaryButtonStyle(systemImage: "square.and.arrow.up", size: .large,
                                         fill: Ink.surface, textStyle: .button)
        Group {
            if let shareImage {
                ShareLink(item: shareImage,
                          subject: Text(L10n.gameOverShareTitle),
                          message: Text(summary.shareText),
                          preview: SharePreview(L10n.gameOverShareTitle, image: shareImage)) {
                    Text(L10n.gameOverShareButton)
                }
            } else {
                ShareLink(item: summary.shareText, subject: Text(L10n.gameOverShareTitle)) {
                    Text(L10n.gameOverShareButton)
                }
            }
        }
        .buttonStyle(style)
        .simultaneousGesture(TapGesture().onEnded { app.feedback.tap() })
    }

    // MARK: - Celebration

    /// Count-up → stamp + confetti + heavy haptic → automatic paywall (if the triggers ask for one).
    /// Runs once per Game over; `.task` cancels it when the view goes away.
    private func celebrate() async {
        guard !hasCelebrated else { return }
        hasCelebrated = true
        let paywallSource = app.paywallTriggers.afterGame(result)

        withWFAnimation(Motion.gameOverReveal.delay(0.1), reduceMotion: reduceMotion) { isRevealed = true }
        if reduceMotion {
            displayedScore = Double(result.score)
            withAnimation(Motion.fade) { isScoreVisible = true }
        } else {
            isScoreVisible = true
            withAnimation(Motion.scoreCountUp(for: result.score)) { displayedScore = Double(result.score) }
        }

        let countUp = reduceMotion ? Motion.fadeDuration : Motion.scoreCountUpDuration(for: result.score)
        try? await Task.sleep(for: .seconds(countUp))
        guard !Task.isCancelled else { return }

        if result.isRecord {
            app.feedback.heavy(withSound: true)
            withWFAnimation(Motion.badgeStamp, reduceMotion: reduceMotion) { isStamped = true }
            isConfettiBursting = true
        } else {
            app.feedback.haptic()
        }

        guard let paywallSource else { return }
        try? await Task.sleep(for: .seconds(Motion.gameOverPaywallDelay(for: result.score) - countUp))
        guard !Task.isCancelled, !isShowingNoWords, router.paywallSource == nil,
              case .gameOver = router.path.last else { return }
        router.showPaywall(source: paywallSource)
    }

    // MARK: - Data

    private func refresh() {
        guard let repository = app.repository else { return }
        let isPro = app.store.isPro
        wordsNotAnswered = repository.countNotAnswered(includePro: isPro)
        proWords = repository.countProWords()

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
