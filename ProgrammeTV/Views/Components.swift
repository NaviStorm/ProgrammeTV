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

/// Cherche l'image d'un programme dans la grille, dans le fichier XML TV Fr, dans sa fiche, puis sur TMDB.
/// Passe à la source suivante si l'image manque ou si son adresse ne marche plus.
struct ProgramImage<Content: View>: View {
    /// Ce qui relance la recherche : une clé TMDB ajoutée ou un fichier XML TV Fr arrivé entre-temps.
    private struct Trigger: Equatable {
        let revision: Int
        let complementURL: URL?
    }

    let request: ImageRequest
    /// Reçoit l'image, ou `nil`, et indique si un chargement est en cours.
    @ViewBuilder let content: (Image?, Bool) -> Content
    @Environment(TMDBAccount.self) private var account
    @State private var url: URL?
    @State private var tried: Set<URL> = []

    var body: some View {
        ZStack {
            if let url {
                AsyncImage(url: url) { phase in
                    if let error = phase.error {
                        ZStack {
                            content(nil, false)
                            // Vue à part : une tâche posée sur un contenu vide ne démarrerait pas.
                            Color.clear.frame(width: 0, height: 0)
                                .task { if Self.isDeadLink(error) { await searchNext() } }
                        }
                    } else {
                        content(phase.image, phase.image == nil)
                    }
                }
                .id(url)
            } else {
                content(nil, false)
            }
        }
        .task(id: Trigger(revision: account.revision, complementURL: request.complement?.imageURL)) {
            guard url == nil else { return }
            if request.imageURL == nil, request.complement?.imageURL == nil {
                // Laisse passer les programmes qui ne font que défiler.
                try? await Task.sleep(for: .milliseconds(300))
                guard !Task.isCancelled else { return }
            }
            await searchNext()
        }
    }

    private func searchNext() async {
        if show(request.imageURL) || show(request.complement?.imageURL) { return }
        let detail = await GuideService.shared.programDetail(slug: request.slug)
        guard !Task.isCancelled else { return }
        if show(detail?.imageURL) { return }
        if let reference = ProgramReference(title: request.title, kind: request.kind, detail: detail, complement: request.complement) {
            let found = await PosterFinder.shared.image(for: reference)
            guard !Task.isCancelled else { return }
            if show(found) { return }
        }
        url = nil
    }

    /// Faux si l'adresse manque ou a déjà été essayée.
    private func show(_ next: URL?) -> Bool {
        guard let next, tried.insert(next).inserted else { return false }
        url = next
        return true
    }

    /// Une coupure du réseau ou un défilement ne dit rien de l'adresse.
    private static func isDeadLink(_ error: Error) -> Bool {
        guard let code = (error as? URLError)?.code else { return true }
        return ![.cancelled, .notConnectedToInternet, .networkConnectionLost, .timedOut].contains(code)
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
