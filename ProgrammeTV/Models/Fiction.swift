import Foundation

enum FictionKind: String, CaseIterable, Identifiable, Sendable {
    case film = "Film"
    case series = "Série"
    case documentary = "Documentaire"
    var id: Self { self }
    var plural: String { rawValue + "s" }

    /// Les chroniques de quelques minutes (« L'éphéméride ») ne sont pas des documentaires.
    func includes(_ broadcast: Broadcast) -> Bool {
        guard broadcast.kind == rawValue else { return false }
        guard self == .documentary, let end = broadcast.end else { return true }
        return end.timeIntervalSince(broadcast.start) >= 15 * 60
    }
}

/// Période montrée par la page Films/Séries.
enum FictionSpan: Hashable, Sendable {
    case now
    case week
    /// Minuit, heure de Paris.
    case day(Date)
}

/// Un film, ou les épisodes d'une même série ou d'un même documentaire diffusés le même jour sur une chaîne.
struct Showing: Identifiable, Hashable, Sendable {
    let channel: Channel
    var broadcasts: [Broadcast]

    var first: Broadcast { broadcasts[0] }
    var id: String { "\(channel.slug) \(first.id)" }

    /// Rassemble les épisodes par chaîne et par titre, dans l'ordre des horaires.
    static func group(_ items: [(channel: Channel, broadcast: Broadcast)]) -> [Showing] {
        var places: [String: Int] = [:]
        var result: [Showing] = []
        for (channel, broadcast) in items.sorted(by: { $0.broadcast.start < $1.broadcast.start }) {
            let key = "\(channel.slug) \(XMLTVGuide.key(broadcast.title))"
            if broadcast.kind != FictionKind.film.rawValue, let place = places[key] {
                if result[place].broadcasts.last?.start != broadcast.start { result[place].broadcasts.append(broadcast) }
            } else {
                places[key] = result.count
                result.append(Showing(channel: channel, broadcasts: [broadcast]))
            }
        }
        return result
    }
}

struct FictionDay: Identifiable, Sendable {
    let date: Date
    let showings: [Showing]
    var id: Date { date }
}
