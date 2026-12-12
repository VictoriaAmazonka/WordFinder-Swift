import Foundation

/// "Founder" = bought Premium before the Swift 2.x app was released. Shown on Me as "Premium · Founder".
///
/// Detection (either one marks the player as a founder, persisted in `IsFounder`; never cleared):
/// 1. **Upgrade from 1.x (MAUI)**: on the first launch of a build with this code, the legacy `IsPro`
///    key was already `true` before `StoreService` ever ran. `Founder.LegacyChecked` marks that the
///    check happened, so a later 2.x purchase (which sets `IsPro`) never counts as legacy.
/// 2. **Reinstall / new device**: a verified Premium transaction whose `originalPurchaseDate` is before
///    `StoreService.founderCutoff`.
///
/// Existing keys (`IsPro`) are only read here, never renamed or rewritten.
struct FounderStatus {
    enum Key {
        static let isFounder = "IsFounder"
        static let legacyChecked = "Founder.LegacyChecked"
        /// MAUI / StoreService Premium cache (read only).
        static let legacyIsPro = "IsPro"
    }

    let defaults: UserDefaults

    var isFounder: Bool { defaults.bool(forKey: Key.isFounder) }

    /// Run once per launch *before* `StoreService` reads or writes `IsPro`. Only the very first run
    /// looks at `IsPro`; later runs do nothing. Returns the founder state.
    @discardableResult
    func checkLegacyUpgrade() -> Bool {
        if !defaults.bool(forKey: Key.legacyChecked) {
            defaults.set(true, forKey: Key.legacyChecked)
            if defaults.bool(forKey: Key.legacyIsPro) { markFounder() }
        }
        return isFounder
    }

    /// Records a verified Premium transaction. Returns the founder state.
    @discardableResult
    func recordPurchase(originalPurchaseDate: Date, cutoff: Date) -> Bool {
        if Self.isFounderPurchase(originalPurchaseDate: originalPurchaseDate, cutoff: cutoff) { markFounder() }
        return isFounder
    }

    static func isFounderPurchase(originalPurchaseDate: Date, cutoff: Date) -> Bool {
        originalPurchaseDate < cutoff
    }

    private func markFounder() {
        defaults.set(true, forKey: Key.isFounder)
    }
}
