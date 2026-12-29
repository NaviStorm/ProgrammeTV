import Foundation

struct Channel: Identifiable, Hashable, Sendable {
    /// Identifiant dans les adresses du site, par exemple « france-2 ».
    let slug: String
    let name: String
    let number: Int?
    let logoURL: URL?

    var id: String { slug }
}

struct Broadcast: Identifiable, Hashable, Sendable {
    let title: String
    var subtitle: String?
    var category: String?
    var summary: String?
    let start: Date
    var end: Date?
    var imageURL: URL?
    /// Identifiant de la fiche du programme, quand le site en publie une.
    var programSlug: String?
    /// Le même programme dans le fichier XML TV Fr.
    var complement: XMLTVEntry?

    var id: String { "\(start.timeIntervalSince1970)-\(title)" }

    func isLive(at date: Date) -> Bool {
        guard let end else { return false }
        return start <= date && date < end
    }

    func progress(at date: Date) -> Double? {
        guard let end, end > start, isLive(at: date) else { return nil }
        return date.timeIntervalSince(start) / end.timeIntervalSince(start)
    }
}

/// Ce qu'une chaîne diffuse en ce moment, et ce qui suit.
struct NowPlaying: Identifiable, Hashable, Sendable {
    let channel: Channel
    let current: Broadcast?
    let nextTitle: String?
    let nextStart: Date?

    var id: String { channel.id }
}

/// La soirée d'une chaîne : tous ses programmes et le programme principal.
struct Evening: Identifiable, Hashable, Sendable {
    let channel: Channel
    let broadcasts: [Broadcast]

    var id: String { channel.id }

    /// Le plus long programme commençant entre 20 h 30 et 22 h 15, pour écarter
    /// la météo et les programmes courts. À défaut, le premier de la liste.
    var main: Broadcast? {
        let candidates = broadcasts.filter {
            let minutes = ParisTime.minutesOfDay($0.start)
            return (20 * 60 + 30...22 * 60 + 15).contains(minutes)
        }
        return candidates.max { duration($0) < duration($1) } ?? broadcasts.first
    }

    private func duration(_ broadcast: Broadcast) -> TimeInterval {
        broadcast.end.map { $0.timeIntervalSince(broadcast.start) } ?? 0
    }
}

struct UpcomingEvening: Identifiable, Hashable, Sendable {
    let when: String
    let title: String
    let programSlug: String?

    var id: String { when + title }
}

struct ChannelSchedule: Equatable, Sendable {
    let broadcasts: [Broadcast]
    let upcomingEvenings: [UpcomingEvening]
}

/// Une journée de la grille d'une chaîne.
struct GuideDay: Identifiable, Sendable {
    /// Minuit, heure de Paris.
    let date: Date
    let broadcasts: [Broadcast]

    var id: Date { date }

    /// Les programmes de la soirée, sans la météo ni les programmes courts.
    var evening: [Broadcast] {
        broadcasts.filter { broadcast in
            ParisTime.minutesOfDay(broadcast.start) >= 20 * 60 + 30
                && (broadcast.end.map { $0.timeIntervalSince(broadcast.start) >= 20 * 60 } ?? true)
        }
    }
}

extension Broadcast {
    /// Programme connu seulement par le fichier XML TV Fr.
    init(_ entry: XMLTVEntry, programSlug: String?) {
        self.init(
            title: entry.title,
            subtitle: entry.number.map { [entry.subtitle, "(\($0))"].compactMap { $0 }.joined(separator: " ") } ?? entry.subtitle,
            category: entry.category, summary: entry.summary, start: entry.start, end: entry.end,
            programSlug: programSlug, complement: entry
        )
    }
}

struct ProgramDetail: Sendable {
    struct Credit: Hashable, Sendable {
        let role: String
        let names: String
    }

    struct Airing: Hashable, Sendable {
        let when: String
        let details: String
    }

    let title: String
    var imageURL: URL?
    let tags: [String]
    let summary: String?
    let credits: [Credit]
    let airings: [Airing]
}

extension ProgramDetail {
    /// Année lue dans « 📅 2015 ».
    var year: Int? {
        tags.lazy.compactMap { Int($0.filter(\.isNumber)) }.first { (1880...2100).contains($0) }
    }
}
