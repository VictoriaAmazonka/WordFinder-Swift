#if DEBUG
import Foundation

extension GameRepository {
    /// `-wfWords demo`: fills My words in both languages for screenshots (DEBUG only, simulator database):
    /// 142 found (96 without hints), 11 missed, with the mockup's words (linguist, chameleon, glacier) on top.
    func applyDebugWords(now: Date = Date()) {
        for language in Language.allCases {
            let table = "GameWords\(language.tableSuffix)"
            let featured = language == .english ? ["linguist", "chameleon", "glacier"] : ["лінгвіст", "хамелеон", "льодовик"]
            var ids: [Int] = []
            for word in featured {
                if let id = try? database.scalarInt("SELECT Id FROM \(table) WHERE Word = ? AND IsRetired = 0", [.text(word)]) {
                    ids.append(id)
                }
            }
            let rest = (try? database.query("SELECT Id FROM \(table) WHERE IsRetired = 0 AND length(Word) <= 9 ORDER BY Id LIMIT 200") { $0.int(0) }) ?? []
            ids += rest.filter { !ids.contains($0) }.prefix(153 - ids.count)
            // ids[0] newest. Missed: glacier + 10 more; hints: 96 clean, the rest 1–2 hints.
            for (index, id) in ids.enumerated() {
                let seen = now.addingTimeInterval(-Double(index) * 600)
                let missed = index == 2 || (index > 2 && index % 14 == 0 && index < 150)
                if missed {
                    recordOutcome(wordId: id, solved: false, hintsUsed: 0, language: language, now: seen)
                    _ = try? database.execute("UPDATE \(table) SET IsPlayed = 1, IsAnswered = 0 WHERE Id = ?", [.int(id)])
                } else {
                    let hints = index == 0 ? 0 : index == 1 ? 1 : (index % 3 == 0 ? index % 2 + 1 : 0)
                    recordOutcome(wordId: id, solved: true, hintsUsed: hints, language: language, now: seen)
                    _ = try? database.execute("UPDATE \(table) SET IsPlayed = 1, IsAnswered = 1 WHERE Id = ?", [.int(id)])
                }
            }
        }
    }
}
#endif
