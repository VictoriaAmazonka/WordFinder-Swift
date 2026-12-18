import Foundation

/// Typed access to `Localizable.xcstrings` (converted from the MAUI `.resx` files).
enum L10n {
    private static func s(_ key: String.LocalizationValue) -> String { String(localized: key) }
    private static func f(_ key: String.LocalizationValue, _ args: CVarArg...) -> String {
        String(format: String(localized: key), locale: .current, arguments: args)
    }

    static var playGame: String { s("PlayGame") }
    static var bestScore: String { s("BestScore") }
    static var bestScoreTitle: String { s("BestScoreTitle") }
    static var settings: String { s("Settings") }
    static var vibrate: String { s("Vibrate") }
    static var sound: String { s("Sound") }
    static var dictionary: String { s("Dictionary") }
    static var theme: String { s("Theme") }
    static var mainMenu: String { s("MainMenu") }
    static var restorePurchase: String { s("RestorePurchase") }
    static var gameDuration: String { s("GameDuration") }
    static var tenMinutes: String { s("TenMinutes") }
    static var fiveMinutes: String { s("FiveMinutes") }
    static var twoMinutes: String { s("TwoMinutes") }
    static var freePlayMode: String { s("FreePlayMode") }
    static var freeplay: String { s("Freeplay") }
    static var answers: String { s("Answers") }
    static var timeLeft: String { s("TimeLeft") }
    static var next: String { s("Next") }
    static var exitGame: String { s("ExitGame") }
    static var yes: String { s("Yes") }
    static var no: String { s("No") }
    static var gameOver: String { s("GameOver") }
    static var score: String { s("Score") }
    static var bestScoreGameOver: String { s("BestScoreGameOver") }
    static var gameDurationGameOver: String { s("GameDurationGameOver") }
    static var tryAgain: String { s("TryAgain") }
    static var answeredTotal: String { s("AnsweredTotal") }
    static var play: String { s("Play") }
    static var howToPlay: String { s("HowToPlay") }
    static var howToPlay1: String { s("HowToPlay1") }
    static var howToPlay2: String {
        let cost = HintPolicy.penaltySteps
        return f("HowToPlay2", HintPolicy.freePerWord, HintPolicy.freeDailyLimit, cost[0], cost[1], cost[2])
    }
    static var howToPlay3: String { s("HowToPlay3") }
    static var skipTheWord: String { s("SkipTheWord") }
    static var getAHint: String { s("GetAHint") }
    static var congratulations: String { s("Congratulations") }
    static var noWordsFree: String { s("NoWordsFree") }
    static var noWordsPremium: String { s("NoWordsPremium") }
    static var dismiss: String { s("Dismiss") }
    static var newRecord: String { s("NewRecord") }
    static var premiumActive: String { s("PremiumActive") }
    static var unlockPremium: String { s("UnlockPremium") }
    static var paywallTitle: String { s("PaywallTitle") }
    static var paywallSubtitle: String { s("PaywallSubtitle") }
    static var paywallBenefitHints: String { s("PaywallBenefitHints") }
    static var paywallBenefitFuture: String { s("PaywallBenefitFuture") }
    static var paywallBenefitOnce: String { s("PaywallBenefitOnce") }
    static var paywallBenefitFamily: String { s("PaywallBenefitFamily") }
    static var buyPremium: String { s("BuyPremium") }
    static var priceUnavailable: String { s("PriceUnavailable") }
    static var purchasePending: String { s("PurchasePending") }
    static var storeUnavailable: String { s("StoreUnavailable") }
    static var restoreSuccess: String { s("RestoreSuccess") }
    static var restoreNotFound: String { s("RestoreNotFound") }
    static var purchaseThanks: String { s("PurchaseThanks") }
    static var notNow: String { s("NotNow") }
    static var close: String { s("Close") }
    static var back: String { s("Back") }
    static var clearWord: String { s("ClearWord") }
    static var deleteLetter: String { s("DeleteLetter") }
    static var noHintsLeft: String { s("NoHintsLeft") }

    static func hint(_ count: Int) -> String { f("Hint", count) }
    static func penalty(_ seconds: Int) -> String { f("PenaltyFormat", seconds) }
    static func minutes(_ count: Int) -> String { f("GameDurationFormat", count) }
    static func premiumUpgrade(proWords: Int) -> String { f("PremiumUpgradeMessage", proWords) }
    static func premiumUpgradeGameOver(wordsLeft: Int, proWords: Int) -> String {
        let only = wordsLeft <= 20 ? s("Only") + " " : ""
        return f("PremiumUpgradeMessageGameOver", only, wordsLeft, proWords)
    }
    static func unlockPremium(price: String) -> String { f("UnlockPremiumPrice", price) }
    static func buy(price: String) -> String { f("BuyForPrice", price) }
    static func paywallBenefitWords(_ count: Int) -> String { f("PaywallBenefitWords", count) }
    static func purchaseFailed(_ reason: String) -> String { f("PurchaseFailedFormat", reason) }

    static func language(_ language: Language) -> String {
        switch language {
        case .english: s("English")
        case .ukrainian: s("Ukrainian")
        }
    }

    static func theme(_ theme: AppTheme) -> String {
        switch theme {
        case .auto: s("Auto")
        case .light: s("Light")
        case .dark: s("Dark")
        }
    }

    static func mode(_ mode: GameMode) -> String {
        switch mode {
        case .freeplay: freePlayMode
        case .timed(minutes: 2): twoMinutes
        case .timed(minutes: 5): fiveMinutes
        case .timed(minutes: 10): tenMinutes
        case .timed(let minutes): self.minutes(minutes)
        case .daily(let number): dailyOverline(number)
        case .review: wordsReviewMode
        }
    }
}
