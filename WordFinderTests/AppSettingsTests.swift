import Foundation
import Testing
@testable import WordFinder

/// New players' word language follows the app's UI language; a stored choice always wins.
struct AppSettingsTests {
    private func makeDefaults() -> UserDefaults {
        let name = "AppSettingsTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test func absentKeyWithUkrainianUIPicksUkrainian() {
        let defaults = makeDefaults()
        #expect(AppSettings(defaults: defaults, preferredLocalization: "uk").language == .ukrainian)
        #expect(AppSettings(defaults: defaults, preferredLocalization: "uk-UA").language == .ukrainian)
        #expect(defaults.object(forKey: "Language") == nil, "Nothing is written until the player changes it")
    }

    @Test(arguments: ["en", "en-GB", "de", "ru", nil] as [String?])
    func absentKeyWithOtherUIPicksEnglish(_ localization: String?) {
        #expect(AppSettings(defaults: makeDefaults(), preferredLocalization: localization).language == .english)
    }

    @Test func storedEnglishIsKeptOnUkrainianPhone() {
        let defaults = makeDefaults()
        defaults.set(0, forKey: "Language")
        #expect(AppSettings(defaults: defaults, preferredLocalization: "uk").language == .english)
    }

    @Test func storedUkrainianIsKeptOnEnglishPhone() {
        let defaults = makeDefaults()
        defaults.set(1, forKey: "Language")
        #expect(AppSettings(defaults: defaults, preferredLocalization: "en").language == .ukrainian)
    }

    @Test func changingTheLanguageStoresIt() {
        let defaults = makeDefaults()
        let settings = AppSettings(defaults: defaults, preferredLocalization: "uk")
        settings.language = .english
        #expect(defaults.integer(forKey: "Language") == 0)
        #expect(defaults.object(forKey: "Language") != nil)
    }
}
