import SwiftUI

@main
struct ProgrammeTVApp: App {
    @State private var favorites = Favorites()
    @State private var tmdbAccount = TMDBAccount()

    init() {
        // Cache des logos et des vignettes.
        URLCache.shared = URLCache(memoryCapacity: 30_000_000, diskCapacity: 150_000_000)
    }

    var body: some Scene {
        WindowGroup {
            TabView {
                HomeView()
                    .tabItem { Label("Accueil", systemImage: "house") }
                NowView()
                    .tabItem { Label("En ce moment", systemImage: "play.tv") }
                TonightView()
                    .tabItem { Label("Ce soir", systemImage: "moon.stars") }
                ChannelsView()
                    .tabItem { Label("Chaînes", systemImage: "list.bullet") }
            }
            .environment(favorites)
            .environment(tmdbAccount)
            .compactText()
            .environment(\.locale, Locale(identifier: "fr_FR"))
        }
    }
}
