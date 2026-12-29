import SwiftUI

struct ChannelsView: View {
    @Environment(Favorites.self) private var favorites
    @State private var state = Loadable<[NowPlaying]>.loading
    @State private var search = ""
    @State private var showsOrder = false

    var body: some View {
        SplitScreen {
            LoadableView(state: state, retry: load) { items in
                let channels = items.map(\.channel).filter {
                    search.isEmpty || $0.name.localizedStandardContains(search)
                }
                let starred = favorites.select(channels) { $0 }
                List {
                    if !starred.isEmpty {
                        Section {
                            rows(starred)
                        } header: {
                            HStack {
                                Text("Favoris")
                                Spacer()
                                Button("Modifier l'ordre") { showsOrder = true }.font(.subheadline)
                            }
                        }
                    }
                    let tnt = channels.filter { $0.number != nil && !favorites.contains($0) }
                    if !tnt.isEmpty {
                        Section("TNT") { rows(tnt) }
                    }
                    let others = channels.filter { $0.number == nil && !favorites.contains($0) }
                    if !others.isEmpty {
                        Section("Autres chaînes") { rows(others) }
                    }
                }
                .overlay { if channels.isEmpty { ContentUnavailableView.search(text: search) } }
            }
            .navigationTitle("Chaînes")
            .searchable(text: $search, prompt: "Nom de la chaîne")
        }
        .sheet(isPresented: $showsOrder) { FavoritesOrderView(channels: state.value?.map(\.channel) ?? []) }
        .task { await load() }
    }

    private func rows(_ channels: [Channel]) -> some View {
        ForEach(channels) { channel in
            NavigationLink(value: channel) {
                HStack(spacing: 12) {
                    ChannelLogo(channel: channel, width: 44)
                    Text(channel.name)
                    Spacer()
                    if let number = channel.number {
                        Text(number, format: .number).foregroundStyle(.secondary).monospacedDigit()
                    }
                }
            }
            .swipeActions { FavoriteButton(channel: channel) }
        }
    }

    private func load() async {
        state.update(with: await capture { try await GuideService.shared.nowPlaying() })
    }
}
