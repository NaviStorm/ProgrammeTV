import SwiftUI

/// Liste et fiche. Sur un écran étroit (iPhone, Duo fermé), la fiche s'ouvre
/// par-dessus la liste. Sur l'écran intérieur du Duo, elles sont côte à côte.
struct SplitScreen<Content: View>: View {
    @ViewBuilder let content: Content
    /// Sans cela, le Duo ouvert en hauteur démarrerait sur une fiche vide, liste masquée.
    @State private var visibility = NavigationSplitViewVisibility.all

    var body: some View {
        NavigationSplitView(columnVisibility: $visibility) {
            content
                .navigationDestination(for: Channel.self) { ChannelView(channel: $0) }
                .navigationDestination(for: Broadcast.self) { broadcast in
                    ProgramView(
                        slug: broadcast.programSlug, title: broadcast.title,
                        imageURL: broadcast.imageURL, broadcast: broadcast
                    )
                    .id(broadcast.id)
                }
        } detail: {
            NavigationStack {
                ContentUnavailableView(
                    "Choisissez un programme",
                    systemImage: "tv",
                    description: Text("Sa fiche s'affichera ici.")
                )
            }
        }
        .navigationSplitViewStyle(.balanced)
    }
}
