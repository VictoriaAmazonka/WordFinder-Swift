import SwiftUI

/// Game screen (Game.dc.html): header with close, timer and score; timer bar; category chip and clue;
/// answer slots; 5×5 letter grid with path line; Back / Hint / Skip (or the solved banner).
///
/// The engine is synchronous and never waits: this view animates from its state and events.
/// A solved word is kept on screen as a `BoardSnapshot` for `Motion.correctHold(count:)` (green wave),
/// while the engine has already loaded the next word; any touch on the grid ends the hold early.
struct GameView: View {
    let mode: GameMode
    /// The Daily Challenge to play (Phase 7): five fixed words, a clock that counts up, and the result goes
    /// to the Daily tab instead of Game over.
    var daily: DailyPuzzle? = nil

    @Environment(AppModel.self) private var app
    @Environment(Router.self) private var router
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var engine: GameEngine?
    @State private var isAskingToExit = false
    @State private var isExitConfirmed = false
    @State private var isShowingHowTo = false
    @State private var isShowingOutOfHints = false
    /// The Out-of-hints video earned its hint (then the sheet was no dismissed purchase prompt).
    @State private var didEarnRewardedHint = false
    /// "+30 s" offer (Phase 8): score and best when the clock ran out.
    @State private var extraTimeOffer: ExtraTimeOffer?

    /// The solved word held on screen, or nil to show the live word.
    @State private var held: DisplayedWord?
    @State private var holdTask: Task<Void, Never>?
    @State private var banner: WordOutcome?
    @State private var bannerTask: Task<Void, Never>?
    @State private var boardMotion: BoardMotion = .slide
    @State private var toast: Toast?
    @State private var toastTask: Task<Void, Never>?
    @State private var penaltyID = 0
    @State private var isShowingPenalty = false
    @State private var shownPenalty = 0
    @State private var plusOneID = 0
    @State private var isShowingPlusOne = false

    // Animation triggers.
    @State private var shakes: CGFloat = 0
    @State private var wrongCount = 0
    @State private var hintCount = 0
    /// The letter a hint just selected, while it is still shown as a hint.
    @State private var revealedTile: Int?
    @State private var revealTask: Task<Void, Never>?
    @State private var bounceCount = 0
    @State private var slotRowWidth: CGFloat = 342

    private enum BoardMotion { case drop, slide }

    private struct ExtraTimeOffer: Identifiable {
        let id = UUID()
        let score: Int
        let best: Int
    }

    private enum Toast: Equatable {
        case noHintsForWord
        case answer(String)
    }

    /// Everything above the controls that can come from either the live engine or a held snapshot.
    private struct DisplayedWord: Equatable {
        var serial: Int
        var clue: String
        var category: String?
        var slots: [String]
        var isSolved: Bool
        var board: BoardSnapshot
    }

    var body: some View {
        ZStack {
            Ink.background.ignoresSafeArea()
            if let engine {
                content(engine)
            }
            if isShowingHowTo {
                HowToPlayView(onClose: finishHowTo)
                    .transition(.opacity)
            }
        }
        .task { startIfNeeded() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                engine?.timer.resume(.background)
            } else {
                engine?.timer.pause(.background)
            }
        }
        .onChange(of: engine?.result) { _, result in
            guard let result else { return }
            app.analytics.track(.gameFinished(mode: result.mode, score: result.score, isRecord: result.isRecord,
                                               hintsUsed: result.hintsUsed))
            app.ads.gameFinished(result.mode)
            if let daily {
                app.daily.record(result, puzzle: daily, leaderboard: app.leaderboard)
                app.sync.syncNow()
                router.finishDaily()
                return
            }
            app.leaderboard.submitIfEligible(result, language: app.settings.language)
            app.sync.syncNow()
            router.showGameOver(result)
        }
        .onDisappear {
            engine?.timer.stop()
            holdTask?.cancel()
            bannerTask?.cancel()
            revealTask?.cancel()
            toastTask?.cancel()
        }
        .wfSheet(isPresented: $isAskingToExit, onDismiss: finishExitPrompt) {
            ExitGameSheet(
                title: daily == nil ? L10n.exitGame : L10n.dailyExitTitle,
                message: daily == nil ? L10n.gameExitMessage : L10n.dailyExitMessage,
                onKeepPlaying: {
                    isAskingToExit = false
                },
                onEnd: {
                    isExitConfirmed = true
                    isAskingToExit = false
                })
        }
        .wfSheet(isPresented: $isShowingOutOfHints, onDismiss: {
            engine?.refreshHints()
            engine?.timer.resume(.dialog)
            // Closed without buying or watching: no interstitial right after it (Phase 8).
            if !didEarnRewardedHint, !app.store.isPro { app.ads.purchasePromptDismissed() }
            didEarnRewardedHint = false
        }) {
            OutOfHintsSheet(onRewardedHint: {
                didEarnRewardedHint = true
                engine?.refillHintsFromVideo()
            }, onKeepTrying: { isShowingOutOfHints = false })
        }
        .wfSheet(item: $extraTimeOffer, onDismiss: {
            // No reward (closed, skipped or failed video): the game ends now.
            if engine?.isAwaitingExtraTime == true { engine?.endGame() }
            engine?.timer.resume(.dialog)
        }) { offer in
            ExtraTimeSheet(score: offer.score, best: offer.best, onExtraTime: {
                engine?.extendTime(seconds: AdPolicy.extraTimeSeconds)
            }, onClose: { extraTimeOffer = nil })
        }
    }

    // MARK: - Layout

    private func content(_ engine: GameEngine) -> some View {
        let shown = held ?? live(engine)
        return GeometryReader { proxy in
            let layout = GameLayout(size: proxy.size)
            VStack(spacing: 0) {
                header(engine)
                    .avoidsWindowControls(maxWidth: layout.contentWidth, padding: Ink.Space.screenFocused)
                progress(engine)
                GameStage(layout: layout, maxBoardSide: GameBoard.maxWidth(for: engine.gridSize) * layout.boardScale) {
                    // Each in its own container: a word sliding out must not count as a fifth view.
                    ZStack { clue(shown, layout) }
                    ZStack { answerRow(shown, engine, layout) }
                    ZStack { grid(shown, engine, layout) }
                    controlsOrBanner(engine)
                }
                .padding(.top, 22)
                .padding(.bottom, layout.isWide ? 16 : 0)
            }
            .padding(.horizontal, Ink.Space.screenFocused)
            .frame(maxWidth: layout.contentWidth)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }

    @ViewBuilder
    private func progress(_ engine: GameEngine) -> some View {
        if engine.daily != nil {
            SegmentedProgress(total: DailyPicker.wordsPerDay, completed: engine.dailyWordIndex, segmentWidth: 44)
                .padding(.top, 12)
                .accessibilityElement()
                .accessibilityLabel(L10n.dailyWordOf(min(engine.dailyWordIndex + 1, DailyPicker.wordsPerDay),
                                                     DailyPicker.wordsPerDay))
        } else if !engine.mode.isFreeplay, let total = engine.mode.seconds, total > 0 {
            ProgressTrack(value: Double(engine.secondsLeft) / Double(total),
                          track: Ink.surfaceRaised, height: 6, animation: Motion.timerBar)
                .padding(.top, 12)
                .accessibilityHidden(true)
        }
    }

    private func controlsOrBanner(_ engine: GameEngine) -> some View {
        ZStack(alignment: .top) {
            // Hidden under the banner, not removed: the board is sized by what the controls leave.
            VStack(spacing: 0) {
                controls(engine)
                Text(L10n.gameHelperSwipe)
                    .textStyle(.footnoteRegular)
                    .foregroundStyle(Ink.textSubtle)
                    .multilineTextAlignment(.center)
                    .padding(.top, 12)
            }
            .opacity(banner == nil ? 1 : 0)
            .allowsHitTesting(banner == nil)
            .accessibilityHidden(banner != nil)
            if let banner {
                solvedBanner(banner)
                    .wfTransition(.scale(scale: 0.9).combined(with: .opacity))
            }
        }
    }

    private func header(_ engine: GameEngine) -> some View {
        let isWarning = engine.mode.isTimed && engine.secondsLeft <= Motion.timerWarningSeconds
        return HStack(spacing: 0) {
            IconCircleButton(systemImage: "xmark", accessibilityLabel: L10n.gameLeave, iconWeight: .bold) {
                askToExit()
            }
            Spacer(minLength: 8)
            HStack(spacing: 8) {
                if engine.daily != nil {
                    HStack(spacing: 8) {
                        Image(systemName: "calendar")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(Ink.ember)
                            .accessibilityHidden(true)
                        Text(DailySummary.clock(engine.dailyClockSeconds))
                            .textStyle(.timer)
                            .monospacedDigit()
                            .foregroundStyle(Ink.text)
                            .contentTransition(.numericText())
                            .accessibilityLabel(L10n.dailyClock(DailySummary.clock(engine.dailyClockSeconds)))
                    }
                    if isShowingPenalty {
                        Chip(L10n.dailyPenalty(shownPenalty), style: .penalty)
                            .wfTransition(.asymmetric(
                                insertion: .move(edge: .bottom).combined(with: .opacity),
                                removal: .move(edge: .top).combined(with: .opacity)))
                    }
                } else if engine.mode == .review {
                    // Review of missed words (Phase 9): no clock, like Zen.
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(Ink.ember)
                        .accessibilityHidden(true)
                    Text(L10n.wordsReviewMode)
                        .textStyle(.cardTitle)
                        .foregroundStyle(Ink.text)
                        .lineLimit(1)
                } else if engine.mode.isFreeplay {
                    Image(systemName: "infinity")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(Ink.ember)
                        .accessibilityHidden(true)
                    Text(L10n.freeplay)
                        .textStyle(.cardTitle)
                        .foregroundStyle(Ink.text)
                        .lineLimit(1)
                } else {
                    HStack(spacing: 8) {
                        Image(systemName: "timer")
                            .font(.system(size: 19, weight: .semibold))
                            .foregroundStyle(Ink.ember)
                            .accessibilityHidden(true)
                        Text(Self.format(engine.secondsLeft))
                            .textStyle(.timer)
                            .monospacedDigit()
                            .foregroundStyle(isWarning ? Ink.ember : Ink.text)
                            .accessibilityLabel(L10n.gameTimeLeft(Self.format(engine.secondsLeft)))
                    }
                    .timerPulse(trigger: isWarning ? engine.secondsLeft : -1)
                    .wfAnimation(Motion.fade, value: isWarning)
                    if isShowingPenalty {
                        Chip(L10n.gamePenalty(shownPenalty), style: .penalty)
                            .wfTransition(.asymmetric(
                                insertion: .move(edge: .bottom).combined(with: .opacity),
                                removal: .move(edge: .top).combined(with: .opacity)))
                    }
                }
            }
            Spacer(minLength: 8)
            Chip("\(engine.score)", systemImage: "star.fill", style: .score)
                .frame(minWidth: Ink.Size.minTouch)
                .contentTransition(.numericText(value: Double(engine.score)))
                .wfAnimation(Motion.score, value: engine.score)
                .overlay(alignment: .top) {
                    if isShowingPlusOne {
                        FloatUpLabel(text: "+1")
                            .id(plusOneID)
                            .offset(y: -18)
                    }
                }
                .accessibilityLabel(L10n.gameWordsFound(engine.score))
        }
        .frame(height: 44)
    }

    private func clue(_ shown: DisplayedWord, _ layout: GameLayout) -> some View {
        VStack(spacing: 14) {
            if let category = shown.category {
                Chip(category, style: .category)
            }
            Text(shown.clue)
                .textStyle(.clue.scaled(by: layout.clueScale))
                .foregroundStyle(Ink.text)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 8)
        }
        .frame(maxWidth: .infinity)
        .id(shown.serial)
        .wfTransition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 12)), removal: .opacity))
        .wfAnimation(Motion.newWord, value: shown.serial)
    }

    private func answerRow(_ shown: DisplayedWord, _ engine: GameEngine, _ layout: GameLayout) -> some View {
        let count = shown.slots.count
        let slotScale = layout.slotScale
        let needed = CGFloat(count) * Ink.Size.slotWidth * slotScale + CGFloat(max(count - 1, 0)) * Ink.Space.slotGap
        let scale = needed > 0 ? min(1, slotRowWidth / needed) : 1
        return HStack(spacing: Ink.Space.slotGap) {
            ForEach(0..<count, id: \.self) { position in
                let letter = shown.slots[position]
                ZStack {
                    AnswerSlot(state: .empty, scale: slotScale)
                    if !letter.isEmpty {
                        AnswerSlot(letter: letter, state: shown.isSolved ? .solved : .filled, scale: slotScale)
                            .id(letter)
                            .wfTransition(.asymmetric(
                                insertion: .offset(y: 28).combined(with: .scale(scale: 0.5)).combined(with: .opacity),
                                removal: .offset(y: 16).combined(with: .opacity)))
                    }
                }
            }
        }
        .fixedSize()
        .animation(Motion.tilePop, value: shown.slots)
        .animation(Motion.tilePop, value: shown.isSolved)
        .scaleEffect(scale)
        // Lay out at the scaled size, so a long word (10+ letters) never widens the screen past its margins.
        .frame(width: needed * scale, height: Ink.Size.slotHeight * slotScale * scale)
        // `minWidth: 0`: the row reports the space it has, not its own width, when the window gets narrower.
        .frame(minWidth: 0, maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { slotRowWidth = $0 }
        .wordBounce(trigger: bounceCount)
        .shake(shakes)
        .id(shown.serial)
        .transition(.opacity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.gameAnswer(answerText(shown)))
        .accessibilityAction(named: L10n.deleteLetter) { removeLastLetter(engine) }
        .accessibilityAction(named: L10n.clearWord) { clear(engine) }
    }

    private func grid(_ shown: DisplayedWord, _ engine: GameEngine, _ layout: GameLayout) -> some View {
        GameBoard(
            board: shown.board,
            size: engine.gridSize,
            isInteractive: held == nil,
            maxScale: layout.boardScale,
            dropsIn: boardMotion == .drop,
            hintTrigger: hintCount,
            wrongTrigger: wrongCount,
            onTap: { tap($0, engine) },
            onEnter: { enter($0, engine) },
            onInactiveTouch: endHold)
            .id(shown.board.serial)
            .wfTransition(boardMotion == .slide
                          ? .asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity),
                                        removal: .move(edge: .leading).combined(with: .opacity))
                          : .asymmetric(insertion: .identity, removal: .opacity))
            .frame(maxWidth: GameBoard.maxWidth(for: engine.gridSize) * layout.boardScale)
            .overlay(alignment: .bottom) {
                if let toast {
                    toastView(toast)
                        .padding(.bottom, 8)
                        .wfTransition(.move(edge: .bottom).combined(with: .opacity))
                        .accessibilityAddTraits(.isStaticText)
                }
            }
            // Hides the boards sliding in and out, but not the larger current tile at the board's edge.
            .padding(6)
            .clipped()
            .padding(-6)
    }

    private func toastView(_ toast: Toast) -> some View {
        switch toast {
        case .noHintsForWord:
            Chip(L10n.noHintsLeft, systemImage: "lightbulb.slash", style: Self.toastStyle)
        case .answer(let word):
            Chip(L10n.gameSkippedAnswer(word), systemImage: "eye", style: Self.toastStyle)
        }
    }

    private func controls(_ engine: GameEngine) -> some View {
        HStack(spacing: 10) {
            IconCircleButton(systemImage: "arrow.uturn.backward", accessibilityLabel: L10n.deleteLetter,
                             size: 56, iconSize: 22, shape: .rounded(Ink.Radius.buttonLarge)) {
                // Also runs when a long press is released; the answer is empty by then.
                removeLastLetter(engine)
            }
            .simultaneousGesture(LongPressGesture(minimumDuration: Motion.clearPressDuration).onEnded { _ in
                clear(engine)
            })
            .accessibilityAction(named: L10n.clearWord) { clear(engine) }

            // Longer labels ("Підказка") drop the bulb before they would truncate or wrap mid-word.
            ViewThatFits(in: .horizontal) {
                hintButton(engine, systemImage: "lightbulb")
                hintButton(engine, systemImage: nil)
            }

            Button {
                skip(engine)
            } label: {
                Text(L10n.gameSkip)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .buttonStyle(.outline(trailingSystemImage: "chevron.forward.2"))
        }
    }

    private func hintButton(_ engine: GameEngine, systemImage: String?) -> some View {
        let cost = engine.hintsLeft > 0 ? engine.nextHintPenalty : nil
        return Button {
            hint(engine)
        } label: {
            HStack(spacing: 8) {
                VStack(spacing: 0) {
                    Text(L10n.gameHint)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    // What the next hint costs, before the tap (nothing in Freeplay and Review).
                    if let cost {
                        Text(engine.daily == nil ? L10n.gamePenalty(cost) : L10n.dailyPenalty(cost))
                            .textStyle(.captionStrong)
                            .lineLimit(1)
                            .contentTransition(.numericText(value: Double(cost)))
                    }
                }
                Chip("\(engine.hintsLeft)", style: .count)
                    .contentTransition(.numericText(value: Double(engine.hintsLeft)))
            }
        }
        .buttonStyle(HintButtonStyle(systemImage: systemImage))
        .accessibilityValue([L10n.gameHintsLeft(engine.hintsLeft), cost.map(L10n.gameHintCost)]
            .compactMap { $0 }.joined(separator: ". "))
    }

    /// "LINGUIST · +1 word, no hints ★★★" (mockup) in place of the controls. Tap to dismiss.
    private func solvedBanner(_ outcome: WordOutcome) -> some View {
        Button {
            hideBanner()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "checkmark")
                    .font(.system(size: 18, weight: .heavy))
                    .accessibilityHidden(true)
                Text(L10n.gameSolvedBanner(word: outcome.word.uppercased(), hints: outcome.hintsUsed)
                     + " " + String(repeating: "★", count: outcome.stars))
                    .textStyle(.buttonLarge)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .foregroundStyle(Ink.success)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity)
            .frame(height: Ink.Size.buttonLarge)
            .background(Ink.successBackground, in: RoundedRectangle(cornerRadius: Ink.Radius.buttonLarge, style: .continuous))
        }
        .buttonStyle(.pressScale)
        .accessibilityLabel(L10n.gameSolvedA11y(word: outcome.word, stars: outcome.stars))
    }

    // MARK: - Derived state

    private func live(_ engine: GameEngine) -> DisplayedWord {
        let word = engine.guessWord
        let count = word.word.count
        var slots = engine.slots.map { engine.tiles[$0].letter }
        if slots.count < count { slots += Array(repeating: "", count: count - slots.count) }
        return DisplayedWord(
            serial: engine.wordSerial,
            clue: word.description,
            category: word.category.map { "\($0.name) · \(L10n.gameComplexity(word.complexity))" },
            slots: Array(slots.prefix(count)),
            isSolved: false,
            board: BoardSnapshot(serial: engine.wordSerial, letters: engine.tiles.map(\.letter),
                                 path: engine.selectedPath, hinted: revealedTile))
    }

    private func answerText(_ shown: DisplayedWord) -> String {
        let letters = shown.slots.joined()
        return letters.isEmpty ? L10n.gameAnswerEmpty : letters
    }

    static func format(_ seconds: Int) -> String {
        String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }

    private static let toastStyle = ChipStyle(
        foreground: Ink.teal, background: Ink.tealBackground,
        textStyle: .calloutStrong, horizontalPadding: 16, verticalPadding: 10, radius: Ink.Radius.row)

    // MARK: - Player actions (all synchronous; the engine never blocks)

    private func tap(_ index: Int, _ engine: GameEngine) {
        touchLetter(engine) { engine.tapTile(at: index) }
    }

    private func enter(_ index: Int, _ engine: GameEngine) {
        touchLetter(engine) { engine.extendPath(to: index) }
    }

    /// Letters are the only thing in the app with haptic and sound, and only when the answer changed.
    private func touchLetter(_ engine: GameEngine, _ action: () -> Void) {
        // Solved earlier in the same swipe: the engine is already on the next word.
        guard held == nil else { return }
        let before = engine.selectedPath
        withWFAnimation(Motion.tilePop, reduceMotion: reduceMotion, action)
        if held != nil || engine.selectedPath != before { app.feedback.letterTap() }
    }

    private func removeLastLetter(_ engine: GameEngine) {
        guard held == nil, !engine.selectedPath.isEmpty else { return }
        withWFAnimation(Motion.undo, reduceMotion: reduceMotion) { engine.removeLastLetter() }
    }

    private func clear(_ engine: GameEngine) {
        endHold()
        withWFAnimation(Motion.undo, reduceMotion: reduceMotion) { engine.clearAnswer() }
    }

    private func hint(_ engine: GameEngine) {
        endHold()
        engine.hint()
    }

    private func skip(_ engine: GameEngine) {
        endHold()
        withWFAnimation(Motion.skip, reduceMotion: reduceMotion) { engine.skipWord() }
    }

    // MARK: - Events

    private func handle(_ event: GameEvent, _ engine: GameEngine) {
        switch event {
        case .correctWord(let outcome):
            endReveal()
            // Read before the engine loads the next word (events are sent first).
            var solved = live(engine)
            solved.isSolved = true
            solved.slots = outcome.path.map { outcome.letters[$0] }
            solved.board = BoardSnapshot(serial: engine.wordSerial, letters: outcome.letters,
                                         path: outcome.path, hinted: nil, isSolved: true)
            held = solved
            boardMotion = .drop
            bounceCount += 1
            showPlusOne()
            withWFAnimation(Motion.banner, reduceMotion: reduceMotion) { banner = outcome }
            holdTask?.cancel()
            holdTask = Task {
                try? await Task.sleep(for: .seconds(Motion.correctHold(count: outcome.path.count)))
                guard !Task.isCancelled else { return }
                endHold()
            }
            bannerTask?.cancel()
            bannerTask = Task {
                try? await Task.sleep(for: .seconds(Motion.solvedBannerDuration))
                guard !Task.isCancelled else { return }
                hideBanner()
            }
        case .wrongWord:
            wrongCount += 1
            withAnimation(Motion.shake) { shakes += 1 }
        case .wordSkipped(let outcome):
            endReveal()
            boardMotion = .slide
            showToast(.answer(outcome.word.uppercased()))
        case .hintShown(let tile):
            showHint(tile)
        case .penalty(let seconds):
            showPenalty(seconds)
        case .timeUp(let best):
            engine.timer.pause(.dialog) // the "+30 s" clock stays still under the offer and the video
            extraTimeOffer = ExtraTimeOffer(score: engine.score, best: best)
        case .hintsExhausted(let daily):
            app.analytics.track(.hintsExhausted(isPro: app.store.isPro))
            if daily && !app.store.isPro {
                presentOutOfHints(engine)
            } else {
                showToast(.noHintsForWord)
            }
        }
    }

    /// Shows the live word again: the held board fades and the next word's tiles drop in.
    private func endHold() {
        holdTask?.cancel()
        holdTask = nil
        guard held != nil else { return }
        withWFAnimation(Motion.newWord, reduceMotion: reduceMotion) { held = nil }
        // The new board already took its insertion transition; later boards slide (skip) by default.
        Task {
            try? await Task.sleep(for: .milliseconds(100))
            if held == nil { boardMotion = .slide }
        }
    }

    /// Shows the revealed letter as a hint, then as a selected letter. Another hint moves straight on.
    private func showHint(_ tile: Int) {
        hintCount += 1
        revealedTile = tile
        revealTask?.cancel()
        revealTask = Task {
            try? await Task.sleep(for: .seconds(Motion.hintReveal))
            guard !Task.isCancelled else { return }
            revealedTile = nil
        }
    }

    private func endReveal() {
        revealTask?.cancel()
        revealedTile = nil
    }

    private func hideBanner() {
        bannerTask?.cancel()
        bannerTask = nil
        withWFAnimation(Motion.banner, reduceMotion: reduceMotion) { banner = nil }
    }

    private func showPlusOne() {
        plusOneID += 1
        let id = plusOneID
        isShowingPlusOne = true
        Task {
            try? await Task.sleep(for: .seconds(Motion.maxDuration + 0.1))
            if plusOneID == id { isShowingPlusOne = false }
        }
    }

    private func showPenalty(_ seconds: Int) {
        shownPenalty = seconds
        penaltyID += 1
        let id = penaltyID
        withWFAnimation(Motion.penaltyChip, reduceMotion: reduceMotion) { isShowingPenalty = true }
        Task {
            try? await Task.sleep(for: .seconds(Motion.penaltyChipVisible))
            guard penaltyID == id else { return }
            withWFAnimation(Motion.penaltyChip, reduceMotion: reduceMotion) { isShowingPenalty = false }
        }
    }

    private func showToast(_ value: Toast) {
        toastTask?.cancel()
        withWFAnimation(Motion.banner, reduceMotion: reduceMotion) { toast = value }
        toastTask = Task {
            try? await Task.sleep(for: .seconds(Motion.toastDuration))
            guard !Task.isCancelled else { return }
            withWFAnimation(Motion.fade, reduceMotion: reduceMotion) { toast = nil }
        }
    }

    private func presentOutOfHints(_ engine: GameEngine) {
        engine.timer.pause(.dialog)
        app.analytics.track(.paywallShown(source: .outOfHints))
        isShowingOutOfHints = true
    }

    // MARK: - Lifecycle

    private func startIfNeeded() {
        guard engine == nil, let repository = app.repository else { return }
        // The very first game starts (and its clock runs) only after the practice round.
        if app.settings.isFirstGame {
            isShowingHowTo = true
            return
        }
        let store = app.store
        // Options that are locked again (e.g. after a refund) fall back to the standard ones.
        let locks = SetupLocks(isPro: store.isPro, freeCategoryIds: repository.freeCategoryIds())
        let setup = locks.effective(app.settings.gameSetup)
        let engine = GameEngine(
            data: repository,
            hints: HintPolicy(isPro: { store.isPro }),
            isPro: { store.isPro },
            setup: setup,
            daily: daily)
        engine.onEvent = { [weak engine] event in
            guard let engine else { return }
            handle(event, engine)
        }
        if daily == nil {
            let ads = app.ads
            engine.offersExtraTime = { mode, score, best in
                ads.canOfferExtraTime(mode: mode, score: score, previousBest: best)
            }
        }
        boardMotion = .drop
        self.engine = engine
        app.analytics.track(.gameStarted(mode: mode))
        if daily == nil, mode != .review {
            app.analytics.track(.gameSetup(setup))
            app.settings.lastMode = mode
        }
        engine.start(mode: mode)

        #if DEBUG
        applyDebugState(engine)
        #endif
    }

    private func finishHowTo() {
        app.settings.isFirstGame = false
        withAnimation(Motion.fade) { isShowingHowTo = false }
        startIfNeeded()
    }

    #if DEBUG
    /// `-wfScreen outOfHints` opens the sheet; `-wfGameState midWord|hint|solved` sets up a state for screenshots.
    private func applyDebugState(_ engine: GameEngine) {
        if DebugLaunch.screen == .outOfHints {
            presentOutOfHints(engine)
        }
        if DebugLaunch.screen == .extraTime {
            engine.timer.pause(.dialog)
            extraTimeOffer = ExtraTimeOffer(score: 9, best: 12)
        }
        let state = UserDefaults.standard.string(forKey: "wfGameState")
        let path = engine.answerPath
        switch state {
        case "midWord":
            engine.selectPath(Array(path.prefix(max(1, path.count - 3))))
        case "hint":
            engine.selectPath(Array(path.prefix(max(1, path.count - 3))))
            engine.hint()
        case "solved":
            engine.selectPath(path)
            holdTask?.cancel() // keep the solved board on screen
            bannerTask?.cancel()
        default:
            break
        }
    }
    #endif

    private func askToExit() {
        guard engine != nil else { return }
        engine?.timer.pause(.dialog)
        isExitConfirmed = false
        isAskingToExit = true
    }

    /// Runs once the exit sheet is gone (button or swipe down).
    private func finishExitPrompt() {
        if isExitConfirmed {
            isExitConfirmed = false
            engine?.endGame()
        } else {
            engine?.timer.resume(.dialog)
        }
    }
}

/// "Exit game?" confirmation as a design-system bottom sheet.
private struct ExitGameSheet: View {
    let title: String
    let message: String
    let onKeepPlaying: () -> Void
    let onEnd: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .textStyle(.title)
                .foregroundStyle(Ink.text)
                .accessibilityAddTraits(.isHeader)
            Text(message)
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
