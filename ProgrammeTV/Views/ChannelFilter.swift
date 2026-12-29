import SwiftUI

/// Chaînes à montrer sur l'accueil et sur la page Films/Séries.
enum ChannelFilter: String, CaseIterable, Identifiable {
    case tnt = "TNT"
    case favorites = "Mes favoris"
    case all = "Toutes les chaînes"
    var id: Self { self }

    @MainActor
    func select(_ channels: [Channel], favorites: Favorites) -> [Channel] {
        switch self {
        case .tnt: channels.filter { $0.number != nil }
        case .favorites: favorites.select(channels) { $0 }
        case .all: channels
        }
    }
}

struct ChannelFilterPicker: View {
    @Binding var selection: ChannelFilter

    var body: some View {
        Picker("Chaînes", selection: $selection) {
            ForEach(ChannelFilter.allCases) { Text($0.rawValue).tag($0) }
        }
    }
}
