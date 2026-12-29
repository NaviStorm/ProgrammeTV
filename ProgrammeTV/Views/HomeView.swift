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

    var body: some View {
        SplitScreen {
            LoadableView(state: state, retry: { await load() }) { items in
                let channels = items.map(\.channel).filter(isVisible)
                VStack(spacing: 0) {
                    moments
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 24) {
                            ForEach(channels) { ChannelShelf(channel: $0, moment: moment, token: token) }
                            if !channels.isEmpty { SourceFooter().padding(.horizontal) }
                        }
                        .padding(.vertical, 12)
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
                ToolbarItem(placement: .topBarTrailing) {
                    Menu("Choisir les chaînes", systemImage: "line.3.horizontal.decrease") {
                        Picker("Chaînes", selection: $filter) {
                            ForEach(Filter.allCases) { Text($0.rawValue).tag($0) }
                        }
                    }
                }
            }
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            await load()
            token += 1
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

    private func isVisible(_ channel: Channel) -> Bool {
        switch filter {
        case .tnt: channel.number != nil
        case .favorites: favorites.contains(channel)
        case .all: true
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
    @ScaledMetric private var cardWidth: CGFloat = 220

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                NavigationLink(value: channel) {
                    HStack(spacing: 10) {
                        ChannelLogo(channel: channel, width: 44)
                        Text(channel.name).font(.title3.bold())
                        Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.tertiary)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Toute la grille de \(channel.name)")
                Spacer()
                FavoriteButton(channel: channel).labelStyle(.iconOnly).imageScale(.large)
            }
            .padding(.horizontal)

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
                        .frame(width: cardWidth, height: cardWidth * 9 / 16 + 84)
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
                                    BroadcastCard(broadcast: card, now: context.date, width: cardWidth)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .scrollTargetLayout()
                    }
                    .contentMargins(.horizontal, 16, for: .scrollContent)
                    .scrollTargetBehavior(.viewAligned)
                    .scrollPosition($position, anchor: .leading)
                    .scrollIndicators(.hidden)
                    .frame(height: cardWidth * 9 / 16 + 84)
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

private struct BroadcastCard: View {
    let broadcast: Broadcast
    let now: Date
    let width: CGFloat

    var body: some View {
        let genre = Genre(broadcast.category)
        VStack(alignment: .leading, spacing: 6) {
            ZStack {
                genre.color.opacity(0.25)
                Image(systemName: genre.symbol)
                    .font(.largeTitle)
                    .foregroundStyle(genre.color)
                if let url = broadcast.imageURL {
                    AsyncImage(url: url) { $0.resizable().scaledToFill() } placeholder: { Color.clear }
                }
            }
            .frame(width: width, height: width * 9 / 16)
            .overlay(alignment: .bottom) {
                if let progress = broadcast.progress(at: now) {
                    ProgressView(value: progress)
                        .padding(8)
                        .background(.black.opacity(0.45))
                }
            }
            .clipShape(.rect(cornerRadius: 14))

            Text(timing)
                .font(.caption.weight(.semibold))
                .foregroundStyle(broadcast.isLive(at: now) ? Color.accentColor : Color.secondary)
            Text(broadcast.title)
                .font(.headline)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
        }
        .frame(width: width, alignment: .topLeading)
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
        return "Encore \(left) · jusqu'à \(ParisTime.hour(end))"
    }
}
