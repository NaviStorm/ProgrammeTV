import ImageIO
import UIKit

/// Garde les images prêtes à dessiner, pour qu'une ligne qui revient à l'écran les montre aussitôt.
@MainActor
final class ImageStore {
    static let shared = ImageStore()

    /// Plus grand côté, en pixels.
    enum Size: Int { case thumbnail = 480, full = 1400 }

    /// Un même programme garde sa clé quand le fichier XML TV Fr vient compléter la grille.
    struct Key: Hashable {
        let imageURL: URL?
        let slug: String?
        let title: String
    }

    typealias Fetch = @Sendable (URL) async throws -> Data

    private let fetch: Fetch
    private let images = NSCache<NSString, UIImage>()
    private var found: [Key: URL] = [:]
    private var missing: Set<Key> = []
    private var downloads: [String: Task<UIImage?, Error>] = [:]

    init(fetch: @escaping Fetch = ImageStore.download) {
        self.fetch = fetch
        images.totalCostLimit = 150_000_000
    }

    // MARK: Programmes

    /// Réponse immédiate, sans réseau.
    func cached(_ request: ImageRequest, size: Size) -> UIImage? {
        for url in [found[request.key], request.imageURL, request.complement?.imageURL] {
            if let url, let image = cached(url, size: size) { return image }
        }
        return nil
    }

    /// Vrai si une recherche complète n'a rien donné.
    func isMissing(_ request: ImageRequest) -> Bool { missing.contains(request.key) }

    /// Cherche dans la grille, dans le fichier XML TV Fr, dans la fiche du site, puis sur TMDB.
    /// Passe à la source suivante si l'image manque ou si son adresse ne marche plus.
    func image(for request: ImageRequest, size: Size) async -> UIImage? {
        let key = request.key
        do {
            var tried: Set<URL> = []
            func attempt(_ url: URL?) async throws -> UIImage? {
                guard let url, tried.insert(url).inserted, let image = try await image(url, size: size) else { return nil }
                found[key] = url
                missing.remove(key)
                return image
            }
            if let image = try await attempt(found[key]) { return image }
            if let image = try await attempt(request.imageURL) { return image }
            if let image = try await attempt(request.complement?.imageURL) { return image }
            let detail = await GuideService.shared.programDetail(slug: request.slug)
            if let image = try await attempt(detail?.imageURL) { return image }
            if let reference = ProgramReference(title: request.title, kind: request.kind, detail: detail, complement: request.complement),
               let image = try await attempt(await PosterFinder.shared.image(for: reference)) { return image }
            missing.insert(key)
        } catch {
            // Une coupure du réseau ne dit rien de l'adresse : nouvel essai au prochain affichage.
        }
        return nil
    }

    // MARK: Adresses

    func cached(_ url: URL, size: Size) -> UIImage? { images.object(forKey: Self.name(url, size)) }

    /// `nil` si l'adresse ne mène pas à une image. Lève une erreur si le réseau a manqué.
    func image(_ url: URL, size: Size) async throws -> UIImage? {
        if let image = cached(url, size: size) { return image }
        let name = Self.name(url, size)
        // Le téléchargement continue si la ligne quitte l'écran : l'image servira à son retour.
        let task = downloads[name as String] ?? Task.detached(priority: .userInitiated) { [fetch] in
            Self.decode(try await fetch(url), size: size)
        }
        downloads[name as String] = task
        defer { downloads[name as String] = nil }
        let image = try await task.value
        if let image {
            images.setObject(image, forKey: name, cost: Int(image.size.width * image.size.height * 4))
        }
        return image
    }

    private static func name(_ url: URL, _ size: Size) -> NSString { "\(size.rawValue) \(url.absoluteString)" as NSString }

    /// Réduit et décode l'image hors du fil principal, qui reste libre pour le défilement.
    private nonisolated static func decode(_ data: Data, size: Size) -> UIImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: size.rawValue,
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: image)
    }

    /// Données vides si le serveur n'a pas l'image.
    private nonisolated static func download(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url, cachePolicy: .returnCacheDataElseLoad, timeoutInterval: 20)
        request.httpShouldHandleCookies = false
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let code = (response as? HTTPURLResponse)?.statusCode ?? 200
            if code == 429 || code >= 500 { throw URLError(.badServerResponse) }
            return code == 200 ? data : Data()
        } catch let error as URLError where [.unsupportedURL, .badURL, .cannotFindHost, .appTransportSecurityRequiresSecureConnection].contains(error.code) {
            return Data()
        }
    }
}

extension ImageRequest {
    var key: ImageStore.Key { ImageStore.Key(imageURL: imageURL, slug: slug, title: title) }
}
