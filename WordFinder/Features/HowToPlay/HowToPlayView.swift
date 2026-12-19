import SwiftUI

/// "How to play" as a full-screen practice round: trace a word after the animated finger, solve one with
/// a hint, then a short summary. Shown before the first game and from Me.
struct HowToPlayView: View {
    /// Opened again from Me: "Skip" closes it and the last button says "Close" instead of "Play".
    var isReplay = false
    let onClose: () -> Void

    @Environment(AppModel.self) private var app
    @State private var round: PracticeRound?

    var body: some View {
        ZStack {
            Ink.background.ignoresSafeArea()
            if let round {
                GeometryReader { proxy in
                    PracticeRoundView(round: round, isReplay: isReplay, layout: GameLayout(size: proxy.size), onClose: onClose)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .onAppear {
            if round == nil { round = PracticeRound(language: app.settings.language) }
        }
    }
}

private struct PracticeRoundView: View {
    let round: PracticeRound
    let isReplay: Bool
    let layout: GameLayout
    let onClose: () -> Void

    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Letters traced by the finger, or nil while there is no demo.
    @State private var demoCount: Int?
    /// Counts touches, so each one restarts the wait for the demo.
    @State private var touches = 0
    @State private var hintedTile: Int?
    @State private var hintCount = 0
    @State private var wrongCount = 0
    @State private var shakes: CGFloat = 0
    @State private var bounces = 0

    var body: some View {
        VStack(spacing: 0) {
            header
                .avoidsWindowControls(maxWidth: maxWidth, padding: Ink.Space.screenFocused)
            message
                .padding(.top, 18)
            if round.step == .ready {
                summary
                    .transition(.opacity)
            } else {
                practice
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, Ink.Space.screenFocused)
        .padding(.top, 8)
        .padding(.bottom, 16)
        .frame(maxWidth: maxWidth, maxHeight: layout.isRegular ? 960 : .infinity, alignment: .top)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .wfAnimation(Motion.fade, value: round.step)
        .task(id: demoKey) { await runDemo() }
        .task(id: round.isSolved) { await leaveSolvedWord() }
        .task(id: round.mistake) { await clearWrongWord() }
        .task(id: hintCount) { await endReveal() }
        .onChange(of: text) { _, text in
            AccessibilityNotification.Announcement("\(text.title) \(text.body)").post()
        }
    }

    /// Only the practice board goes beside its clue in a wide window.
    private var maxWidth: CGFloat {
        guard layout.isRegular else { return 480 }
        return layout.isWide && round.step != .ready ? 960 : 600
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 16) {
            HStack(spacing: 6) {
                ForEach(PracticeRound.Step.allCases, id: \.self) { step in
                    ProgressTrack(value: progress(of: step), height: 6)
                }
            }
            .accessibilityHidden(true)
            if round.step != .ready {
                Button(L10n.howToSkip) {
                    if isReplay { onClose() } else { round.skipToEnd() }
                }
                .buttonStyle(GhostButtonStyle(fullWidth: false))
            }
        }
        .frame(minHeight: Ink.Size.minTouch)
    }

    private func progress(of step: PracticeRound.Step) -> Double {
        if round.step == .ready || step.rawValue < round.step.rawValue { return 1 }
        guard step == round.step else { return 0 }
        return round.isSolved ? 1 : 0.35
    }

    // MARK: - Message

    private struct Message: Equatable {
        var title: String
        var body: String
    }

    private var text: Message {
        let mistake: String? = switch round.mistake {
        case .notTouching: L10n.howToNotTouching
        case .wrongWord: L10n.howToWrongWord
        case nil: nil
        }
        switch round.step {
        case .trace:
            return round.isSolved
                ? Message(title: L10n.howToTraceSolvedTitle, body: L10n.howToTraceSolvedText)
                : Message(title: L10n.howToTraceTitle, body: mistake ?? L10n.howToTraceText)
        case .hint:
            return round.isSolved
                ? Message(title: L10n.howToHintSolvedTitle, body: L10n.howToHintSolvedText)
                : Message(title: L10n.howToHintTitle,
                          body: mistake ?? (round.hasUsedHint ? L10n.howToHintFinish : L10n.howToHintText))
        case .ready:
            return Message(title: L10n.howToReadyTitle, body: L10n.howToReadyText)
        }
    }

    private var message: some View {
        let text = text
        return VStack(spacing: 8) {
            Text(text.title)
                .textStyle(.hero)
                .foregroundStyle(round.isSolved ? Ink.success : Ink.text)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .accessibilityAddTraits(.isHeader)
                .id(text.title)
                .transition(.opacity)
            // Two lines are always reserved, so the board never moves when the text changes.
            Text(text.body)
                .textStyle(.dailyRowTitle)
                .foregroundStyle(round.mistake == nil ? Ink.textSecondary : Ink.emberSoft)
                .lineLimit(2, reservesSpace: true)
                .minimumScaleFactor(0.8)
                .id(text.body)
                .transition(.opacity)
                .shake(shakes)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .wfAnimation(Motion.fade, value: text)
    }

    // MARK: - Practice

    private var practice: some View {
        GameStage(layout: layout, maxBoardSide: GameBoard.maxWidth(for: PracticeRound.gridSize) * layout.boardScale,
                  answerSpacing: 18, boardSpacing: 22, controlsSpacing: 16, pinsControls: true) {
            VStack(spacing: 2) {
                Text(L10n.howToClue)
                    .textStyle(.footnote)
                    .foregroundStyle(Ink.emberSoft)
                Text(round.word.clue)
                    .textStyle(.section)
                    .foregroundStyle(Ink.text)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 14)
            .padding(.horizontal, 18)
            .frame(maxWidth: .infinity)
            .background(Ink.surface, in: RoundedRectangle(cornerRadius: Ink.Radius.card, style: .continuous))
            .accessibilityElement(children: .combine)

            answerRow

            board

            // The button's place is kept on the first step too.
            ZStack {
                if round.step == .hint, !round.isSolved {
                    Button(L10n.gameHint, action: takeHint)
                        .buttonStyle(.hint)
                        .invitePulse(!round.hasUsedHint, color: Ink.teal, cornerRadius: Ink.Radius.buttonLarge)
                        .transition(.opacity)
                }
            }
            .frame(height: Ink.Size.buttonLarge)
            .wfAnimation(Motion.fade, value: round.isSolved)
        }
        .padding(.top, 12)
        .id(round.step)
    }

    private var answerRow: some View {
        let path = shownPath
        return HStack(spacing: Ink.Space.slotGap) {
            ForEach(round.word.answer.indices, id: \.self) { position in
                ZStack {
                    AnswerSlot(state: .empty, scale: layout.slotScale)
                    if position < path.count {
                        AnswerSlot(letter: round.word.letters[path[position]], state: round.isSolved ? .solved : .filled,
                                   scale: layout.slotScale)
                            .id(path[position])
                            .wfTransition(.asymmetric(
                                insertion: .offset(y: 28).combined(with: .scale(scale: 0.5)).combined(with: .opacity),
                                removal: .offset(y: 16).combined(with: .opacity)))
                    }
                }
            }
        }
        .wfAnimation(Motion.tilePop, value: path)
        .wfAnimation(Motion.tilePop, value: round.isSolved)
        .wordBounce(trigger: bounces)
        .shake(shakes)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.gameAnswer(round.path.isEmpty
            ? L10n.gameAnswerEmpty : round.path.map { round.word.letters[$0] }.joined()))
    }

    private var board: some View {
        let size = PracticeRound.gridSize
        return GameBoard(
            board: BoardSnapshot(serial: round.step.rawValue, letters: round.word.letters, path: round.path,
                                 hinted: hintedTile, isSolved: round.isSolved),
            size: size,
            isInteractive: round.isPlayable,
            maxScale: layout.boardScale,
            hintTrigger: hintCount,
            wrongTrigger: wrongCount,
            onTap: tap,
            onEnter: enter)
            // The demo is drawn over the real board, which keeps getting the touches: the player's first
            // swipe counts from its first letter.
            .overlay {
                GameBoard(
                    board: BoardSnapshot(serial: round.step.rawValue, letters: round.word.letters, path: demoPath),
                    size: size, isInteractive: false, maxScale: layout.boardScale, dropsIn: false, onTap: { _ in }, onEnter: { _ in })
                    .overlay { if !reduceMotion { finger } }
                    .opacity(demoCount == nil ? 0 : 1)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: GameBoard.maxWidth(for: size) * layout.boardScale)
    }

    private var finger: some View {
        GeometryReader { proxy in
            let layout = GameBoard.layout(for: PracticeRound.gridSize)
            let scale = proxy.size.width / GameBoard.maxWidth(for: PracticeRound.gridSize)
            let count = demoCount ?? 0
            let tile = round.word.answer[min(max(count - 1, 0), round.word.answer.count - 1)]
            let pitch = (layout.tile + layout.gap) * scale
            Circle()
                .fill(Ink.text.opacity(0.35))
                .strokeBorder(Ink.text, lineWidth: 4)
                .frame(width: 52 * scale, height: 52 * scale)
                .shadow(color: Ink.background.opacity(0.5), radius: 9, y: 6)
                .position(x: CGFloat(tile % PracticeRound.gridSize) * pitch + layout.tile * scale / 2,
                          y: CGFloat(tile / PracticeRound.gridSize) * pitch + layout.tile * scale * 0.66)
                // Only a move along the path slides; the jump back to the first letter happens unseen.
                .animation(count > 1 ? Motion.demoFinger : nil, value: count)
                .opacity(count > 0 ? 1 : 0)
                .animation(Motion.fade, value: count > 0)
        }
    }

    // MARK: - Summary

    private var summary: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 10) {
                    ForEach(Array(round.words.enumerated()), id: \.offset) { row, word in
                        HStack(spacing: Ink.Space.tileGap) {
                            ForEach(Array(word.answer.enumerated()), id: \.offset) { column, tile in
                                LetterTile(letter: word.letters[tile], state: .solved)
                                    .frame(width: 52, height: 52)
                                    .dropIn(delay: Motion.newWordDelay(index: row * 5 + column))
                            }
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(word.word)
                    }
                    SettingsGroup {
                        fact(symbol: "lightbulb", tint: Ink.teal, fill: Ink.tealBackground, title: L10n.gameHint,
                             text: app.store.isPro ? L10n.howToReadyHintsTimed
                                 : L10n.howToReadyHints(freePerDay: HintPolicy.freeDailyLimit))
                        Rectangle().fill(Ink.separator).frame(height: 1).padding(.horizontal, 16)
                        fact(symbol: "chevron.forward.2", tint: Ink.textSecondary, fill: Ink.surfaceRaised,
                             title: L10n.gameSkip, text: L10n.howToReadySkip)
                    }
                    .padding(.top, 24)
                }
                .padding(.vertical, 12)
            }
            .scrollBounceBehavior(.basedOnSize)

            if isReplay {
                Button(L10n.close, action: onClose)
                    .buttonStyle(.primary(size: .large))
            } else {
                Button(L10n.play, action: onClose)
                    .buttonStyle(.primary(systemImage: "play.fill", size: .large))
            }
        }
    }

    private func fact(symbol: String, tint: Color, fill: Color, title: String, text: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 44, height: 44)
                .background(fill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .textStyle(.section)
                    .foregroundStyle(Ink.text)
                Text(text)
                    .textStyle(.body)
                    .foregroundStyle(Ink.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(16)
        .accessibilityElement(children: .combine)
    }

    // MARK: - Moves

    private func tap(_ index: Int) {
        touched()
        if round.tap(index) {
            app.feedback.letterTap()
            showOutcome()
        } else if round.mistake == .notTouching {
            shake()
        }
    }

    private func enter(_ index: Int) {
        touched()
        guard round.enter(index) else { return }
        app.feedback.letterTap()
        showOutcome()
    }

    private func takeHint() {
        guard let tile = round.hint() else { return }
        hintedTile = tile
        hintCount += 1
        showOutcome()
    }

    private func touched() {
        touches += 1
        demoCount = nil
        hintedTile = nil
    }

    private func showOutcome() {
        if round.isSolved {
            bounces += 1
        } else if round.mistake == .wrongWord {
            wrongCount += 1
            shake()
        }
    }

    private func shake() {
        withAnimation(Motion.shake) { shakes += 1 }
    }

    // MARK: - Timed steps (each restarts with its `.task(id:)`)

    private struct DemoKey: Equatable {
        var canRun: Bool
        var touches: Int
        var isStill: Bool
    }

    private var demoKey: DemoKey {
        DemoKey(canRun: round.step == .trace && round.path.isEmpty, touches: touches, isStill: reduceMotion)
    }

    private var demoPath: [Int] { Array(round.word.answer.prefix(demoCount ?? 0)) }
    private var shownPath: [Int] { demoCount == nil ? round.path : demoPath }

    /// The finger traces the word in a loop while the board is untouched.
    private func runDemo() async {
        demoCount = nil
        guard demoKey.canRun else { return }
        let length = round.word.answer.count
        do {
            try await Task.sleep(for: .seconds(touches == 0 ? Motion.demoStartDelay : Motion.demoIdle))
            if reduceMotion {
                demoCount = length
                return
            }
            while true {
                for count in 1...length {
                    demoCount = count
                    try await Task.sleep(for: .seconds(Motion.demoStep))
                }
                try await Task.sleep(for: .seconds(Motion.demoHold))
                demoCount = 0
                try await Task.sleep(for: .seconds(Motion.demoPause))
            }
        } catch {} // cancelled by a touch or by leaving the step
    }

    private func leaveSolvedWord() async {
        guard round.isSolved, (try? await Task.sleep(for: .seconds(Motion.practiceSolvedHold))) != nil else { return }
        hintedTile = nil
        round.advance()
    }

    private func clearWrongWord() async {
        guard round.mistake == .wrongWord,
              (try? await Task.sleep(for: .seconds(Motion.practiceWrongHold))) != nil else { return }
        round.retry()
    }

    private func endReveal() async {
        guard hintedTile != nil, (try? await Task.sleep(for: .seconds(Motion.hintReveal))) != nil else { return }
        hintedTile = nil
    }
}
