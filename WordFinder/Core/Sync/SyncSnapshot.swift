import Foundation

// iCloud sync (Phase 9): what is synced and how two devices' copies merge.
//
// Merge rules never lose progress: every rule is a union, a max or a min, so merging is commutative,
// associative and idempotent (two devices that merge each other's copies end up with the same data).
// - Word progress per language: the higher `cycle` wins the found-this-cycle set (a device that found every
//   word and started the list over must not get its old answers back); equal cycles take the union. Best
//   hints per word take the minimum (capped at 2: stars only need 0, 1, 2+). Missed words are the union,
//   minus words found this cycle.
// - Best scores per language and game length: the maximum.
// - Daily results per day: an on-time result beats an archive play, then the earlier finish wins (the first
//   on-time result stays, as on the daily board). Streak freezes: the union.

/// Word progress of one language.
struct WordProgressSnapshot: Hashable, Sendable {
    /// Times the player found every word and the list started over (`GameRepository.resetAnswered`).
    var cycle = 0
    /// Ids found in this cycle (`IsAnswered = 1`).
    var answered: Set<Int> = []
    /// Fewest hints on a solve, per id, capped at `maxHints`.
    var bestHints: [Int: Int] = [:]
    /// Ids missed and not found this cycle (the review list).
    var missed: Set<Int> = []

    static let maxHints = 2

    func merged(with other: WordProgressSnapshot) -> WordProgressSnapshot {
        var result = WordProgressSnapshot()
        result.cycle = max(cycle, other.cycle)
        if cycle == other.cycle {
            result.answered = answered.union(other.answered)
        } else {
            result.answered = cycle > other.cycle ? answered : other.answered
        }
        result.bestHints = bestHints.merging(other.bestHints) { min($0, $1) }
            .mapValues { min(max(0, $0), Self.maxHints) }
        result.missed = missed.union(other.missed).subtracting(result.answered)
        return result
    }

    var isEmpty: Bool { answered.isEmpty && bestHints.isEmpty && missed.isEmpty && cycle == 0 }
}

/// Everything iCloud sync carries.
struct SyncSnapshot: Hashable, Sendable {
    var words: [Language: WordProgressSnapshot] = [:]
    /// Best score per language and stored game length (`GameMode.storedDuration`: minutes, -1 = Zen).
    var scores: [Language: [Int: Int]] = [:]
    /// Daily results by day number (`DailyService.Keys.results`).
    var dailyResults: [Int: DailyResult] = [:]
    /// Days bridged by a streak freeze (`DailyService.Keys.frozen`).
    var frozenDays: Set<Int> = []

    func merged(with other: SyncSnapshot) -> SyncSnapshot {
        var result = SyncSnapshot()
        for language in Language.allCases {
            let mine = words[language] ?? WordProgressSnapshot()
            let theirs = other.words[language] ?? WordProgressSnapshot()
            let merged = mine.merged(with: theirs)
            if !merged.isEmpty { result.words[language] = merged }

            let best = (scores[language] ?? [:]).merging(other.scores[language] ?? [:]) { max($0, $1) }
                .filter { $0.value > 0 }
            if !best.isEmpty { result.scores[language] = best }
        }
        result.dailyResults = dailyResults.merging(other.dailyResults) { Self.preferred($0, $1) }
        result.frozenDays = frozenDays.union(other.frozenDays)
        return result
    }

    /// The result of a day that both devices finished: on time first, then the earlier finish.
    static func preferred(_ a: DailyResult, _ b: DailyResult) -> DailyResult {
        if a.isOnTime != b.isOnTime { return a.isOnTime ? a : b }
        if a.finishedAt != b.finishedAt { return a.finishedAt < b.finishedAt ? a : b }
        // Same moment (the same result already synced): any stable choice.
        return a.solved >= b.solved ? a : b
    }
}

// MARK: - Encoding (NSUbiquitousKeyValueStore: 1 MB, 1,024 keys)

/// Compact encoding for the key-value store: four keys in all. Word sets are bitsets (one bit per id,
/// ≈ 500 bytes for 4,000 ids) and best hints 2 bits per id, both base64 in JSON; about 5 KB per language.
enum SyncCodec {
    /// Stored iCloud key-value keys: never rename them (older app versions read them).
    enum Key {
        static func words(_ language: Language) -> String { "Sync.v1.Words.\(language.rawValue)" }
        static let scores = "Sync.v1.Scores"
        static let daily = "Sync.v1.Daily"
        static var all: [String] { Language.allCases.map(words) + [scores, daily] }
    }

    private struct WordsPayload: Codable {
        var c: Int
        var a: String
        var h: String
        var m: String
    }

    private struct DailyPayload: Codable {
        var r: [String: DailyResult]
        var f: [Int]
    }

    static func encode(_ snapshot: SyncSnapshot) -> [String: Data] {
        var out: [String: Data] = [:]
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        for language in Language.allCases {
            guard let words = snapshot.words[language] else { continue }
            let payload = WordsPayload(c: words.cycle,
                                       a: Bitset.encode(words.answered),
                                       h: HintMap.encode(words.bestHints),
                                       m: Bitset.encode(words.missed))
            out[Key.words(language)] = try? encoder.encode(payload)
        }
        let scores = Dictionary(uniqueKeysWithValues: snapshot.scores.map { language, best in
            (String(language.rawValue), Dictionary(uniqueKeysWithValues: best.map { (String($0.key), $0.value) }))
        })
        if !scores.isEmpty { out[Key.scores] = try? encoder.encode(scores) }
        if !snapshot.dailyResults.isEmpty || !snapshot.frozenDays.isEmpty {
            let payload = DailyPayload(r: Dictionary(uniqueKeysWithValues: snapshot.dailyResults.map { (String($0.key), $0.value) }),
                                       f: snapshot.frozenDays.sorted())
            out[Key.daily] = try? encoder.encode(payload)
        }
        return out
    }

    /// Unreadable or missing keys decode as empty (a newer format is ignored, never applied partly).
    static func decode(_ values: [String: Data]) -> SyncSnapshot {
        var snapshot = SyncSnapshot()
        let decoder = JSONDecoder()
        for language in Language.allCases {
            guard let data = values[Key.words(language)],
                  let payload = try? decoder.decode(WordsPayload.self, from: data) else { continue }
            snapshot.words[language] = WordProgressSnapshot(cycle: max(0, payload.c),
                                                            answered: Bitset.decode(payload.a),
                                                            bestHints: HintMap.decode(payload.h),
                                                            missed: Bitset.decode(payload.m))
        }
        if let data = values[Key.scores],
           let scores = try? decoder.decode([String: [String: Int]].self, from: data) {
            for (languageKey, best) in scores {
                guard let raw = Int(languageKey), let language = Language(rawValue: raw) else { continue }
                snapshot.scores[language] = best.reduce(into: [:]) { map, entry in
                    if let duration = Int(entry.key) { map[duration] = entry.value }
                }
            }
        }
        if let data = values[Key.daily], let payload = try? decoder.decode(DailyPayload.self, from: data) {
            snapshot.dailyResults = payload.r.reduce(into: [:]) { map, entry in
                if let number = Int(entry.key) { map[number] = entry.value }
            }
            snapshot.frozenDays = Set(payload.f)
        }
        return snapshot
    }
}

/// A set of non-negative ids as a bitset (bit `id` set), base64.
enum Bitset {
    static func encode(_ ids: Set<Int>) -> String {
        guard let top = ids.filter({ $0 >= 0 }).max() else { return "" }
        var bytes = [UInt8](repeating: 0, count: top / 8 + 1)
        for id in ids where id >= 0 { bytes[id / 8] |= 1 << UInt8(id % 8) }
        return Data(bytes).base64EncodedString()
    }

    static func decode(_ text: String) -> Set<Int> {
        guard let data = Data(base64Encoded: text) else { return [] }
        var ids = Set<Int>()
        for (index, byte) in data.enumerated() where byte != 0 {
            for bit in 0..<8 where byte & (1 << UInt8(bit)) != 0 { ids.insert(index * 8 + bit) }
        }
        return ids
    }
}

/// Best hints per id, 2 bits each: 0 = no entry, 1 = 0 hints, 2 = 1 hint, 3 = 2 or more. Base64.
enum HintMap {
    static func encode(_ hints: [Int: Int]) -> String {
        let valid = hints.filter { $0.key >= 0 }
        guard let top = valid.keys.max() else { return "" }
        var bytes = [UInt8](repeating: 0, count: top / 4 + 1)
        for (id, value) in valid {
            let code = UInt8(min(max(0, value), WordProgressSnapshot.maxHints) + 1)
            bytes[id / 4] |= code << UInt8((id % 4) * 2)
        }
        return Data(bytes).base64EncodedString()
    }

    static func decode(_ text: String) -> [Int: Int] {
        guard let data = Data(base64Encoded: text) else { return [:] }
        var hints: [Int: Int] = [:]
        for (index, byte) in data.enumerated() where byte != 0 {
            for slot in 0..<4 {
                let code = Int((byte >> UInt8(slot * 2)) & 0b11)
                if code > 0 { hints[index * 4 + slot] = code - 1 }
            }
        }
        return hints
    }
}
