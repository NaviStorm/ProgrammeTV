import SwiftUI

/// Les films, les séries ou les documentaires, en ce moment et jusqu'au dernier jour connu.
struct FictionView: View {
    /// Tout ce qui change la liste.
    private struct Query: Equatable {
        let kind: FictionKind
        let span: FictionSpan
        let channels: [Channel]
        let version: Int
    }

    static let kindKey = "fictionKind"

    @Environment(Favorites.self) private var favorites
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(Self.kindKey) private var kind = FictionKind.film
    @AppStorage("fictionChannels") private var filter = ChannelFilter.tnt
    @State private var span: FictionSpan = StartView.current.weekKind == nil ? .now : .week
    @State private var state = Loadable<[NowPlaying]>.loading
    @State private var dates: [Date] = []
    @State private var days: [FictionDay]?
    /// Change quand les données sont à relire.
    @State private var version = 0
    @State private var isUpdating = true

    private var spans: [FictionSpan] { [.now] + (dates.isEmpty ? [] : [.week]) + dates.map { .day($0) } }

    var body: some View {
        SplitScreen {
            LoadableView(state: state, retry: { await load() }) { items in
                let channels = filter.select(items.map(\.channel), favorites: favorites)
                VStack(spacing: 0) {
                    Picker("Type", selection: $kind) {
                        ForEach(FictionKind.allCases) { Text($0.plural).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal)
                    .padding(.top, 8)
                    ChoiceBar(choices: spans, selection: span, title: { title($0, isShort: true) }, spokenTitle: { title($0, isShort: false) }) { span = $0 }
                    list
                }
                .task(id: Query(kind: kind, span: span, channels: channels, version: version)) {
                    let found = await XMLTVGuide.shared.fictions(kind, span: span, channels: channels, playing: items)
                    guard !Task.isCancelled else { return }
                    days = found
                }
            }
            .navigationTitle(filter.rawValue)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu("Choisir les chaînes", systemImage: "line.3.horizontal.decrease") { ChannelFilterPicker(selection: $filter) }
                }
            }
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            await load()
            isUpdating = true
            if await XMLTVGuide.shared.update() { await load() }
            isUpdating = false
        }
    }

    @ViewBuilder
    private var list: some View {
        if let days {
            List {
                ForEach(days) { day in
                    Section {
                        ForEach(Array(day.showings.enumerated()), id: \.element.id) { index, showing in
                            NavigationLink(value: showing.first) { ShowingRow(showing: showing) }
                                .onAppear { prepareImages(day.showings.dropFirst(index + 1).prefix(8)) }
                        }
                    } header: {
                        if span == .week { Text(ParisTime.day(day.date)) }
                    }
                }
                if !days.isEmpty { SourceFooter().listRowSeparator(.hidden) }
            }
            .listStyle(.plain)
            // Un autre choix repart du haut de la liste.
            .id([AnyHashable(span), AnyHashable(kind), AnyHashable(filter)])
            .overlay { if days.isEmpty { empty } }
            .refreshable {
                await load(refresh: true)
            }
        } else {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private var empty: some View {
        if filter == .favorites, favorites.slugs.isEmpty {
            NoFavoritesView()
        } else {
            ContentUnavailableView(
                kind == .series ? "Aucune série" : "Aucun \(kind.rawValue.lowercased())",
                systemImage: AppTab.fiction.symbol,
                description: Text(dates.isEmpty && isUpdating ? "Le guide de la semaine se télécharge…"
                    : dates.isEmpty ? "Le guide de la semaine se télécharge une fois par jour, en Wi-Fi."
                    : "Rien d'annoncé sur ces chaînes pour ce choix.")
            )
        }
    }

    private func title(_ span: FictionSpan, isShort: Bool) -> String {
        switch span {
        case .now: "En ce moment"
        case .week: "Toute la semaine"
        case .day(let date):
            isShort && !["Aujourd'hui", "Demain"].contains(ParisTime.day(date)) ? ParisTime.shortDay(date) : ParisTime.day(date)
        }
    }

    private func prepareImages(_ showings: ArraySlice<Showing>) {
        for showing in showings {
            guard let url = showing.first.imageURL ?? showing.first.complement?.imageURL,
                  ImageStore.shared.cached(url, size: .thumbnail) == nil else { continue }
            Task { try? await ImageStore.shared.image(url, size: .thumbnail) }
        }
    }

    private func load(refresh: Bool = false) async {
        state.update(with: await capture { try await GuideService.shared.nowPlaying(refresh: refresh) })
        dates = await XMLTVGuide.shared.dates()
        if case .day(let date) = span, !dates.contains(date) { span = .now }
        version += 1
    }
}

private struct ShowingRow: View {
    let showing: Showing

    var body: some View {
        let broadcast = showing.first
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    ChannelLogo(channel: showing.channel, width: 32)
                    Text(showing.channel.name).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Text(broadcast.title).font(.headline)
                TimelineView(.everyMinute) { context in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(ParisTime.range(broadcast))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(broadcast.isLive(at: context.date) ? Color.accentColor : Color.secondary)
                        if let progress = broadcast.progress(at: context.date) {
                            ProgressView(value: progress).accessibilityLabel("Avancement")
                        }
                    }
                }
                if let details { Text(details).font(.caption).foregroundStyle(.secondary) }
                if let others { Text(others).font(.caption).foregroundStyle(.secondary) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Thumbnail(request: broadcast.imageRequest)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private var details: String? {
        let parts = [showing.first.category, showing.first.complement?.year.map(String.init)].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// « Autres épisodes à 22:00, 22:50 », ou « Aussi à » pour un documentaire
    private var others: String? {
        let times = showing.broadcasts.dropFirst().map { ParisTime.hour($0.start) }
        guard !times.isEmpty else { return nil }
        let text = times.prefix(4).joined(separator: ", ")
        let start = showing.first.kind != FictionKind.series.rawValue ? "Aussi à "
            : times.count == 1 ? "Autre épisode à " : "Autres épisodes à "
        return start + text + (times.count > 4 ? "…" : "")
    }
}
