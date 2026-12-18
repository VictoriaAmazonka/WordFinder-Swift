import Foundation
import Testing
@testable import WordFinder

/// Records every event it receives.
final class SpyAnalytics: AnalyticsService {
    private(set) var events: [AnalyticsEvent] = []
    func track(_ event: AnalyticsEvent) { events.append(event) }
}

@MainActor
struct AnalyticsTests {
    @Test func gameFinishedSendsNumbersAndBoolsAsInts() {
        let event = AnalyticsEvent.gameFinished(mode: .timed(minutes: 5), score: 12, isRecord: true, hintsUsed: 4)
        #expect(event.firebaseParameters == ["mode": .int(5), "score": .int(12), "is_record": .int(1), "hints_used": .int(4)])
        #expect(event.firebaseParameters["score"]?.firebaseValue as? NSNumber == 12)
    }

    @Test func freeplayModeIsMinusOne() {
        #expect(AnalyticsEvent.gameStarted(mode: .freeplay).firebaseParameters == ["mode": .int(-1)])
    }

    @Test func isProBecomesZeroOrOne() {
        #expect(AnalyticsEvent.appLaunched(isPro: false).firebaseParameters == ["is_pro": .int(0)])
        #expect(AnalyticsEvent.hintsExhausted(isPro: true).firebaseParameters == ["is_pro": .int(1)])
    }

    @Test func paywallSourceIsAString() {
        let event = AnalyticsEvent.paywallShown(source: .newBest)
        #expect(event.firebaseParameters == ["source": .string("best_score")])
        #expect(event.firebaseParameters["source"]?.firebaseValue as? String == "best_score")
    }

    @Test func paywallSourceRawValuesAreStable() {
        // Raw values are the `source` parameter in Analytics: never rename them.
        let expected: [PaywallSource: String] = [
            .settings: "settings", .newBest: "best_score", .gameOver: "game_over", .noWordsLeft: "no_words_left",
            .outOfHints: "out_of_hints", .freeWords50: "free_words_50", .freeWords80: "free_words_80",
            .freeWords100: "free_words_100", .lockedCategory: "locked_category",
            .lockedDifficulty: "locked_difficulty", .lockedGrid: "locked_grid", .softSession: "soft_session", .home: "home", .me: "me", .dailyArchive: "daily_archive",
        ]
        #expect(Set(PaywallSource.allCases) == Set(expected.keys))
        for source in PaywallSource.allCases {
            #expect(source.rawValue == expected[source])
            #expect(AnalyticsEvent.paywallShown(source: source).firebaseParameters == ["source": .string(source.rawValue)])
            #expect(AnalyticsEvent.purchaseStarted(source: source).parameters == ["source": source.rawValue])
        }
    }

    @Test func purchaseFailedReasonIsTruncatedTo100Chars() {
        let event = AnalyticsEvent.purchaseFailed(reason: String(repeating: "x", count: 250))
        guard case .string(let reason)? = event.firebaseParameters["reason"] else {
            Issue.record("reason missing"); return
        }
        #expect(reason.count == 100)
    }

    @Test func eventsWithoutPayloadHaveNoParameters() {
        #expect(AnalyticsEvent.purchaseSucceeded.firebaseParameters.isEmpty)
        #expect(AnalyticsEvent.legacyDataImported.firebaseParameters.isEmpty)
    }

    @Test func parameterNamesMatchTheLogParameters() {
        let events: [AnalyticsEvent] = [
            .appLaunched(isPro: true), .gameStarted(mode: .timed(minutes: 2)),
            .gameFinished(mode: .freeplay, score: 3, isRecord: false, hintsUsed: 0), .hintsExhausted(isPro: false),
            .paywallShown(source: .settings), .purchaseStarted(source: .gameOver), .purchaseFailed(reason: "x"),
        ]
        for event in events {
            #expect(Set(event.firebaseParameters.keys) == Set(event.parameters.keys))
        }
    }

    @Test func namesFollowFirebaseRules() {
        let events: [AnalyticsEvent] = [
            .appLaunched(isPro: true), .legacyDataImported, .gameStarted(mode: .freeplay),
            .gameFinished(mode: .freeplay, score: 0, isRecord: false, hintsUsed: 0), .hintsExhausted(isPro: true),
            .freeWordsExhausted, .paywallShown(source: .settings), .purchaseStarted(source: .settings),
            .purchaseSucceeded, .purchasePending, .purchaseCancelled, .purchaseFailed(reason: ""),
            .restoreStarted, .restoreSucceeded, .restoreFoundNothing, .entitlementRevoked,
            .contentUpdated(version: 3, words: 150),
        ]
        let valid = /^[a-z][a-z0-9_]*$/
        for event in events {
            #expect(event.name.count <= 40)
            #expect(event.name.wholeMatch(of: valid) != nil)
            for key in event.firebaseParameters.keys {
                #expect(key.count <= 40 && key.wholeMatch(of: valid) != nil)
            }
        }
    }

    @Test func revealedIsProDrivesUserProperty() {
        #expect(AnalyticsEvent.appLaunched(isPro: true).revealedIsPro == true)
        #expect(AnalyticsEvent.purchaseSucceeded.revealedIsPro == true)
        #expect(AnalyticsEvent.entitlementRevoked.revealedIsPro == false)
        #expect(AnalyticsEvent.gameStarted(mode: .freeplay).revealedIsPro == nil)
    }

    @Test func compositeForwardsEveryEventToEveryService() {
        let first = SpyAnalytics(), second = SpyAnalytics()
        let composite = CompositeAnalytics([first, second])
        composite.track(.purchaseSucceeded)
        composite.track(.paywallShown(source: .gameOver))
        let expected: [AnalyticsEvent] = [.purchaseSucceeded, .paywallShown(source: .gameOver)]
        #expect(first.events == expected)
        #expect(second.events == expected)
    }

    @Test func firebaseServiceIsANoOpWithoutConfiguration() {
        // No GoogleService-Info.plist in the test host, so this must not crash or configure.
        #expect(!FirebaseBootstrap.hasConfigFile || FirebaseBootstrap.isConfigured)
        FirebaseAnalyticsService().track(.appLaunched(isPro: false))
    }
}
