import Foundation
import os
#if canImport(FirebaseCore)
import FirebaseCore
#endif
#if canImport(FirebaseAppCheck)
import FirebaseAppCheck
#endif

/// Configures Firebase once at launch, but only when the SDK is linked and
/// `GoogleService-Info.plist` is in the bundle (it is never committed; CI injects it).
/// Otherwise the app runs with no-op Firebase services.
enum FirebaseBootstrap {
    private(set) static var isConfigured = false
    private static var didAttempt = false
    private static let log = Logger(subsystem: "com.seniuk.wordfinder", category: "firebase")

    static var hasConfigFile: Bool {
        Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist") != nil
    }

    @discardableResult
    static func configureIfAvailable() -> Bool {
        guard !didAttempt else { return isConfigured }
        didAttempt = true

        #if canImport(FirebaseCore)
        guard hasConfigFile else {
            log.notice("GoogleService-Info.plist not found; Firebase is off")
            return false
        }
        #if canImport(FirebaseAppCheck)
        // Must be set before FirebaseApp.configure().
        #if DEBUG || targetEnvironment(simulator)
        AppCheck.setAppCheckProviderFactory(AppCheckDebugProviderFactory())
        #else
        AppCheck.setAppCheckProviderFactory(WordFinderAppAttestProviderFactory())
        #endif
        #endif
        if FirebaseApp.app() == nil { FirebaseApp.configure() }
        isConfigured = true
        log.info("Firebase configured")
        #else
        log.notice("Firebase SDK not linked; Firebase is off")
        #endif
        return isConfigured
    }
}

#if canImport(FirebaseAppCheck)
/// App Attest in release builds on device (iOS 14+, always true on iOS 17).
nonisolated final class WordFinderAppAttestProviderFactory: NSObject, AppCheckProviderFactory {
    func createProvider(with app: FirebaseApp) -> (any AppCheckProvider)? {
        AppAttestProvider(app: app)
    }
}
#endif
