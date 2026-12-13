import SwiftUI

/// Game over (Phase 6): where this timed game puts the player this week. "Adding to the rating…" while
/// `submitScore` runs, then "#12 this week · of 812 players · Rating ›" (opens the board), or a muted line when the
/// server refused the result. Hidden for freeplay, a score of 0, Firebase off, offline, or another game's result.
/// Pops in when the rank arrives (`Motion.leaderboardPinned`, soft haptic; Reduce Motion: fade).
struct RatingRankRow: View {
    let result: GameResult

    @Environment(AppModel.self) private var app
    @Environment(Router.self) private var router

    var body: some View {
        Group {
            if let latest = app.leaderboard.latest, latest.result == result {
                switch latest.state {
                case .sending:
                    sending
                case .ranked:
                    if let week = latest.weekStanding, let mode = LeaderboardMode(result.mode) {
                        ranked(week.standing, mode: mode)
                    }
                case .failed(.refused):
                    note(L10n.leaderboardNotAdded)
                case .failed:
                    EmptyView()
                }
            }
        }
        .wfAnimation(Motion.leaderboardPinned, value: app.leaderboard.latest?.state)
        .onChange(of: app.leaderboard.latest?.weekStanding) { _, standing in
            if standing != nil { app.feedback.soft() }
        }
    }

    private var sending: some View {
        HStack(spacing: 10) {
            ProgressView()
                .tint(Ink.textMuted)
            Text(L10n.leaderboardSending)
                .textStyle(.footnote)
                .foregroundStyle(Ink.textMuted)
        }
        .frame(maxWidth: .infinity, minHeight: 64)
        .background(Ink.surface, in: RoundedRectangle(cornerRadius: Ink.Radius.card, style: .continuous))
        .transition(.opacity)
    }

    private func ranked(_ standing: LeaderboardStanding, mode: LeaderboardMode) -> some View {
        Button {
            app.feedback.tap()
            router.showLeaderboard(LeaderboardRequest(mode: mode, period: .week, source: .gameOver))
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "trophy.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Ink.ember)
                    .frame(width: 44, height: 44)
                    .background(Ink.emberBackground, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.leaderboardWeekRank(standing.rank))
                        .textStyle(.cardTitle)
                        .foregroundStyle(Ink.text)
                        .contentTransition(.numericText())
                    Text(L10n.leaderboardOfPlayers(standing.total))
                        .textStyle(.caption)
                        .foregroundStyle(Ink.textMuted)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Ink.textMuted)
                    .accessibilityHidden(true)
            }
            .padding(EdgeInsets(top: 10, leading: 10, bottom: 10, trailing: 16))
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Ink.surface, in: RoundedRectangle(cornerRadius: Ink.Radius.card, style: .continuous))
        }
        .buttonStyle(.pressScale)
        .accessibilityElement(children: .combine)
        .wfTransition(.scale(scale: 0.92).combined(with: .opacity))
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .textStyle(.footnoteRegular)
            .foregroundStyle(Ink.textMuted)
            .frame(maxWidth: .infinity)
            .transition(.opacity)
    }
}
