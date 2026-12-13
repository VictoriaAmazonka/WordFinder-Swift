import SwiftUI

/// Play tab (Main mockup): logo header, Daily challenge hero, Quick play modes, free-words progress.
struct HomeView: View {
    @Environment(AppModel.self) private var app
    @Environment(Router.self) private var router

    @State private var isChoosingDuration = false
    @State private var freeAnswered = 0
    @State private var freeTotal = 0
    @State private var proWords = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let isPro = app.store.isPro
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header
                if let newWords = app.remoteContent.bannerCounts[app.settings.language] {
                    NewWordsBanner(count: newWords, isPro: isPro) {
                        app.feedback.tap()
                        withAnimation(reduceMotion ? .easeOut(duration: Motion.fadeDuration) : Motion.banner) {
                            app.remoteContent.dismissBanner()
                        }
                    }
                    .padding(.top, 12)
                    .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
                    .onAppear { app.feedback.soft() }
                }
                DailyHeroCard()
                    .padding(.top, 18)

                HStack(alignment: .firstTextBaseline) {
                    Text(L10n.shellQuickPlay)
                        .textStyle(.section)
                        .foregroundStyle(Ink.text)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 8)
                    categoriesLink
                }
                .padding(.horizontal, 2)
                .padding(.top, 22)
                .padding(.bottom, 10)

                modeGrid

                if !isPro, freeTotal > 0 {
                    freeWordsCard
                        .padding(.top, 14)
                }
            }
            .padding(.horizontal, Ink.Space.screen)
            .padding(.bottom, 24)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Ink.background)
        .onAppear(perform: refresh)
        #if DEBUG
        .task { if DebugLaunch.screen == .classic { isChoosingDuration = true } }
        #endif
        .onChange(of: router.path.isEmpty) { _, isHome in if isHome { refresh() } }
        .onChange(of: isPro) { refresh() }
        .onChange(of: app.settings.language) { refresh() }
        .onChange(of: app.remoteContent.contentRevision) { refresh() }
        .animation(reduceMotion ? .easeOut(duration: Motion.fadeDuration) : Motion.banner,
                   value: app.remoteContent.bannerCounts)
        .wfSheet(isPresented: $isChoosingDuration) {
            ClassicDurationSheet(onStart: { mode in
                isChoosingDuration = false
                router.startGame(mode)
            }, onSetup: {
                isChoosingDuration = false
                router.showCategories()
            })
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 8) {
            Text("\(Text(verbatim: "Word"))\(Text(verbatim: "Finder").foregroundStyle(Ink.ember))")
                .textStyle(.logo)
                .foregroundStyle(Ink.text)
                .accessibilityLabel(Text(verbatim: "WordFinder"))
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            if app.daily.streak > 0 {
                StreakChip(days: app.daily.streak) {
                    app.feedback.tap()
                    router.tab = .daily
                }
            }
            if app.leaderboard.isAvailable {
                IconCircleButton(systemImage: "trophy", accessibilityLabel: L10n.leaderboardTitle) {
                    app.feedback.tap()
                    let mode = LeaderboardMode(app.settings.lastMode) ?? .timed5
                    router.showLeaderboard(LeaderboardRequest(mode: mode, source: .home))
                }
            }
            IconCircleButton(systemImage: "gearshape", accessibilityLabel: L10n.settings) {
                app.feedback.tap()
                router.tab = .me
            }
        }
        .frame(height: 44)
    }

    // MARK: - Quick play

    private var categoriesLink: some View {
        Button {
            app.feedback.tap()
            router.showCategories()
        } label: {
            Text(L10n.shellCategories)
                .textStyle(.calloutStrong)
                .foregroundStyle(Ink.teal)
                .frame(minHeight: Ink.Size.minTouch)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, -12) // keeps the 44 pt touch target without moving the section header
    }

    private var modeGrid: some View {
        Grid(horizontalSpacing: Ink.Space.gridGap, verticalSpacing: Ink.Space.gridGap) {
            GridRow {
                ModeTile(title: L10n.shellClassic, caption: L10n.shellClassicCaption,
                         systemImage: "timer", tint: Ink.teal) {
                    app.feedback.tap()
                    isChoosingDuration = true
                }
                ModeTile(title: L10n.shellSurvival, caption: L10n.shellSurvivalCaption,
                         systemImage: "bolt", tint: Ink.ember, isSoon: true)
            }
            GridRow {
                ModeTile(title: L10n.shellZen, caption: L10n.shellZenCaption,
                         systemImage: "water.waves", tint: Ink.success) {
                    app.feedback.tap()
                    router.startGame(.freeplay)
                }
                ModeTile(title: L10n.shellMultiWord, caption: L10n.shellMultiWordCaption,
                         systemImage: "square.grid.3x3", tint: Ink.gold, isSoon: true)
            }
        }
    }

    // MARK: - Free words

    private var freeWordsCard: some View {
        Button {
            app.feedback.tap()
            router.showPaywall(source: .home)
        } label: {
            VStack(spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Text(L10n.shellFreeWords(answered: freeAnswered, total: freeTotal))
                        .textStyle(.calloutHeavy)
                        .foregroundStyle(Ink.text)
                    Spacer(minLength: 8)
                    if proWords > 0 {
                        Text(L10n.shellUnlockWords(proWords.formatted()))
                            .textStyle(.footnoteHeavy)
                            .foregroundStyle(Ink.gold)
                    }
                }
                ProgressTrack(value: Double(freeAnswered) / Double(max(freeTotal, 1)), fill: Ink.gold)
            }
            .padding(EdgeInsets(top: 14, leading: 16, bottom: 14, trailing: 16))
            .cardBackground(.standard)
        }
        .buttonStyle(.pressScale)
    }

    private func refresh() {
        guard let repository = app.repository else { return }
        freeAnswered = repository.countAnswered(includePro: false)
        freeTotal = repository.countWords(includePro: false)
        proWords = repository.countProWords()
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

// MARK: - Daily hero

/// Daily challenge hero (Main mockup): "Daily challenge · #312", "5 words. Same for everyone.", the countdown to
/// the next puzzle, today's progress and "Play today's challenge" (starts it at once). Once today is played:
/// "Done for today: 4/5 in 1:42" and a button to the Daily tab.
private struct DailyHeroCard: View {
    @Environment(AppModel.self) private var app
    @Environment(Router.self) private var router
    @State private var isLoading = false

    var body: some View {
        let daily = app.daily
        let result = daily.todayResult.flatMap { $0.isOnTime ? $0 : nil }
        VStack(alignment: .leading, spacing: 0) {
            Text(L10n.dailyOverline(daily.today))
                .textStyle(.overline)
                .foregroundStyle(Ink.emberSoft)
            Text(L10n.shellDailyTitle)
                .textStyle(.hero)
                .foregroundStyle(Ink.text)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
                .padding(.bottom, 4)
            Group {
                if let result {
                    Text(L10n.dailyHomeDone(solved: result.solved, time: DailySummary.clock(result.seconds)))
                } else {
                    TimelineView(.periodic(from: .now, by: 30)) { context in
                        Text(DailyView.countdown(to: daily.nextPuzzleDate, from: context.date, style: L10n.dailyNewPuzzleIn))
                    }
                }
            }
            .textStyle(.callout)
            .foregroundStyle(Ink.textMuted)
            SegmentedProgress(total: DailyPicker.wordsPerDay, completed: result?.solved ?? 0)
                .padding(.vertical, 16)
                .accessibilityHidden(true)
            if result != nil {
                Button(L10n.dailySeeResult) {
                    app.feedback.tap()
                    router.tab = .daily
                }
                .buttonStyle(.secondary(systemImage: "calendar"))
            } else {
                Button(action: play) {
                    if isLoading { ProgressView().tint(Ink.onEmber) } else { Text(L10n.shellDailyPlay) }
                }
                .buttonStyle(.primary(systemImage: isLoading ? nil : "play.fill"))
                .disabled(isLoading)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(alignment: .topTrailing) {
            TilePattern()
                .rotationEffect(.degrees(12))
                .opacity(0.16)
                .offset(x: 30, y: -30)
                .accessibilityHidden(true)
        }
        .cardBackground(.hero)
    }

    /// Loads today's puzzle (published or bundled) and plays it; without one, the Daily tab explains.
    private func play() {
        app.feedback.tap()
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

/// Home streak chip (Main mockup): ember flame (flickers, `Motion+Daily`) and the streak, to the Daily tab.
private struct StreakChip: View {
    let days: Int
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "flame.fill")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Ink.ember)
                    .flameFlicker()
                Text(days.formatted())
                    .textStyle(.streak)
                    .foregroundStyle(Ink.emberSoft)
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }
            .padding(.horizontal, 12)
            .frame(height: 36)
            .background(Ink.emberBackground, in: Capsule())
            .frame(minHeight: Ink.Size.minTouch)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressScale)
        .accessibilityLabel(L10n.dailyDaysInARow(days))
    }
}

/// Decorative 4×3 grid of colored tiles behind the hero text.
private struct TilePattern: View {
    private let colors: [[Color]] = [
        [Ink.ember, Ink.teal, Ink.ember, Ink.text],
        [Ink.text, Ink.ember, Ink.teal, Ink.ember],
        [Ink.teal, Ink.text, Ink.ember, Ink.teal],
    ]

    var body: some View {
        Grid(horizontalSpacing: 6, verticalSpacing: 6) {
            ForEach(colors.indices, id: \.self) { row in
                GridRow {
                    ForEach(colors[row].indices, id: \.self) { column in
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(colors[row][column])
                            .frame(width: 34, height: 34)
                    }
                }
            }
        }
    }
}

// MARK: - Mode tile

/// Quick-play tile: 84 pt, `surface`, radius 20, padding 14; icon on top, title 15/800 and caption 12 muted at the bottom.
private struct ModeTile: View {
    let title: String
    let caption: String
    let systemImage: String
    let tint: Color
    var isSoon = false
    var action: (() -> Void)? = nil

    var body: some View {
        Button {
            action?()
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    Image(systemName: systemImage)
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(tint)
                        .frame(width: 22, height: 22)
                        .accessibilityHidden(true)
                    Spacer(minLength: 4)
                    if isSoon { SoonChip() }
                }
                Spacer(minLength: 4)
                Text(title)
                    .textStyle(.sectionSmall)
                    .foregroundStyle(Ink.text)
                    .lineLimit(1)
                Text(caption)
                    .textStyle(.caption)
                    .foregroundStyle(Ink.textMuted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 84, alignment: .leading)
            .cardBackground(CardStyle(fill: Ink.surface, radius: Ink.Radius.card, padding: EdgeInsets()))
        }
        .buttonStyle(.pressScale)
        .disabled(action == nil)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Classic duration sheet

/// Bottom sheet for Classic: pick 2 · 5 · 10 minutes (shows the best score for each).
private struct ClassicDurationSheet: View {
    let onStart: (GameMode) -> Void
    /// Opens Categories & difficulty.
    let onSetup: () -> Void

    @Environment(AppModel.self) private var app
    private let durations = [2, 5, 10]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 14) {
                Image(systemName: "timer")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(Ink.teal)
                    .frame(width: 56, height: 56)
                    .background(Ink.tealBackground, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.shellClassic)
                        .textStyle(.title)
                        .foregroundStyle(Ink.text)
                        .accessibilityAddTraits(.isHeader)
                    Text(L10n.shellClassicSheetSubtitle)
                        .textStyle(.callout)
                        .foregroundStyle(Ink.textMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Text(L10n.gameDuration)
                .textStyle(.groupLabel)
                .foregroundStyle(Ink.textMuted)
                .padding(.top, 22)
                .padding(.bottom, 8)

            HStack(spacing: 8) {
                ForEach(durations, id: \.self) { minutes in
                    durationButton(minutes)
                }
            }

            setupRow
                .padding(.top, 12)
        }
        .padding(.bottom, 8)
    }

    /// The current Categories & difficulty choice; opens the screen.
    private var setupRow: some View {
        Button {
            app.feedback.tap()
            onSetup()
        } label: {
            HStack(spacing: 8) {
                Text(setupSummary)
                    .textStyle(.calloutStrong)
                    .foregroundStyle(Ink.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 8)
                Text(L10n.categoriesChange)
                    .textStyle(.calloutStrong)
                    .foregroundStyle(Ink.teal)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: Ink.Size.button)
            .background(Ink.surfaceRaised, in: RoundedRectangle(cornerRadius: Ink.Radius.button, style: .continuous))
        }
        .buttonStyle(.pressScale)
        .accessibilityLabel(Text("\(L10n.shellCategories): \(setupSummary)"))
    }

    /// "All words · Medium · 5×5", with locked options shown as they will be played.
    private var setupSummary: String {
        guard let repository = app.repository else { return "" }
        let locks = SetupLocks(isPro: app.store.isPro, freeCategoryIds: repository.freeCategoryIds())
        let setup = locks.effective(app.settings.gameSetup)
        let category = setup.categoryId.flatMap { id in
            repository.categorySummaries(includePro: true).first { $0.id == id }?.name
        } ?? L10n.categoriesAllWords
        return [category, L10n.gameComplexity(setup.difficulty), L10n.gridLabel(setup.grid)].joined(separator: " · ")
    }

    private func durationButton(_ minutes: Int) -> some View {
        let mode = GameMode.timed(minutes: minutes)
        let best = app.repository?.bestScore(duration: minutes) ?? 0
        return Button {
            app.feedback.tap()
            onStart(mode)
        } label: {
            VStack(spacing: 4) {
                Text(L10n.shellMinutesShort(minutes))
                    .textStyle(.stat)
                    .foregroundStyle(Ink.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(best > 0 ? L10n.shellBest(best) : " ")
                    .textStyle(.caption)
                    .foregroundStyle(Ink.textMuted)
            }
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity)
            .background(Ink.surfaceRaised, in: RoundedRectangle(cornerRadius: Ink.Radius.buttonLarge, style: .continuous))
        }
        .buttonStyle(.pressScale)
        .accessibilityLabel(Text(L10n.mode(mode)))
    }
}
