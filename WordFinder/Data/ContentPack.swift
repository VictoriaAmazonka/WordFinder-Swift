import CryptoKit
import Foundation

// Remote word packs (Phase 4). Format, written by `Tools/wordgen publish` (see Docs/Firebase.md):
// - Firestore doc `content/manifest`: `{format, version, minAppBuild, publishedAt, packs: [{lang, path, sha256, count, bytes}]}`.
// - Storage `content/{lang}/v{N}.json`: a FULL pack, every row of `Content/{lang}.csv` (retired rows included)
//   plus the categories and that language's spelling corrections. Applying it upserts by `Id`, like the
//   bundled `ContentSync`, so it is idempotent and a device that missed versions catches up in one download.

extension Language {
    /// Code used by `Content/`, pack paths and the manifest (`en`, `uk`).
    nonisolated var contentCode: String {
        switch self {
        case .english: "en"
        case .ukrainian: "uk"
        }
    }

    nonisolated init?(contentCode: String) {
        guard let language = Language.allCases.first(where: { $0.contentCode == contentCode }) else { return nil }
        self = language
    }
}

/// Firestore `content/manifest`.
nonisolated struct RemoteContentManifest: Codable, Sendable, Equatable {
    struct Pack: Codable, Sendable, Equatable {
        let lang: String
        let path: String
        let sha256: String
        let count: Int
    }

    var format: Int = ContentPack.supportedFormat
    let version: Int
    let minAppBuild: Int
    let packs: [Pack]
}

/// One language's full pack (`content/{lang}/v{N}.json`). Keys are the CSV column names.
nonisolated struct ContentPack: Decodable, Sendable {
    static let supportedFormat = 1
    /// Packs are about 0.7–0.8 MB today; anything far bigger is a publishing mistake.
    static let maxBytes: Int64 = 10 * 1024 * 1024

    struct Category: Decodable, Sendable {
        let id: Int
        let nameEn: String
        let nameUk: String
        let isFree: Int
    }

    struct Correction: Decodable, Sendable {
        let id: Int
        let oldWord: String
        let newWord: String
    }

    struct Word: Decodable, Sendable {
        let id: Int
        let word: String
        let clue: String
        let easierClue: String
        let translation: String
        let category: Int
        let complexity: String
        let isPro: Int
        let isDaily: Int
        let addedIn: Int
        let retired: String
    }

    let format: Int
    let lang: String
    let version: Int
    let categories: [Category]
    let corrections: [Correction]
    let words: [Word]

    enum PackError: Error, Equatable, CustomStringConvertible {
        case checksumMismatch(lang: String)
        case unsupportedFormat(Int)
        case mismatch(String)
        case invalid(String)

        var description: String {
            switch self {
            case .checksumMismatch(let lang): "pack \(lang): SHA-256 does not match the manifest"
            case .unsupportedFormat(let format): "pack format \(format) is not supported"
            case .mismatch(let detail): "pack does not match the manifest: \(detail)"
            case .invalid(let detail): "invalid pack: \(detail)"
            }
        }
    }

    nonisolated static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// Verifies the bytes against the manifest entry, then decodes and validates them.
    nonisolated static func decode(_ data: Data, expected entry: RemoteContentManifest.Pack, version: Int) throws -> ContentPack {
        guard sha256Hex(data) == entry.sha256.lowercased() else { throw PackError.checksumMismatch(lang: entry.lang) }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let pack = try decoder.decode(ContentPack.self, from: data)
        guard pack.format == supportedFormat else { throw PackError.unsupportedFormat(pack.format) }
        guard pack.lang == entry.lang else { throw PackError.mismatch("lang \(pack.lang) ≠ \(entry.lang)") }
        guard pack.version == version else { throw PackError.mismatch("version \(pack.version) ≠ \(version)") }
        try pack.validate(expectedLiveCount: entry.count)
        return pack
    }

    var language: Language? { Language(contentCode: lang) }

    /// Same rules the app relies on: known language, ids in the allowed ranges, known categories and complexity.
    /// (`wordgen check` runs the full content checks before publishing.)
    nonisolated func validate(expectedLiveCount: Int) throws {
        guard language != nil else { throw PackError.invalid("unknown language \(lang)") }
        guard !words.isEmpty, !categories.isEmpty else { throw PackError.invalid("empty pack") }
        let categoryIds = Set(categories.map(\.id))
        guard categoryIds.count == categories.count else { throw PackError.invalid("duplicate category id") }
        var ids = Set<Int>()
        for word in words {
            guard word.id >= 1, !(684...1000).contains(word.id) else { throw PackError.invalid("id \(word.id) is not allowed") }
            guard ids.insert(word.id).inserted else { throw PackError.invalid("duplicate id \(word.id)") }
            guard categoryIds.contains(word.category) else { throw PackError.invalid("id \(word.id): unknown category") }
            guard ContentPack.complexity(word.complexity) != nil else { throw PackError.invalid("id \(word.id): bad complexity") }
            guard !word.word.trimmingCharacters(in: .whitespaces).isEmpty,
                  !word.clue.trimmingCharacters(in: .whitespaces).isEmpty else { throw PackError.invalid("id \(word.id): empty word or clue") }
        }
        let live = words.count(where: { $0.retired.isEmpty })
        guard live == expectedLiveCount else { throw PackError.mismatch("\(live) live words, manifest says \(expectedLiveCount)") }
    }

    /// `Complexity` raw value for a CSV complexity name.
    nonisolated static func complexity(_ value: String) -> Int? {
        switch value {
        case "easy": 0
        case "medium": 1
        case "hard": 2
        default: nil
        }
    }
}

/// Writes packs into the working database. Upserts by `Id` and never touches `IsPlayed`/`IsAnswered`;
/// nothing is deleted (a word leaves the game through `retired`). Categories are upserted, never removed.
enum ContentPackApplier {
    /// Live words each pack added (ids the database did not have), per language.
    typealias Added = [Language: Int]

    /// Applies all packs in one transaction: either every pack lands or none does.
    @discardableResult
    static func apply(_ packs: [ContentPack], to db: SQLiteDatabase) throws -> Added {
        var added: Added = [:]
        try db.transaction {
            for pack in packs {
                guard let language = pack.language else { throw ContentPack.PackError.invalid("unknown language \(pack.lang)") }
                added[language, default: 0] += try apply(pack, language: language, db: db)
            }
        }
        return added
    }

    private static func apply(_ pack: ContentPack, language: Language, db: SQLiteDatabase) throws -> Int {
        let categories = "GameWordCategories\(language.tableSuffix)"
        let words = "GameWords\(language.tableSuffix)"

        // Ids are stable: an existing id may only change to a listed spelling fix of the same word.
        let existing = Dictionary(try db.query("SELECT Id, Word FROM \(words)") { ($0.int(0), $0.string(1)) },
                                  uniquingKeysWith: { first, _ in first })
        let allowed = Set(pack.corrections.map { "\($0.id)|\($0.newWord.lowercased())" })
        for word in pack.words {
            if let current = existing[word.id], current.lowercased() != word.word.lowercased(),
               !allowed.contains("\(word.id)|\(word.word.lowercased())") {
                throw ContentPack.PackError.invalid("id \(word.id) would change from '\(current)' to '\(word.word)'")
            }
        }

        for category in pack.categories {
            let name = language == .english ? category.nameEn : category.nameUk
            try db.execute("""
                INSERT INTO \(categories) (Id, Name, IsFree) VALUES (?, ?, ?)
                ON CONFLICT (Id) DO UPDATE SET Name = excluded.Name, IsFree = excluded.IsFree
                """, [.int(category.id), .text(name), .int(category.isFree == 1 ? 1 : 0)])
        }

        var added = 0
        for word in pack.words {
            let isRetired = !word.retired.isEmpty
            if existing[word.id] == nil, !isRetired { added += 1 }
            try db.execute("""
                INSERT INTO \(words)
                    (Id, Word, Description, IsPlayed, IsAnswered, IsPro, CategoryId, Complexity,
                     EasierClue, Translation, AddedInVersion, IsDaily, IsRetired)
                VALUES (?, ?, ?, 0, 0, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT (Id) DO UPDATE SET
                    Word = excluded.Word, Description = excluded.Description, IsPro = excluded.IsPro,
                    CategoryId = excluded.CategoryId, Complexity = excluded.Complexity,
                    EasierClue = excluded.EasierClue, Translation = excluded.Translation,
                    AddedInVersion = excluded.AddedInVersion, IsDaily = excluded.IsDaily,
                    IsRetired = excluded.IsRetired
                """, [
                    .int(word.id), .text(word.word), .text(word.clue), .int(word.isPro), .int(word.category),
                    .int(ContentPack.complexity(word.complexity) ?? 0),
                    word.easierClue.isEmpty ? .null : .text(word.easierClue),
                    word.translation.isEmpty ? .null : .text(word.translation),
                    .int(word.addedIn), .int(word.isDaily), .int(isRetired ? 1 : 0),
                ])
        }
        return added
    }
}

/// Verified packs kept on disk (`Library/RemoteContent/{lang}.json`), so that an app update whose bundled
/// words are older than the last remote pack can put the remote content back after `ContentSync`.
nonisolated struct ContentPackCache: Sendable {
    let folder: URL

    static var standard: ContentPackCache {
        let library = (try? FileManager.default.url(for: .libraryDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            ?? FileManager.default.temporaryDirectory
        return ContentPackCache(folder: library.appendingPathComponent("RemoteContent", isDirectory: true))
    }

    func save(_ data: Data, lang: String) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var url = folder.appendingPathComponent("\(lang).json")
        try data.write(to: url, options: .atomic)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true  // re-downloadable
        try? url.setResourceValues(values)
    }

    /// Cached packs that are newer than `version`, decoded (they were verified before they were saved).
    func packs(newerThan version: Int) -> [ContentPack] {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return Language.allCases.compactMap { language in
            let url = folder.appendingPathComponent("\(language.contentCode).json")
            guard let data = try? Data(contentsOf: url),
                  let pack = try? decoder.decode(ContentPack.self, from: data),
                  pack.version > version, pack.format == ContentPack.supportedFormat else { return nil }
            return pack
        }
    }
}

/// Content version of the bundled `Words.db` (`Resources/ContentVersion.json`, written by `wordgen build`).
enum BundledContent {
    nonisolated static func version(bundle: Bundle = .main) -> Int {
        guard let url = bundle.url(forResource: "ContentVersion", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let version = object["version"] as? Int else { return 0 }
        return version
    }
}
