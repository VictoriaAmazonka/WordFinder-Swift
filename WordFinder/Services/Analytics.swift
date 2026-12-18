import Foundation
import os

/// Funnel events from the plan (§5.1 #7).
enum AnalyticsEvent: Equatable {
    case appLaunched(isPro: Bool)
    case legacyDataImported
    case gameStarted(mode: GameMode)
    case gameFinished(mode: GameMode, score: Int, isRecord: Bool, hintsUsed: Int)
    /// Sent with `gameStarted`: the Categories & difficulty choice the game uses (Phase 5).
    case gameSetup(GameSetup)
    /// A free player tapped a Premium option on Categories & difficulty (the paywall opens next).
    case lockedOptionTapped(LockedOption)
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
    /// A remote word pack was applied (Phase 4): content version and live words it added.
    case contentUpdated(version: Int, words: Int)
    /// Global rating (Phase 6). Seeded results never reach analytics: only the player's own actions do.
    case leaderboardViewed(mode: LeaderboardMode, period: LeaderboardPeriod, source: String)
    /// `submitScore` answered: `accepted` false = the server refused the result (anti-cheat, rate limit).
    case scoreSubmitted(mode: LeaderboardMode, accepted: Bool)
    case nicknameSet
    case ratingDataDeleted
    /// Daily Challenge (Phase 7). `source`: `published` (Firestore) or `bundled` (fallback pick); `archive`: a past day.
    case dailyStarted(number: Int, source: String, isArchive: Bool)
    case dailyFinished(number: Int, solved: Int, seconds: Int, isOnTime: Bool)
    case dailyShared(number: Int)
    /// `score_submitted` for a daily result (`mode = daily`).
    case dailyScoreSubmitted(accepted: Bool)
    /// A Premium streak freeze bridged a missed day.
    case streakFreezeUsed(number: Int)
    /// The notification permission prompt was answered (asked after the 2nd daily or from Me).
    case reminderPermission(granted: Bool)
    /// Ads (Phase 8). An ad offer became visible (the refill-hints button, the "+30 s" offer, an interstitial about to show).
    case adOfferShown(format: AdFormat, placement: AdPlacement)
    /// A full-screen ad was shown and closed.
    case adWatched(format: AdFormat)
    /// The SDK's reward callback granted the reward.
    case adRewardGranted(placement: AdPlacement)
    /// An ad could not be loaded or presented.
    case adFailed(format: AdFormat, reason: String)
    /// Ads group of a free player (sent at launch): `holdout` = the 10 % no-ads group. Also the `ads_holdout` user property.
    case adsGroup(holdout: Bool)
    /// My words (Phase 9): "Look it up" opened the system dictionary for a word (`lang`: word language).
    case wordLookedUp(language: Language)
    /// A review game of missed words started from My words (`count`: missed words waiting).
    case reviewStarted(count: Int)
    /// Me → iCloud sync switched on or off.
    case syncEnabled(Bool)
    /// iCloud sync brought progress from another device to this one.
    case syncApplied

    var name: String {
        switch self {
        case .appLaunched: "app_launched"
        case .legacyDataImported: "legacy_data_imported"
        case .gameStarted: "game_started"
        case .gameFinished: "game_finished"
        case .gameSetup: "game_setup"
        case .lockedOptionTapped: "locked_option_tapped"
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
        case .contentUpdated: "content_updated"
        case .leaderboardViewed: "leaderboard_viewed"
        case .scoreSubmitted, .dailyScoreSubmitted: "score_submitted"
        case .nicknameSet: "nickname_set"
        case .ratingDataDeleted: "rating_data_deleted"
        case .dailyStarted: "daily_started"
        case .dailyFinished: "daily_finished"
        case .dailyShared: "daily_shared"
        case .streakFreezeUsed: "streak_freeze_used"
        case .reminderPermission: "reminder_permission"
        case .adOfferShown: "ad_offer_shown"
        case .adWatched: "ad_watched"
        case .adRewardGranted: "ad_reward_granted"
        case .adFailed: "ad_failed"
        case .adsGroup: "ads_group"
        case .wordLookedUp: "word_looked_up"
        case .reviewStarted: "review_started"
        case .syncEnabled: "sync_enabled"
        case .syncApplied: "sync_applied"
        }
    }

    var parameters: [String: String] {
        switch self {
        case .appLaunched(let isPro): ["is_pro": "\(isPro)"]
        case .gameStarted(let mode): ["mode": "\(mode.storedDuration)"]
        case .gameFinished(let mode, let score, let isRecord, let hintsUsed):
            ["mode": "\(mode.storedDuration)", "score": "\(score)", "is_record": "\(isRecord)", "hints_used": "\(hintsUsed)"]
        case .hintsExhausted(let isPro): ["is_pro": "\(isPro)"]
        case .gameSetup(let setup):
            ["category": setup.analyticsCategory, "difficulty": setup.difficulty.analyticsValue,
             "grid": "\(setup.grid.side)"]
        case .lockedOptionTapped(let option): ["kind": option.kind, "value": option.value]
        case .paywallShown(let source), .purchaseStarted(let source): ["source": source.rawValue]
        case .purchaseFailed(let reason): ["reason": reason]
        case .contentUpdated(let version, let words): ["version": "\(version)", "words": "\(words)"]
        case .leaderboardViewed(let mode, let period, let source):
            ["mode": "\(mode.minutes)", "period": period.rawValue, "source": source]
        case .scoreSubmitted(let mode, let accepted): ["mode": "\(mode.minutes)", "accepted": "\(accepted)"]
        case .dailyStarted(let number, let source, let isArchive):
            ["number": "\(number)", "source": source, "archive": "\(isArchive)"]
        case .dailyFinished(let number, let solved, let seconds, let isOnTime):
            ["number": "\(number)", "solved": "\(solved)", "seconds": "\(seconds)", "on_time": "\(isOnTime)"]
        case .dailyShared(let number), .streakFreezeUsed(let number): ["number": "\(number)"]
        case .reminderPermission(let granted): ["granted": "\(granted)"]
        case .dailyScoreSubmitted(let accepted): ["mode": "daily", "accepted": "\(accepted)"]
        case .adOfferShown(let format, let placement): ["type": format.rawValue, "source": placement.rawValue]
        case .adWatched(let format): ["type": format.rawValue]
        case .adRewardGranted(let placement): ["source": placement.rawValue]
        case .adFailed(let format, let reason): ["type": format.rawValue, "reason": reason]
        case .adsGroup(let holdout): ["holdout": "\(holdout)"]
        case .wordLookedUp(let language): ["lang": language.boardCode]
        case .reviewStarted(let count): ["count": "\(count)"]
        case .syncEnabled(let enabled): ["enabled": "\(enabled)"]
        default: [:]
        }
    }

    /// Typed parameters for Firebase: numbers stay numbers, bools become 0/1 (Firebase convention).
    /// Names are snake_case and ≤ 40 chars; string values are cut to Firebase's 100-char limit.
    var firebaseParameters: [String: AnalyticsValue] {
        switch self {
        case .appLaunched(let isPro), .hintsExhausted(let isPro): ["is_pro": .bool(isPro)]
        case .gameStarted(let mode): ["mode": .int(mode.storedDuration)]
        case .gameFinished(let mode, let score, let isRecord, let hintsUsed):
            ["mode": .int(mode.storedDuration), "score": .int(score), "is_record": .bool(isRecord),
             "hints_used": .int(hintsUsed)]
        case .gameSetup(let setup):
            ["category": Int(setup.analyticsCategory).map { .int($0) } ?? .string(setup.analyticsCategory),
             "difficulty": .string(setup.difficulty.analyticsValue), "grid": .int(setup.grid.side)]
        case .lockedOptionTapped(let option): ["kind": .string(option.kind), "value": .string(option.value)]
        case .paywallShown(let source), .purchaseStarted(let source): ["source": .string(source.rawValue)]
        case .purchaseFailed(let reason): ["reason": .string(String(reason.prefix(100)))]
        case .contentUpdated(let version, let words): ["version": .int(version), "words": .int(words)]
        case .leaderboardViewed(let mode, let period, let source):
            ["mode": .int(mode.minutes), "period": .string(period.rawValue), "source": .string(source)]
        case .scoreSubmitted(let mode, let accepted): ["mode": .int(mode.minutes), "accepted": .bool(accepted)]
        case .dailyStarted(let number, let source, let isArchive):
            ["number": .int(number), "source": .string(source), "archive": .bool(isArchive)]
        case .dailyFinished(let number, let solved, let seconds, let isOnTime):
            ["number": .int(number), "solved": .int(solved), "seconds": .int(seconds), "on_time": .bool(isOnTime)]
        case .dailyShared(let number), .streakFreezeUsed(let number): ["number": .int(number)]
        case .reminderPermission(let granted): ["granted": .bool(granted)]
        case .dailyScoreSubmitted(let accepted): ["mode": .string("daily"), "accepted": .bool(accepted)]
        case .adOfferShown(let format, let placement):
            ["type": .string(format.rawValue), "source": .string(placement.rawValue)]
        case .adWatched(let format): ["type": .string(format.rawValue)]
        case .adRewardGranted(let placement): ["source": .string(placement.rawValue)]
        case .adFailed(let format, let reason): ["type": .string(format.rawValue), "reason": .string(String(reason.prefix(100)))]
        case .adsGroup(let holdout): ["holdout": .bool(holdout)]
        case .wordLookedUp(let language): ["lang": .string(language.boardCode)]
        case .reviewStarted(let count): ["count": .int(count)]
        case .syncEnabled(let enabled): ["enabled": .bool(enabled)]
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

/// A Premium option on Categories & difficulty (`locked_option_tapped`).
enum LockedOption: Equatable, Sendable {
    case difficulty(Complexity)
    case grid(GridSize)
    /// `nil`: the "+N more with Premium" tile.
    case category(Int?)

    var kind: String {
        switch self {
        case .difficulty: "difficulty"
        case .grid: "grid"
        case .category: "category"
        }
    }

    var value: String {
        switch self {
        case .difficulty(let complexity): complexity.analyticsValue
        case .grid(let grid): "\(grid.side)x\(grid.side)"
        case .category(let id): id.map(String.init) ?? "more"
        }
    }

    /// The paywall source this tap opens.
    var paywallSource: PaywallSource {
        switch self {
        case .difficulty: .lockedDifficulty
        case .grid: .lockedGrid
        case .category: .lockedCategory
        }
    }
}

extension Complexity {
    /// Stable analytics value (`easy`, `medium`, `hard`, as in `Content/*.csv`).
    var analyticsValue: String {
        switch self {
        case .easy: "easy"
        case .medium: "medium"
        case .hard: "hard"
        }
    }
}

/// Where the paywall was opened from.
/// Raw values are the `source` parameter of `paywall_shown` / `purchase_started`; never rename them.
enum PaywallSource: String, Identifiable, CaseIterable {
    case settings
    /// New best score on Game over (kept the 1.x raw value).
    case newBest = "best_score"
    /// Upsell card on Game over.
    case gameOver = "game_over"
    case noWordsLeft = "no_words_left"
    /// Out-of-hints sheet (free daily hints used up).
    case outOfHints = "out_of_hints"
    /// Free-word progress milestones.
    case freeWords50 = "free_words_50"
    case freeWords80 = "free_words_80"
    case freeWords100 = "free_words_100"
    /// Tapping a locked (Premium) category or difficulty (Phase 5 hooks).
    case lockedCategory = "locked_category"
    case lockedDifficulty = "locked_difficulty"
    /// Tapping a locked grid size, 4×4 or 6×6 (Phase 5).
    case lockedGrid = "locked_grid"
    /// Soft paywall on the 3rd session.
    case softSession = "soft_session"
    /// Premium entry points on Home / Me.
    case home
    case me
    /// The locked Daily archive row (Phase 7): past puzzles are Premium.
    case dailyArchive = "daily_archive"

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

private extension GameSetup {
    /// The category id, "all", or "multiple" for a mix (the ids would give too many distinct values).
    var analyticsCategory: String {
        guard let first = categoryIds.first else { return "all" }
        return categoryIds.count == 1 ? "\(first)" : "multiple"
    }
}
