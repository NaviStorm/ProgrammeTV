import Foundation
import os

/// Ce que l'on sait d'un film ou d'une série, pour retrouver la bonne version sur TMDB.
struct ProgramReference: Hashable, Sendable {
    /// Titre de la grille et titre de la fiche, parfois un peu différents.
    var titles: [String]
    var isSeries: Bool
    var year: Int?
    var directors: [String] = []
    var actors: [String] = []

    init(titles: [String], isSeries: Bool, year: Int? = nil, directors: [String] = [], actors: [String] = []) {
        self.titles = titles
        self.isSeries = isSeries
        self.year = year
        self.directors = directors
        self.actors = actors
    }

    /// `nil` si le programme n'est ni un film ni une série.
    init?(title: String, kind: String?, detail: ProgramDetail?, complement: XMLTVEntry? = nil) {
        let tags = detail?.tags ?? []
        if tags.contains(where: { ["Film", "Téléfilm"].contains($0) }) {
            isSeries = false
        } else if tags.contains("Série") {
            isSeries = true
        } else if kind == "Film" || kind == "Série" {
            isSeries = kind == "Série"
        } else {
            return nil
        }
        titles = [title]
        if let other = detail?.title, other != title { titles.append(other) }
        year = detail?.year ?? complement?.year
        func names(_ role: String) -> [String] {
            (detail?.credits ?? []).filter { $0.role == role }.flatMap { $0.names.components(separatedBy: ", ") }
        }
        directors = names("Réalisation")
        actors = names("Avec")
        if directors.isEmpty { directors = complement?.directors ?? [] }
        if actors.isEmpty { actors = complement?.actors ?? [] }
    }
}

/// Cherche sur TMDB l'image ou l'année d'un programme quand guidetvplus.com et XML TV Fr ne la donnent pas.
/// Dans le doute entre plusieurs versions, ne renvoie rien.
actor PosterFinder {
    typealias Fetch = @Sendable (URLRequest) async throws -> Data

    static let shared = PosterFinder(key: KeychainItem.tmdbKey.read()) { request in
        let (data, response) = try await URLSession.shared.data(for: request)
        if let code = (response as? HTTPURLResponse)?.statusCode, code != 200 { throw GuideError.server(code) }
        return data
    }

    private static let log = Logger(subsystem: "com.tandreuperouges.programmetv", category: "TMDB")
    private var key: String?
    private let fetch: Fetch
    private var results: [ProgramReference: Task<Candidate?, Error>] = [:]

    init(key: String?, fetch: @escaping Fetch) {
        self.key = key
        self.fetch = fetch
    }

    func use(key: String?) {
        self.key = key
        results = [:]
    }

    /// Demande à TMDB si la clé est valable. Lève `GuideError.server(401)` si elle est refusée.
    func check(_ key: String) async throws {
        let _: Validation = try await get("authentication", [:], key: key)
    }

    func image(for reference: ProgramReference) async -> URL? { await match(reference)?.imageURL }

    /// « 2015 » pour un film ou un épisode, « depuis 2017 » pour une série dont l'épisode n'est pas trouvé.
    func year(for reference: ProgramReference, episode: Episode? = nil) async -> String? {
        guard let match = await match(reference) else { return nil }
        guard reference.isSeries else { return match.year.map(String.init) }
        if let season = episode?.season, let number = episode?.episode,
           let details: EpisodeDetails = try? await get("tv/\(match.id)/season/\(season)/episode/\(number)", ["language": "fr-FR"]),
           let year = details.airDate.flatMap({ Int($0.prefix(4)) }) {
            return String(year)
        }
        return match.year.map { "depuis \($0)" }
    }

    private func match(_ reference: ProgramReference) async -> Candidate? {
        guard key != nil else {
            Self.log.notice("Pas de clé TMDB : \(reference.titles[0], privacy: .public) n'est pas cherché")
            return nil
        }
        let task = results[reference] ?? Task { try await search(reference) }
        results[reference] = task
        do {
            return try await task.value
        } catch {
            Self.log.error("TMDB : \(error.localizedDescription, privacy: .public)")
            results[reference] = nil // Nouvel essai au prochain affichage.
            return nil
        }
    }

    // MARK: Recherche

    private func search(_ reference: ProgramReference) async throws -> Candidate? {
        let kind = reference.isSeries ? "tv" : "movie"
        var candidates: [Candidate] = []
        for title in reference.titles where candidates.isEmpty {
            let page: Page = try await get("search/\(kind)", ["query": title, "language": "fr-FR"])
            candidates = page.results.filter { $0.matches(titles: reference.titles) }
        }
        if let year = reference.year {
            candidates.removeAll { candidate in
                guard let release = candidate.year else { return true }
                // La fiche d'une série donne l'année de l'épisode, pas celle du début de la série.
                return reference.isSeries ? release > year : abs(release - year) > 1
            }
        }
        if candidates.count == 1, reference.year != nil { return candidates[0] }

        let isVerifiable = !reference.directors.isEmpty || !reference.actors.isEmpty
        guard isVerifiable else { return candidates.count == 1 ? candidates[0] : nil }

        var agreeing: [(candidate: Candidate, both: Bool)] = []
        for candidate in candidates {
            let credits = reference.isSeries ? "aggregate_credits" : "credits"
            let details: Details = try await get("\(kind)/\(candidate.id)", ["append_to_response": credits, "language": "fr-FR"])
            let sameDirector = details.directors.shares(1, with: reference.directors)
            let sameActors = details.actors.shares(min(2, reference.actors.count), with: reference.actors)
            if sameDirector || sameActors { agreeing.append((candidate, sameDirector && sameActors)) }
        }
        if agreeing.count > 1 { agreeing.removeAll { !$0.both } }
        return agreeing.count == 1 ? agreeing[0].candidate : nil
    }

    private func get<Response: Decodable>(_ path: String, _ query: [String: String], key: String? = nil) async throws -> Response {
        var components = URLComponents(string: "https://api.themoviedb.org/3/\(path)")
        var items = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        let key = key ?? self.key ?? ""
        // Le site propose une clé courte et un jeton long : les deux conviennent.
        let isToken = key.count > 40
        if !isToken { items.append(URLQueryItem(name: "api_key", value: key)) }
        components?.queryItems = items
        guard let url = components?.url else { throw GuideError.unreadable }
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.httpShouldHandleCookies = false
        if isToken { request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(Response.self, from: try await fetch(request))
    }
}

// MARK: Réponses de TMDB

private struct Validation: Decodable {}

private struct EpisodeDetails: Decodable {
    let airDate: String?
}

private struct Page: Decodable {
    let results: [Candidate]
}

private struct Candidate: Decodable, Sendable {
    let id: Int
    let title, originalTitle, name, originalName: String?
    let releaseDate, firstAirDate: String?
    let backdropPath, posterPath: String?

    var year: Int? { (releaseDate ?? firstAirDate).flatMap { Int($0.prefix(4)) } }

    /// L'image en largeur convient mieux aux cartes ; l'affiche sert de secours.
    var imageURL: URL? {
        (backdropPath ?? posterPath).flatMap { URL(string: "https://image.tmdb.org/t/p/w780\($0)") }
    }

    func matches(titles: [String]) -> Bool {
        [title, originalTitle, name, originalName].compactMap { $0 }.shares(1, with: titles)
    }
}

private struct Details: Decodable {
    struct Credits: Decodable {
        let cast: [Person]?
        let crew: [Person]?
    }

    struct Person: Decodable {
        struct Job: Decodable { let job: String? }
        let name: String?
        let job: String?
        let jobs: [Job]?
    }

    let credits, aggregateCredits: Credits?
    let createdBy: [Person]?

    var actors: [String] { ((credits ?? aggregateCredits)?.cast ?? []).compactMap(\.name) }

    var directors: [String] {
        let crew = (credits ?? aggregateCredits)?.crew ?? []
        let directing = crew.filter { $0.job == "Director" || $0.jobs?.contains { $0.job == "Director" } == true }
        return (directing + (createdBy ?? [])).compactMap(\.name)
    }
}

private extension [String] {
    /// Compare sans tenir compte des accents, des majuscules ni de la ponctuation.
    func shares(_ count: Int, with others: [String]) -> Bool {
        func keys(_ names: [String]) -> Set<String> {
            Set(names.map {
                $0.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR"))
                    .filter { $0.isLetter || $0.isNumber }
            }.filter { !$0.isEmpty })
        }
        return count > 0 && keys(self).intersection(keys(others)).count >= count
    }
}
