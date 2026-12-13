import Foundation

/// Strings for the Me screen added in Phase 9 (iCloud sync; keys prefixed `Me.`).
/// The older Me strings live in `L10n+Shell.swift` (`Shell.Me.*`).
extension L10n {
    /// English default keeps the UI readable until the key is merged into the catalog.
    private static func me(_ key: StaticString, _ english: String) -> String {
        String(localized: key, defaultValue: String.LocalizationValue(english))
    }

    static var meSyncNoAccount: String {
        me("Me.Sync.NoAccount", "Sign in to iCloud in Settings to sync between your devices.")
    }
}
