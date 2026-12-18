import SwiftUI

/// Daily tab (Daily mockup): title and countdown; today's challenge, or once played the result card with
/// "Share result" and today's rating; "This week" with the streak dots (a finished day fills with a ring burst);
/// the archive (yesterday free, earlier puzzles Premium). Motion: `Motion+Daily`.
struct DailyView: View {
    @Environment(AppModel.self) private var app
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The day whose puzzle is loading (its Play button shows a spinner).
    @State private var loadingDay: Int?
    @State private var failedDay: Int?
    @State private var burstDay: Int?
    @State private var blocksShown = false
    @State private var shareImage: Image?
    @State private var isShowingArchive = false
    @State private var isShowingBoard = false

    private var daily: DailyService { app.daily }

    var body: some View {
        let today = daily.today
        let result = daily.todayResult.flatMap { $0.isOnTime ? $0 : nil }
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header
                    .pageEntrance(0)
                if let result {
                    let summary = DailySummary(result: result, streak: daily.streak, date: daily.date(of: today))
                    DailyResultCard(summary: summary, barsShown: blocksShown)
                        .padding(.top, 14)
                        .pageEntrance(1)
                    shareButton(summary)
                        .padding(.top, 12)
                        .pageEntrance(2)
                    if app.leaderboard.isAvailable {
                        ratingRow(today)
                            .padding(.top, 10)
                            .pageEntrance(2)
                    }
                } else {
                    todayCard(today)
                        .padding(.top, 14)
                        .pageEntrance(1)
                }
                weekCard
                    .padding(.top, 18)
                    .pageEntrance(3)
                archive
                    .pageEntrance(4)
            }
            .padding(.horizontal, Ink.Space.screen)
            .padding(.bottom, 24)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Ink.background)
        .onAppear(perform: appear)
        .onChange(of: router.tab) { _, tab in if tab == .daily { appear() } }
        .onChange(of: daily.revision) { refreshShareImage() }
        .onChange(of: daily.pendingCelebration) { if router.tab == .daily { celebrateIfPending() } }
        .sheet(isPresented: $isShowingArchive) {
            DailyArchiveView { number in
                isShowingArchive = false
                play(number, isArchive: true)
            }
        }
        .sheet(isPresented: $isShowingBoard) {
            DailyBoardView(number: today, language: daily.boardLanguage(for: today, current: app.settings.language))
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(L10n.shellDailyScreenTitle)
                .textStyle(.screenTitle)
                .foregroundStyle(Ink.text)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            TimelineView(.periodic(from: .now, by: 30)) { context in
                Text(Self.countdown(to: daily.nextPuzzleDate, from: context.date, style: L10n.dailyNextIn))
                    .textStyle(.calloutStrong)
                    .foregroundStyle(Ink.textMuted)
                    .monospacedDigit()
            }
        }
        .frame(minHeight: 44)
    }

    /// "Next in 6 h 12 min" (rounded up to the minute).
    static func countdown(to next: Date, from now: Date, style: (Int, Int) -> String) -> String {
        let minutes = max(1, Int((next.timeIntervalSince(now) / 60).rounded(.up)))
        return style(minutes / 60, minutes % 60)
    }

    // MARK: - Today (not played yet)

    private func todayCard(_ today: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            DailyPanelTitle(number: today)
                .padding(.bottom, 6)
            Text(L10n.dailyTodayText(penalty: HintPolicy.penaltySteps[0]...HintPolicy.penaltySteps[2]))
                .textStyle(.calloutRegular)
                .foregroundStyle(Ink.textMuted)
                .fixedSize(horizontal: false, vertical: true)
            SegmentedProgress(total: DailyPicker.wordsPerDay, completed: 0, track: Ink.dash,
                              segmentWidth: 18, height: 5, spacing: 4)
                .padding(.vertical, 16)
                .accessibilityHidden(true)
            Button {
                play(today, isArchive: false)
            } label: {
                if loadingDay == today {
                    ProgressView().tint(Ink.onEmber)
                } else {
                    Text(L10n.shellDailyPlay)
                }
            }
            .buttonStyle(.primary(systemImage: loadingDay == today ? nil : "play.fill"))
            .disabled(loadingDay != nil)
            if failedDay == today {
                Text(L10n.dailyUnavailable)
                    .textStyle(.footnote)
                    .foregroundStyle(Ink.ember)
                    .padding(.top, 8)
            }
        }
        .padding(CardStyle.dailyPanel.padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardBackground(.dailyPanel)
    }

    // MARK: - Played: share and rating

    private func shareButton(_ summary: DailySummary) -> some View {
        Group {
            if let shareImage {
                ShareLink(item: shareImage, subject: Text(L10n.dailyShareTitle), message: Text(summary.shareText),
                          preview: SharePreview(L10n.dailyShareTitle, image: shareImage)) {
                    Text(L10n.dailyShare)
                }
            } else {
                ShareLink(item: summary.shareText, subject: Text(L10n.dailyShareTitle)) {
                    Text(L10n.dailyShare)
                }
            }
        }
        .buttonStyle(SecondaryButtonStyle(systemImage: "square.and.arrow.up"))
        .simultaneousGesture(TapGesture().onEnded {
            app.analytics.track(.dailyShared(number: summary.result.number))
        })
    }

    private func ratingRow(_ today: Int) -> some View {
        let state = app.leaderboard.daily[today]
        let detail: String = switch state {
        case .sending: L10n.dailyRatingSending
        case .ranked(let standing): L10n.dailyRatingRank(standing.rank, standing.total)
        case .failed(.offline): L10n.dailyRatingOffline
        case .failed: L10n.dailyRatingFailed
        case nil: L10n.dailyRatingOpen
        }
        return Button {
            isShowingBoard = true
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "trophy.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Ink.ember)
                    .accessibilityHidden(true)
                Text(L10n.dailyRating)
                    .textStyle(.rowTitle)
                    .foregroundStyle(Ink.text)
                Spacer(minLength: 8)
                if case .sending = state {
                    ProgressView().tint(Ink.textMuted).controlSize(.small)
                }
                Text(detail)
                    .textStyle(.calloutHeavy)
                    .foregroundStyle(state.isRanked ? Ink.emberSoft : Ink.textMuted)
                    .contentTransition(.numericText())
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Ink.textMuted)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 52)
            .cardBackground(.row)
        }
        .buttonStyle(.pressScale)
        .wfAnimation(Motion.leaderboardPinned, value: state)
        .accessibilityElement(children: .combine)
    }

    // MARK: - This week

    private var weekCard: some View {
        let streak = daily.streak
        let week = daily.week()
        return Card(style: .section) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
                    Text(L10n.dailyThisWeek)
                        .textStyle(.sectionSmall)
                        .foregroundStyle(Ink.text)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 8)
                    Text(streak > 0 ? L10n.dailyDaysInARow(streak) : L10n.dailyNoStreak)
                        .textStyle(.footnoteHeavy)
                        .foregroundStyle(streak > 0 ? Ink.emberSoft : Ink.textMuted)
                        .contentTransition(.numericText())
                }
                HStack(spacing: 6) {
                    ForEach(week) { day in
                        dayColumn(day, index: day.number - (week.first?.number ?? day.number))
                    }
                }
                .padding(.top, 12)
                Text(freezeNote(week))
                    .textStyle(.caption)
                    .foregroundStyle(Ink.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 10)
            }
        }
    }

    private func freezeNote(_ week: [DailyService.WeekDay]) -> String {
        guard app.store.isPro else { return L10n.dailyFreezeNote }
        return week.contains { $0.state == .frozen } ? L10n.dailyFreezeUsed : L10n.dailyFreezeNotePremium
    }

    private func dayColumn(_ day: DailyService.WeekDay, index: Int) -> some View {
        let isToday = day.number == daily.today
        let isWaitingForBurst = day.state == .done && daily.pendingCelebration == day.number && burstDay != day.number
        return VStack(spacing: 6) {
            Text(day.letter)
                .textStyle(.captionStrong)
                .foregroundStyle(isToday ? Ink.text : Ink.textMuted)
            ZStack {
                switch day.state {
                case .done:
                    Circle().fill(Ink.ember)
                        .dailyRingBurst(!isWaitingForBurst, color: Ink.ember)
                        .overlay {
                            if isToday {
                                Circle().stroke(Ink.ember, lineWidth: 2).padding(-5)
                                    .opacity(isWaitingForBurst ? 0 : 1)
                            }
                        }
                    if isWaitingForBurst { dashedDot }
                case .frozen:
                    Circle().fill(Ink.tealBackground)
                    Image(systemName: "snowflake")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(Ink.teal)
                case .today:
                    dashedDot
                    Circle().stroke(Ink.emberSoft, lineWidth: 2).padding(-5).opacity(0.6)
                case .missed:
                    Circle().fill(Ink.surfaceRaised)
                case .future:
                    dashedDot
                }
            }
            .frame(width: 32, height: 32)
            .weekDotEntrance(index: index, isFilled: day.state == .done || day.state == .frozen,
                             isEnabled: daily.pendingCelebration != day.number)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(dayLabel(day))
    }

    private var dashedDot: some View {
        Circle().strokeBorder(Ink.borderStrong, style: StrokeStyle(lineWidth: 2, dash: [4, 3]))
    }

    private func dayLabel(_ day: DailyService.WeekDay) -> String {
        let name = daily.date(of: day.number).formatted(.dateTime.weekday(.wide))
        return switch day.state {
        case .done: L10n.dailyDayDone(name)
        case .frozen: L10n.dailyDayFrozen(name)
        case .today: L10n.dailyDayToday(name)
        case .missed: L10n.dailyDayMissed(name)
        case .future: name
        }
    }

    // MARK: - Archive

    @ViewBuilder
    private var archive: some View {
        let days = daily.archiveDays
        if let yesterday = days.first {
            Text(L10n.dailyArchive)
                .textStyle(.sectionSmall)
                .foregroundStyle(Ink.text)
                .accessibilityAddTraits(.isHeader)
                .padding(.top, 18)
                .padding(.bottom, 8)
            VStack(spacing: 8) {
                DailyArchiveRow(number: yesterday, result: daily.results[yesterday], date: daily.date(of: yesterday),
                                isLoading: loadingDay == yesterday) {
                    play(yesterday, isArchive: true)
                }
                if days.count > 1 {
                    earlierRow(count: days.count - 1)
                }
            }
        }
    }

    private func earlierRow(count: Int) -> some View {
        let isPro = app.store.isPro
        return Button {
            if let source = app.paywallTriggers.lockedContent(.dailyArchive) {
                router.showPaywall(source: source)
            } else {
                isShowingArchive = true
            }
        } label: {
            HStack(spacing: 8) {
                Text(L10n.dailyEarlierPuzzles(count))
                    .textStyle(.rowTitle)
                    .foregroundStyle(Ink.text)
                Spacer(minLength: 8)
                if isPro {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Ink.textMuted)
                        .accessibilityHidden(true)
                } else {
                    Label(L10n.shellMePremium, systemImage: "lock.fill")
                        .labelStyle(.titleAndIcon)
                        .textStyle(.calloutHeavy)
                        .foregroundStyle(Ink.gold)
                }
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 52)
            .cardBackground(isPro ? .row : .premiumRow)
        }
        .buttonStyle(.pressScale)
        .accessibilityElement(children: .combine)
    }

    // MARK: - Actions

    private func appear() {
        daily.refreshDay()
        refreshShareImage()
        celebrateIfPending()
        if !blocksShown {
            Task {
                try? await Task.sleep(for: .seconds(0.15))
                blocksShown = true
            }
        }
    }

    /// Today was just finished: after a short pause the dot fills with a ring burst.
    private func celebrateIfPending() {
        guard let day = daily.pendingCelebration, day == daily.today else { return }
        blocksShown = false
        Task {
            try? await Task.sleep(for: .seconds(Motion.dailyBurstDelay))
            blocksShown = true
            burstDay = day
            try? await Task.sleep(for: .seconds(Motion.dailyRingDuration))
            if daily.pendingCelebration == day { daily.pendingCelebration = nil }
        }
    }

    private func refreshShareImage() {
        guard let result = daily.todayResult, result.isOnTime else {
            shareImage = nil
            return
        }
        shareImage = DailyShareCard.render(DailySummary(result: result, streak: daily.streak,
                                                        date: daily.date(of: result.number)))
    }

    private func play(_ number: Int, isArchive: Bool) {
        guard loadingDay == nil else { return }
        loadingDay = number
        failedDay = nil
        Task {
            let puzzle = await daily.puzzle(number, language: app.settings.language)
            loadingDay = nil
            guard let puzzle else {
                failedDay = number
                return
            }
            app.analytics.track(.dailyStarted(number: number, source: puzzle.source.rawValue, isArchive: isArchive))
            router.playDaily(puzzle)
        }
    }
}

private extension Optional where Wrapped == LeaderboardService.DailyState {
    var isRanked: Bool {
        if case .ranked = self { true } else { false }
    }
}

/// An archive row: "#311 · 11 Dec" and the result ("5/5 · 1:55" in green), or "Play" for a day not played yet.
struct DailyArchiveRow: View {
    let number: Int
    let result: DailyResult?
    let date: Date
    var isLoading = false
    let onPlay: () -> Void

    var body: some View {
        Button(action: onPlay) {
            HStack(spacing: 8) {
                Text(verbatim: "#\(number) · \(date.formatted(.dateTime.day().month(.abbreviated)))")
                    .textStyle(.rowTitle)
                    .foregroundStyle(Ink.text)
                Spacer(minLength: 8)
                if isLoading {
                    ProgressView().tint(Ink.textMuted).controlSize(.small)
                } else if let result {
                    Text(verbatim: "\(result.solved)/5 · \(DailySummary.clock(result.seconds))")
                        .textStyle(.calloutHeavy)
                        .foregroundStyle(Ink.success)
                        .monospacedDigit()
                } else {
                    Label(L10n.dailyArchivePlay, systemImage: "play.fill")
                        .labelStyle(.titleAndIcon)
                        .textStyle(.calloutHeavy)
                        .foregroundStyle(Ink.ember)
                }
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 52)
            .cardBackground(.row)
        }
        .buttonStyle(.pressScale)
        .disabled(result != nil || isLoading)
        .accessibilityElement(children: .combine)
    }
}
