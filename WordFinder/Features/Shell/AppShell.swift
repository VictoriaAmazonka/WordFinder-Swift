import SwiftUI

/// Root of the app: four tabs (each with its own NavigationStack and state) and the custom tab bar.
/// Pushing Game / Game over on the Play tab hides the tab bar (the game is full screen).
struct AppShell: View {
    @Environment(AppModel.self) private var app
    @Environment(Router.self) private var router
    @Environment(\.scenePhase) private var scenePhase
    /// Tabs are created on first visit and then kept alive, so each keeps its scroll and navigation state.
    @State private var visitedTabs: Set<AppTab> = [.play]
    @State private var isShowingDebugHowToPlay = false

    var body: some View {
        @Bindable var router = router
        // The tab bar sits below the tabs, not in a `safeAreaInset`: the inset does not reach scroll views
        // inside a NavigationStack, which then hid their last rows behind the bar and would not scroll.
        VStack(spacing: 0) {
            ZStack {
                ForEach(AppTab.allCases, id: \.self) { tab in
                    if visitedTabs.contains(tab) {
                        let isActive = router.tab == tab
                        tabContent(tab)
                            .opacity(isActive ? 1 : 0)
                            .allowsHitTesting(isActive)
                            .accessibilityHidden(!isActive)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            if !router.isTabBarHidden {
                WFTabBar(selection: $router.tab) { tab in
                    if tab == .play { router.popToRoot() }
                }
            }
        }
        .background(Ink.background.ignoresSafeArea())
        .onChange(of: router.tab, initial: true) { _, tab in
            visitedTabs.insert(tab)
        }
        .sheet(item: $router.paywallSource, onDismiss: {
            // No interstitial right after a purchase prompt that was closed without buying (Phase 8).
            if !app.store.isPro { app.ads.purchasePromptDismissed() }
        }) { source in
            PaywallView(source: source)
        }
        .sheet(item: $router.leaderboard) { request in
            LeaderboardView(request: request)
        }
        .fullScreenCover(item: $router.dailyGame) { puzzle in
            GameView(mode: .daily(number: puzzle.number), daily: puzzle)
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            switch phase {
            case .active:
                app.paywallTriggers.sceneDidBecomeActive()
                showSoftPaywallIfDue()
                app.checkForNewWords()
                app.daily.refreshDay()
                app.sync.start()
                app.sync.syncNow()
                Task { await app.daily.updateReminders() }
                Task { await app.ads.prepare() }
            case .background:
                app.paywallTriggers.sceneDidEnterBackground()
            default:
                break
            }
        }
        // Ads start only after StoreKit has confirmed the player is not Premium.
        .onChange(of: app.store.hasCheckedEntitlements) { Task { await app.ads.prepare() } }
        .onChange(of: app.store.isPro) { app.ads.premiumDidChange() }
        .onChange(of: router.path.isEmpty) { _, isHome in
            if isHome { showSoftPaywallIfDue() }
        }
        #if DEBUG
        .overlay {
            if isShowingDebugHowToPlay {
                ZStack {
                    Ink.scrim.ignoresSafeArea()
                    HowToPlayView { isShowingDebugHowToPlay = false }
                        .padding(24)
                        .frame(maxWidth: 360)
                        .background(Ink.surface, in: RoundedRectangle(cornerRadius: Ink.Radius.cardLarge, style: .continuous))
                        .padding(24)
                }
            }
        }
        .task { applyDebugLaunch() }
        #endif
    }

    /// Soft paywall (3rd session, once): only on Home, never over a game or another paywall.
    private func showSoftPaywallIfDue() {
        #if DEBUG
        if DebugLaunch.screen != nil { return } // screenshot runs stay predictable
        #endif
        Task {
            try? await Task.sleep(for: .seconds(0.8))
            guard scenePhase == .active, router.tab == .play, router.path.isEmpty, router.dailyGame == nil,
                  router.paywallSource == nil, !app.settings.isFirstGame,
                  let source = app.paywallTriggers.softSessionSourceIfDue() else { return }
            router.showPaywall(source: source)
        }
    }

    @ViewBuilder
    private func tabContent(_ tab: AppTab) -> some View {
        @Bindable var router = router
        switch tab {
        case .play:
            NavigationStack(path: $router.path) {
                HomeView()
                    .toolbar(.hidden, for: .navigationBar)
                    .navigationDestination(for: Route.self) { route in
                        Group {
                            switch route {
                            case .categories: CategoriesView()
                            case .game(let mode, _): GameView(mode: mode)
                            case .gameOver(let result): GameOverView(result: result)
                            }
                        }
                        .toolbar(.hidden, for: .navigationBar)
                        .navigationBarBackButtonHidden()
                    }
            }
        case .daily:
            NavigationStack {
                DailyView().toolbar(.hidden, for: .navigationBar)
            }
        case .words:
            NavigationStack {
                WordsView().toolbar(.hidden, for: .navigationBar)
            }
        case .me:
            NavigationStack {
                MeView().toolbar(.hidden, for: .navigationBar)
            }
        }
    }

    #if DEBUG
    private func applyDebugLaunch() {
        guard let screen = DebugLaunch.screen else { return }
        switch screen {
        case .home: router.tab = .play
        case .categories: router.showCategories()
        case .daily: router.tab = .daily
        case .dailyGame:
            Task {
                if let puzzle = await app.daily.puzzle(app.daily.today, language: app.settings.language) {
                    router.playDaily(puzzle)
                }
            }
        case .words: router.tab = .words
        case .me: router.tab = .me
        case .game, .outOfHints, .extraTime:
            if let grid = DebugLaunch.grid {
                app.settings.gameSetup.grid = grid
            }
            router.startGame(.timed(minutes: 2))
        case .gameOver, .trackingExplainer:
            router.tab = .play
            app.leaderboard.submitIfEligible(DebugLaunch.sampleResult, language: app.settings.language)
            router.path = [.gameOver(DebugLaunch.sampleResult)]
        case .leaderboard:
            router.showLeaderboard(LeaderboardRequest(mode: DebugLaunch.leaderboardMode, source: .debug))
        case .paywall: router.showPaywall(source: DebugLaunch.paywallSource)
        case .howToPlay: isShowingDebugHowToPlay = true
        }
    }
    #endif
}
