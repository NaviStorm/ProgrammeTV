import SwiftUI

/// Range les chaînes favorites : on les fait glisser par la poignée, à droite.
struct FavoritesOrderView: View {
    let channels: [Channel]
    @Environment(Favorites.self) private var favorites
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let starred = favorites.select(channels) { $0 }
        NavigationStack {
            List {
                Section {
                    ForEach(starred) { channel in
                        HStack(spacing: 12) {
                            ChannelLogo(channel: channel, width: 44)
                            Text(channel.name)
                        }
                    }
                    .onMove { favorites.move(starred, from: $0, to: $1) }
                    .onDelete { for channel in $0.map({ starred[$0] }) { favorites.toggle(channel) } }
                } footer: {
                    if !starred.isEmpty { Text("Faites glisser une chaîne par la poignée à droite pour la déplacer.") }
                }
            }
            .environment(\.editMode, .constant(.active))
            .overlay { if starred.isEmpty { NoFavoritesView() } }
            .navigationTitle("Ordre des favoris")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("OK") { dismiss() } }
            }
        }
    }
}
