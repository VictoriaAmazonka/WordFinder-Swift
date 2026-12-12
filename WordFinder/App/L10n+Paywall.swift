import Foundation

/// Paywall and Premium card strings (area `Paywall`). English defaults keep the screen readable
/// until the keys are merged into `Localizable.xcstrings`.
extension L10n {
    // Header tiles (decorative, split into letters)
    static var paywallTilesTop: String { String(localized: "Paywall.TilesTop", defaultValue: "BUY") }
    static var paywallTilesBottom: String { String(localized: "Paywall.TilesBottom", defaultValue: "ONCE") }

    // Title and subtitle
    static var paywallTitleLine1: String { String(localized: "Paywall.TitleLine1", defaultValue: "Everything.") }
    static var paywallTitleLine2: String { String(localized: "Paywall.TitleLine2", defaultValue: "Forever.") }
    static var paywallLead: String {
        String(localized: "Paywall.Subtitle",
               defaultValue: "One payment unlocks every word, mode and feature, plus all future words and languages.")
    }

    // Comparison table
    static var paywallColumnFree: String { String(localized: "Paywall.ColumnFree", defaultValue: "Free") }
    static var paywallColumnPremium: String { String(localized: "Paywall.ColumnPremium", defaultValue: "Premium") }
    static var paywallRowWords: String { String(localized: "Paywall.RowWords", defaultValue: "Words per language") }
    static var paywallRowHints: String { String(localized: "Paywall.RowHints", defaultValue: "Hints") }
    static var paywallRowHintsPerWord: String { String(localized: "Paywall.RowHintsPerWord", defaultValue: "Hints per word") }
    static var paywallRowCategories: String { String(localized: "Paywall.RowCategories", defaultValue: "Categories") }
    static var paywallRowNoAds: String { String(localized: "Paywall.RowNoAds", defaultValue: "No ads") }
    static var paywallRowHardModes: String { String(localized: "Paywall.RowHardModes", defaultValue: "Hard mode, 4×4 & 6×6") }
    static var paywallRowDailyArchive: String { String(localized: "Paywall.RowDailyArchive", defaultValue: "Daily archive, themes") }
    static var paywallRowFuture: String { String(localized: "Paywall.RowFuture", defaultValue: "Future words & languages") }
    static var paywallUnlimited: String { String(localized: "Paywall.Unlimited", defaultValue: "Unlimited") }
    static var paywallFutureIncluded: String { String(localized: "Paywall.FutureIncluded", defaultValue: "Free") }
    static var paywallSoon: String { String(localized: "Paywall.Soon", defaultValue: "Soon") }
    static var paywallIncluded: String { String(localized: "Paywall.Included", defaultValue: "Included") }
    static var paywallNotIncluded: String { String(localized: "Paywall.NotIncluded", defaultValue: "Not included") }
    static func paywallHintsPerDay(_ count: Int) -> String {
        String(format: String(localized: "Paywall.HintsPerDay", defaultValue: "%d a day"), locale: .current, count)
    }

    // Footer
    static var paywallPriceNote: String {
        String(localized: "Paywall.PriceNote", defaultValue: "The price goes up as we add words. You keep everything.")
    }
    static var paywallBuySubtitle: String {
        String(localized: "Paywall.BuySubtitle", defaultValue: "One time. No subscription. Family Sharing on.")
    }
    static var paywallLoadingPrice: String { String(localized: "Paywall.LoadingPrice", defaultValue: "Loading price") }
    static var paywallTerms: String { String(localized: "Paywall.Terms", defaultValue: "Terms") }
    static var paywallPrivacy: String { String(localized: "Paywall.Privacy", defaultValue: "Privacy") }

    // Premium card
    static var paywallCardNote: String {
        String(localized: "Paywall.CardNote", defaultValue: "One payment. No subscription. Family Sharing.")
    }
}
