import SwiftUI

/// Les vues de l'app, dans l'ordre de la barre d'onglets.
enum AppTab: String, CaseIterable, Identifiable {
    case home, now, tonight, fiction, channels

    var id: Self { self }

    var title: String {
        switch self {
        case .home: "Accueil"
        case .now: "En ce moment"
        case .tonight: "Ce soir"
        case .fiction: "Films/Séries"
        case .channels: "Chaînes"
        }
    }

    var symbol: String {
        switch self {
        case .home: "house"
        case .now: "play.tv"
        case .tonight: "moon.stars"
        case .fiction: "film"
        case .channels: "list.bullet"
        }
    }

    @ViewBuilder @MainActor
    var view: some View {
        switch self {
        case .home: HomeView()
        case .now: NowView()
        case .tonight: TonightView()
        case .fiction: FictionView()
        case .channels: ChannelsView()
        }
    }
}

/// Réglage « Ouvrir l'app sur » : un onglet, ou une liste de la semaine.
enum StartView: String, CaseIterable, Identifiable {
    // Mêmes noms que les onglets, pour garder un choix déjà enregistré.
    case home, now, tonight, fiction, films, series, documentaries, channels

    static let key = "startTab"
    static var current: StartView { UserDefaults.standard.string(forKey: key).flatMap(StartView.init) ?? .home }

    var id: Self { self }

    var tab: AppTab { AppTab(rawValue: rawValue) ?? .fiction }

    /// Genre à montrer pour toute la semaine.
    var weekKind: FictionKind? {
        switch self {
        case .films: .film
        case .series: .series
        case .documentaries: .documentary
        default: nil
        }
    }

    var title: String { weekKind.map { "\($0.plural) de la semaine" } ?? tab.title }
}
