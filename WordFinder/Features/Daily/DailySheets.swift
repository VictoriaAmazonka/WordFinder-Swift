import SwiftUI

/// Premium archive: every past puzzle, newest first; played days show their result, the others play.
/// Past puzzles count for neither the streak nor the rating.
struct DailyArchiveView: View {
    let onPlay: (Int) -> Void

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let daily = app.daily
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.dailyArchive)
                        .textStyle(.screenTitle)
                        .foregroundStyle(Ink.text)
                        .accessibilityAddTraits(.isHeader)
                    Text(L10n.dailyArchiveNote)
                        .textStyle(.footnoteRegular)
                        .foregroundStyle(Ink.textMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                IconCircleButton(systemImage: "xmark", accessibilityLabel: L10n.dailyArchiveClose, iconWeight: .bold) {
                    app.feedback.tap()
                    dismiss()
                }
            }
            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(daily.archiveDays, id: \.self) { number in
                        DailyArchiveRow(number: number, result: daily.results[number], date: daily.date(of: number)) {
                            onPlay(number)
                        }
                    }
                }
                .padding(.vertical, 14)
            }
            .scrollIndicators(.hidden)
        }
        .padding(.horizontal, Ink.Space.screen)
        .padding(.top, 24)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Ink.background.ignoresSafeArea())
        .presentationBackground(Ink.background)
        .presentationDragIndicator(.visible)
    }
}

/// Today's board `daily-{n}-{lang}` (the language the player's words were in): most words first, then the fastest time; the player's own row pinned at the
/// bottom. Built from the rating sheet's parts (`LeaderboardRowView`, `Motion+Leaderboard`).
struct DailyBoardView: View {
    let number: Int
    let language: Language

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var phase: LeaderboardView.Phase = .loading
    @State private var rowsShown = false
    @State private var isPickingNickname = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.dailyTitle(number))
                        .textStyle(.screenTitle)
                        .foregroundStyle(Ink.text)
                        .accessibilityAddTraits(.isHeader)
                    Text(L10n.dailyBoardSubtitle)
                        .textStyle(.footnoteRegular)
                        .foregroundStyle(Ink.textMuted)
                    if app.leaderboard.isAvailable {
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
                        .padding(.vertical, -8)
                        .accessibilityElement(children: .combine)
                    }
                }
                Spacer(minLength: 8)
                IconCircleButton(systemImage: "xmark", accessibilityLabel: L10n.leaderboardClose, iconWeight: .bold) {
                    app.feedback.tap()
                    dismiss()
                }
            }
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
        .task { await load() }
        .task(id: app.leaderboard.revision) {
            if case .loaded = phase { await load(quietly: true) }
        }
        .onAppear {
            guard app.leaderboard.takeNicknamePrompt() else { return }
            Task {
                try? await Task.sleep(for: .seconds(0.5))
                isPickingNickname = true
            }
        }
        .wfSheet(isPresented: $isPickingNickname) {
            NicknameSheet { isPickingNickname = false }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch phase {
        case .loading:
            ProgressView().tint(Ink.textMuted).frame(maxWidth: .infinity, maxHeight: .infinity)
        case .loaded(let page) where page.rows.isEmpty:
            message(icon: "trophy", title: L10n.leaderboardEmpty, text: nil, retry: false)
        case .loaded(let page):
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
        case .offline:
            message(icon: "wifi.slash", title: L10n.leaderboardOfflineTitle, text: L10n.leaderboardOfflineText, retry: true)
        case .unavailable:
            message(icon: "trophy", title: L10n.leaderboardUnavailableTitle, text: L10n.leaderboardUnavailableText, retry: false)
        case .failed:
            message(icon: "exclamationmark.triangle", title: L10n.leaderboardErrorTitle, text: nil, retry: true)
        }
    }

    private func isMine(_ row: LeaderboardRow, page: LeaderboardPage) -> Bool {
        guard let me = page.me else { return false }
        return row.rank == me.rank && row.timeMs == me.timeMs && row.nickname == app.leaderboard.nickname
    }

    private func message(icon: String, title: String, text: String?, retry: Bool) -> some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(Ink.textMuted)
                .frame(width: 64, height: 64)
                .background(Ink.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .accessibilityHidden(true)
            Text(title).textStyle(.cardTitle).foregroundStyle(Ink.text)
            if let text {
                Text(text).textStyle(.callout).foregroundStyle(Ink.textMuted)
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
    }

    @ViewBuilder
    private var pinned: some View {
        if case .loaded(let page) = phase {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(page.me.map { L10n.leaderboardYouRank($0.rank, $0.total) } ?? L10n.dailyBoardNoResult)
                        .textStyle(.calloutHeavy)
                        .foregroundStyle(Ink.text)
                        .contentTransition(.numericText())
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Text(page.me == nil ? L10n.dailyBoardNoResultHint : (app.leaderboard.nickname ?? ""))
                        .textStyle(.caption)
                        .foregroundStyle(Ink.textMuted)
                        .lineLimit(2)
                }
                Spacer(minLength: 8)
                if let me = page.me, let timeMs = me.timeMs {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(DailySummary.clock(timeMs / 1000))
                            .textStyle(.stat)
                            .foregroundStyle(Ink.ember)
                            .monospacedDigit()
                        Text(verbatim: "\(me.score)/5")
                            .textStyle(.captionStrong)
                            .foregroundStyle(Ink.textMuted)
                    }
                }
            }
            .accessibilityElement(children: .combine)
            .padding(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16))
            .frame(minHeight: 64)
            .background(Ink.surface, in: RoundedRectangle(cornerRadius: Ink.Radius.card, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Ink.Radius.card, style: .continuous).strokeBorder(Ink.ember, lineWidth: 1.5)
            }
            .padding(.horizontal, Ink.Space.screen)
            .padding(.vertical, 8)
            .frame(maxWidth: 560)
            .background(Ink.background)
            .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
        }
    }

    private func load(quietly: Bool = false) async {
        guard app.leaderboard.isAvailable else {
            phase = .unavailable
            return
        }
        if !quietly { rowsShown = false }
        let next: LeaderboardView.Phase
        do {
            next = .loaded(try await app.leaderboard.loadDailyPage(number, language: language))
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
