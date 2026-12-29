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
    /// Change quand les grilles sont à relire, sans déplacer les cartes.
    @State private var version = 0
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
                            ForEach(Array(channels.enumerated()), id: \.element.id) { index, channel in
                                ChannelShelf(channel: channel, moment: moment, token: token, version: version,
                                             next: Array(channels.dropFirst(index + 1).prefix(14)))
                            }
                            if !channels.isEmpty { SourceFooter().padding(.horizontal) }
                        }
                        .padding(.vertical, 8)
                    }
                    .overlay { if channels.isEmpty { NoFavoritesView() } }
                    .refreshable {
                        await load(refresh: true)
                        ScheduleStore.shared.invalidate(refresh: true)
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
            if await XMLTVGuide.shared.update() {
                ScheduleStore.shared.invalidate()
                version += 1
            }
        }
    }

    private var moments: some View {
        ChoiceBar(choices: HomeDay.Moment.allCases, selection: moment, title: \.rawValue) { item in
            moment = item
            token += 1
        }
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
    let version: Int
    /// Les chaînes suivantes, préparées avant d'arriver à l'écran.
    let next: [Channel]
    @State private var state: Loadable<ChannelSchedule>
    @State private var position: ScrollPosition
    /// Dernier `token` pour lequel les cartes ont été placées.
    @State private var placedToken: Int?
    @ScaledMetric private var cardWidth: CGFloat = 284
    @ScaledMetric private var cardHeight: CGFloat = 75
    @ScaledMetric private var channelWidth: CGFloat = 80
    @Environment(Favorites.self) private var favorites

    init(channel: Channel, moment: HomeDay.Moment, token: Int, version: Int, next: [Channel]) {
        self.channel = channel
        self.moment = moment
        self.token = token
        self.version = version
        self.next = next
        // Une grille déjà lue s'affiche tout de suite, au bon endroit.
        let known = ScheduleStore.shared.known(channel.slug)
        _state = State(initialValue: known.map { .loaded($0) } ?? .loading)
        _position = State(initialValue: Self.position(in: known, moment: moment))
        _placedToken = State(initialValue: known == nil ? nil : token)
    }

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
        .onAppear { place(isAnimated: false) }
        .onChange(of: token) { place(isAnimated: true) }
        .task(id: [token, version]) {
            if state.value == nil {
                // Laisse passer les chaînes qui ne font que défiler.
                try? await Task.sleep(for: .milliseconds(100))
                guard !Task.isCancelled else { return }
            }
            await load()
            // Quatre chaînes à la fois, pour rester léger envers le site.
            await withTaskGroup(of: Void.self) { group in
                for (index, channel) in next.enumerated() {
                    if index >= 4 { await group.next() }
                    guard !Task.isCancelled else { return }
                    group.addTask { await Self.prepare(channel, moment: moment) }
                }
            }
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
                Button("Réessayer") { Task { await load() } }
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
                                .onAppear { Self.prepareImages(in: cards, after: card) }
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

    private func place(isAnimated: Bool) {
        guard placedToken != token, let schedule = state.value else { return }
        placedToken = token
        guard let target = Self.target(in: schedule, moment: moment) else { return }
        withAnimation(isAnimated ? .default : nil) { position.scrollTo(id: target.id, anchor: .leading) }
    }

    private static func target(in schedule: ChannelSchedule, moment: HomeDay.Moment) -> Broadcast? {
        HomeDay.target(in: HomeDay.cards(schedule.broadcasts, now: .now), at: moment.date(now: .now))
    }

    private static func position(in schedule: ChannelSchedule?, moment: HomeDay.Moment) -> ScrollPosition {
        guard let target = schedule.flatMap({ target(in: $0, moment: moment) }) else { return ScrollPosition(idType: Broadcast.ID.self) }
        return ScrollPosition(id: target.id, anchor: .leading)
    }

    private func load() async {
        let slug = channel.slug
        let result = await capture { try await ScheduleStore.shared.schedule(slug) }
        // Une grille identique ne redessine rien.
        if case .success(let schedule) = result, schedule == state.value { return }
        if state.value == nil, case .success(let schedule) = result {
            position = Self.position(in: schedule, moment: moment)
            placedToken = token
        }
        state.update(with: result)
    }

    /// Lit la grille d'une chaîne qui va arriver à l'écran, et ses premières images.
    private static func prepare(_ channel: Channel, moment: HomeDay.Moment) async {
        if let url = channel.logoURL { Task { try? await ImageStore.shared.image(url, size: .thumbnail) } }
        guard let schedule = try? await ScheduleStore.shared.schedule(channel.slug),
              let target = target(in: schedule, moment: moment) else { return }
        let cards = HomeDay.cards(schedule.broadcasts, now: .now)
        await withTaskGroup { group in
            for card in cards.drop(while: { $0.id != target.id }).prefix(3) {
                group.addTask { _ = await ImageStore.shared.image(for: card.imageRequest, size: .thumbnail) }
            }
        }
    }

    private static func prepareImages(in cards: [Broadcast], after card: Broadcast) {
        guard let index = cards.firstIndex(of: card) else { return }
        for other in cards[max(0, index - 2)..<min(cards.count, index + 4)] where other != card {
            guard ImageStore.shared.cached(other.imageRequest, size: .thumbnail) == nil, !ImageStore.shared.isMissing(other.imageRequest) else { continue }
            Task { await ImageStore.shared.image(for: other.imageRequest, size: .thumbnail) }
        }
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
                ProgramImage(request: broadcast.imageRequest) { image, isLoading in
                    if let image {
                        image.resizable().scaledToFill()
                    } else if !isLoading {
                        // Seulement quand aucune image n'existe, pour ne pas la remplacer ensuite.
                        Image(systemName: genre.symbol)
                            .font(.title2)
                            .foregroundStyle(genre.color)
                    }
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
