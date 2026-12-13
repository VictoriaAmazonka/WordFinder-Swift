import Foundation
#if canImport(FirebaseFirestore) && canImport(FirebaseAuth) && canImport(FirebaseCore)
import FirebaseAuth
import FirebaseCore
import FirebaseFirestore
#endif
#if canImport(FirebaseAppCheck)
import FirebaseAppCheck
#endif

/// Global rating on Firebase (Phase 6).
/// - Reads: `leaderboards/{boardId}` (seeds hidden?) and its `entries`, top 50 by score, plus `count()` queries
///   for the board size and the player's rank. Signed-in players may read; nobody may write (`firestore.rules`).
/// - Nickname: the player's own `players/{uid}` doc (the only client write the rules allow).
/// - `submitScore` / `deletePlayerData`: callable functions over HTTPS with the Firebase ID token and an App Check
///   token (the callable protocol: POST `{"data": …}`), so the app needs no extra Firebase package.
/// `nil` when Firebase is off.
enum FirebaseLeaderboardSource {
    /// Same region as `functions/src/index.ts`.
    nonisolated static let functionsRegion = "europe-west1"

    static func makeIfAvailable() -> (any LeaderboardSource)? {
        #if canImport(FirebaseFirestore) && canImport(FirebaseAuth) && canImport(FirebaseCore)
        guard FirebaseBootstrap.isConfigured, let projectID = FirebaseApp.app()?.options.projectID else { return nil }
        return LiveSource(projectID: projectID)
        #else
        return nil
        #endif
    }

    /// Ranks for rows sorted by score (descending): ties share the rank of the first row with that score.
    nonisolated static func rows(_ sorted: [(id: String, nickname: String, score: Int)]) -> [LeaderboardRow] {
        var rows: [LeaderboardRow] = []
        for (index, entry) in sorted.enumerated() {
            let rank = if let previous = rows.last, previous.score == entry.score { previous.rank } else { index + 1 }
            rows.append(LeaderboardRow(id: entry.id, nickname: entry.nickname, score: entry.score, rank: rank))
        }
        return rows
    }

    /// Ranks for a daily board, sorted by score (descending) then time (ascending): rows share a rank only
    /// when both are equal.
    nonisolated static func dailyRows(_ sorted: [(id: String, nickname: String, score: Int, timeMs: Int)]) -> [LeaderboardRow] {
        var rows: [LeaderboardRow] = []
        for (index, entry) in sorted.enumerated() {
            let rank = if let previous = rows.last, previous.score == entry.score, previous.timeMs == entry.timeMs {
                previous.rank
            } else {
                index + 1
            }
            rows.append(LeaderboardRow(id: entry.id, nickname: entry.nickname, score: entry.score, rank: rank,
                                       timeMs: entry.timeMs))
        }
        return rows
    }

    /// The daily standing from `submitScore`'s answer (`standings[0]` with `period: "daily"`).
    nonisolated static func dailyStanding(from result: Any) -> LeaderboardStanding? {
        guard let list = (result as? [String: Any])?["standings"] as? [[String: Any]],
              let item = list.first(where: { ($0["period"] as? String) == "daily" }) ?? list.first,
              let score = (item["score"] as? NSNumber)?.intValue, let rank = (item["rank"] as? NSNumber)?.intValue,
              let total = (item["total"] as? NSNumber)?.intValue else { return nil }
        return LeaderboardStanding(score: score, rank: rank, total: total, timeMs: (item["timeMs"] as? NSNumber)?.intValue)
    }

    /// Parses a callable response: `{"result": …}` or `{"error": {"status", "message"}}`.
    nonisolated static func callableResult(_ data: Data, statusCode: Int) throws -> Any {
        let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        if let error = object?["error"] as? [String: Any] {
            let status = error["status"] as? String ?? "UNKNOWN"
            let message = error["message"] as? String ?? ""
            switch status {
            case "UNAUTHENTICATED": throw LeaderboardError.notSignedIn
            case "INVALID_ARGUMENT", "FAILED_PRECONDITION", "RESOURCE_EXHAUSTED", "PERMISSION_DENIED":
                throw LeaderboardError.refused(message)
            default: throw LeaderboardError.failed("\(status) \(message)")
            }
        }
        guard (200..<300).contains(statusCode), let result = object?["result"] else {
            throw LeaderboardError.failed("HTTP \(statusCode)")
        }
        return result
    }

    nonisolated static func standings(from result: Any) -> [BoardStanding] {
        guard let list = (result as? [String: Any])?["standings"] as? [[String: Any]] else { return [] }
        return list.compactMap { item in
            guard let periodRaw = item["period"] as? String, let period = LeaderboardPeriod(rawValue: periodRaw),
                  let score = (item["score"] as? NSNumber)?.intValue, let rank = (item["rank"] as? NSNumber)?.intValue,
                  let total = (item["total"] as? NSNumber)?.intValue else { return nil }
            return BoardStanding(period: period, standing: LeaderboardStanding(score: score, rank: rank, total: total),
                                 improved: item["improved"] as? Bool ?? false)
        }
    }
}

#if canImport(FirebaseFirestore) && canImport(FirebaseAuth) && canImport(FirebaseCore)
private nonisolated struct LiveSource: LeaderboardSource {
    let projectID: String

    private var db: Firestore { Firestore.firestore() }

    private func uid() throws -> String {
        guard let uid = Auth.auth().currentUser?.uid else { throw LeaderboardError.notSignedIn }
        return uid
    }

    func fetchPage(boardId: String, limit: Int) async throws -> LeaderboardPage {
        let uid = try uid()
        let boardRef = db.collection("leaderboards").document(boardId)
        let board = try await boardRef.getDocument(source: .server)
        var entries: Query = boardRef.collection("entries")
        if board.data()?["seedsHidden"] as? Bool == true {
            entries = entries.whereField("isSeed", isEqualTo: false)
        }
        // Sequential on purpose: Firestore snapshots are not Sendable, so no `async let` across them.
        let top = try await entries.order(by: "score", descending: true).limit(to: limit).getDocuments(source: .server)
        let rows = FirebaseLeaderboardSource.rows(top.documents.map { doc in
            (id: doc.documentID, nickname: doc.data()["nickname"] as? String ?? "",
             score: (doc.data()["score"] as? NSNumber)?.intValue ?? 0)
        })
        let size = try await entries.count.getAggregation(source: .server).count.intValue
        let mine = try await boardRef.collection("entries").document(uid).getDocument(source: .server)
        var me: LeaderboardStanding?
        if let score = (mine.data()?["score"] as? NSNumber)?.intValue {
            let above = try await entries.whereField("score", isGreaterThan: score).count.getAggregation(source: .server)
            me = LeaderboardStanding(score: score, rank: above.count.intValue + 1, total: size)
        }
        return LeaderboardPage(rows: rows, total: size, me: me)
    }

    func fetchDailyPage(number: Int, limit: Int) async throws -> LeaderboardPage {
        let uid = try uid()
        let boardRef = db.collection("leaderboards").document(LeaderboardBoard.dailyId(number))
        let board = try await boardRef.getDocument(source: .server)
        var entries: Query = boardRef.collection("entries")
        if board.data()?["seedsHidden"] as? Bool == true {
            entries = entries.whereField("isSeed", isEqualTo: false)
        }
        let top = try await entries.order(by: "score", descending: true).order(by: "timeMs")
            .limit(to: limit).getDocuments(source: .server)
        let rows = FirebaseLeaderboardSource.dailyRows(top.documents.map { doc in
            (id: doc.documentID, nickname: doc.data()["nickname"] as? String ?? "",
             score: (doc.data()["score"] as? NSNumber)?.intValue ?? 0,
             timeMs: (doc.data()["timeMs"] as? NSNumber)?.intValue ?? 0)
        })
        let size = try await entries.count.getAggregation(source: .server).count.intValue
        let mine = try await boardRef.collection("entries").document(uid).getDocument(source: .server)
        var me: LeaderboardStanding?
        if let score = (mine.data()?["score"] as? NSNumber)?.intValue,
           let timeMs = (mine.data()?["timeMs"] as? NSNumber)?.intValue {
            // Rank = 1 + more words + same words in less time (composite indexes in firestore.indexes.json).
            let more = try await entries.whereField("score", isGreaterThan: score).count.getAggregation(source: .server)
            let faster = try await entries.whereField("score", isEqualTo: score).whereField("timeMs", isLessThan: timeMs)
                .count.getAggregation(source: .server)
            me = LeaderboardStanding(score: score, rank: more.count.intValue + faster.count.intValue + 1, total: size,
                                     timeMs: timeMs)
        }
        return LeaderboardPage(rows: rows, total: size, me: me)
    }

    func submitDaily(_ submission: DailySubmission) async throws -> LeaderboardStanding {
        let result = try await call("submitScore", data: submission.payload)
        guard let standing = FirebaseLeaderboardSource.dailyStanding(from: result) else {
            throw LeaderboardError.failed("submitScore: no daily standing")
        }
        return standing
    }

    func fetchNickname() async throws -> String? {
        let snapshot = try await db.collection("players").document(try uid()).getDocument(source: .server)
        return snapshot.data()?["nickname"] as? String
    }

    func saveNickname(_ nickname: String) async throws {
        let ref = db.collection("players").document(try uid())
        // Rules: create needs createdAt = server time; an update may change the nickname only.
        if try await ref.getDocument(source: .server).exists {
            try await ref.updateData(["nickname": nickname])
        } else {
            try await ref.setData(["nickname": nickname, "createdAt": FieldValue.serverTimestamp()])
        }
    }

    func submit(_ submission: ScoreSubmission) async throws -> [BoardStanding] {
        FirebaseLeaderboardSource.standings(from: try await call("submitScore", data: submission.payload))
    }

    func deleteMyData() async throws {
        _ = try await call("deletePlayerData", data: [:])
    }

    /// The callable protocol by hand: POST `{"data": …}` with `Authorization` and `X-Firebase-AppCheck`.
    private func call(_ name: String, data: [String: Any]) async throws -> Any {
        guard let user = Auth.auth().currentUser else { throw LeaderboardError.notSignedIn }
        let idToken = try await user.getIDToken()
        let url = URL(string: "https://\(FirebaseLeaderboardSource.functionsRegion)-\(projectID).cloudfunctions.net/\(name)")!
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
        #if canImport(FirebaseAppCheck)
        if let token = try? await AppCheck.appCheck().token(forcingRefresh: false).token {
            request.setValue(token, forHTTPHeaderField: "X-Firebase-AppCheck")
        }
        #endif
        request.httpBody = try JSONSerialization.data(withJSONObject: ["data": data])
        let (body, response) = try await URLSession.shared.data(for: request)
        return try FirebaseLeaderboardSource.callableResult(body, statusCode: (response as? HTTPURLResponse)?.statusCode ?? 0)
    }
}
#endif
