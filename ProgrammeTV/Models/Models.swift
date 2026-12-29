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

struct ChannelSchedule: Sendable {
    let broadcasts: [Broadcast]
    let upcomingEvenings: [UpcomingEvening]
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
    let tags: [String]
    let summary: String?
    let credits: [Credit]
    let airings: [Airing]
}

/// Toutes les chaînes sur une journée, de minuit à 3 h le lendemain.
struct DayGrid: Sendable {
    static let duration: TimeInterval = 27 * 3600

    let dayStart: Date
    let rows: [Evening]

    /// Réunit les tranches horaires publiées par le site. Un programme présent
    /// dans deux tranches n'est gardé qu'une fois, et finit quand le suivant commence.
    static func merge(slices: [[Evening]], extras: [Evening], order: [Channel], dayStart: Date) -> DayGrid {
        var byChannel: [String: [Date: Broadcast]] = [:]
        var found: [String: Channel] = [:]
        for evening in slices.joined() {
            found[evening.channel.slug] = evening.channel
            for broadcast in evening.broadcasts {
                let known = byChannel[evening.channel.slug, default: [:]][broadcast.start]
                if known == nil || known?.imageURL == nil {
                    byChannel[evening.channel.slug, default: [:]][broadcast.start] = broadcast
                }
            }
        }
        let end = dayStart.addingTimeInterval(duration)
        func row(_ channel: Channel) -> Evening? {
            guard let known = byChannel[channel.slug] else { return nil }
            var broadcasts = known.values.sorted { $0.start < $1.start }
            for index in broadcasts.indices {
                broadcasts[index].end = index + 1 < broadcasts.count ? broadcasts[index + 1].start : max(end, broadcasts[index].start)
            }
            return Evening(channel: channel, broadcasts: broadcasts)
        }
        let ordered = Set(order.map(\.slug))
        let others = found.values.filter { !ordered.contains($0.slug) }.sorted { $0.name < $1.name }
        return DayGrid(dayStart: dayStart, rows: (order + others).compactMap(row) + extras)
    }
}
