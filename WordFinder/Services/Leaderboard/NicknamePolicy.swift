import Foundation

/// Nickname rules (Phase 6), the same as `functions/src/nickname.ts`: 3–16 characters (Latin or Cyrillic
/// letters, digits, space, `_ - . '` and ’), at least two letters, and not on the EN/UK profanity lists
/// (`Resources/Profanity.json`, a copy of `functions/data/profanity.json`). The app checks before saving;
/// the functions check again before a nickname reaches a public board.
nonisolated struct NicknamePolicy: Sendable {
    enum Problem: Equatable, Sendable {
        case tooShort, tooLong, characters, letters, profane
    }

    static let minLength = 3
    static let maxLength = 16

    private let containsLatin: [String]
    private let containsCyrillic: [String]
    private let exactLatin: Set<String>
    private let exactCyrillic: Set<String>
    let handles: Handles

    struct Handles: Decodable, Sendable {
        let adjectives: [String]
        let nouns: [String]
        let namesEn: [String]
        let namesUk: [String]

        static let empty = Handles(adjectives: [], nouns: [], namesEn: [], namesUk: [])
    }

    private struct ProfanityList: Decodable {
        struct Words: Decodable {
            let en: [String]
            let uk: [String]
        }
        let contains: Words
        let exact: Words
    }

    /// Loaded once from the app bundle.
    static let standard = NicknamePolicy(bundle: .main)

    init(bundle: Bundle) {
        func load<T: Decodable>(_ name: String, as type: T.Type) -> T? {
            guard let url = bundle.url(forResource: name, withExtension: "json"),
                  let data = try? Data(contentsOf: url) else { return nil }
            return try? JSONDecoder().decode(type, from: data)
        }
        let list = load("Profanity", as: ProfanityList.self)
            ?? ProfanityList(contains: .init(en: [], uk: []), exact: .init(en: [], uk: []))
        self.init(contains: (list.contains.en, list.contains.uk), exact: (list.exact.en, list.exact.uk),
                  handles: load("Handles", as: Handles.self) ?? .empty)
    }

    init(contains: (en: [String], uk: [String]), exact: (en: [String], uk: [String]), handles: Handles) {
        containsLatin = contains.en.map { Self.latinKey($0) }
        containsCyrillic = contains.uk.map { Self.cyrillicKey($0) }
        exactLatin = Set(exact.en.map { Self.latinKey($0) })
        exactCyrillic = Set(exact.uk.map { Self.cyrillicKey($0) })
        self.handles = handles
    }

    /// Trims, collapses inner spaces and composes accents (what is saved).
    static func clean(_ raw: String) -> String {
        raw.precomposedStringWithCanonicalMapping
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    /// The first problem with an already cleaned nickname, or `nil` when it can be saved.
    func problem(_ nickname: String) -> Problem? {
        let length = nickname.count
        if length < Self.minLength { return .tooShort }
        if length > Self.maxLength { return .tooLong }
        guard nickname.unicodeScalars.allSatisfy(Self.isAllowed), nickname == Self.clean(nickname) else { return .characters }
        if nickname.unicodeScalars.filter(Self.isLetter).count < 2 { return .letters }
        if isProfane(nickname) { return .profane }
        return nil
    }

    func isProfane(_ nickname: String) -> Bool {
        let latin = Self.latinKey(nickname)
        let cyrillic = Self.cyrillicKey(nickname)
        if containsLatin.contains(where: { !$0.isEmpty && latin.contains($0) }) { return true }
        if containsCyrillic.contains(where: { !$0.isEmpty && cyrillic.contains($0) }) { return true }
        for token in Self.tokens(nickname) {
            if exactLatin.contains(Self.latinKey(token)) || exactCyrillic.contains(Self.cyrillicKey(token)) { return true }
        }
        return false
    }

    /// Ready-made handles to pick from: two "Adjective+Noun+number" and one first name + number.
    func suggestions(count: Int = 3, ukrainianNames: Bool, using rng: inout some RandomNumberGenerator) -> [String] {
        guard !handles.adjectives.isEmpty, !handles.nouns.isEmpty else { return [] }
        var result: [String] = []
        let names = ukrainianNames ? handles.namesUk : handles.namesEn
        var attempts = 0
        while result.count < count, attempts < 50 {
            attempts += 1
            let number = Int.random(in: 10...99, using: &rng)
            let candidate = if result.count == count - 1, let name = names.randomElement(using: &rng) {
                "\(name)\(number)"
            } else {
                "\(handles.adjectives.randomElement(using: &rng)!)\(handles.nouns.randomElement(using: &rng)!)\(number)"
            }
            if problem(candidate) == nil, !result.contains(candidate) { result.append(candidate) }
        }
        return result
    }

    // MARK: - Normalizing (mirrors nickname.ts)

    private static let leet: [Character: Character] = ["0": "o", "1": "i", "3": "e", "4": "a", "5": "s", "7": "t",
                                                       "@": "a", "$": "s", "!": "i"]
    /// Cyrillic letters that look Latin → Latin.
    private static let toLatin: [Character: Character] = [
        "а": "a", "в": "b", "е": "e", "є": "e", "к": "k", "м": "m", "н": "h", "о": "o", "р": "p", "с": "c",
        "т": "t", "у": "y", "х": "x", "і": "i", "ї": "i",
    ]
    /// Latin letters that look Cyrillic → Cyrillic, and vowel variants folded together.
    private static let toCyrillic: [Character: Character] = [
        "a": "а", "b": "в", "c": "с", "e": "е", "h": "н", "i": "и", "k": "к", "m": "м", "o": "о", "p": "р",
        "t": "т", "x": "х", "y": "у", "і": "и", "ї": "и", "й": "и", "ы": "и", "є": "е", "э": "е", "ё": "е",
        "ґ": "г", "ъ": "ь",
    ]

    private static func key(_ text: String, _ table: [Character: Character]) -> String {
        var out = ""
        var last: Character?
        for character in text.lowercased() {
            let mapped = table[leet[character] ?? character] ?? leet[character] ?? character
            guard mapped.unicodeScalars.allSatisfy({ ("a"..."z").contains($0) || (0x0400...0x04FF).contains($0.value) })
            else { continue }
            if mapped != last { out.append(mapped) }
            last = mapped
        }
        return out
    }

    static func latinKey(_ text: String) -> String { key(text, toLatin) }
    static func cyrillicKey(_ text: String) -> String { key(text, toCyrillic) }

    /// Words of a name: split at non-letters and camelCase humps ("QuietAss42" → Quiet, Ass).
    static func tokens(_ nickname: String) -> [String] {
        var words: [String] = []
        var current = ""
        var previousIsLower = false
        for character in nickname {
            guard character.unicodeScalars.allSatisfy(isLetter) else {
                if !current.isEmpty { words.append(current) }
                current = ""
                previousIsLower = false
                continue
            }
            if character.isUppercase, previousIsLower, !current.isEmpty {
                words.append(current)
                current = ""
            }
            current.append(character)
            previousIsLower = character.isLowercase
        }
        if !current.isEmpty { words.append(current) }
        return words
    }

    private static func isLetter(_ scalar: Unicode.Scalar) -> Bool {
        ("A"..."Z").contains(scalar) || ("a"..."z").contains(scalar) || (0x0400...0x04FF).contains(scalar.value)
    }

    private static func isAllowed(_ scalar: Unicode.Scalar) -> Bool {
        isLetter(scalar) || ("0"..."9").contains(scalar) || " _.'-\u{2019}".unicodeScalars.contains(scalar)
    }
}
