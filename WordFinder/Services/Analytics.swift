import Foundation
import os

/// Funnel events from the plan (§5.1 #7).
enum AnalyticsEvent: Equatable {
    case appLaunched(isPro: Bool)
    case legacyDataImported
    case gameStarted(mode: GameMode)
    case gameFinished(mode: GameMode, score: Int, isRecord: Bool)
    case hintsExhausted(isPro: Bool)
    case freeWordsExhausted
    case paywallShown(source: PaywallSource)
    case purchaseStarted(source: PaywallSource)
    case purchaseSucceeded
    case purchasePending
    case purchaseCancelled
    case purchaseFailed(reason: String)
    case restoreStarted
    case restoreSucceeded
    case restoreFoundNothing
    case entitlementRevoked

    var name: String {
        switch self {
        case .appLaunched: "app_launched"
        case .legacyDataImported: "legacy_data_imported"
        case .gameStarted: "game_started"
        case .gameFinished: "game_finished"
        case .hintsExhausted: "hints_exhausted"
        case .freeWordsExhausted: "free_words_exhausted"
        case .paywallShown: "paywall_shown"
        case .purchaseStarted: "purchase_started"
        case .purchaseSucceeded: "purchase_succeeded"
        case .purchasePending: "purchase_pending"
        case .purchaseCancelled: "purchase_cancelled"
        case .purchaseFailed: "purchase_failed"
        case .restoreStarted: "restore_started"
        case .restoreSucceeded: "restore_succeeded"
        case .restoreFoundNothing: "restore_found_nothing"
        case .entitlementRevoked: "entitlement_revoked"
        }
    }

    var parameters: [String: String] {
        switch self {
        case .appLaunched(let isPro): ["is_pro": "\(isPro)"]
        case .gameStarted(let mode): ["mode": "\(mode.storedDuration)"]
        case .gameFinished(let mode, let score, let isRecord):
            ["mode": "\(mode.storedDuration)", "score": "\(score)", "is_record": "\(isRecord)"]
        case .hintsExhausted(let isPro): ["is_pro": "\(isPro)"]
        case .paywallShown(let source), .purchaseStarted(let source): ["source": source.rawValue]
        case .purchaseFailed(let reason): ["reason": reason]
        default: [:]
        }
    }

    /// Typed parameters for Firebase: numbers stay numbers, bools become 0/1 (Firebase convention).
    /// Names are snake_case and ≤ 40 chars; string values are cut to Firebase's 100-char limit.
    var firebaseParameters: [String: AnalyticsValue] {
        switch self {
        case .appLaunched(let isPro), .hintsExhausted(let isPro): ["is_pro": .bool(isPro)]
        case .gameStarted(let mode): ["mode": .int(mode.storedDuration)]
        case .gameFinished(let mode, let score, let isRecord):
            ["mode": .int(mode.storedDuration), "score": .int(score), "is_record": .bool(isRecord)]
        case .paywallShown(let source), .purchaseStarted(let source): ["source": .string(source.rawValue)]
        case .purchaseFailed(let reason): ["reason": .string(String(reason.prefix(100)))]
        default: [:]
        }
    }

    /// The Premium state this event reveals, used for the `is_pro` user property and Crashlytics key.
    var revealedIsPro: Bool? {
        switch self {
        case .appLaunched(let isPro): isPro
        case .purchaseSucceeded, .restoreSucceeded: true
        case .entitlementRevoked: false
        default: nil
        }
    }
}

/// A Firebase-compatible parameter value.
enum AnalyticsValue: Equatable, Sendable {
    case int(Int)
    case string(String)

    static func bool(_ value: Bool) -> AnalyticsValue { .int(value ? 1 : 0) }

    /// The value as Firebase expects it (`NSNumber` or `String`).
    var firebaseValue: Any {
        switch self {
        case .int(let value): NSNumber(value: value)
        case .string(let value): value
        }
    }
}

/// Where the paywall was opened from.
enum PaywallSource: String, Identifiable {
    case settings
    case bestScore = "best_score"
    case gameOver = "game_over"
    case noWordsLeft = "no_words_left"

    var id: String { rawValue }
}

/// `LogAnalytics` always; `FirebaseAnalyticsService` too when Firebase is configured (see `AppModel`).
protocol AnalyticsService {
    func track(_ event: AnalyticsEvent)
}

/// Forwards every event to several services (e.g. the log and Firebase).
struct CompositeAnalytics: AnalyticsService {
    let services: [any AnalyticsService]

    init(_ services: [any AnalyticsService]) {
        self.services = services
    }

    func track(_ event: AnalyticsEvent) {
        services.forEach { $0.track(event) }
    }
}

struct LogAnalytics: AnalyticsService {
    private let log = Logger(subsystem: "com.seniuk.wordfinder", category: "analytics")

    func track(_ event: AnalyticsEvent) {
        let params = event.parameters.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: " ")
        log.info("\(event.name, privacy: .public) \(params, privacy: .public)")
    }
}
