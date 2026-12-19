import SwiftUI

@main
struct WordFinderApp: App {
    @State private var app: AppModel
    @State private var router = Router()

    init() {
        Typography.registerFonts()
        // Firebase must be configured before AppModel picks its analytics services.
        FirebaseBootstrap.configureIfAvailable()
        _app = State(initialValue: AppModel())
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(app)
                .environment(router)
        }
    }
}

/// Dark-only until Phase 10: the stored `AppSettings.theme` is kept but no longer applied.
struct RootView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        Group {
            if let error = app.startupError {
                StartupErrorView(message: error)
            } else {
                AppShell()
            }
        }
        .readsWindowControls()
        .tint(Ink.ember)
        .preferredColorScheme(.dark)
    }
}

private struct StartupErrorView: View {
    let message: String

    var body: some View {
        ZStack {
            Ink.background.ignoresSafeArea()
            VStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(Ink.ember)
                Text(verbatim: "Word Finder could not open its word list.")
                    .textStyle(.rowTitle)
                    .foregroundStyle(Ink.text)
                Text(verbatim: message)
                    .textStyle(.footnoteRegular)
                    .foregroundStyle(Ink.textMuted)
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
