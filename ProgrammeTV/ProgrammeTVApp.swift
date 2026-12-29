import SwiftUI

@main
struct ProgrammeTVApp: App {
    @State private var favorites = Favorites()
    @State private var tmdbAccount = TMDBAccount()
    @State private var tab = StartView.current.tab

    init() {
        if let kind = StartView.current.weekKind { UserDefaults.standard.set(kind.rawValue, forKey: FictionView.kindKey) }
        // Aucun cookie : ceux des serveurs d'images ou de TMDB sont refusés, et les anciens effacés.
        HTTPCookieStorage.shared.cookieAcceptPolicy = .never
        HTTPCookieStorage.shared.removeCookies(since: .distantPast)
        // Cache des logos et des vignettes.
        URLCache.shared = URLCache(memoryCapacity: 30_000_000, diskCapacity: 150_000_000)
    }

    var body: some Scene {
        WindowGroup {
            TabView(selection: $tab) {
                ForEach(AppTab.allCases) { tab in
                    tab.view
                        .tabItem { Label(tab.title, systemImage: tab.symbol) }
                        .tag(tab)
                }
            }
            .environment(favorites)
            .environment(tmdbAccount)
            .compactText()
            .environment(\.locale, Locale(identifier: "fr_FR"))
        }
    }
}
