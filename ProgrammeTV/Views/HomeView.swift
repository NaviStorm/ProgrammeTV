import SwiftUI

/// Page d'accueil : la journée de chaque chaîne en cartes illustrées,
/// placées sur le moment choisi en haut de l'écran.
struct HomeView: View {
    private enum Filter: String, CaseIterable, Identifiable {
        case tnt = "TNT"
        case favorites = "Mes favoris"
        case all = "Toutes les chaînes"
        var id: Self { self }
    }

    @Environment(Favorites.self) private var favorites
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("homeFilter") private var filter = Filter.tnt
    @State private var state = Loadable<[NowPlaying]>.loading
    @State private var moment = HomeDay.Moment.now
    /// Change à chaque appui et à chaque retour dans l'app, pour replacer les cartes.
    @State private var token = 0
    @Environment(TMDBAccount.self) private var tmdbAccount
    @AppStorage("hidesTMDBInvitation") private var hidesInvitation = false
    @State private var showsSettings = false
    @State private var showsOrder = false

    var body: some View {
        SplitScreen {
            LoadableView(state: state, retry: { await load() }) { items in
                let channels = visible(items.map(\.channel))
                VStack(spacing: 0) {
                    moments
                    if !channels.isEmpty {
                        Text(channels.count == 1 ? "1 chaîne" : "\(channels.count) chaînes")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal)
                    }
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 12) {
                            if !tmdbAccount.hasKey, !hidesInvitation {
                                TMDBInvitation { showsSettings = true } dismiss: {
                                    withAnimation { hidesInvitation = true }
                                }
                            }
                            ForEach(channels) { ChannelShelf(channel: $0, moment: moment, token: token) }
                            if !channels.isEmpty { SourceFooter().padding(.horizontal) }
                        }
                        .padding(.vertical, 8)
                    }
                    .overlay { if channels.isEmpty { NoFavoritesView() } }
                    .refreshable {
                        await load(refresh: true)
                        token += 1
                    }
                }
            }
            .navigationTitle(filter.rawValue)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if filter == .favorites {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Ordre des favoris", systemImage: "arrow.up.arrow.down") { showsOrder = true }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu("Choisir les chaînes", systemImage: "line.3.horizontal.decrease") {
                        Picker("Chaînes", selection: $filter) {
                            ForEach(Filter.allCases) { Text($0.rawValue).tag($0) }
                        }
                        Divider()
                        Button("Réglages", systemImage: "gearshape") { showsSettings = true }
                    }
                }
            }
        }
        .sheet(isPresented: $showsSettings) { SettingsView() }
        .sheet(isPresented: $showsOrder) { FavoritesOrderView(channels: state.value?.map(\.channel) ?? []) }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            await load()
            token += 1
            // Les grilles s'affichent sans attendre, puis se complètent.
            if await XMLTVGuide.shared.update() { token += 1 }
        }
    }

    private var moments: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(HomeDay.Moment.allCases) { item in
                    let isSelected = item == moment
                    Button {
                        moment = item
                        token += 1
                    } label: {
                        Text(item.rawValue)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(isSelected ? Color(.systemBackground) : Color.primary)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .background(isSelected ? Color.accentColor : Color(.secondarySystemBackground), in: .capsule)
                    }
                    .buttonStyle(.plain)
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

    private func visible(_ channels: [Channel]) -> [Channel] {
        switch filter {
        case .tnt: channels.filter { $0.number != nil }
        case .favorites: favorites.select(channels) { $0 }
        case .all: channels
        }
    }

    private func load(refresh: Bool = false) async {
        state.update(with: await capture { try await GuideService.shared.nowPlaying(refresh: refresh) })
    }
}

/// Une chaîne et ses programmes. La grille n'est demandée que lorsque la chaîne apparaît à l'écran.
private struct ChannelShelf: View {
    let channel: Channel
    let moment: HomeDay.Moment
    let token: Int
    @State private var state = Loadable<ChannelSchedule>.loading
    @State private var position = ScrollPosition(idType: Broadcast.ID.self)
    @ScaledMetric private var cardWidth: CGFloat = 284
    @ScaledMetric private var cardHeight: CGFloat = 75
    @ScaledMetric private var channelWidth: CGFloat = 80
    @Environment(Favorites.self) private var favorites

    var body: some View {
        HStack(spacing: 0) {
            NavigationLink(value: channel) {
                VStack(spacing: 4) {
                    ChannelLogo(channel: channel, width: 48)
                        .overlay(alignment: .topTrailing) {
                            if favorites.contains(channel) {
                                Image(systemName: "star.fill")
                                    .font(.caption2)
                                    .foregroundStyle(.yellow)
                                    .offset(x: 6, y: -6)
                            }
                        }
                    Text(channel.name)
                        .font(.caption2.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                .padding(.horizontal, 4)
                .frame(width: channelWidth, height: cardHeight)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .contextMenu { FavoriteButton(channel: channel) }
            .accessibilityLabel("Toute la grille de \(channel.name)")

            shelf
        }
        .task(id: token) {
            // Laisse passer les chaînes qui ne font que défiler.
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            await load()
            place()
        }
    }

    @ViewBuilder
    private var shelf: some View {
        switch state {
        case .loading:
            HStack(spacing: 12) {
                ForEach(0..<3, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 14)
                        .fill(Color(.secondarySystemBackground))
                        .frame(width: cardWidth, height: cardHeight)
                }
            }
            .padding(.horizontal)
            .frame(maxWidth: .infinity, alignment: .leading)
            .clipped()
            .accessibilityLabel("Chargement")
        case .failed(let message):
            VStack(alignment: .leading, spacing: 8) {
                Text(message).font(.subheadline).foregroundStyle(.secondary)
                Button("Réessayer") { Task { await load(); place() } }
            }
            .padding(.horizontal)
        case .loaded(let schedule):
            TimelineView(.everyMinute) { context in
                let cards = HomeDay.cards(schedule.broadcasts, now: context.date)
                if cards.isEmpty {
                    Text("Programme non communiqué").foregroundStyle(.secondary).padding(.horizontal)
                } else {
                    ScrollView(.horizontal) {
                        LazyHStack(alignment: .top, spacing: 12) {
                            ForEach(cards) { card in
                                NavigationLink(value: card) {
                                    BroadcastCard(broadcast: card, now: context.date, width: cardWidth, height: cardHeight)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .scrollTargetLayout()
                    }
                    .contentMargins(.trailing, 16, for: .scrollContent)
                    // Les cartes passées ne glissent pas sous le nom de la chaîne.
                    .clipShape(LeadingClip())
                    .scrollTargetBehavior(.viewAligned)
                    .scrollPosition($position, anchor: .leading)
                    .scrollIndicators(.hidden)
                    .frame(height: cardHeight)
                }
            }
        }
    }

    private func place() {
        guard let schedule = state.value else { return }
        let cards = HomeDay.cards(schedule.broadcasts, now: .now)
        if let target = HomeDay.target(in: cards, at: moment.date(now: .now)) {
            withAnimation { position.scrollTo(id: target.id, anchor: .leading) }
        }
    }

    private func load() async {
        let slug = channel.slug
        state.update(with: await capture { try await GuideService.shared.schedule(channel: slug, day: .today) })
    }
}

/// Coupe à gauche seulement : à droite, les cartes vont jusqu'au bord de l'écran.
private struct LeadingClip: Shape {
    func path(in rect: CGRect) -> Path {
        Path(CGRect(x: rect.minX, y: rect.minY, width: rect.width + 400, height: rect.height))
    }
}

private struct BroadcastCard: View {
    let broadcast: Broadcast
    let now: Date
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        let genre = Genre(broadcast.category)
        HStack(spacing: 10) {
            ZStack {
                genre.color.opacity(0.25)
                Image(systemName: genre.symbol)
                    .font(.title2)
                    .foregroundStyle(genre.color)
                ProgramImage(request: broadcast.imageRequest) { image, _ in
                    if let image { image.resizable().scaledToFill() }
                }
            }
            .frame(width: height * 16 / 9, height: height)
            .overlay(alignment: .bottom) {
                if let progress = broadcast.progress(at: now) {
                    ProgressView(value: progress)
                        .padding(6)
                        .background(.black.opacity(0.45))
                }
            }
            .overlay(alignment: .topLeading) {
                if let kind = broadcast.kind {
                    Text(kind)
                        .font(.caption2.bold())
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.black.opacity(0.7), in: .capsule)
                        .padding(5)
                }
            }
            .clipShape(.rect(cornerRadius: 10))

            VStack(alignment: .leading, spacing: 2) {
                Text(timing)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(broadcast.isLive(at: now) ? Color.accentColor : Color.secondary)
                    .lineLimit(1)
                Text(broadcast.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(width: width, height: height)
        .compositingGroup()
        .opacity((broadcast.end.map { $0 <= now } ?? false) ? 0.55 : 1)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    /// « Encore 1 h 20 » pendant la diffusion, sinon l'horaire.
    private var timing: String {
        guard broadcast.isLive(at: now), let end = broadcast.end else { return ParisTime.range(broadcast) }
        let minutes = max(1, Int((end.timeIntervalSince(now) / 60).rounded(.up)))
        let left = minutes < 60 ? "\(minutes) min" : "\(minutes / 60) h " + String(format: "%02d", minutes % 60)
        return "Encore \(left)"
    }
}
