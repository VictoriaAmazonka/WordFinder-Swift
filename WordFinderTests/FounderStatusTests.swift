import Foundation
import Testing
@testable import WordFinder

@MainActor
struct FounderStatusTests {
    private func makeDefaults() -> UserDefaults {
        UserDefaults(suiteName: "FounderStatusTests.\(UUID().uuidString)")!
    }

    private let cutoff = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func legacyIsProUpgradeIsFounder() {
        let defaults = makeDefaults()
        defaults.set(true, forKey: "IsPro") // written by the MAUI 1.x app
        let status = FounderStatus(defaults: defaults)
        #expect(status.checkLegacyUpgrade())
        #expect(defaults.bool(forKey: "IsFounder"))
        #expect(defaults.bool(forKey: "IsPro")) // legacy key untouched
    }

    @Test func purchaseAfterFirstTwoXLaunchIsNotLegacyFounder() {
        let defaults = makeDefaults()
        let status = FounderStatus(defaults: defaults)
        #expect(!status.checkLegacyUpgrade()) // fresh 2.x install: no IsPro yet
        defaults.set(true, forKey: "IsPro") // bought in 2.x
        #expect(!status.checkLegacyUpgrade()) // the legacy check ran only once
        #expect(!status.isFounder)
    }

    @Test func freeLegacyPlayerIsNotFounder() {
        let defaults = makeDefaults()
        defaults.set(false, forKey: "IsPro")
        #expect(!FounderStatus(defaults: defaults).checkLegacyUpgrade())
    }

    @Test func purchaseBeforeCutoffIsFounder() {
        let defaults = makeDefaults()
        let status = FounderStatus(defaults: defaults)
        status.checkLegacyUpgrade()
        #expect(status.recordPurchase(originalPurchaseDate: cutoff.addingTimeInterval(-1), cutoff: cutoff))
        #expect(status.isFounder)
    }

    @Test func purchaseOnOrAfterCutoffIsNotFounder() {
        let defaults = makeDefaults()
        let status = FounderStatus(defaults: defaults)
        #expect(!status.recordPurchase(originalPurchaseDate: cutoff, cutoff: cutoff))
        #expect(!status.recordPurchase(originalPurchaseDate: cutoff.addingTimeInterval(86_400), cutoff: cutoff))
        #expect(!status.isFounder)
    }

    @Test func founderIsNeverCleared() {
        let defaults = makeDefaults()
        let status = FounderStatus(defaults: defaults)
        status.recordPurchase(originalPurchaseDate: cutoff.addingTimeInterval(-1), cutoff: cutoff)
        #expect(status.recordPurchase(originalPurchaseDate: cutoff.addingTimeInterval(1), cutoff: cutoff))
    }
}
