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

    /// Chaque page « colonnes » couvre environ quatre heures à partir de l'heure demandée,
    /// pour les quarante chaînes principales. Les favorites absentes de ces pages
    /// sont ajoutées à partir de leur propre grille.
    func dayGrid(favorites: Set<String>, refresh: Bool = false) async throws -> DayGrid {
        let dayStart = ParisTime.calendar.startOfDay(for: .now)
        async let playing = nowPlaying(refresh: refresh)
        let slices = try await withThrowingTaskGroup(of: [Evening].self) { group in
            for hour in [0, 3, 6, 9, 13, 17, 21, 23] {
                group.addTask {
                    let html = try await self.page("/programme-tv/colonnes/?heure=\(hour)", refresh: refresh)
                    let slice = GuideParser.evenings(html)
                    guard !slice.isEmpty else { throw GuideError.unreadable }
                    return slice
                }
            }
            var slices: [[Evening]] = []
            for try await slice in group { slices.append(slice) }
            return slices
        }
        let channels = try await playing.map(\.channel)
        let covered = Set(slices.joined().map(\.channel.slug))
        let missing = channels.filter { favorites.contains($0.slug) && !covered.contains($0.slug) }
        let extras = await withTaskGroup(of: Evening?.self) { group in
            for channel in missing {
                group.addTask {
                    let schedule = try? await self.schedule(channel: channel.slug, day: .today, refresh: refresh)
                    return schedule.map { Evening(channel: channel, broadcasts: $0.broadcasts) }
                }
            }
            var rows: [Evening] = []
            for await row in group { if let row { rows.append(row) } }
            return rows
        }
        return DayGrid.merge(
            slices: slices,
            extras: extras.sorted { $0.channel.name < $1.channel.name },
            order: channels,
            dayStart: dayStart
        )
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
