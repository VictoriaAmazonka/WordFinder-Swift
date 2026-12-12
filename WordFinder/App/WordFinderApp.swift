import SwiftUI

@main
struct WordFinderApp: App {
    @State private var app = AppModel()
    @State private var router = Router()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(app)
                .environment(router)
                .onAppear { app.applyTheme() }
                .onChange(of: app.settings.theme) { app.applyTheme() }
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var app
    @Environment(Router.self) private var router

    var body: some View {
        @Bindable var router = router
        if let error = app.startupError {
            StartupErrorView(message: error)
        } else {
            NavigationStack(path: $router.path) {
                HomeView()
                    .navigationDestination(for: Route.self) { route in
                        Group {
                            switch route {
                            case .game(let mode, _): GameView(mode: mode)
                            case .gameOver(let result): GameOverView(result: result)
                            case .bestScore: BestScoreView()
                            case .settings: SettingsView()
                            }
                        }
                        .toolbar(.hidden, for: .navigationBar)
                        .navigationBarBackButtonHidden()
                    }
                    .toolbar(.hidden, for: .navigationBar)
            }
            .tint(Color.wfPrimary)
        }
    }
}

private struct StartupErrorView: View {
    let message: String

    var body: some View {
        ZStack {
            ScreenBackground()
            VStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.largeTitle)
                    .foregroundStyle(Color.wfAccentStrong)
                Text(verbatim: "Word Finder could not open its word list.")
                    .normalLabel()
                Text(verbatim: message)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            .padding(32)
        }
    }
}

extension View {
    /// Right swipe goes back (the navigation bar, and with it the system gesture, is hidden).
    func onSwipeBack(_ action: @escaping () -> Void) -> some View {
        simultaneousGesture(
            DragGesture(minimumDistance: 30)
                .onEnded { value in
                    if value.translation.width > 80, abs(value.translation.height) < 60 { action() }
                }
        )
    }
}
