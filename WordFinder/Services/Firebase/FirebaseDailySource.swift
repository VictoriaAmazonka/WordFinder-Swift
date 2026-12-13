import Foundation
#if canImport(FirebaseFirestore) && canImport(FirebaseAuth) && canImport(FirebaseCore)
import FirebaseAuth
import FirebaseCore
import FirebaseFirestore
#endif

/// Reads published Daily Challenge days, `daily/{n}` in Firestore (Phase 7). Signed-in players may read;
/// nobody writes from the app (`firebase/firestore.rules`); `Tools/wordgen daily` publishes them ahead.
/// `nil` when Firebase is off: the app then always uses the bundled pick.
enum FirebaseDailySource {
    static func makeIfAvailable() -> (any DailySource)? {
        #if canImport(FirebaseFirestore) && canImport(FirebaseAuth) && canImport(FirebaseCore)
        guard FirebaseBootstrap.isConfigured else { return nil }
        return LiveSource()
        #else
        return nil
        #endif
    }
}

#if canImport(FirebaseFirestore) && canImport(FirebaseAuth) && canImport(FirebaseCore)
private nonisolated struct LiveSource: DailySource {
    func fetchDay(_ number: Int) async throws -> DailyDocument? {
        // The rules need a signed-in player; before anonymous sign-in finishes the bundled pick is used.
        guard Auth.auth().currentUser != nil else { return nil }
        let snapshot = try await Firestore.firestore().collection("daily").document(String(number)).getDocument()
        guard let data = snapshot.data() else { return nil }
        return DailyDocument(fields: data)
    }
}
#endif
