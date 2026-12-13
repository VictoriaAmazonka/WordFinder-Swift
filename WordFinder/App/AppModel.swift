import Observation
import SwiftUI
import UIKit

/// App-wide services (replaces the MAUI DI container).
@Observable
final class AppModel {
    let settings: AppSettings
    let analytics: any AnalyticsService
    let store: StoreService
    let feedback: FeedbackService
    let auth = AuthService()
    let paywallTriggers: PaywallTriggers
    let repository: GameRepository?
    let remoteContent: RemoteContentService
    /// Global rating (Phase 6); a no-op without Firebase.
    let leaderboard: LeaderboardService
    /// Daily Challenge and streaks (Phase 7).
    let daily: DailyService
    /// Rewarded and interstitial ads (Phase 8); never active for Premium players.
    let ads: AdsController
    /// iCloud sync of scores, daily results and word progress (Phase 9).
    let sync: SyncService
    let startupError: String?

    init(defaults: UserDefaults = .standard) {
        let analytics: any AnalyticsService = FirebaseBootstrap.isConfigured
            ? CompositeAnalytics([LogAnalytics(), FirebaseAnalyticsService()])
            : LogAnalytics()
        let settings = AppSettings(defaults: defaults)
        self.analytics = analytics
        self.settings = settings
        store = StoreService(defaults: defaults, analytics: analytics)
        feedback = FeedbackService(settings: settings)

        var database: SQLiteDatabase?
        do {
            let outcome = try DatabaseBootstrap.open(defaults: defaults)
            database = outcome.database
            repository = GameRepository(database: outcome.database) { settings.language }
            startupError = nil
            if outcome.importedLegacyData { analytics.track(.legacyDataImported) }
        } catch {
            repository = nil
            startupError = String(describing: error)
        }
        #if DEBUG
        let alwaysCheck = true
        #else
        let alwaysCheck = false
        #endif
        #if DEBUG
        if UserDefaults.standard.string(forKey: "wfWords") == "demo" { repository?.applyDebugWords() }
        #endif
        remoteContent = RemoteContentService(source: FirebaseContentSource.makeIfAvailable(),
                                             database: database,
                                             defaults: defaults, analytics: analytics, alwaysCheck: alwaysCheck)
        #if DEBUG
        remoteContent.applyDebugLaunchArguments()
        #endif
        var leaderboardSource = FirebaseLeaderboardSource.makeIfAvailable()
        #if DEBUG
        if DebugLeaderboardSource.isRequested { leaderboardSource = DebugLeaderboardSource() }
        #endif
        leaderboard = LeaderboardService(source: leaderboardSource, defaults: defaults, analytics: analytics)
        let store = self.store
        let repository = self.repository
        paywallTriggers = PaywallTriggers(
            defaults: defaults,
            isPro: { store.isPro },
            freeWordProgress: {
                repository.map { ($0.countAnswered(includePro: false), $0.countWords(includePro: false)) }
            })
        daily = DailyService(defaults: defaults, source: FirebaseDailySource.makeIfAvailable(),
                             repository: { repository }, isPro: { store.isPro }, analytics: analytics,
                             reminders: SystemReminderScheduler())
        #if DEBUG
        if let state = UserDefaults.standard.string(forKey: "wfDaily") { daily.applyDebugState(state) }
        #endif
        let paywallTriggers = self.paywallTriggers
        var adPolicy = AdPolicy(defaults: defaults)
        #if DEBUG
        // `-wfFakeAds YES`: never in the holdout, so the fake offers always show.
        if DebugAdService.isRequested { adPolicy = AdPolicy(defaults: defaults, percentile: { 99 }) }
        #endif
        ads = AdsController(service: AdStack.makeService(), consent: AdStack.makeConsent(),
                            tracking: AdStack.makeTracking(), configSource: FirebaseAdConfigSource.makeIfAvailable(),
                            policy: adPolicy, analytics: analytics,
                            isPro: { store.isPro }, entitlementsChecked: { store.hasCheckedEntitlements },
                            sessionCount: { paywallTriggers.sessionCount })
        var cloudStore: (any CloudKeyValueStore)? = NSUbiquitousKeyValueStore.default
        #if DEBUG
        // Screenshots and UI checks never touch the developer's iCloud data.
        if DebugLaunch.screen != nil { cloudStore = InMemoryKeyValueStore() }
        #endif
        let dailyService = daily
        sync = SyncService(store: cloudStore,
                           local: repository.map { AppSyncLocalData(repository: $0, daily: dailyService) },
                           defaults: defaults, analytics: analytics)
        analytics.track(.appLaunched(isPro: store.isPro))

        // Anonymous sign-in runs in the background; startup never waits for it.
        Task { [auth, leaderboard] in
            await auth.signInAnonymouslyIfNeeded()
            await leaderboard.refreshNickname()
        }
    }

    /// New words from Firebase: on launch and on every return to the foreground (the service keeps it to once every 7 days).
    func checkForNewWords() {
        Task { [remoteContent, repository, daily] in
            if case .applied = await remoteContent.refresh() {
                repository?.clearCaches()
                daily.contentDidChange()
            }
        }
    }

    /// Applies the Auto / Light / Dark setting to every window.
    func applyTheme() {
        let style: UIUserInterfaceStyle = switch settings.theme {
        case .auto: .unspecified
        case .light: .light
        case .dark: .dark
        }
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            scene.windows.forEach { $0.overrideUserInterfaceStyle = style }
        }
    }
}

/// Destinations pushed on the Play tab's stack. Game and Game over are full screen (the tab bar hides).
enum Route: Hashable {
    /// Categories & difficulty (Phase 5). The tab bar hides here too (the mockup has none).
    case categories
    case game(GameMode, id: UUID)
    case gameOver(GameResult)
}

/// Root tabs (Play, Daily, Words, Me).
enum AppTab: Hashable, CaseIterable {
    case play
    case daily
    case words
    case me
}

@Observable
final class Router {
    /// Selected root tab.
    var tab: AppTab = .play
    /// Play tab navigation path.
    var path: [Route] = []
    /// Paywall presented over the whole app (`nil` = hidden).
    var paywallSource: PaywallSource?
    /// Global rating sheet (Phase 6), over the whole app like the paywall (`nil` = hidden).
    var leaderboard: LeaderboardRequest?
    /// The Daily Challenge being played, full screen over the whole app (`nil` = none).
    var dailyGame: DailyPuzzle?

    /// True while a full-screen route (Categories, Game, Game over) is on the Play stack.
    var isTabBarHidden: Bool { tab == .play && !path.isEmpty }

    func push(_ route: Route) {
        tab = .play
        path.append(route)
    }

    func popToRoot() { path.removeAll() }

    func pop() {
        if !path.isEmpty { path.removeLast() }
    }

    func showCategories() {
        tab = .play
        path = [.categories]
    }

    func startGame(_ mode: GameMode) {
        tab = .play
        path = [.game(mode, id: UUID())]
    }

    func showGameOver(_ result: GameResult) {
        if case .game = path.last { path.removeLast() }
        path.append(.gameOver(result))
    }

    func showPaywall(source: PaywallSource) {
        paywallSource = source
    }

    func showLeaderboard(_ request: LeaderboardRequest) {
        leaderboard = request
    }

    /// Plays a daily puzzle full screen (from Home's hero, the Daily tab or the archive).
    func playDaily(_ puzzle: DailyPuzzle) {
        dailyGame = puzzle
    }

    /// A daily ended: back to the Daily tab, where the result (and today's ring burst) shows.
    func finishDaily() {
        dailyGame = nil
        tab = .daily
    }
}

/// Opens the rating on a board: from Home (last mode), Game over (that game's mode, this week) or Me.
struct LeaderboardRequest: Identifiable, Hashable {
    enum Source: String {
        case home, gameOver = "game_over", me
        #if DEBUG
        case debug
        #endif
    }

    let id = UUID()
    var mode: LeaderboardMode = .timed5
    var period: LeaderboardPeriod = .week
    var source: Source
}
