import Foundation
import Observation
import Security

/// Clé TMDB de l'utilisateur, saisie dans les réglages et gardée dans le trousseau de l'iPhone.
@MainActor @Observable
final class TMDBAccount {
    enum KeyError: LocalizedError {
        case refused, unreachable, notSaved

        var errorDescription: String? {
            switch self {
            case .refused: "TMDB a refusé cette clé. Vérifiez qu'elle est complète."
            case .unreachable: "TMDB ne répond pas. Vérifiez la connexion, puis réessayez."
            case .notSaved: "La clé n'a pas pu être enregistrée sur cet iPhone."
            }
        }
    }

    private(set) var hasKey: Bool
    /// Change avec la clé, pour relancer la recherche des images manquantes.
    private(set) var revision = 0
    private let finder: PosterFinder
    private let store: KeychainItem

    init(finder: PosterFinder = .shared, store: KeychainItem = .tmdbKey) {
        self.finder = finder
        self.store = store
        hasKey = store.read() != nil
    }

    /// N'enregistre la clé que si TMDB l'accepte.
    func save(_ text: String) async throws(KeyError) {
        let key = text.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try await finder.check(key)
        } catch GuideError.server(401) {
            throw .refused
        } catch {
            throw .unreachable
        }
        guard store.write(key) else { throw .notSaved }
        await finder.use(key: key)
        hasKey = true
        revision += 1
    }

    func removeKey() async {
        store.delete()
        await finder.use(key: nil)
        hasKey = false
        revision += 1
    }
}

/// Un secret du trousseau, qui reste sur cet appareil.
struct KeychainItem: Sendable {
    static let tmdbKey = KeychainItem(service: "com.tandreuperouges.programmetv.tmdb")

    let service: String

    private var query: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: "key"]
    }

    func read() -> String? {
        var result: CFTypeRef?
        let search = query.merging([kSecReturnData: true, kSecMatchLimit: kSecMatchLimitOne]) { $1 }
        guard SecItemCopyMatching(search as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    @discardableResult
    func write(_ value: String) -> Bool {
        delete()
        let item = query.merging([
            kSecValueData: Data(value.utf8),
            kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]) { $1 }
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    func delete() {
        SecItemDelete(query as CFDictionary)
    }
}
