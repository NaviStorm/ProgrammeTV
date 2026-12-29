import SwiftUI

/// Les vues de l'app, dans l'ordre de la barre d'onglets.
enum AppTab: String, CaseIterable, Identifiable {
    case home, now, tonight, fiction, channels

    /// Réglage « Ouvrir l'app sur ».
    static let startKey = "startTab"
    static var start: AppTab { UserDefaults.standard.string(forKey: startKey).flatMap(AppTab.init) ?? .home }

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
