import Foundation
import Observation

/// Chaînes favorites, conservées sur l'iPhone.
@MainActor @Observable
final class Favorites {
    private static let key = "favoriteChannels"
    private let defaults: UserDefaults
    private(set) var slugs: Set<String>

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        slugs = Set(defaults.stringArray(forKey: Self.key) ?? [])
    }

    func contains(_ channel: Channel) -> Bool { slugs.contains(channel.slug) }

    func toggle(_ channel: Channel) {
        if slugs.remove(channel.slug) == nil { slugs.insert(channel.slug) }
        defaults.set(slugs.sorted(), forKey: Self.key)
    }
}
