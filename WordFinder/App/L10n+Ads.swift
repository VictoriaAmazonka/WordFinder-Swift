import Foundation

/// Strings for ads (Phase 8): the rewarded offers and the tracking explainer (keys prefixed `Ads.`).
extension L10n {
    /// English default keeps the UI readable until the key is merged into the catalog.
    private static func ads(_ key: StaticString, _ english: String) -> String {
        String(localized: key, defaultValue: String.LocalizationValue(english))
    }
    private static func ads(_ key: StaticString, _ english: String, _ args: CVarArg...) -> String {
        String(format: String(localized: key, defaultValue: String.LocalizationValue(english)), locale: .current, arguments: args)
    }

    // MARK: Out-of-hints sheet

    static var adsWatchForHint: String { ads("Ads.WatchForHint", "Watch a short video to refill hints") }

    // MARK: +30 s offer

    static var adsExtraTimeTitle: String { ads("Ads.ExtraTime.Title", "Time’s up!") }
    /// "So close! Your best is 12, you have 9."
    static func adsExtraTimeBehind(best: Int, score: Int) -> String {
        ads("Ads.ExtraTime.Behind", "So close! Your best is %1$d, you have %2$d.", best, score)
    }
    static func adsExtraTimeTied(best: Int) -> String {
        ads("Ads.ExtraTime.Tied", "You matched your best (%d). One more word beats it.", best)
    }
    static func adsExtraTimeWatch(_ seconds: Int) -> String {
        ads("Ads.ExtraTime.Watch", "Watch a short video for +%d s", seconds)
    }
    static var adsExtraTimeNote: String { ads("Ads.ExtraTime.Note", "Games with extra time don’t count in the rating.") }
    static var adsExtraTimeSeeResults: String { ads("Ads.ExtraTime.SeeResults", "See results") }

    // MARK: Tracking explainer (before the App Tracking Transparency prompt)

    static var adsTrackingTitle: String { ads("Ads.Tracking.Title", "Ads keep Word Finder free") }
    static var adsTrackingBody: String {
        ads("Ads.Tracking.Body",
            "Next, iOS asks whether ads may use your activity in other apps. You see the same number of ads either way; allowing only makes them more relevant.")
    }
    static var adsTrackingPremium: String { ads("Ads.Tracking.Premium", "Premium removes all ads.") }
    static var adsTrackingContinue: String { ads("Ads.Tracking.Continue", "Continue") }
}
