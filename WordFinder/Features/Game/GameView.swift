import SwiftUI

/// Game screen (Game.dc.html): header with close, timer and score; timer bar; category chip and clue;
/// answer slots; 5×5 letter grid; Clear / Hint / Skip.
struct GameView: View {
    let mode: GameMode

    @Environment(AppModel.self) private var app
    @Environment(Router.self) private var router
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var engine: GameEngine?
    @State private var isAskingToExit = false
    @State private var isExitConfirmed = false
    @State private var isShowingHowTo = false
    @State private var pulse = false
    @State private var shakes: CGFloat = 0
    @State private var isShowingPenalty = false
    @State private var isShowingNoHints = false
    /// True while "Skip" reveals the answer, so revealed letters are not drawn as solved.
    @State private var isRevealing = false
    /// The tile the player tapped last; drawn in the "current" state while it stays selected.
    @State private var lastTappedTile: UUID?
    @State private var slotRowWidth: CGFloat = 342

    private static let gridMaxWidth: CGFloat = 332

    var body: some View {
        ZStack {
            Ink.background.ignoresSafeArea()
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
        .wfSheet(isPresented: $isAskingToExit, onDismiss: finishExitPrompt) {
            ExitGameSheet(
                onKeepPlaying: {
                    app.feedback.tap()
                    isAskingToExit = false
                },
                onEnd: {
                    app.feedback.tap()
                    isExitConfirmed = true
                    isAskingToExit = false
                })
        }
        .wfSheet(isPresented: $isShowingHowTo, onDismiss: { engine?.timer.resume(.dialog) }) {
            HowToPlayView { isShowingHowTo = false }
        }
    }

    // MARK: - Layout

    @ViewBuilder
    private func content(_ engine: GameEngine) -> some View {
        VStack(spacing: 0) {
            header(engine)

            if !engine.mode.isFreeplay, let total = engine.mode.seconds, total > 0 {
                ProgressTrack(value: Double(engine.secondsLeft) / Double(total),
                              track: Ink.surfaceRaised, height: 6, animation: Motion.timerBar)
                    .padding(.top, 12)
                    .accessibilityHidden(true)
            }

            clue(engine)
                .padding(.top, 22)

            answerRow(engine)
                .padding(.top, 22)

            grid(engine)
                .padding(.top, 22)

            controls(engine)
                .padding(.top, 18)

            Text(L10n.gameHelper)
                .textStyle(.footnoteRegular)
                .foregroundStyle(Ink.textSubtle)
                .multilineTextAlignment(.center)
                .padding(.top, 12)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, Ink.Space.screenFocused)
        .frame(maxWidth: 500)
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

    private func header(_ engine: GameEngine) -> some View {
        HStack(spacing: 0) {
            IconCircleButton(systemImage: "xmark", accessibilityLabel: L10n.gameLeave, iconWeight: .bold) {
                askToExit()
            }
            Spacer(minLength: 8)
            HStack(spacing: 8) {
                if engine.mode.isFreeplay {
                    Image(systemName: "infinity")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(Ink.ember)
                        .accessibilityHidden(true)
                    Text(L10n.freeplay)
                        .textStyle(.cardTitle)
                        .foregroundStyle(Ink.text)
                        .lineLimit(1)
                } else {
                    Image(systemName: "timer")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(Ink.ember)
                        .accessibilityHidden(true)
                    Text(Self.format(engine.secondsLeft))
                        .textStyle(.timer)
                        .monospacedDigit()
                        .foregroundStyle(Ink.text)
                        .accessibilityLabel(L10n.gameTimeLeft(Self.format(engine.secondsLeft)))
                    if isShowingPenalty {
                        Chip(L10n.gamePenalty(engine.hintPenaltySeconds), style: .penalty)
                            .wfTransition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
            }
            Spacer(minLength: 8)
            Chip("\(engine.score)", systemImage: "star.fill", style: .score)
                .frame(minWidth: Ink.Size.minTouch)
                .wfScale(pulse ? 1.15 : 1)
                .contentTransition(.numericText())
                .accessibilityLabel(L10n.gameWordsFound(engine.score))
        }
        .frame(height: 44)
    }

    private func clue(_ engine: GameEngine) -> some View {
        VStack(spacing: 14) {
            if let category = engine.guessWord.category {
                Chip("\(category.name) · \(L10n.gameComplexity(engine.guessWord.complexity))", style: .category)
            }
            Text(engine.guessWord.description)
                .textStyle(.clue)
                .foregroundStyle(Ink.text)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 8)
        }
        .frame(maxWidth: .infinity)
        .animation(.easeInOut(duration: Motion.fadeDuration), value: engine.guessWord.id)
    }

    private func answerRow(_ engine: GameEngine) -> some View {
        let count = engine.guessWord.word.count
        let solved = isSolved(engine)
        let needed = CGFloat(count) * Ink.Size.slotWidth + CGFloat(max(count - 1, 0)) * Ink.Space.slotGap
        let scale = needed > 0 ? min(1, slotRowWidth / needed) : 1
        return HStack(spacing: Ink.Space.slotGap) {
            ForEach(0..<count, id: \.self) { position in
                let letter = letter(at: position, engine)
                AnswerSlot(letter: letter, state: letter.isEmpty ? .empty : (solved ? .solved : .filled))
            }
        }
        .fixedSize()
        .scaleEffect(scale)
        .frame(height: Ink.Size.slotHeight * scale)
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { slotRowWidth = $0 }
        .wfScale(pulse ? 1.08 : 1)
        .shake(shakes)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.gameAnswer(answerText(engine)))
        .accessibilityAction(named: L10n.deleteLetter) { engine.removeLastLetter() }
        .accessibilityAction(named: L10n.clearWord) { Task { await engine.clearAnswer() } }
    }

    /// The grid sits in its own container so a path-line overlay (Phase 2) can be layered on top.
    private func grid(_ engine: GameEngine) -> some View {
        let size = GameEngine.gridSize
        let solved = isSolved(engine)
        return ZStack {
            VStack(spacing: Ink.Space.tileGap) {
                ForEach(0..<size, id: \.self) { row in
                    HStack(spacing: Ink.Space.tileGap) {
                        ForEach(0..<size, id: \.self) { column in
                            let index = row * size + column
                            if engine.tiles.indices.contains(index) {
                                let tile = engine.tiles[index]
                                TileButton(tile: tile, state: tileState(tile, solved: solved)) {
                                    tap(index, engine)
                                }
                                .id(tile.id)
                                .wfTransition(.scale(scale: 0.6).combined(with: .opacity))
                            }
                        }
                    }
                }
            }
            .animation(.spring(duration: 0.3), value: engine.guessWord.id)
        }
        .frame(maxWidth: Self.gridMaxWidth)
        .overlay(alignment: .bottom) {
            if isShowingNoHints {
                Chip(L10n.noHintsLeft, systemImage: "lightbulb.slash", style: Self.noHintsToast)
                    .padding(.bottom, 8)
                    .wfTransition(.move(edge: .bottom).combined(with: .opacity))
                    .accessibilityAddTraits(.isStaticText)
            }
        }
    }

    private func controls(_ engine: GameEngine) -> some View {
        HStack(spacing: 10) {
            IconCircleButton(systemImage: "arrow.uturn.backward", accessibilityLabel: L10n.clearWord,
                             size: 56, iconSize: 22, shape: .rounded(Ink.Radius.buttonLarge)) {
                app.feedback.tap()
                Task { await engine.clearAnswer() }
            }

            Button {
                app.feedback.tap()
                Task { await engine.hint() }
            } label: {
                HStack(spacing: 8) {
                    Text(L10n.gameHint)
                    Chip("\(engine.hintsLeft)", style: .count)
                }
            }
            .buttonStyle(.hint)
            .accessibilityValue(L10n.gameHintsLeft(engine.hintsLeft))

            Button(L10n.gameSkip) {
                app.feedback.tap()
                Task {
                    isRevealing = true
                    await engine.skipWord()
                    isRevealing = false
                }
            }
            .buttonStyle(.outline(trailingSystemImage: "chevron.forward.2"))
        }
    }

    // MARK: - Derived state

    private func isSolved(_ engine: GameEngine) -> Bool {
        engine.isAnswerCorrect && !isRevealing
    }

    private func tileState(_ tile: Tile, solved: Bool) -> LetterTileState {
        guard tile.isChecked else { return .idle }
        if solved { return .solved }
        if tile.isFixed { return .hint }
        return tile.id == lastTappedTile ? .current : .selected
    }

    private func letter(at position: Int, _ engine: GameEngine) -> String {
        guard engine.slots.indices.contains(position), let index = engine.slots[position],
              engine.tiles.indices.contains(index) else { return "" }
        return engine.tiles[index].letter
    }

    private func answerText(_ engine: GameEngine) -> String {
        let letters = engine.slots.compactMap { $0.map { engine.tiles[$0].letter } }.joined()
        return letters.isEmpty ? L10n.gameAnswerEmpty : letters
    }

    static func format(_ seconds: Int) -> String {
        String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }

    private static let noHintsToast = ChipStyle(
        foreground: Ink.teal, background: Ink.tealBackground,
        textStyle: .calloutStrong, horizontalPadding: 16, verticalPadding: 10, radius: Ink.Radius.row)

    // MARK: - Behaviour

    private func tap(_ index: Int, _ engine: GameEngine) {
        let tile = engine.tiles[index]
        app.feedback.tap()
        lastTappedTile = tile.isChecked ? nil : tile.id
        Task { await engine.tapTile(at: index) }
    }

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
        isExitConfirmed = false
        isAskingToExit = true
    }

    /// Runs once the exit sheet is gone (button or swipe down).
    private func finishExitPrompt() {
        if isExitConfirmed {
            isExitConfirmed = false
            Task { await engine?.endGame() }
        } else {
            engine?.timer.resume(.dialog)
        }
    }

    private func handle(_ event: GameEvent) async {
        switch event {
        case .correctWord, .answerRevealed:
            if event == .correctWord { app.feedback.success() }
            withWFAnimation(.easeOut(duration: 0.12), reduceMotion: reduceMotion) { pulse = true }
            try? await Task.sleep(for: .milliseconds(120))
            withWFAnimation(.easeIn(duration: 0.12), reduceMotion: reduceMotion) { pulse = false }
            try? await Task.sleep(for: .milliseconds(120))
        case .wrongWord:
            app.feedback.fail()
            withAnimation(Motion.shake) { shakes += 1 }
        case .penalty:
            Task {
                withWFAnimation(Motion.penaltyChip, reduceMotion: reduceMotion) { isShowingPenalty = true }
                try? await Task.sleep(for: .seconds(1.25))
                withWFAnimation(Motion.fade, reduceMotion: reduceMotion) { isShowingPenalty = false }
            }
        case .letterAutoToggled:
            app.feedback.haptic()
        case .hintsExhausted:
            app.analytics.track(.hintsExhausted(isPro: app.store.isPro))
            app.feedback.fail()
            Task {
                withWFAnimation(Motion.fade, reduceMotion: reduceMotion) { isShowingNoHints = true }
                try? await Task.sleep(for: .seconds(2))
                withWFAnimation(Motion.fade, reduceMotion: reduceMotion) { isShowingNoHints = false }
            }
        }
    }
}

/// "Exit game?" confirmation as a design-system bottom sheet.
private struct ExitGameSheet: View {
    let onKeepPlaying: () -> Void
    let onEnd: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(L10n.exitGame)
                .textStyle(.title)
                .foregroundStyle(Ink.text)
                .accessibilityAddTraits(.isHeader)
            Text(L10n.gameExitMessage)
                .textStyle(.callout)
                .foregroundStyle(Ink.textMuted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)
            Button(L10n.gameExitKeepPlaying, action: onKeepPlaying)
                .buttonStyle(.primary)
                .padding(.top, 22)
            Button(L10n.gameExitEnd, action: onEnd)
                .buttonStyle(.secondary)
                .padding(.top, 12)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, 8)
    }
}
