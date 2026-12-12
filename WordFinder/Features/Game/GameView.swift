import SwiftUI

struct GameView: View {
    let mode: GameMode

    @Environment(AppModel.self) private var app
    @Environment(Router.self) private var router
    @Environment(\.scenePhase) private var scenePhase

    @State private var engine: GameEngine?
    @State private var isAskingToExit = false
    @State private var isShowingHowTo = false
    @State private var pulse = false
    @State private var shakes: CGFloat = 0
    @State private var isShowingPenalty = false
    @State private var isShowingNoHints = false

    private let columns = Array(repeating: GridItem(.fixed(56), spacing: 0), count: GameEngine.gridSize)

    var body: some View {
        ZStack {
            ScreenBackground()
            if let engine {
                content(engine)
            }
        }
        .task { await startIfNeeded() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                engine?.timer.resume(.background)
            } else {
                engine?.timer.pause(.background)
            }
        }
        .onChange(of: engine?.result) { _, result in
            guard let result else { return }
            app.analytics.track(.gameFinished(mode: result.mode, score: result.score, isRecord: result.isRecord))
            router.showGameOver(result)
        }
        .onDisappear { engine?.timer.stop() }
        .popup(isPresented: isAskingToExit, onDismiss: { answerExit(false) }) {
            VStack(spacing: 20) {
                Text(L10n.exitGame)
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(Color.wfText)
                HStack(spacing: 16) {
                    Button(L10n.yes) { answerExit(true) }
                        .buttonStyle(MenuButtonStyle(width: 120))
                    Button(L10n.no) { answerExit(false) }
                        .buttonStyle(MenuButtonStyle(color: .wfAccent, width: 120))
                }
            }
        }
        .popup(isPresented: isShowingHowTo) {
            HowToPlayView {
                isShowingHowTo = false
                engine?.timer.resume(.dialog)
            }
        }
    }

    // MARK: - Layout

    @ViewBuilder
    private func content(_ engine: GameEngine) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .top) {
                stat(L10n.answers, value: "\(engine.score)")
                    .scaleEffect(pulse ? 1.15 : 1)
                    .frame(maxWidth: .infinity)
                VStack(spacing: 2) {
                    stat(L10n.timeLeft, value: engine.mode.isFreeplay ? "--:--" : Self.format(engine.secondsLeft))
                    Text(L10n.penalty(engine.hintPenaltySeconds))
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(Color.wfAccentStrong)
                        .opacity(isShowingPenalty ? 1 : 0)
                        .accessibilityHidden(!isShowingPenalty)
                }
                .frame(maxWidth: .infinity)
            }
            .padding(.top, 10)

            Spacer(minLength: 12)

            VStack(spacing: 6) {
                Text(engine.guessWord.category?.name ?? " ")
                    .font(.system(size: 18))
                    .foregroundStyle(Color.wfText.opacity(0.8))
                Text(engine.guessWord.description)
                    .font(.system(size: 18))
                    .foregroundStyle(Color.wfText)
                    .multilineTextAlignment(.center)
                    .frame(minHeight: 75)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 15)
            .animation(.easeInOut(duration: 0.2), value: engine.guessWord.id)

            Spacer(minLength: 12)

            VStack(spacing: 10) {
                HStack(spacing: 0) {
                    iconButton("eraser", label: L10n.clearWord) {
                        app.feedback.tap()
                        Task { await engine.clearAnswer() }
                    }
                    Text(engine.userWord)
                        .font(.system(size: 22, design: .monospaced))
                        .tracking(1)
                        .foregroundStyle(Color.wfText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .frame(width: 280)
                        .scaleEffect(pulse ? 1.15 : 1)
                        .modifier(ShakeEffect(shakes: shakes))
                    iconButton("delete.left", label: L10n.deleteLetter) {
                        app.feedback.tap()
                        engine.removeLastLetter()
                    }
                }

                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(Array(engine.tiles.enumerated()), id: \.element.id) { index, tile in
                        TileButton(tile: tile) {
                            app.feedback.tap()
                            Task { await engine.tapTile(at: index) }
                        }
                        .transition(.scale(scale: 0.6).combined(with: .opacity))
                    }
                }
                .frame(width: 280)
                .animation(.spring(duration: 0.3), value: engine.guessWord.id)

                HStack(spacing: 20) {
                    Button(L10n.hint(engine.hintsLeft)) {
                        app.feedback.tap()
                        Task { await engine.hint() }
                    }
                    .buttonStyle(MenuButtonStyle(width: 125))

                    Button(L10n.next) {
                        app.feedback.tap()
                        Task { await engine.skipWord() }
                    }
                    .buttonStyle(MenuButtonStyle(color: .wfAccent, width: 125))
                }
                .padding(.top, 20)
            }
            .padding(.bottom, 25)
        }
        .frame(maxWidth: 500)
        .overlay(alignment: .topLeading) {
            BackButton { askToExit() }
                .padding(.leading, 6)
                .padding(.top, 4)
        }
        .overlay(alignment: .bottom) {
            if isShowingNoHints {
                Text(L10n.noHintsLeft)
                    .font(.subheadline)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(.regularMaterial, in: Capsule())
                    .padding(.bottom, 4)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 30).onEnded { value in
                // Swipe left removes the last letter, as in the MAUI app.
                if value.translation.width < -60, abs(value.translation.height) < 50 {
                    app.feedback.haptic()
                    engine.removeLastLetter()
                }
            }
        )
    }

    private func stat(_ title: String, value: String) -> some View {
        VStack(spacing: 2) {
            Text(title).font(.system(size: 18, weight: .medium))
            Text(value).font(.system(size: 20, weight: .medium)).monospacedDigit()
        }
        .foregroundStyle(Color.wfText)
        .accessibilityElement(children: .combine)
    }

    private func iconButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(Color.wfPrimary)
                .frame(width: 40, height: 40)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(label)
    }

    static func format(_ seconds: Int) -> String {
        String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }

    // MARK: - Behaviour

    private func startIfNeeded() async {
        guard engine == nil, let repository = app.repository else { return }
        let store = app.store
        let engine = GameEngine(
            data: repository,
            hints: HintPolicy(isPro: { store.isPro }),
            isPro: { store.isPro })
        engine.onEvent = { event in await handle(event) }
        self.engine = engine
        app.analytics.track(.gameStarted(mode: mode))
        await engine.start(mode: mode)

        if app.settings.isFirstGame {
            app.settings.isFirstGame = false
            engine.timer.pause(.dialog)
            isShowingHowTo = true
        }
    }

    private func askToExit() {
        guard let engine, !engine.isBusy else { return }
        app.feedback.tap()
        engine.timer.pause(.dialog)
        isAskingToExit = true
    }

    private func answerExit(_ exit: Bool) {
        app.feedback.tap()
        isAskingToExit = false
        if exit {
            Task { await engine?.endGame() }
        } else {
            engine?.timer.resume(.dialog)
        }
    }

    private func handle(_ event: GameEvent) async {
        switch event {
        case .correctWord, .answerRevealed:
            if event == .correctWord { app.feedback.success() }
            withAnimation(.easeOut(duration: 0.12)) { pulse = true }
            try? await Task.sleep(for: .milliseconds(120))
            withAnimation(.easeIn(duration: 0.12)) { pulse = false }
            try? await Task.sleep(for: .milliseconds(120))
        case .wrongWord:
            app.feedback.fail()
            withAnimation(.linear(duration: 0.4)) { shakes += 1 }
        case .penalty:
            Task {
                withAnimation(.easeOut(duration: 0.25)) { isShowingPenalty = true }
                try? await Task.sleep(for: .seconds(1.25))
                withAnimation(.easeIn(duration: 0.25)) { isShowingPenalty = false }
            }
        case .letterAutoToggled:
            app.feedback.haptic()
        case .hintsExhausted:
            app.analytics.track(.hintsExhausted(isPro: app.store.isPro))
            app.feedback.fail()
            Task {
                withAnimation { isShowingNoHints = true }
                try? await Task.sleep(for: .seconds(2))
                withAnimation { isShowingNoHints = false }
            }
        }
    }
}

/// Horizontal shake for a wrong answer (MAUI `AnimateShake`).
private struct ShakeEffect: GeometryEffect {
    var shakes: CGFloat
    var animatableData: CGFloat {
        get { shakes }
        set { shakes = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: 10 * sin(shakes * .pi * 6), y: 0))
    }
}
