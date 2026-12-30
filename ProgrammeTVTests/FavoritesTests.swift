import Foundation
import Testing
@testable import ProgrammeTV

@MainActor
struct FavoritesTests {
    private let channels = ["tf1", "france-2", "arte", "rtl9"].map { Channel(slug: $0, name: $0, number: nil, logoURL: nil) }

    @Test func keepsTheChosenOrder() throws {
        let suite = "tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        // Favoris d'une version précédente, enregistrés sans ordre.
        defaults.set(["arte", "france-2", "tf1"], forKey: "favoriteChannels")
        let favorites = Favorites(defaults: defaults)
        func shown(_ favorites: Favorites) -> [String] { favorites.select(channels) { $0 }.map(\.slug) }
        #expect(shown(favorites) == ["tf1", "france-2", "arte"])

        favorites.move(favorites.select(channels) { $0 }, from: [2], to: 0)
        #expect(shown(favorites) == ["arte", "tf1", "france-2"])
        favorites.move(favorites.select(channels) { $0 }, from: [0], to: 2)
        #expect(shown(favorites) == ["tf1", "arte", "france-2"])

        favorites.toggle(channels[3])
        favorites.toggle(channels[0])
        #expect(shown(Favorites(defaults: defaults)) == ["arte", "france-2", "rtl9"])
    }

    @Test func namesTheDay() throws {
        let now = try #require(ParisTime.parse("2026-12-29T23:30:00+01:00"))
        #expect(ParisTime.day(now, now: now) == "Aujourd'hui")
        #expect(ParisTime.day(now.addingTimeInterval(3600), now: now) == "Demain")
        #expect(ParisTime.day(now.addingTimeInterval(2 * 86400), now: now) == "Jeudi 31 décembre")
    }

    @Test func opensOnTheChosenView() {
        #expect(AppTab.allCases.allSatisfy { StartView(rawValue: $0.rawValue)?.tab == $0 })
        #expect(StartView.documentaries.tab == .fiction && StartView.documentaries.weekKind == .documentary)
        #expect(StartView.films.title == "Films de la semaine" && StartView.home.weekKind == nil)
    }

    @Test func writesTheVersionWithItsBuild() {
        #expect(AppVersion.text(["CFBundleShortVersionString": "1.0.0", "CFBundleVersion": "29"]) == "Version 1.0.0 (29)")
    }
}
