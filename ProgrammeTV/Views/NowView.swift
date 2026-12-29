import SwiftUI

struct NowView: View {
    @Environment(Favorites.self) private var favorites
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("onlyFavorites") private var onlyFavorites = false
    @State private var state = Loadable<[NowPlaying]>.loading
    @State private var search = ""

    var body: some View {
        NavigationStack {
            LoadableView(state: state, retry: { await load() }) { items in
                let visible = filter(items)
                List {
                    Section {
                        ForEach(visible) { item in
                            NavigationLink(value: item.channel) { NowRow(item: item) }
                                .swipeActions { FavoriteButton(channel: item.channel) }
                        }
                    } footer: {
                        if !visible.isEmpty { SourceFooter() }
                    }
                }
                .listStyle(.plain)
                .overlay {
                    if visible.isEmpty {
                        if search.isEmpty { NoFavoritesView() } else { ContentUnavailableView.search(text: search) }
                    }
                }
                .refreshable { await load(refresh: true) }
            }
            .navigationTitle("En ce moment")
            .navigationDestination(for: Channel.self) { ChannelView(channel: $0) }
            .searchable(text: $search, prompt: "Chaîne ou programme")
            .toolbar { FavoritesFilter(isOn: $onlyFavorites) }
        }
        // Recharge à l'ouverture et au retour dans l'app ; le cache évite les demandes inutiles.
        .task(id: scenePhase) {
            if scenePhase == .active { await load() }
        }
    }

    private func filter(_ items: [NowPlaying]) -> [NowPlaying] {
        items.filter { item in
            (!onlyFavorites || favorites.contains(item.channel))
                && (search.isEmpty
                    || item.channel.name.localizedStandardContains(search)
                    || item.current?.title.localizedStandardContains(search) == true)
        }
    }

    private func load(refresh: Bool = false) async {
        state.update(with: await capture { try await GuideService.shared.nowPlaying(refresh: refresh) })
    }
}

private struct NowRow: View {
    let item: NowPlaying

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ChannelLogo(channel: item.channel)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.channel.name)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let current = item.current {
                    Text(current.title).font(.headline)
                    if let subtitle = current.subtitle {
                        Text(subtitle).font(.subheadline)
                    }
                    Text([ParisTime.range(current), current.category].compactMap { $0 }.joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TimelineView(.everyMinute) { context in
                        if let progress = current.progress(at: context.date) {
                            ProgressView(value: progress)
                                .accessibilityLabel("Avancement")
                        }
                    }
                } else {
                    Text("Programme non communiqué").foregroundStyle(.secondary)
                }
                if let title = item.nextTitle, let start = item.nextStart {
                    Text("Ensuite à \(ParisTime.hour(start)) : \(title)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}
