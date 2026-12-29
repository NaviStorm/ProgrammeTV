import Foundation
import Observation

/// Chaînes favorites et leur ordre, conservés sur l'iPhone.
@MainActor @Observable
final class Favorites {
    private static let key = "favoriteChannels"
    private static let orderKey = "favoriteChannelsOrder"
    private let defaults: UserDefaults
    private(set) var slugs: Set<String>
    /// Vide tant que l'utilisateur n'a rien déplacé : les favoris suivent alors l'ordre du site.
    private var order: [String]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        slugs = Set(defaults.stringArray(forKey: Self.key) ?? [])
        order = defaults.stringArray(forKey: Self.orderKey) ?? []
    }

    func contains(_ channel: Channel) -> Bool { slugs.contains(channel.slug) }

    /// Une chaîne ajoutée après un rangement se place à la fin.
    func toggle(_ channel: Channel) {
        if slugs.remove(channel.slug) != nil {
            order.removeAll { $0 == channel.slug }
        } else {
            slugs.insert(channel.slug)
            if !order.isEmpty { order.append(channel.slug) }
        }
        save()
    }

    /// Garde les favoris de la liste, dans l'ordre choisi.
    func select<Item>(_ items: [Item], channel: (Item) -> Channel) -> [Item] {
        let ranks = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        return items.filter { contains(channel($0)) }.enumerated()
            .sorted { (ranks[channel($0.element).slug] ?? .max, $0.offset) < (ranks[channel($1.element).slug] ?? .max, $1.offset) }
            .map(\.element)
    }

    /// `channels` : les favoris tels qu'ils sont affichés.
    func move(_ channels: [Channel], from source: IndexSet, to destination: Int) {
        var shown = channels.map(\.slug)
        let moved = source.map { shown[$0] }
        let index = destination - source.count { $0 < destination }
        shown.removeAll(where: moved.contains)
        shown.insert(contentsOf: moved, at: index)
        // Un favori absent du site en ce moment garde une place, à la fin.
        order = shown + order.filter { !shown.contains($0) }
        save()
    }

    private func save() {
        defaults.set(slugs.sorted(), forKey: Self.key)
        defaults.set(order, forKey: Self.orderKey)
    }
}
