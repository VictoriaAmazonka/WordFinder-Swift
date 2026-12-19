import SwiftUI
import UIKit

/// Me tab (Profile mockup). Replaces the old Settings and Best score screens:
/// Premium card (or upgrade card), best scores, word progress, settings and Restore purchase.
struct MeView: View {
    @Environment(AppModel.self) private var app
    @Environment(Router.self) private var router

    @State private var scores: [Int: Int] = [:]
    @State private var zenBest = 0
    @State private var answered = 0
    @State private var total = 0
    @State private var allWords = 0
    @State private var proWords = 0
    @State private var newThisMonth = 0
    @State private var isChoosingLanguage = false
    @State private var isPickingNickname = false
    @State private var isShowingHowToPlay = false
    @State private var isConfirmingDelete = false
    @State private var isDeleting = false
    @State private var deleteMessage: (text: String, isError: Bool)?

    private let timedDurations = [2, 5, 10]

    var body: some View {
        @Bindable var settings = app.settings
        let isPro = app.store.isPro
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(L10n.shellMeTitle)
                    .textStyle(.screenTitle)
                    .foregroundStyle(Ink.text)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
                    .avoidsWindowControls()
                    .pageEntrance(0)

                Group {
                    if isPro { premiumCard } else { upgradeCard }
                }
                .padding(.top, 14)
                .pageEntrance(1)

                groupLabel(L10n.shellMeBestScores)
                    .pageEntrance(2)
                bestScores
                    .pageEntrance(2)
                progressRows
                    .padding(.top, 8)
                    .pageEntrance(3)

                if app.leaderboard.isAvailable {
                    groupLabel(L10n.leaderboardMeGroup)
                        .pageEntrance(4)
                    ratingGroup
                        .pageEntrance(4)
                }

                groupLabel(L10n.shellMeSettings)
                    .pageEntrance(5)
                settingsGroup(settings)
                    .pageEntrance(5)

                restore
                    .padding(.top, 6)
                    .pageEntrance(5)
            }
            .padding(.horizontal, Ink.Space.screen)
            .padding(.bottom, 24)
            .pageWidth()
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Ink.background)
        .onAppear(perform: refresh)
        .onChange(of: router.tab) { _, tab in
            if tab == .me {
                refresh()
                Task { await app.daily.updateReminders() }
            }
        }
        .onChange(of: isPro) { refresh() }
        .onChange(of: settings.language) { refresh() }
        .onChange(of: app.remoteContent.contentRevision) { refresh() }
        .onChange(of: app.sync.revision) { refresh() }
        .fullScreenCover(isPresented: $isShowingHowToPlay) {
            HowToPlayView(isReplay: true) { isShowingHowToPlay = false }
        }
        .wfSheet(isPresented: $isPickingNickname) {
            NicknameSheet { isPickingNickname = false }
        }
    }

    // MARK: - Premium

    /// Premium owner card: gold crown, "Premium" (or "Premium · Founder" for 1.x buyers) and the mockup's
    /// "N new words added this month, included" row (remote word packs, Phase 4). In a month with no new
    /// words the row shows how many words are included instead.
    private var premiumCard: some View {
        let isFounder = app.store.isFounder
        return Card(style: .premium) {
            VStack(alignment: .leading, spacing: 14) {
                premiumHeader(title: isFounder ? L10n.shellMePremiumFounder : L10n.shellMePremium,
                              subtitle: isFounder ? L10n.shellMeFounderOwned : L10n.shellMePremiumOwned)
                if newThisMonth > 0 {
                    goldInsetRow(L10n.shellMeNewWordsThisMonth(newThisMonth))
                } else if allWords > 0 {
                    goldInsetRow(L10n.shellMeWordsIncluded(allWords))
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// Free player: the same gold card as an upgrade offer leading to the paywall, with the real price.
    private var upgradeCard: some View {
        Card(style: .premium) {
            VStack(alignment: .leading, spacing: 14) {
                premiumHeader(title: L10n.shellMePremium, subtitle: L10n.shellMeUpgradeText)
                if proWords > 0 {
                    goldInsetRow(L10n.shellMeProWords(proWords))
                }
                Button(app.store.displayPrice.map(L10n.unlockPremium(price:)) ?? L10n.unlockPremium) {
                    router.showPaywall(source: .me)
                }
                .buttonStyle(.premium)
            }
        }
    }

    private func premiumHeader(title: String, subtitle: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "crown.fill")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(Ink.onGold)
                .frame(width: 48, height: 48)
                .background(Ink.gold, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .textStyle(.cardTitle)
                    .foregroundStyle(Ink.gold)
                Text(subtitle)
                    .textStyle(.footnoteRegular)
                    .foregroundStyle(Ink.goldMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func goldInsetRow(_ text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "plus")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(Ink.gold)
                .frame(width: 18, height: 18)
                .accessibilityHidden(true)
            Text(text)
                .textStyle(.calloutStrong)
                .foregroundStyle(Ink.text)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Ink.goldInset, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    // MARK: - Scores

    private var bestScores: some View {
        let top = scores.values.max() ?? 0
        return HStack(spacing: 8) {
            ForEach(timedDurations, id: \.self) { minutes in
                let score = scores[minutes] ?? 0
                StatTile(count: score,
                         caption: L10n.shellMinutesShort(minutes),
                         valueColor: top > 0 && score == top ? Ink.gold : Ink.text,
                         size: .compact)
            }
        }
    }

    /// Zen best and words found (kept from the old Best score screen).
    private var progressRows: some View {
        SettingsGroup {
            SettingsRow(title: L10n.shellMeZenBest, showsSeparator: false) {
                valueText("\(zenBest)")
            }
            SettingsRow(title: L10n.shellMeWordsFound) {
                valueText("\(answered) / \(total)")
            }
        }
    }

    private func valueText(_ text: String) -> some View {
        Text(text)
            .textStyle(.body)
            .foregroundStyle(Ink.textMuted)
            .monospacedDigit()
    }

    // MARK: - Rating (Phase 6)

    /// Global rating, nickname and "Delete my rating data" (App Store 5.1.1(v)).
    private var ratingGroup: some View {
        VStack(spacing: 6) {
            SettingsGroup {
                SettingsValueRow(title: L10n.leaderboardMeOpen, value: "", showsSeparator: false) {
                    let mode = LeaderboardMode(app.settings.lastMode) ?? .timed5
                    router.showLeaderboard(LeaderboardRequest(mode: mode, source: .me))
                }
                SettingsValueRow(title: L10n.leaderboardMeNickname,
                                 value: app.leaderboard.nickname ?? L10n.leaderboardMeNotSet) {
                    isPickingNickname = true
                }
                SettingsActionRow(title: L10n.leaderboardDelete, isBusy: isDeleting) {
                    isConfirmingDelete = true
                }
                .confirmationDialog(L10n.leaderboardDeleteTitle, isPresented: $isConfirmingDelete, titleVisibility: .visible) {
                    Button(L10n.leaderboardDeleteConfirm, role: .destructive, action: deleteRatingData)
                } message: {
                    Text(L10n.leaderboardDeleteMessage)
                }
            }
            if let deleteMessage {
                Text(deleteMessage.text)
                    .textStyle(.footnoteRegular)
                    .foregroundStyle(deleteMessage.isError ? Ink.ember : Ink.textMuted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 4)
                    .transition(.opacity)
            }
        }
    }

    private func deleteRatingData() {
        isDeleting = true
        deleteMessage = nil
        Task {
            defer { isDeleting = false }
            do {
                try await app.leaderboard.deleteMyData()
                deleteMessage = (L10n.leaderboardDeleted, false)
            } catch {
                deleteMessage = (L10n.leaderboardDeleteFailed, true)
            }
        }
    }

    // MARK: - Settings

    private func settingsGroup(_ settings: AppSettings) -> some View {
        @Bindable var settings = settings
        return SettingsGroup {
            SettingsValueRow(title: L10n.shellMeWordLanguage, value: L10n.language(settings.language), showsSeparator: false) {
                isChoosingLanguage = true
            }
            // On the row: iPad shows the dialog as a popover that points at it.
            .confirmationDialog(L10n.shellMeWordLanguage, isPresented: $isChoosingLanguage, titleVisibility: .visible) {
                ForEach(Language.allCases, id: \.self) { language in
                    Button(L10n.language(language)) {
                        settings.language = language
                    }
                }
            }
            soonRow(L10n.shellMeThemeTiles)
            SettingsToggleRow(title: L10n.shellMeDailyReminder, isOn: reminderBinding)
            if app.daily.isReminderOn && app.daily.isNotificationDenied {
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.dailyReminderDenied)
                            .textStyle(.footnoteRegular)
                            .foregroundStyle(Ink.textMuted)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(L10n.dailyOpenSettings)
                            .textStyle(.footnote)
                            .foregroundStyle(Ink.teal)
                    }
                    .frame(maxWidth: .infinity, minHeight: Ink.Size.minTouch, alignment: .leading)
                    .padding(.horizontal, 16)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
            }
            SettingsToggleRow(title: L10n.shellMeSounds, isOn: $settings.click)
            if UIDevice.current.userInterfaceIdiom != .pad { // no iPad can vibrate
                SettingsToggleRow(title: L10n.shellMeHaptics, isOn: $settings.vibrate)
            }
            SettingsToggleRow(title: L10n.shellMeICloudSync, isOn: syncBinding)
            if app.sync.isEnabled && !app.sync.isAccountAvailable {
                Text(L10n.meSyncNoAccount)
                    .textStyle(.footnoteRegular)
                    .foregroundStyle(Ink.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
            }
            SettingsValueRow(title: L10n.howToPlay, value: "") {
                isShowingHowToPlay = true
            }
        }
    }

    /// Me → iCloud sync (Phase 9): scores, streaks and word progress through iCloud; off keeps everything local.
    private var syncBinding: Binding<Bool> {
        Binding(get: { app.sync.isEnabled }, set: { isOn in
            app.sync.isEnabled = isOn
        })
    }

    /// Me → Daily reminder: on asks for notification permission (if never asked) and schedules the reminders.
    private var reminderBinding: Binding<Bool> {
        Binding(get: { app.daily.isReminderOn }, set: { isOn in
            if isOn {
                Task { await app.daily.enableReminders() }
            } else {
                app.daily.isReminderOn = false
            }
        })
    }

    /// Entry point for a later phase: mockup row with a "Soon" chip, no action.
    private func soonRow(_ title: String) -> some View {
        SettingsRow(title: title) {
            SoonChip()
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - Restore

    private var restore: some View {
        let store = app.store
        return VStack(spacing: 4) {
            Button(L10n.restorePurchase) {
                Task { await store.restore() }
            }
            .buttonStyle(GhostButtonStyle(textStyle: .calloutStrong))
            .disabled(store.isWorking)

            if let message = restoreMessage(store.status) {
                Text(message.text)
                    .textStyle(.footnoteRegular)
                    .foregroundStyle(message.isError ? Ink.ember : Ink.textMuted)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func restoreMessage(_ status: StoreService.Status) -> (text: String, isError: Bool)? {
        switch status {
        case .idle, .loading, .purchasing: nil
        case .pending: (L10n.purchasePending, false)
        case .succeeded: (L10n.purchaseThanks, false)
        case .restored: (L10n.restoreSuccess, false)
        case .nothingToRestore: (L10n.restoreNotFound, true)
        case .failed(let reason): (L10n.purchaseFailed(reason), true)
        }
    }

    // MARK: - Helpers

    private func groupLabel(_ title: String) -> some View {
        Text(title)
            .textStyle(.groupLabel)
            .foregroundStyle(Ink.textMuted)
            .padding(.top, 20)
            .padding(.bottom, 8)
            .accessibilityAddTraits(.isHeader)
    }

    private func refresh() {
        guard let repository = app.repository else { return }
        let isPro = app.store.isPro
        scores = Dictionary(uniqueKeysWithValues: timedDurations.map { ($0, repository.bestScore(duration: $0) ?? 0) })
        zenBest = repository.bestScore(duration: GameMode.freeplay.storedDuration) ?? 0
        answered = repository.countAnswered(includePro: isPro)
        total = repository.countWords(includePro: isPro)
        allWords = repository.countWords(includePro: true)
        proWords = repository.countProWords()
        newThisMonth = app.remoteContent.wordsAddedThisMonth(language: app.settings.language)
    }
}
