import SwiftUI

/// Global rating (Phase 6). No mockup of its own: built from the Daily / Me mockups' parts — screen title,
/// segmented pickers (game length; period and word language as compact pickers), `surface` rows like the Daily
/// archive, and the player's own row pinned at the bottom ("You · #128 of 3,402") in an ember outline.
/// Opened as a sheet from Home (trophy), Game over (rank row) and Me (Rating group). Motion: `Motion+Leaderboard`.
struct LeaderboardView: View {
    let request: LeaderboardRequest

    @Environment(AppModel.self) private var app
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var mode: LeaderboardMode = .timed5
    @State private var period: LeaderboardPeriod = .week
    @State private var language: Language = .english
    @State private var phase: Phase = .loading
    @State private var rowsShown = false
    @State private var isPickingNickname = false
    @State private var didSetUp = false

    enum Phase: Equatable {
        case loading
        case loaded(LeaderboardPage)
        case offline
        case unavailable
        case failed
    }

    private var board: LeaderboardBoard { LeaderboardBoard(mode: mode, language: language, period: period) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            switchers
                .padding(.top, 16)
            content
                .padding(.top, 14)
        }
        .padding(.horizontal, Ink.Space.screen)
        .padding(.top, 24)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Ink.background.ignoresSafeArea())
        .safeAreaInset(edge: .bottom, spacing: 0) { pinned }
        .presentationBackground(Ink.background)
        .presentationDragIndicator(.visible)
        .onAppear(perform: setUp)
        .task(id: board) { await load() }
        .task(id: app.leaderboard.revision) {
            if case .loaded = phase { await load(quietly: true) }
        }
        .wfSheet(isPresented: $isPickingNickname) {
            NicknameSheet { isPickingNickname = false }
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.leaderboardTitle)
                    .textStyle(.screenTitle)
                    .foregroundStyle(Ink.text)
                    .accessibilityAddTraits(.isHeader)
                if app.leaderboard.isAvailable {
                    nicknameLine
                }
            }
            .frame(minHeight: 44, alignment: .leading)
            Spacer(minLength: 8)
            IconCircleButton(systemImage: "xmark", accessibilityLabel: L10n.leaderboardClose, iconWeight: .bold) {
                app.feedback.tap()
                dismiss()
            }
        }
    }

    private var nicknameLine: some View {
        Button {
            app.feedback.tap()
            isPickingNickname = true
        } label: {
            HStack(spacing: 6) {
                Text(L10n.leaderboardPlayingAs(app.leaderboard.nickname ?? "…"))
                    .foregroundStyle(Ink.textMuted)
                    .lineLimit(1)
                Text(L10n.leaderboardChangeNickname)
                    .foregroundStyle(Ink.teal)
            }
            .textStyle(.footnote)
            .frame(minHeight: Ink.Size.minTouch)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, -12)
        .accessibilityElement(children: .combine)
    }

    // MARK: - Switchers

    private var switchers: some View {
        VStack(spacing: 10) {
            SegmentedPicker(options: LeaderboardMode.allCases, selection: $mode, title: { L10n.shellMinutesShort($0.minutes) })
                .accessibilityLabel(L10n.leaderboardMode)
            HStack(spacing: 8) {
                SegmentedPicker(options: [.week, .allTime], selection: $period, size: .compact, title: { period in
                    period == .week ? L10n.leaderboardThisWeek : L10n.leaderboardAllTime
                })
                .accessibilityLabel(L10n.leaderboardPeriod)
                Spacer(minLength: 0)
                SegmentedPicker(options: Language.allCases, selection: $language, size: .compact, title: { language in
                    language == .english ? L10n.leaderboardLanguageEnglish : L10n.leaderboardLanguageUkrainian
                })
                .accessibilityLabel(L10n.leaderboardLanguage)
            }
        }
        .onChange(of: board) { app.feedback.select() }
    }

    // MARK: - Content

    @ViewBuilder
    private var content: some View {
        switch phase {
        case .loading:
            ProgressView()
                .tint(Ink.textMuted)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .loaded(let page) where page.rows.isEmpty:
            message(icon: "trophy", title: L10n.leaderboardEmpty, text: nil, retry: false)
        case .loaded(let page):
            rows(page)
        case .offline:
            message(icon: "wifi.slash", title: L10n.leaderboardOfflineTitle, text: L10n.leaderboardOfflineText, retry: true)
        case .unavailable:
            message(icon: "trophy", title: L10n.leaderboardUnavailableTitle, text: L10n.leaderboardUnavailableText, retry: false)
        case .failed:
            message(icon: "exclamationmark.triangle", title: L10n.leaderboardErrorTitle, text: nil, retry: true)
        }
    }

    private func rows(_ page: LeaderboardPage) -> some View {
        ScrollView {
            LazyVStack(spacing: 6) {
                ForEach(Array(page.rows.enumerated()), id: \.element.id) { index, row in
                    LeaderboardRowView(row: row, isMe: isMine(row, page: page))
                        .leaderboardRowAppear(rowsShown, index: index)
                }
            }
            .padding(.bottom, 12)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
    }

    /// The player's own row in the top list: same score and rank as their standing, and their nickname.
    private func isMine(_ row: LeaderboardRow, page: LeaderboardPage) -> Bool {
        guard let me = page.me else { return false }
        return row.rank == me.rank && row.score == me.score && row.nickname == app.leaderboard.nickname
    }

    private func message(icon: String, title: String, text: String?, retry: Bool) -> some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(Ink.textMuted)
                .frame(width: 64, height: 64)
                .background(Ink.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .accessibilityHidden(true)
            Text(title)
                .textStyle(.cardTitle)
                .foregroundStyle(Ink.text)
            if let text {
                Text(text)
                    .textStyle(.callout)
                    .foregroundStyle(Ink.textMuted)
            }
            if retry {
                Button(L10n.leaderboardRetry) {
                    app.feedback.tap()
                    Task { await load() }
                }
                .buttonStyle(.secondary(systemImage: "arrow.clockwise"))
                .frame(maxWidth: 240)
                .padding(.top, 8)
            }
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 12)
        .transition(.opacity)
    }

    // MARK: - Pinned "You" row

    @ViewBuilder
    private var pinned: some View {
        if case .loaded(let page) = phase {
            PinnedStandingView(standing: page.me, nickname: app.leaderboard.nickname, minutes: mode.minutes) {
                app.feedback.tap()
                dismiss()
                router.startGame(mode.gameMode)
            }
            .padding(.horizontal, Ink.Space.screen)
            .padding(.top, 8)
            .padding(.bottom, 8)
            .frame(maxWidth: 560)
            .background(Ink.background)
            .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
        }
    }

    // MARK: - Loading

    private func setUp() {
        guard !didSetUp else { return }
        didSetUp = true
        mode = request.mode
        period = request.period
        language = app.settings.language
        if let source = analyticsSource {
            app.analytics.track(.leaderboardViewed(mode: mode, period: period, source: source))
        }
        guard app.leaderboard.takeNicknamePrompt() else { return }
        Task {
            try? await Task.sleep(for: .seconds(0.5))
            isPickingNickname = true
        }
    }

    private var analyticsSource: String? {
        request.source.rawValue
    }

    private func load(quietly: Bool = false) async {
        guard app.leaderboard.isAvailable else {
            phase = .unavailable
            return
        }
        if !quietly {
            withAnimation(Motion.leaderboardSwitch) { rowsShown = false }
            if case .loaded = phase {} else { phase = .loading }
        }
        let next: Phase
        do {
            next = .loaded(try await app.leaderboard.loadPage(board))
        } catch LeaderboardError.offline {
            next = .offline
        } catch is CancellationError {
            return
        } catch {
            next = .failed
        }
        guard !Task.isCancelled else { return }
        withWFAnimation(Motion.leaderboardPinned, reduceMotion: reduceMotion) { phase = next }
        rowsShown = true
        if case .loaded(let page) = next, page.me != nil, !quietly { app.feedback.soft() }
    }
}

// MARK: - Rows

/// One board row: rank, nickname, words. The player's own row has an ember outline and a "You" chip.
struct LeaderboardRowView: View {
    let row: LeaderboardRow
    var isMe = false

    var body: some View {
        HStack(spacing: 12) {
            Text(row.rank.formatted())
                .textStyle(TypeStyle(family: .unbounded, size: 15, weight: .bold, relativeTo: .body))
                .foregroundStyle(row.rank <= 3 ? Ink.ember : Ink.textMuted)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(width: 40, alignment: .leading)
            Text(row.nickname)
                .textStyle(.rowTitle)
                .foregroundStyle(Ink.text)
                .lineLimit(1)
            if isMe {
                Chip(L10n.leaderboardYou, style: .streak)
            }
            Spacer(minLength: 8)
            if let timeMs = row.timeMs {
                // Daily boards: the time, with the words solved when not all five.
                if row.score < DailyPicker.wordsPerDay {
                    Text(verbatim: "\(row.score)/5")
                        .textStyle(.captionStrong)
                        .foregroundStyle(Ink.textMuted)
                }
                Text(DailySummary.clock(timeMs / 1000))
                    .textStyle(TypeStyle(family: .unbounded, size: 16, weight: .bold, relativeTo: .body))
                    .foregroundStyle(Ink.text)
                    .monospacedDigit()
            } else {
                Text(row.score.formatted())
                    .textStyle(TypeStyle(family: .unbounded, size: 16, weight: .bold, relativeTo: .body))
                    .foregroundStyle(Ink.text)
                    .monospacedDigit()
            }
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 52)
        .background(isMe ? Ink.emberBackground : Ink.surface,
                    in: RoundedRectangle(cornerRadius: Ink.Radius.row, style: .continuous))
        .overlay {
            if isMe {
                RoundedRectangle(cornerRadius: Ink.Radius.row, style: .continuous)
                    .strokeBorder(Ink.ember, lineWidth: 1.5)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.timeMs.map {
            L10n.dailyBoardRowLabel(row.nickname, rank: row.rank, solved: row.score, time: DailySummary.clock($0 / 1000))
        } ?? L10n.leaderboardRowLabel(row.nickname, rank: row.rank, score: row.score))
    }
}

/// The pinned bottom row: "You · #128 of 3,402" with the player's best, or how to get on the board.
struct PinnedStandingView: View {
    let standing: LeaderboardStanding?
    let nickname: String?
    let minutes: Int
    let onPlay: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(standing.map { L10n.leaderboardYouRank($0.rank, $0.total) } ?? L10n.leaderboardNoResult)
                    .textStyle(.calloutHeavy)
                    .foregroundStyle(Ink.text)
                    .contentTransition(.numericText())
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(standing == nil ? L10n.leaderboardNoResultHint(minutes) : (nickname ?? ""))
                    .textStyle(.caption)
                    .foregroundStyle(Ink.textMuted)
                    .lineLimit(2)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 8)
            if let standing {
                Text(standing.score.formatted())
                    .textStyle(.stat)
                    .foregroundStyle(Ink.ember)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .accessibilityLabel(L10n.leaderboardWords(standing.score))
            } else {
                Button(L10n.leaderboardPlay, action: onPlay)
                    .buttonStyle(.primary(systemImage: "play.fill"))
                    .fixedSize()
            }
        }
        .padding(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16))
        .frame(minHeight: 64)
        .background(Ink.surface, in: RoundedRectangle(cornerRadius: Ink.Radius.card, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Ink.Radius.card, style: .continuous)
                .strokeBorder(Ink.ember, lineWidth: 1.5)
        }
    }
}
