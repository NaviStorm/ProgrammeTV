import SwiftUI

/// Logo de la chaîne, ou ses initiales quand le site n'en fournit pas.
struct ChannelLogo: View {
    let channel: Channel
    var width: CGFloat = 52

    var body: some View {
        AsyncImage(url: channel.logoURL) { phase in
            if let image = phase.image {
                image.resizable().scaledToFit().padding(4)
            } else {
                Text(channel.name.prefix(3).uppercased())
                    .font(.caption.bold())
                    .foregroundStyle(.black.opacity(0.6))
            }
        }
        .frame(width: width, height: width * 0.75)
        // Les logos sont dessinés pour un fond clair.
        .background(.white, in: .rect(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(.quaternary) }
        .accessibilityHidden(true)
    }
}

/// Fournit l'image d'une diffusion, cherchée dans la fiche du programme si la grille n'en a pas.
struct BroadcastImage<Content: View>: View {
    let broadcast: Broadcast
    @ViewBuilder let content: (URL?) -> Content
    @State private var found: URL?

    var body: some View {
        ZStack { content(broadcast.imageURL ?? found) }
            .task(id: broadcast.id) {
                guard broadcast.imageURL == nil, let slug = broadcast.programSlug else { return }
                // Laisse passer les programmes qui ne font que défiler.
                try? await Task.sleep(for: .milliseconds(300))
                guard !Task.isCancelled else { return }
                found = await GuideService.shared.programImage(slug: slug)
            }
    }
}

/// Vignette d'un programme. Ne prend aucune place si l'image manque.
struct Thumbnail: View {
    let url: URL?

    var body: some View {
        if let url {
            AsyncImage(url: url) { phase in
                if let image = phase.image {
                    image.resizable().scaledToFill()
                } else {
                    Rectangle().fill(.quaternary)
                }
            }
            .frame(width: 96, height: 54)
            .clipShape(.rect(cornerRadius: 6))
            .accessibilityHidden(true)
        }
    }
}

struct FavoriteButton: View {
    @Environment(Favorites.self) private var favorites
    let channel: Channel

    var body: some View {
        let isFavorite = favorites.contains(channel)
        Button {
            favorites.toggle(channel)
        } label: {
            Label(
                isFavorite ? "Retirer des favoris" : "Ajouter aux favoris",
                systemImage: isFavorite ? "star.fill" : "star"
            )
        }
        .tint(.yellow)
    }
}

/// Bascule entre toutes les chaînes et les favorites, mémorisée d'un lancement à l'autre.
struct FavoritesFilter: ToolbarContent {
    @Binding var isOn: Bool

    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Toggle(isOn: $isOn) {
                Label("Favoris seulement", systemImage: isOn ? "star.fill" : "star")
            }
        }
    }
}

struct NoFavoritesView: View {
    var body: some View {
        ContentUnavailableView(
            "Aucune chaîne favorite",
            systemImage: "star",
            description: Text("Balayez une chaîne vers la gauche pour l'ajouter à vos favoris.")
        )
    }
}

struct SourceFooter: View {
    var body: some View {
        Link("Source : guidetvplus.com", destination: GuideParser.baseURL)
            .font(.footnote)
    }
}

extension View {
    /// Affiche les textes deux crans sous la taille réglée sur l'iPhone.
    /// Les grandes tailles d'accessibilité sont respectées telles quelles.
    func compactText() -> some View {
        transformEnvironment(\.dynamicTypeSize) { size in
            guard !size.isAccessibilitySize, let index = DynamicTypeSize.allCases.firstIndex(of: size) else { return }
            size = DynamicTypeSize.allCases[max(0, index - 2)]
        }
    }
}
