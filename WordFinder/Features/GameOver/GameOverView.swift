import SwiftUI

struct GameOverView: View {
    let result: GameResult

    @Environment(AppModel.self) private var app
    @Environment(Router.self) private var router
    @State private var wordsNotAnswered = 0
    @State private var proWords = 0
    @State private var isShowingNoWords = false
    @State private var celebrate = false

    var body: some View {
        let isPro = app.store.isPro
        ZStack {
            ScreenBackground()
            VStack(spacing: 0) {
                Spacer()
                VStack(spacing: 36) {
                    VStack(spacing: 8) {
                        Text(L10n.gameOver)
                            .headline()
                            .tracking(1)
                            .accessibilityAddTraits(.isHeader)
                        if result.isRecord {
                            Label(L10n.newRecord, systemImage: "trophy.fill")
                                .font(.system(size: 20, weight: .semibold))
                                .foregroundStyle(Color.wfAccentStrong)
                                .scaleEffect(celebrate ? 1 : 0.4)
                                .opacity(celebrate ? 1 : 0)
                        }
                    }

                    Grid(alignment: .leading, horizontalSpacing: 40, verticalSpacing: 10) {
                        row(L10n.score, "\(result.score)")
                        row(L10n.bestScoreGameOver, "\(result.bestScore)")
                        row(L10n.gameDurationGameOver, durationText)
                    }

                    VStack(spacing: 20) {
                        Button(L10n.tryAgain) {
                            app.feedback.tap()
                            router.startGame(result.mode)
                        }
                        .buttonStyle(.menuAccent)
                        Button(L10n.mainMenu) {
                            app.feedback.tap()
                            router.popToRoot()
                        }
                        .buttonStyle(.menu)
                    }
                }
                .padding(.horizontal, 40)
                Spacer()
                if !isPro {
                    PremiumCard(
                        message: L10n.premiumUpgradeGameOver(wordsLeft: wordsNotAnswered, proWords: proWords),
                        source: .gameOver)
                    .padding([.horizontal, .bottom], 20)
                }
            }
        }
        .overlay(alignment: .topLeading) {
            BackButton {
                app.feedback.tap()
                router.popToRoot()
            }
            .padding(.leading, 6)
            .padding(.top, 4)
        }
        .onSwipeBack { router.popToRoot() }
        .onAppear(perform: refresh)
        .onChange(of: isPro) { refresh() }
        .task {
            guard result.isRecord else { return }
            app.feedback.success()
            withAnimation(.spring(duration: 0.5, bounce: 0.5)) { celebrate = true }
        }
        .popup(isPresented: isShowingNoWords) {
            VStack(spacing: 16) {
                Text(L10n.congratulations)
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(Color.wfText)
                Text(isPro ? L10n.noWordsPremium : L10n.noWordsFree)
                    .normalLabel()
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Button(L10n.dismiss) {
                    app.feedback.tap()
                    isShowingNoWords = false
                }
                .buttonStyle(.menu)
            }
        }
    }

    private var durationText: String {
        switch result.mode {
        case .freeplay: L10n.freeplay
        case .timed(let minutes): L10n.minutes(minutes)
        }
    }

    private func row(_ title: String, _ value: String) -> some View {
        GridRow {
            Text(title).normalLabel()
            Text(value).normalLabel().gridColumnAlignment(.trailing).monospacedDigit()
        }
    }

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
