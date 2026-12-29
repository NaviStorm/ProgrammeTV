import Foundation

/// Garde les grilles du jour déjà lues, pour qu'une chaîne qui revient à l'écran s'affiche aussitôt.
@MainActor
final class ScheduleStore {
    typealias Fetch = @Sendable (String, Bool) async throws -> ChannelSchedule

    static let shared = ScheduleStore(fetch: download)

    private struct Entry {
        let date: Date
        let revision: Int
        let schedule: ChannelSchedule
    }

    private let fetch: Fetch
    private let lifetime: TimeInterval = 30 * 60
    private var entries: [String: Entry] = [:]
    private var running: [String: Task<ChannelSchedule, Error>] = [:]
    private var revision = 0
    private var refreshes = false

    init(fetch: @escaping Fetch) { self.fetch = fetch }

    /// Réponse immédiate, même un peu ancienne, mais jamais celle de la veille.
    func known(_ slug: String, now: Date = .now) -> ChannelSchedule? {
        guard let entry = entries[slug], ParisTime.calendar.isDate(entry.date, inSameDayAs: now) else { return nil }
        return entry.schedule
    }

    func schedule(_ slug: String, now: Date = .now) async throws -> ChannelSchedule {
        if let entry = entries[slug], entry.revision == revision, now.timeIntervalSince(entry.date) < lifetime,
           let schedule = known(slug, now: now) { return schedule }
        let current = revision
        let id = "\(current) \(slug)"
        let task = running[id] ?? Task { [fetch, refreshes] in try await fetch(slug, refreshes) }
        running[id] = task
        defer { running[id] = nil }
        let schedule = try await task.value
        if (entries[slug]?.revision ?? 0) <= current { entries[slug] = Entry(date: now, revision: current, schedule: schedule) }
        return schedule
    }

    /// Les grilles restent affichées, puis sont relues. `refresh` les redemande aussi au site.
    func invalidate(refresh: Bool = false) {
        revision += 1
        refreshes = refresh
    }

    private nonisolated static func download(_ slug: String, refresh: Bool) async throws -> ChannelSchedule {
        try await GuideService.shared.schedule(channel: slug, day: .today, refresh: refresh)
    }
}
