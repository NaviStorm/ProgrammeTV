import Foundation

enum GuideError: LocalizedError {
    case server(Int)
    case unreadable

    var errorDescription: String? {
        switch self {
        case .server(429): "guidetvplus.com reçoit trop de demandes. Réessayez dans une minute."
        case .server(let code): "guidetvplus.com a répondu par une erreur (\(code))."
        case .unreadable: "La page de guidetvplus.com n'a pas pu être lue. Sa présentation a peut-être changé."
        }
    }
}

/// Télécharge les pages du site et les garde cinq minutes en mémoire,
/// pour rester léger envers guidetvplus.com.
actor GuideService {
    static let shared = GuideService()

    enum Day: String, CaseIterable, Identifiable, Sendable {
        case today, tomorrow
        var id: Self { self }
    }

    private struct Entry {
        let date: Date
        let html: String
    }

    private let session: URLSession
    private let lifetime: TimeInterval = 5 * 60
    private var cache: [String: Entry] = [:]
    /// Images trouvées dans les fiches, une seule demande par programme.
    private var images: [String: Task<URL?, Error>] = [:]

    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 20
        session = URLSession(configuration: configuration)
    }

    func nowPlaying(refresh: Bool = false) async throws -> [NowPlaying] {
        let result = GuideParser.nowPlaying(try await page("/programme-tv/", refresh: refresh))
        guard !result.isEmpty else { throw GuideError.unreadable }
        return result
    }

    func evenings(refresh: Bool = false) async throws -> [Evening] {
        let result = GuideParser.evenings(try await page("/programme-tv/colonnes/?heure=21", refresh: refresh))
        guard !result.isEmpty else { throw GuideError.unreadable }
        return result
    }

    /// Une grille vide est normale : le site n'a pas les programmes de toutes les chaînes.
    func schedule(channel slug: String, day: Day, refresh: Bool = false) async throws -> ChannelSchedule {
        let suffix = day == .tomorrow ? "demain/" : ""
        return GuideParser.schedule(try await page("/programme-tv/\(slug)/\(suffix)", refresh: refresh))
    }

    func program(slug: String) async throws -> ProgramDetail {
        guard let detail = GuideParser.program(try await page("/programmes/\(slug)/", refresh: false)) else {
            throw GuideError.unreadable
        }
        return detail
    }

    /// Image de la fiche, pour les chaînes dont la grille n'en donne pas (RTL9, par exemple).
    func programImage(slug: String) async -> URL? {
        let task = images[slug] ?? Task { try await program(slug: slug).imageURL }
        images[slug] = task
        do {
            return try await task.value
        } catch {
            images[slug] = nil // Nouvel essai au prochain affichage.
            return nil
        }
    }

    private func page(_ path: String, refresh: Bool) async throws -> String {
        if !refresh, let entry = cache[path], Date.now.timeIntervalSince(entry.date) < lifetime {
            return entry.html
        }
        guard let url = URL(string: path, relativeTo: GuideParser.baseURL) else { throw GuideError.unreadable }
        let (data, response) = try await session.data(from: url)
        if let code = (response as? HTTPURLResponse)?.statusCode, code != 200 { throw GuideError.server(code) }
        let html = String(decoding: data, as: UTF8.self)
        cache = cache.filter { Date.now.timeIntervalSince($0.value.date) < lifetime }
        cache[path] = Entry(date: .now, html: html)
        return html
    }
}
