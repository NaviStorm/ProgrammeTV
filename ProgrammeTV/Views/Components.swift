import SwiftUI

/// Logo de la chaîne, ou ses initiales quand le site n'en fournit pas.
struct ChannelLogo: View {
    let channel: Channel
    var width: CGFloat = 52
    @State private var logo: UIImage?
    @State private var hasNoLogo = false

    var body: some View {
        ZStack {
            if let image = logo ?? channel.logoURL.flatMap({ ImageStore.shared.cached($0, size: .thumbnail) }) {
                Image(uiImage: image).resizable().scaledToFit().padding(4)
            } else if hasNoLogo || channel.logoURL == nil {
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
        .task(id: channel.logoURL) {
            guard let url = channel.logoURL else { return }
            logo = try? await ImageStore.shared.image(url, size: .thumbnail)
            hasNoLogo = logo == nil
        }
    }
}

/// Programme à illustrer.
struct ImageRequest: Hashable {
    var imageURL: URL?
    var slug: String?
    let title: String
    var kind: String?
    var complement: XMLTVEntry?
}

extension Broadcast {
    var imageRequest: ImageRequest {
        ImageRequest(imageURL: imageURL, slug: programSlug, title: title, kind: kind, complement: complement)
    }
}

/// Image d'un programme, dessinée dès la première image si elle est déjà connue, sinon en fondu.
struct ProgramImage<Content: View>: View {
    /// Ce qui relance la recherche : une clé TMDB ajoutée ou un fichier XML TV Fr arrivé entre-temps.
    private struct Trigger: Equatable {
        let key: ImageStore.Key
        let revision: Int
        let complementURL: URL?
    }

    let request: ImageRequest
    var size = ImageStore.Size.thumbnail
    /// Reçoit l'image, ou `nil`, et indique si un chargement est en cours.
    @ViewBuilder let content: (Image?, Bool) -> Content
    @Environment(TMDBAccount.self) private var account
    @State private var loaded: (key: ImageStore.Key, image: UIImage?)?

    var body: some View {
        let store = ImageStore.shared
        let result = loaded?.key == request.key ? loaded : nil
        // En attendant la grande image, la vignette.
        let image = result?.image ?? store.cached(request, size: size) ?? store.cached(request, size: .thumbnail)
        ZStack {
            content(image.map { Image(uiImage: $0) }, image == nil && result == nil && !store.isMissing(request))
        }
        .task(id: Trigger(key: request.key, revision: account.revision, complementURL: request.complement?.imageURL)) {
            if result?.image != nil { return }
            if let known = store.cached(request, size: size) {
                loaded = (request.key, known)
                return
            }
            if request.imageURL == nil, request.complement?.imageURL == nil {
                // Laisse passer les programmes qui ne font que défiler.
                try? await Task.sleep(for: .milliseconds(200))
                guard !Task.isCancelled else { return }
            }
            let found = await store.image(for: request, size: size)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.2)) { loaded = (request.key, found) }
        }
    }
}

/// Vignette d'un programme. Ne prend aucune place si l'image manque.
struct Thumbnail: View {
    let request: ImageRequest

    var body: some View {
        ProgramImage(request: request) { image, isLoading in
            if image != nil || isLoading {
                Group {
                    if let image {
                        image.resizable().scaledToFill()
                    } else {
                        Rectangle().fill(.quaternary)
                    }
                }
                .frame(width: 96, height: 54)
                .clipShape(.rect(cornerRadius: 6))
            }
        }
        .accessibilityHidden(true)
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
        VStack(alignment: .leading, spacing: 6) {
            Link("Source : guidetvplus.com", destination: GuideParser.baseURL)
            Link("Compléments : XML TV Fr", destination: XMLTVGuide.website)
            Link("Certaines images : TMDB", destination: URL(string: "https://www.themoviedb.org")!)
            Text("Cette app utilise l'API de TMDB, mais n'est ni approuvée ni certifiée par TMDB.")
                .foregroundStyle(.secondary)
        }
        .font(.footnote)
        .buttonStyle(.borderless)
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

/// Boutons qui défilent sur une ligne : moments de la journée, jours de la semaine.
struct ChoiceBar<Choice: Hashable>: View {
    let choices: [Choice]
    let selection: Choice
    let title: (Choice) -> String
    var spokenTitle: ((Choice) -> String)?
    let select: (Choice) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(choices, id: \.self) { choice in
                    let isSelected = choice == selection
                    Button { select(choice) } label: {
                        Text(title(choice))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(isSelected ? Color(.systemBackground) : Color.primary)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .background(isSelected ? Color.accentColor : Color(.secondarySystemBackground), in: .capsule)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel((spokenTitle ?? title)(choice))
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
        }
        .scrollIndicators(.hidden)
        .fixedSize(horizontal: false, vertical: true)
        // Sur le Duo fermé, les boutons ne passent pas sous la barre latérale.
        .clipped()
    }
}
