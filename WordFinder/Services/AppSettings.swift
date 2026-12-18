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

    /// Phase 5 keys (new in 2.2; stored values, never rename them).
    enum SetupKey {
        /// The category id when exactly one is chosen (the only form before several could be picked).
        static let category = "GameSetup.Category"
        /// Category ids when two or more are chosen. Neither key = all words.
        static let categories = "GameSetup.Categories"
        /// `Complexity` raw value.
        static let difficulty = "GameSetup.Difficulty"
        /// Grid side: 4, 5 or 6.
        static let grid = "GameSetup.Grid"
        /// `GameMode.storedDuration` of the last Quick play game (the Categories screen's Start plays it).
        static let lastMode = "GameSetup.LastMode"
    }

    @ObservationIgnored private let defaults: UserDefaults

    var language: Language { didSet { defaults.set(language.rawValue, forKey: Key.language) } }
    var theme: AppTheme { didSet { defaults.set(theme.rawValue, forKey: Key.theme) } }
    var vibrate: Bool { didSet { defaults.set(vibrate, forKey: Key.vibrate) } }
    var click: Bool { didSet { defaults.set(click, forKey: Key.click) } }
    var isFirstGame: Bool { didSet { defaults.set(isFirstGame, forKey: Key.isFirstGame) } }
    /// The player's choice on Categories & difficulty, as stored (it may hold options that are locked
    /// again, e.g. after a refund: use `SetupLocks.effective(_:)` before playing).
    var gameSetup: GameSetup {
        didSet {
            let ids = gameSetup.categoryIds.sorted()
            defaults.removeObject(forKey: SetupKey.category)
            defaults.removeObject(forKey: SetupKey.categories)
            if ids.count == 1 {
                defaults.set(ids[0], forKey: SetupKey.category)
            } else if ids.count > 1 {
                defaults.set(ids, forKey: SetupKey.categories)
            }
            defaults.set(gameSetup.difficulty.rawValue, forKey: SetupKey.difficulty)
            defaults.set(gameSetup.grid.rawValue, forKey: SetupKey.grid)
        }
    }
    /// The mode the Categories screen's Start button plays (the last Quick play mode; Classic 2 min at first).
    var lastMode: GameMode {
        didSet { defaults.set(lastMode.storedDuration, forKey: SetupKey.lastMode) }
    }

    /// - Parameter preferredLocalization: the app's resolved UI language (respects the per-app language setting);
    ///   used only for new players, who have no stored `Language` yet.
    init(defaults: UserDefaults = .standard,
         preferredLocalization: String? = Bundle.main.preferredLocalizations.first) {
        self.defaults = defaults
        language = Self.initialLanguage(defaults: defaults, preferredLocalization: preferredLocalization)
        theme = AppTheme(rawValue: defaults.integer(forKey: Key.theme)) ?? .auto
        vibrate = defaults.object(forKey: Key.vibrate) as? Bool ?? true
        click = defaults.object(forKey: Key.click) as? Bool ?? true
        isFirstGame = defaults.object(forKey: Key.isFirstGame) as? Bool ?? true
        gameSetup = Self.storedSetup(defaults: defaults)
        lastMode = (defaults.object(forKey: SetupKey.lastMode) as? Int).map(GameMode.init(storedDuration:))
            ?? .timed(minutes: 2)
    }

    static func storedSetup(defaults: UserDefaults) -> GameSetup {
        let standard = GameSetup.standard
        let categoryIds = defaults.object(forKey: SetupKey.categories) as? [Int]
            ?? (defaults.object(forKey: SetupKey.category) as? Int).map { [$0] } ?? []
        return GameSetup(
            categoryIds: Set(categoryIds),
            difficulty: (defaults.object(forKey: SetupKey.difficulty) as? Int).flatMap(Complexity.init(rawValue:))
                ?? standard.difficulty,
            grid: (defaults.object(forKey: SetupKey.grid) as? Int).flatMap(GridSize.init(rawValue:)) ?? standard.grid)
    }

    /// A stored choice (including MAUI players' `Language`) always wins. Without one, the word language
    /// follows the UI language: Ukrainian on a Ukrainian phone, English otherwise. Nothing is written
    /// until the player changes it, so a later change of the phone's language still applies.
    static func initialLanguage(defaults: UserDefaults, preferredLocalization: String?) -> Language {
        if defaults.object(forKey: Key.language) != nil {
            return Language(rawValue: defaults.integer(forKey: Key.language)) ?? .english
        }
        let code = preferredLocalization.map { Locale(identifier: $0).language.languageCode?.identifier ?? $0 }
        return code == "uk" ? .ukrainian : .english
    }
}
