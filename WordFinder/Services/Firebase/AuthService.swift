import Foundation
import Observation
import os
#if canImport(FirebaseAuth)
import FirebaseAuth
#endif

/// Anonymous Firebase sign-in. `uid` identifies the player for remote content (Phase 4)
/// and leaderboards (Phase 6). Errors are logged, never thrown; no-op without Firebase.
@Observable
@MainActor
final class AuthService {
    private(set) var uid: String?
    @ObservationIgnored private var isSigningIn = false
    @ObservationIgnored private let log = Logger(subsystem: "com.seniuk.wordfinder", category: "auth")

    func signInAnonymouslyIfNeeded() async {
        guard uid == nil, !isSigningIn else { return }
        guard FirebaseBootstrap.isConfigured else {
            log.info("Firebase off; skipping anonymous sign-in")
            return
        }
        #if canImport(FirebaseAuth)
        if let user = Auth.auth().currentUser {
            uid = user.uid
            return
        }
        isSigningIn = true
        defer { isSigningIn = false }
        do {
            uid = try await Self.signInAnonymously()
            log.info("Signed in anonymously")
        } catch {
            log.error("Anonymous sign-in failed: \(String(describing: error), privacy: .public)")
        }
        #endif
    }

    #if canImport(FirebaseAuth)
    /// Returns only the uid so no non-Sendable Firebase type crosses an isolation boundary.
    private nonisolated static func signInAnonymously() async throws -> String {
        try await Auth.auth().signInAnonymously().user.uid
    }
    #endif
}
