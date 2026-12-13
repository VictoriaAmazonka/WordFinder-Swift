import Foundation

/// Strings for My words (Phase 9, learning mode) and the review game (keys prefixed `Words.`).
extension L10n {
    /// English default keeps the UI readable until the key is merged into the catalog.
    private static func words(_ key: StaticString, _ english: String) -> String {
        String(localized: key, defaultValue: String.LocalizationValue(english))
    }
    private static func words(_ key: StaticString, _ english: String, _ args: CVarArg...) -> String {
        String(format: String(localized: key, defaultValue: String.LocalizationValue(english)), locale: .current, arguments: args)
    }

    // MARK: Counts

    static var wordsFound: String { words("Words.Found", "found") }
    static var wordsNoHints: String { words("Words.NoHints", "no hints") }
    static var wordsToReview: String { words("Words.ToReview", "to review") }

    // MARK: Review

    static func wordsReviewMissed(_ count: Int) -> String {
        switch pluralForm(count) {
        case .one: words("Words.Review.One", "Review %d missed word", count)
        case .few: words("Words.Review.Few", "Review %d missed words", count)
        case .many: words("Words.Review.Many", "Review %d missed words", count)
        }
    }
    static var wordsReviewNote: String { words("Words.Review.Note", "They come back sooner than the rest") }
    /// Mode name of a review game (Game header, Game over).
    static var wordsReviewMode: String { words("Words.Review.Mode", "Review") }

    // MARK: List

    static var wordsSearch: String { words("Words.Search", "Search your words") }
    static var wordsMissed: String { words("Words.Missed", "Missed") }
    /// A word found before 2.5, when hints per word were not kept.
    static var wordsFoundLabel: String { words("Words.FoundLabel", "Found") }
    static func wordsHints(_ count: Int) -> String {
        switch pluralForm(count) {
        case .one: words("Words.Hints.One", "%d hint", count)
        case .few: words("Words.Hints.Few", "%d hints", count)
        case .many: words("Words.Hints.Many", "%d hints", count)
        }
    }
    static func wordsStars(_ count: Int) -> String {
        switch pluralForm(count) {
        case .one: words("Words.Stars.One", "%d star", count)
        case .few: words("Words.Stars.Few", "%d stars", count)
        case .many: words("Words.Stars.Many", "%d stars", count)
        }
    }
    static var wordsLookUp: String { words("Words.LookUp", "Look it up") }
    /// "UA · лінгвіст": the other language's short code and the translation.
    static func wordsTranslation(code: String, _ word: String) -> String {
        words("Words.Translation", "%1$@ · %2$@", code, word)
    }
    static func wordsTranslationLabel(_ word: String) -> String { words("Words.TranslationLabel", "Translation: %@", word) }
    static var wordsLanguage: String { words("Words.Language", "Word language") }
    static var wordsCodeEnglish: String { words("Words.Code.En", "EN") }
    static var wordsCodeUkrainian: String { words("Words.Code.Uk", "UA") }

    // MARK: Empty states

    static var wordsEmptyTitle: String { words("Words.Empty.Title", "No words yet") }
    static var wordsEmptyText: String {
        words("Words.Empty.Text", "Words you find or miss show up here, with their clues and translations.")
    }
    static var wordsEmptyPlay: String { words("Words.Empty.Play", "Play a game") }
    static func wordsNoMatches(_ query: String) -> String { words("Words.NoMatches", "No words match “%@”", query) }
}
