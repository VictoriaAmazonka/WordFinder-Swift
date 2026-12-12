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
}

/// Where the paywall was opened from.
enum PaywallSource: String, Identifiable {
    case settings
    case bestScore = "best_score"
    case gameOver = "game_over"
    case noWordsLeft = "no_words_left"

    var id: String { rawValue }
}

/// Swap `LogAnalytics` for a TelemetryDeck, Firebase or PostHog adapter when an account is set up.
protocol AnalyticsService {
    func track(_ event: AnalyticsEvent)
}

struct LogAnalytics: AnalyticsService {
    private let log = Logger(subsystem: "com.seniuk.wordfinder", category: "analytics")

    func track(_ event: AnalyticsEvent) {
        let params = event.parameters.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: " ")
        log.info("\(event.name, privacy: .public) \(params, privacy: .public)")
    }
}
