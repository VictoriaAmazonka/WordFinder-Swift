import SwiftUI

struct BestScoreView: View {
    @Environment(AppModel.self) private var app
    @Environment(Router.self) private var router
    @State private var scores: [GameMode: Int] = [:]
    @State private var answered = 0
    @State private var total = 0
    @State private var proWords = 0

    private let modes: [GameMode] = [.timed(minutes: 2), .timed(minutes: 5), .timed(minutes: 10), .freeplay]

    var body: some View {
        let isPro = app.store.isPro
        ZStack {
            ScreenBackground()
            VStack(spacing: 0) {
                Spacer()
                VStack(spacing: 36) {
                    Text(L10n.bestScoreTitle)
                        .headline()
                        .tracking(1)
                        .accessibilityAddTraits(.isHeader)

                    Grid(alignment: .leading, horizontalSpacing: 40, verticalSpacing: 10) {
                        ForEach(modes, id: \.self) { mode in
                            row(mode == .freeplay ? L10n.freeplay : L10n.mode(mode), "\(scores[mode] ?? 0)")
                        }
                        row(L10n.answeredTotal, "\(answered) / \(total)")
                    }

                    Button(L10n.mainMenu) {
                        app.feedback.tap()
                        router.popToRoot()
                    }
                    .buttonStyle(.menu)
                }
                .padding(.horizontal, 40)
                Spacer()
                if !isPro {
                    PremiumCard(message: L10n.premiumUpgrade(proWords: proWords), source: .bestScore)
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
        .onChange(of: app.settings.language) { refresh() }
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
        scores = Dictionary(uniqueKeysWithValues: modes.map { ($0, repository.bestScore(duration: $0.storedDuration) ?? 0) })
        answered = repository.countAnswered(includePro: isPro)
        total = repository.countWords(includePro: isPro)
        proWords = repository.countProWords()
    }
}
