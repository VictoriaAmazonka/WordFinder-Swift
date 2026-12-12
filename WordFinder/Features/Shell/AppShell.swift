import SwiftUI

/// Root of the app: four tabs (each with its own NavigationStack and state) and the custom tab bar.
/// Pushing Game / Game over on the Play tab hides the tab bar (the game is full screen).
struct AppShell: View {
    @Environment(AppModel.self) private var app
    @Environment(Router.self) private var router
    /// Tabs are created on first visit and then kept alive, so each keeps its scroll and navigation state.
    @State private var visitedTabs: Set<AppTab> = [.play]
    @State private var isShowingDebugHowToPlay = false

    var body: some View {
        @Bindable var router = router
        ZStack {
            Ink.background.ignoresSafeArea()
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
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !router.isTabBarHidden {
                WFTabBar(selection: $router.tab) { tab in
                    if tab == .play { router.popToRoot() }
                }
            }
        }
        .onChange(of: router.tab, initial: true) { _, tab in
            visitedTabs.insert(tab)
        }
        .sheet(item: $router.paywallSource) { source in
            PaywallView(source: source)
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
        case .home, .classic: router.tab = .play
        case .daily: router.tab = .daily
        case .words: router.tab = .words
        case .me: router.tab = .me
        case .game: router.startGame(.timed(minutes: 2))
        case .gameOver:
            router.tab = .play
            router.path = [.gameOver(DebugLaunch.sampleResult)]
        case .paywall: router.showPaywall(source: .settings)
        case .howToPlay: isShowingDebugHowToPlay = true
        }
    }
    #endif
}
