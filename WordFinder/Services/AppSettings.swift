import Foundation
import Observation
import SwiftUI

enum AppTheme: Int, CaseIterable {
    case auto = 0
    case light = 1
    case dark = 2

    var colorScheme: ColorScheme? {
        switch self {
        case .auto: nil
        case .light: .light
        case .dark: .dark
        }
    }

    var next: AppTheme {
        switch self {
        case .auto: .light
        case .light: .dark
        case .dark: .auto
        }
    }
}

/// Player settings. Port of `GameSettings`.
/// Uses the same `UserDefaults` keys and value types as MAUI `Preferences`, so settings carry over.
@Observable
final class AppSettings {
    private enum Key {
        static let language = "Language"
        static let theme = "Theme"
        static let vibrate = "Vibrate"
        static let click = "Click"
        static let isFirstGame = "IsFirstGame"
    }

    @ObservationIgnored private let defaults: UserDefaults

    var language: Language { didSet { defaults.set(language.rawValue, forKey: Key.language) } }
    var theme: AppTheme { didSet { defaults.set(theme.rawValue, forKey: Key.theme) } }
    var vibrate: Bool { didSet { defaults.set(vibrate, forKey: Key.vibrate) } }
    var click: Bool { didSet { defaults.set(click, forKey: Key.click) } }
    var isFirstGame: Bool { didSet { defaults.set(isFirstGame, forKey: Key.isFirstGame) } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        language = Language(rawValue: defaults.integer(forKey: Key.language)) ?? .english
        theme = AppTheme(rawValue: defaults.integer(forKey: Key.theme)) ?? .auto
        vibrate = defaults.object(forKey: Key.vibrate) as? Bool ?? true
        click = defaults.object(forKey: Key.click) as? Bool ?? true
        isFirstGame = defaults.object(forKey: Key.isFirstGame) as? Bool ?? true
    }
}
