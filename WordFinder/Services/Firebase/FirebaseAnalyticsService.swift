import Foundation
#if canImport(FirebaseAnalytics)
import FirebaseAnalytics
#endif
#if canImport(FirebaseCrashlytics)
import FirebaseCrashlytics
#endif

/// Sends events to Firebase Analytics and keeps Crashlytics context (`is_pro`, purchase failures).
/// Does nothing when the SDK is not linked or Firebase is not configured.
struct FirebaseAnalyticsService: AnalyticsService {
    func track(_ event: AnalyticsEvent) {
        guard FirebaseBootstrap.isConfigured else { return }

        #if canImport(FirebaseAnalytics)
        let parameters = event.firebaseParameters.mapValues(\.firebaseValue)
        Analytics.logEvent(event.name, parameters: parameters.isEmpty ? nil : parameters)
        if let isPro = event.revealedIsPro {
            Analytics.setUserProperty(isPro ? "1" : "0", forName: "is_pro")
        }
        if case .adsGroup(let holdout) = event {
            Analytics.setUserProperty(holdout ? "1" : "0", forName: "ads_holdout")
        }
        #endif

        #if canImport(FirebaseCrashlytics)
        let crashlytics = Crashlytics.crashlytics()
        if let isPro = event.revealedIsPro {
            crashlytics.setCustomValue(isPro, forKey: "is_pro")
        }
        if case .purchaseFailed(let reason) = event {
            crashlytics.log("purchase_failed: \(reason)")
        }
        #endif
    }
}
