import Foundation

/// Strings for Categories & difficulty (Phase 5), keys `Categories.*`.
extension L10n {
    private static func categories(_ key: StaticString, _ english: String) -> String {
        String(localized: key, defaultValue: String.LocalizationValue(english))
    }

    private static func categories(_ key: StaticString, _ english: String, _ args: CVarArg...) -> String {
        String(format: String(localized: key, defaultValue: String.LocalizationValue(english)), locale: .current, arguments: args)
    }

    static var categoriesTitle: String { categories("Categories.Title", "Set up a game") }
    static var categoriesDifficulty: String { categories("Categories.Difficulty", "Difficulty") }
    static var categoriesGrid: String { categories("Categories.Grid", "Grid") }
    static var categoriesGridSize: String { categories("Categories.GridSize", "Grid size") }
    static var categoriesCategory: String { categories("Categories.Category", "Categories") }
    static func categoriesFreeCount(_ free: Int, _ total: Int) -> String {
        categories("Categories.FreeCount", "%1$d of %2$d free", free, total)
    }
    static var categoriesAllWords: String { categories("Categories.AllWords", "All words") }
    static func categoriesAllWordsCaption(_ left: Int) -> String {
        categories("Categories.AllWordsCaption", "Mixed · %@ left", left.formatted())
    }
    static func categoriesFound(_ found: Int, _ total: Int) -> String {
        categories("Categories.Found", "%1$@ / %2$@ found", found.formatted(), total.formatted())
    }
    static func categoriesWords(_ count: Int) -> String {
        categories("Categories.Words", "%@ words", count.formatted())
    }
    static func categoriesMore(_ count: Int) -> String {
        categories("Categories.More", "+%d more", count)
    }
    static var categoriesMoreCaption: String { categories("Categories.MoreCaption", "with Premium") }
    static var categoriesPremium: String { categories("Categories.Premium", "Premium") }
    /// Start button, two or more chosen: "3 categories".
    static func categoriesCount(_ count: Int) -> String {
        categories("Categories.Count", "%d categories", count)
    }
    static func categoriesStart(category: String, difficulty: String, grid: String) -> String {
        categories("Categories.Start", "Start · %1$@, %2$@, %3$@", category, difficulty, grid)
    }
    /// Classic sheet row that opens Categories & difficulty: "Medium · 5×5 · All words".
    static var categoriesChange: String { categories("Categories.Change", "Change") }
    /// Paywall table, Categories row, Premium column ("All 33").
    static func categoriesPaywallAll(_ count: Int) -> String {
        categories("Categories.PaywallAll", "All %d", count)
    }

    /// "4×4", "5×5", "6×6" (the same in every language).
    static func gridLabel(_ grid: GridSize) -> String { "\(grid.side)×\(grid.side)" }
}
