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
    let repository: GameRepository?
    let startupError: String?

    init(defaults: UserDefaults = .standard) {
        let analytics = LogAnalytics()
        let settings = AppSettings(defaults: defaults)
        self.analytics = analytics
        self.settings = settings
        store = StoreService(defaults: defaults, analytics: analytics)
        feedback = FeedbackService(settings: settings)

        do {
            let outcome = try DatabaseBootstrap.open(defaults: defaults)
            repository = GameRepository(database: outcome.database) { settings.language }
            startupError = nil
            if outcome.importedLegacyData { analytics.track(.legacyDataImported) }
        } catch {
            repository = nil
            startupError = String(describing: error)
        }
        analytics.track(.appLaunched(isPro: store.isPro))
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

enum Route: Hashable {
    case game(GameMode, id: UUID)
    case gameOver(GameResult)
    case bestScore
    case settings
}

@Observable
final class Router {
    var path: [Route] = []

    func push(_ route: Route) { path.append(route) }
    func popToRoot() { path.removeAll() }

    func startGame(_ mode: GameMode) {
        path = [.game(mode, id: UUID())]
    }

    func showGameOver(_ result: GameResult) {
        if case .game = path.last { path.removeLast() }
        path.append(.gameOver(result))
    }
}
