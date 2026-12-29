import SwiftUI

struct TonightView: View {
    @Environment(Favorites.self) private var favorites
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("onlyFavorites") private var onlyFavorites = false
    @State private var state = Loadable<[Evening]>.loading

    var body: some View {
        NavigationStack {
            LoadableView(state: state, retry: { await load() }) { evenings in
                let visible = evenings.filter { !onlyFavorites || favorites.contains($0.channel) }
                List {
                    Section {
                        ForEach(visible) { evening in
                            NavigationLink(value: evening.channel) { EveningRow(evening: evening) }
                                .swipeActions { FavoriteButton(channel: evening.channel) }
                        }
                    } footer: {
                        if !visible.isEmpty { SourceFooter() }
                    }
                }
                .listStyle(.plain)
                .overlay { if visible.isEmpty { NoFavoritesView() } }
                .refreshable { await load(refresh: true) }
            }
            .navigationTitle("Ce soir")
            .navigationDestination(for: Channel.self) { ChannelView(channel: $0) }
            .toolbar { FavoritesFilter(isOn: $onlyFavorites) }
        }
        .task(id: scenePhase) {
            if scenePhase == .active { await load() }
        }
    }

    private func load(refresh: Bool = false) async {
        state.update(with: await capture { try await GuideService.shared.evenings(refresh: refresh) })
    }
}

private struct EveningRow: View {
    let evening: Evening

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ChannelLogo(channel: evening.channel)
            VStack(alignment: .leading, spacing: 3) {
                Text(evening.channel.name)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let main = evening.main {
                    Text(main.title).font(.headline)
                    Text([ParisTime.range(main), main.category].compactMap { $0 }.joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if let next = evening.broadcasts.first(where: { $0.start > main.start }) {
                        Text("Ensuite à \(ParisTime.hour(next.start)) : \(next.title)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Text("Programme non communiqué").foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}
