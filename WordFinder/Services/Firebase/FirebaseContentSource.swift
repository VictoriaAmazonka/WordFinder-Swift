import Foundation
#if canImport(FirebaseFirestore) && canImport(FirebaseStorage)
import FirebaseFirestore
import FirebaseStorage
#endif

/// Reads the word-pack manifest from Firestore (`content/manifest`) and packs from Cloud Storage
/// (`content/{lang}/v{N}.json`). Both are public read; clients never write (`firebase/*.rules`).
/// `nil` when Firebase is off, which makes `RemoteContentService` a no-op.
enum FirebaseContentSource {
    static func makeIfAvailable() -> (any RemoteContentSource)? {
        #if canImport(FirebaseFirestore) && canImport(FirebaseStorage)
        guard FirebaseBootstrap.isConfigured else { return nil }
        return LiveSource()
        #else
        return nil
        #endif
    }

    enum SourceError: Error, CustomStringConvertible {
        case missingManifest
        case badManifest(String)

        var description: String {
            switch self {
            case .missingManifest: "content/manifest does not exist"
            case .badManifest(let field): "content/manifest: missing or bad \(field)"
            }
        }
    }

    /// Plain-value parsing of the Firestore document (kept apart for tests).
    nonisolated static func manifest(from data: [String: Any]) throws -> RemoteContentManifest {
        func int(_ key: String, in object: [String: Any]) throws -> Int {
            if let value = object[key] as? Int { return value }
            if let value = object[key] as? NSNumber { return value.intValue }
            throw SourceError.badManifest(key)
        }
        guard let packs = data["packs"] as? [[String: Any]] else { throw SourceError.badManifest("packs") }
        return RemoteContentManifest(
            format: (try? int("format", in: data)) ?? 1,
            version: try int("version", in: data),
            minAppBuild: try int("minAppBuild", in: data),
            packs: try packs.map { pack in
                guard let lang = pack["lang"] as? String, let path = pack["path"] as? String,
                      let sha = pack["sha256"] as? String else { throw SourceError.badManifest("packs[]") }
                return RemoteContentManifest.Pack(lang: lang, path: path, sha256: sha, count: try int("count", in: pack))
            })
    }
}

#if canImport(FirebaseFirestore) && canImport(FirebaseStorage)
private nonisolated struct LiveSource: RemoteContentSource {
    func fetchManifest() async throws -> RemoteContentManifest {
        // From the server only: a cached manifest offline would just repeat what we already applied.
        let snapshot = try await Firestore.firestore().collection("content").document("manifest").getDocument(source: .server)
        guard let data = snapshot.data() else { throw FirebaseContentSource.SourceError.missingManifest }
        return try FirebaseContentSource.manifest(from: data)
    }

    func download(path: String, maxBytes: Int64) async throws -> Data {
        try await Storage.storage().reference(withPath: path).data(maxSize: maxBytes)
    }
}
#endif
