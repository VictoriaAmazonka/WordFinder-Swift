import SwiftUI

/// Play tab ("WordFinder Play screen redesign" mockup): logo header, Quick play with the Classic card
/// (a time button starts the game at once), Zen and today's Daily challenge.
struct HomeView: View {
    @Environment(AppModel.self) private var app
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header
                    .avoidsWindowControls()
                    .pageEntrance(0)
                if let newWords = app.remoteContent.bannerCounts[app.settings.language] {
                    NewWordsBanner(count: newWords, isPro: app.store.isPro) {
                        withAnimation(reduceMotion ? .easeOut(duration: Motion.fadeDuration) : Motion.banner) {
                            app.remoteContent.dismissBanner()
                        }
                    }
                    .padding(.top, 12)
                    .pageEntrance(1)
                    .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
                }
                quickPlayHeader
                    .padding(.top, 24)
                    .pageEntrance(1)
                ClassicCard { mode in
                    router.startGame(mode)
                }
                .padding(.top, 8)
                .pageEntrance(2)
                ZenRow {
                    router.startGame(.freeplay)
                }
                .padding(.top, 18)
                .pageEntrance(3)
                DailyRow()
                    .padding(.top, 18)
                    .pageEntrance(4)
            }
            .padding(.horizontal, Ink.Space.screen)
            .padding(.bottom, 24)
            .pageWidth()
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Ink.background)
        .animation(reduceMotion ? .easeOut(duration: Motion.fadeDuration) : Motion.banner,
                   value: app.remoteContent.bannerCounts)
    }

    // MARK: - Header

    private var header: some View {
        @Bindable var settings = app.settings
        return HStack(spacing: 8) {
            Text("\(Text(verbatim: "Word"))\(Text(verbatim: "Finder").foregroundStyle(Ink.ember))")
                .textStyle(.homeLogo)
                .foregroundStyle(Ink.text)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .accessibilityLabel(Text(verbatim: "WordFinder"))
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            LanguageFlagButton(selection: $settings.language)
            if app.leaderboard.isAvailable {
                IconCircleButton(systemImage: "trophy", accessibilityLabel: L10n.leaderboardTitle,
                                 iconSize: 18, iconWeight: .medium) {
                    let mode = LeaderboardMode(app.settings.lastMode) ?? .timed5
                    router.showLeaderboard(LeaderboardRequest(mode: mode, source: .home))
                }
            }
            IconCircleButton(systemImage: "gearshape", accessibilityLabel: L10n.settings,
                             iconSize: 19, iconWeight: .medium) {
                router.tab = .me
            }
        }
        .frame(height: 44)
    }

    private var quickPlayHeader: some View {
        HStack(spacing: 8) {
            Text(L10n.shellQuickPlay)
                .textStyle(.sectionLarge)
                .foregroundStyle(Ink.text)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            Button(L10n.shellCategories) {
                router.showCategories()
            }
            .buttonStyle(TextLinkButtonStyle(textStyle: .link))
        }
        .frame(minHeight: Ink.Size.minTouch)
    }
}

// MARK: - New words banner

/// Shown after a remote word pack added words in the player's language (Phase 4), until dismissed.
/// No mockup: a standard Home card with an ember icon tile, like the quick-play tiles.
private struct NewWordsBanner: View {
    let count: Int
    let isPro: Bool
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "sparkles")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(Ink.ember)
                .frame(width: 44, height: 44)
                .background(Ink.emberBackground, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.shellNewWordsTitle(count))
                    .textStyle(.sectionSmall)
                    .foregroundStyle(Ink.text)
                    .fixedSize(horizontal: false, vertical: true)
                Text(isPro ? L10n.shellNewWordsIncluded : L10n.shellNewWordsText)
                    .textStyle(.caption)
                    .foregroundStyle(Ink.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 4)
            IconCircleButton(systemImage: "xmark", accessibilityLabel: L10n.shellNewWordsDismiss,
                             iconSize: 14, fill: Ink.surfaceRaised, action: onDismiss)
        }
        .padding(EdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 12))
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardBackground(CardStyle(fill: Ink.surface, border: Ink.border, radius: Ink.Radius.card, padding: EdgeInsets()))
    }
}

// MARK: - Classic

/// Classic card: what the mode is, a preview board with a found word, and one button per game length.
private struct ClassicCard: View {
    let onStart: (GameMode) -> Void

    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    private let durations = [2, 5, 10]

    var body: some View {
        VStack(spacing: 20) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(L10n.shellClassic)
                        .textStyle(.modeTitle)
                        .foregroundStyle(Ink.text)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .padding(.vertical, -1.5) // 32 pt line height
                        .frame(minHeight: 32)
                        .accessibilityAddTraits(.isHeader)
                    Text(L10n.shellClassicText)
                        .textStyle(.calloutRegular)
                        .foregroundStyle(Ink.textMuted)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Text(L10n.shellTapTime)
                        .textStyle(.calloutStrong)
                        .foregroundStyle(Ink.text)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if !dynamicTypeSize.isAccessibilitySize { // the text needs the whole width
                    PreviewBoard(language: app.settings.language)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                ForEach(durations, id: \.self) { timeButton($0) }
            }
        }
        .padding(21) // 20 pt plus the 1 pt border
        .cardBackground(.hero)
    }

    private func timeButton(_ minutes: Int) -> some View {
        let mode = GameMode.timed(minutes: minutes)
        return Button {
            onStart(mode)
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(minutes.formatted()).textStyle(.minutes)
                Text(L10n.shellMinutesUnit).textStyle(.calloutStrong)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(Ink.onEmber)
            .padding(.bottom, 2)
            .frame(maxWidth: .infinity, minHeight: Ink.Size.button)
            .background(Ink.ember, in: RoundedRectangle(cornerRadius: Ink.Radius.button, style: .continuous))
        }
        .buttonStyle(.pressScale)
        .accessibilityLabel(Text(verbatim: "\(L10n.shellClassic), \(L10n.mode(mode))"))
    }
}

/// Decorative 5×5 board (176 pt) with one word in the player's word language, found letter by letter each time
/// the tab opens.
private struct PreviewBoard: View {
    let language: Language

    @Environment(\.isPageShown) private var isPageShown

    /// Cells of the found word, in path order: FOUND / СЛОВО.
    private static let path: [Int] = [1, 6, 7, 12, 13]

    private var letters: [String] {
        switch language {
        case .english: "TFERASOULIKANDEMRIPOETBSG".map(String.init)
        case .ukrainian: "ТСЕРАКЛОИНМАВОЕДРІПУЕТБСГ".map(String.init)
        }
    }

    var body: some View {
        Grid(horizontalSpacing: 5, verticalSpacing: 5) {
            ForEach(0..<5, id: \.self) { row in
                GridRow {
                    ForEach(0..<5, id: \.self) { column in
                        tile(row * 5 + column)
                    }
                }
            }
        }
        .frame(width: 176, height: 176)
        .accessibilityHidden(true)
    }

    private func tile(_ index: Int) -> some View {
        let step = Self.path.firstIndex(of: index)
        let isFound = step != nil && isPageShown
        let delay = Motion.previewTraceDelay(step: step ?? 0)
        return Text(letters[index])
            .textStyle(.previewLetter)
            .foregroundStyle(isFound ? Ink.textOnLight : Ink.textMuted)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(isFound ? Ink.teal : Ink.surfaceTile, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            // The color changes while the tile is edge-on, as on the game board.
            .wfAnimation(isFound ? Motion.flipColor.delay(delay + Motion.flipInDuration) : nil, value: isFound)
            .flipWave(isOn: isFound, delay: delay)
    }
}

// MARK: - Zen and Daily rows

private extension CardStyle {
    /// Home row card: `surface`, radius 24.
    static let homeRow = CardStyle(fill: Ink.surface, radius: Ink.Radius.cardLarge,
                                   padding: EdgeInsets(top: 12, leading: 20, bottom: 12, trailing: 16))
}

/// Zen: the whole row starts a game without a timer.
private struct ZenRow: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 16) {
                Image(systemName: "water.waves")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Ink.success)
                    .frame(width: 26, height: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.shellZen)
                        .textStyle(.modeRowTitle)
                        .foregroundStyle(Ink.text)
                    Text(L10n.shellZenCaption)
                        .textStyle(.calloutRegular)
                        .foregroundStyle(Ink.textMuted)
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "play.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Ink.textOnLight)
                    .frame(width: 44, height: 44)
                    .background(Ink.success, in: Circle())
            }
            .padding(CardStyle.homeRow.padding)
            .frame(maxWidth: .infinity, minHeight: 104)
            .cardBackground(.homeRow)
        }
        .buttonStyle(.pressScale)
        .accessibilityElement(children: .combine)
    }
}

/// Today's Daily challenge: number, progress and the time left; the whole row plays it.
/// Once today is played it shows the result ("4/5 · 1:42") and opens the Daily tab.
private struct DailyRow: View {
    @Environment(AppModel.self) private var app
    @Environment(Router.self) private var router
    @State private var isLoading = false

    var body: some View {
        let daily = app.daily
        let result = daily.todayResult.flatMap { $0.isOnTime ? $0 : nil }
        Button {
            if result == nil { play() } else { showResult() }
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("\(Text(L10n.dailyHomeTitle)) \(Text(verbatim: "#\(daily.today)").foregroundStyle(Ink.emberSoft))")
                        .textStyle(.dailyRowTitle)
                        .foregroundStyle(Ink.text)
                        .multilineTextAlignment(.leading)
                    HStack(spacing: 10) {
                        SegmentedProgress(total: DailyPicker.wordsPerDay, completed: result?.solved ?? 0,
                                          track: Ink.dash, segmentWidth: 18, height: 5, spacing: 4)
                            .accessibilityHidden(true)
                        status(result)
                            .textStyle(.footnoteLight)
                            .foregroundStyle(Ink.textMuted)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text(result == nil ? L10n.dailyHomePlay : L10n.dailyHomeResult)
                    .textStyle(.calloutStrong)
                    .foregroundStyle(Ink.emberSoft)
                    .lineLimit(1)
                    .fixedSize()
                    .opacity(isLoading ? 0 : 1)
                    .overlay { if isLoading { ProgressView().tint(Ink.emberSoft) } }
                    .padding(.horizontal, 16)
                    .frame(minHeight: 36)
                    .background(Ink.surfaceTile, in: Capsule())
            }
            .padding(CardStyle.homeRow.padding)
            .frame(maxWidth: .infinity, minHeight: 104)
            .cardBackground(.homeRow)
        }
        .buttonStyle(.pressScale)
        .disabled(isLoading)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func status(_ result: DailyResult?) -> some View {
        if let result {
            let clock = DailySummary.clock(result.seconds)
            Text(verbatim: "\(result.solved)/\(DailyPicker.wordsPerDay) · \(clock)")
                .accessibilityLabel(Text(L10n.dailyHomeDone(solved: result.solved, time: clock)))
        } else {
            TimelineView(.periodic(from: .now, by: 30)) { context in
                Text(DailyView.countdown(to: app.daily.nextPuzzleDate, from: context.date, style: L10n.dailyTimeLeft))
            }
        }
    }

    private func showResult() {
        router.tab = .daily
    }

    /// Loads today's puzzle (published or bundled) and plays it; without one, the Daily tab explains.
    private func play() {
        isLoading = true
        Task {
            let today = app.daily.today
            let puzzle = await app.daily.puzzle(today, language: app.settings.language)
            isLoading = false
            if let puzzle {
                app.analytics.track(.dailyStarted(number: today, source: puzzle.source.rawValue, isArchive: false))
                router.playDaily(puzzle)
            } else {
                router.tab = .daily
            }
        }
    }
}
