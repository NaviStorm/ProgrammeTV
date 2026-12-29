import SwiftUI

/// Fiche d'un programme : résumé, équipe et prochaines diffusions.
struct ProgramView: View {
    let slug: String?
    let title: String
    let imageURL: URL?
    /// Diffusion touchée, affichée telle quelle si le site n'a pas de fiche.
    var broadcast: Broadcast?
    @Environment(TMDBAccount.self) private var account
    @State private var foundYear: String?
    @State private var state = Loadable<ProgramDetail>.loading

    var body: some View {
        LoadableView(state: state, retry: load) { detail in
            List {
                Section {
                    ProgramImage(request: broadcast?.imageRequest ?? ImageRequest(imageURL: imageURL, slug: slug, title: title), size: .full) { image, isLoading in
                        if let image {
                            image.resizable().scaledToFit()
                                // Une affiche verticale ne doit pas repousser le titre et l'horaire hors de l'écran.
                                .frame(maxWidth: .infinity, maxHeight: 280)
                        } else {
                            Rectangle().fill(.quaternary).aspectRatio(16 / 9, contentMode: .fit)
                                .overlay {
                                    if !isLoading {
                                        Image(systemName: Genre(broadcast?.category).symbol)
                                            .font(.largeTitle)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                        }
                    }
                    .listRowInsets(EdgeInsets())
                    .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(detail.title).font(.title2.bold())
                        if let episode = Episode(broadcast?.subtitle) {
                            if let number = episode.number { Text(number).font(.headline) }
                            if let name = episode.name { Text(name).font(.subheadline) }
                        }
                        if let broadcast {
                            HStack(spacing: 6) {
                                Image(systemName: "clock").accessibilityHidden(true)
                                Text("\(ParisTime.day(broadcast.start)), \(ParisTime.range(broadcast))")
                            }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                        }
                        Text((broadcast?.tags(with: detail, foundYear: foundYear) ?? detail.tags).joined(separator: " · "))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .task(id: account.revision) { await findYear(detail) }
                }
                if let summary = broadcast.map({ $0.summary(with: detail) }) ?? detail.summary {
                    Section("Résumé") { Text(summary) }
                }
                let credits = detail.credits.isEmpty ? broadcast?.complement?.credits ?? [] : detail.credits
                if !credits.isEmpty {
                    Section("Casting et équipe") {
                        ForEach(credits, id: \.self) { credit in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(credit.role).font(.caption).foregroundStyle(.secondary)
                                Text(credit.names)
                            }
                        }
                    }
                }
                if !detail.airings.isEmpty {
                    Section("Prochaines diffusions") {
                        ForEach(Array(detail.airings.enumerated()), id: \.offset) { _, airing in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(airing.when)
                                Text(airing.details).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                if let slug {
                    Section {
                        Link("Voir sur guidetvplus.com", destination: GuideParser.baseURL.appending(path: "programmes/\(slug)/"))
                    }
                }
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    /// Cherche l'année sur TMDB si aucune des deux sources ne la donne.
    private func findYear(_ detail: ProgramDetail) async {
        guard foundYear == nil,
              let reference = ProgramReference(title: title, kind: broadcast?.kind, detail: detail, complement: broadcast?.complement),
              reference.year == nil else { return }
        foundYear = await PosterFinder.shared.year(for: reference, episode: Episode(broadcast?.subtitle))
    }

    private func load() async {
        guard let slug else {
            state = .loaded(ProgramDetail(
                title: title,
                tags: [broadcast?.category].compactMap { $0 },
                summary: broadcast?.summary, credits: [], airings: []
            ))
            return
        }
        state.update(with: await capture { try await GuideService.shared.program(slug: slug) })
    }
}

private extension XMLTVEntry {
    var credits: [ProgramDetail.Credit] {
        [("Réalisation", directors), ("Avec", actors)].filter { !$0.1.isEmpty }
            .map { .init(role: $0.0, names: $0.1.joined(separator: ", ")) }
    }
}
