import SwiftUI

/// Page d'accueil : la journée de chaque chaîne sur un même axe horaire.
struct TimelineScreen: View {
    private enum Filter: String, CaseIterable, Identifiable {
        case tnt = "TNT"
        case favorites = "Favoris"
        case all = "Toutes les chaînes"
        var id: Self { self }
    }

    private static let jumps: [(label: String, hour: Double)] = [
        ("6 h", 6), ("9 h", 9), ("12 h", 12), ("14 h", 14), ("18 h", 18), ("21 h", 21), ("23 h", 23),
    ]

    @Environment(Favorites.self) private var favorites
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("timelineFilter") private var filter = Filter.tnt
    @State private var state = Loadable<DayGrid>.loading
    @State private var position = ScrollPosition()
    @State private var viewport = Viewport()

    private struct Viewport: Equatable {
        var x: CGFloat = 0
        var y: CGFloat = 0
        var width: CGFloat = 0
    }

    private struct LoadKey: Equatable {
        let phase: ScenePhase
        let favorites: Set<String>
    }

    var body: some View {
        NavigationStack {
            LoadableView(state: state, retry: { await load() }) { grid in
                let rows = visibleRows(grid)
                if rows.isEmpty {
                    NoFavoritesView()
                } else {
                    TimelineView(.everyMinute) { context in
                        timeline(grid, rows: rows, now: context.date)
                    }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: Channel.self) { ChannelView(channel: $0) }
            .navigationDestination(for: Broadcast.self) { broadcast in
                ProgramView(slug: broadcast.programSlug ?? "", title: broadcast.title, imageURL: broadcast.imageURL)
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu("Aller à", systemImage: "clock") {
                        ForEach(Self.jumps, id: \.hour) { jump in
                            Button(jump.label) {
                                scroll(to: jump.hour * 60 * TimelineGrid.pointsPerMinute)
                            }
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu("Chaînes affichées", systemImage: "line.3.horizontal.decrease") {
                        Picker("Chaînes affichées", selection: $filter) {
                            ForEach(Filter.allCases) { Text($0.rawValue).tag($0) }
                        }
                        Button("Actualiser", systemImage: "arrow.clockwise") {
                            Task { await load(refresh: true) }
                        }
                    }
                }
            }
        }
        .task(id: LoadKey(phase: scenePhase, favorites: favorites.slugs)) {
            if scenePhase == .active { await load() }
        }
    }

    private func timeline(_ grid: DayGrid, rows: [Evening], now: Date) -> some View {
        let nowX = TimelineGrid.x(now, from: grid.dayStart)
        let isNowVisible = viewport.width == 0 || (viewport.x...viewport.x + viewport.width).contains(nowX)
        return TimelineGrid(dayStart: grid.dayStart, rows: rows, now: now, position: $position)
            .onScrollGeometryChange(for: Viewport.self) { geometry in
                Viewport(
                    x: geometry.contentOffset.x,
                    y: geometry.contentOffset.y + geometry.contentInsets.top,
                    width: geometry.containerSize.width
                )
            } action: { _, new in
                viewport = new
            }
            .onAppear { position.scrollTo(point: CGPoint(x: max(0, nowX - 60), y: viewport.y)) }
            .overlay(alignment: .bottomTrailing) {
                if !isNowVisible {
                    Button {
                        scroll(to: nowX - 60)
                    } label: {
                        Label("En direct", systemImage: nowX < viewport.x ? "arrow.left" : "arrow.right")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color(.systemBackground))
                    }
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
                    .padding()
                }
            }
    }

    private var title: String {
        guard let day = state.value?.dayStart else { return "Aujourd'hui" }
        var style = Date.FormatStyle(date: .omitted, time: .omitted, locale: Locale(identifier: "fr_FR"), timeZone: ParisTime.timeZone)
        style = style.weekday(.wide).day().month(.wide)
        let text = day.formatted(style)
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    private func visibleRows(_ grid: DayGrid) -> [Evening] {
        switch filter {
        case .tnt: grid.rows.filter { $0.channel.number != nil }
        case .favorites: grid.rows.filter { favorites.contains($0.channel) }
        case .all: grid.rows
        }
    }

    /// Change d'heure sans perdre la chaîne affichée.
    private func scroll(to x: CGFloat) {
        withAnimation { position.scrollTo(point: CGPoint(x: max(0, x), y: max(0, viewport.y))) }
    }

    private func load(refresh: Bool = false) async {
        let slugs = favorites.slugs
        state.update(with: await capture {
            try await GuideService.shared.dayGrid(favorites: slugs, refresh: refresh)
        })
    }
}

/// La grille défile dans les deux sens. Les heures restent en haut ; le nom de
/// chaque chaîne reste à gauche, au-dessus de ses programmes.
private struct TimelineGrid: View {
    static let pointsPerMinute: CGFloat = 3.2
    static let width = CGFloat(DayGrid.duration / 60) * pointsPerMinute

    static func x(_ date: Date, from dayStart: Date) -> CGFloat {
        CGFloat(date.timeIntervalSince(dayStart) / 60) * pointsPerMinute
    }

    let dayStart: Date
    let rows: [Evening]
    let now: Date
    @Binding var position: ScrollPosition
    @ScaledMetric private var blockHeight: CGFloat = 62
    @ScaledMetric private var nameHeight: CGFloat = 34
    @ScaledMetric private var headerHeight: CGFloat = 32

    var body: some View {
        ScrollView([.horizontal, .vertical]) {
            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionHeaders) {
                Section {
                    ForEach(rows) { row in
                        ChannelLane(row: row, dayStart: dayStart, now: now, nameHeight: nameHeight, blockHeight: blockHeight)
                    }
                } header: {
                    hours
                }
            }
            .frame(width: Self.width)
        }
        .scrollPosition($position)
        .scrollIndicators(.hidden)
        .defaultScrollAnchor(.topLeading)
        // Sans cela, les blocs dépassent à gauche des noms en paysage.
        .clipped()
    }

    private var hours: some View {
        ZStack(alignment: .leading) {
            Color(.systemBackground)
            ForEach(0..<Int(DayGrid.duration / 3600), id: \.self) { hour in
                Text("\(hour % 24) h")
                    .font(.footnote.weight(.medium).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .offset(x: CGFloat(hour) * 60 * Self.pointsPerMinute + 4)
            }
            // Bulle de l'heure actuelle, à l'aplomb de l'avancement des programmes en cours.
            Text(ParisTime.hour(now))
                .font(.footnote.bold().monospacedDigit())
                .foregroundStyle(Color(.systemBackground))
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color.primary, in: .capsule)
                .fixedSize()
                .frame(width: 0)
                .offset(x: Self.x(now, from: dayStart))
        }
        .frame(width: Self.width, height: headerHeight)
        .accessibilityHidden(true)
    }
}

private struct ChannelLane: View {
    let row: Evening
    let dayStart: Date
    let now: Date
    let nameHeight: CGFloat
    let blockHeight: CGFloat
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            name
            ZStack(alignment: .leading) {
                ForEach(row.broadcasts) { block($0) }
            }
            .frame(width: TimelineGrid.width, height: blockHeight, alignment: .leading)
        }
        .padding(.bottom, 10)
        .clipped()
    }

    private var name: some View {
        NavigationLink(value: row.channel) {
            HStack(spacing: 8) {
                ChannelLogo(channel: row.channel, width: 34)
                Text(row.channel.name).font(.subheadline.weight(.semibold))
                Image(systemName: "chevron.right").font(.caption2.bold()).foregroundStyle(.tertiary)
            }
            .padding(.trailing, 8)
            .frame(height: nameHeight)
            .background(Color(.systemBackground))
            .padding(.leading, 12)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Grille de \(row.channel.name)")
        // Le nom reste au bord gauche pendant le défilement horizontal.
        .visualEffect { content, proxy in
            content.offset(x: max(0, -proxy.frame(in: .scrollView).minX))
        }
    }

    @ViewBuilder
    private func block(_ broadcast: Broadcast) -> some View {
        let start = max(0, TimelineGrid.x(broadcast.start, from: dayStart))
        let end = min(TimelineGrid.width, TimelineGrid.x(broadcast.end ?? broadcast.start, from: dayStart))
        if end > start {
            Group {
                if broadcast.programSlug != nil {
                    NavigationLink(value: broadcast) { blockLabel(broadcast, width: end - start) }
                } else {
                    NavigationLink(value: row.channel) { blockLabel(broadcast, width: end - start) }
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel([row.channel.name, ParisTime.range(broadcast), broadcast.title, broadcast.category]
                .compactMap { $0 }.joined(separator: ", "))
            .offset(x: start)
        }
    }

    private func blockLabel(_ broadcast: Broadcast, width: CGFloat) -> some View {
        let isPast = broadcast.end.map { $0 <= now } ?? false
        let color = Genre(broadcast.category).color
        let blockWidth = max(1, width - 2)
        let isDark = colorScheme == .dark
        return ZStack(alignment: .leading) {
            color.opacity(isPast ? (isDark ? 0.18 : 0.07) : (isDark ? 0.34 : 0.16))
            // La part déjà diffusée est plus soutenue.
            if let progress = broadcast.progress(at: now) {
                color.opacity(isDark ? 0.35 : 0.2).frame(width: blockWidth * progress)
            }
            // Trop court pour un texte lisible : le bloc reste touchable.
            if blockWidth >= 44 {
                VStack(alignment: .leading, spacing: 3) {
                    Text(broadcast.title)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(2)
                    Text([ParisTime.hour(broadcast.start), broadcast.category].compactMap { $0 }.joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .padding(.horizontal, 10)
                .fixedSize(horizontal: false, vertical: true)
                .opacity(isPast ? 0.6 : 1)
                // Le titre d'un programme déjà commencé reste visible au bord gauche.
                .visualEffect { content, proxy in
                    let hidden = -proxy.frame(in: .scrollView).minX
                    return content.offset(x: min(max(0, hidden), max(0, blockWidth - proxy.size.width)))
                }
            }
        }
        .frame(width: blockWidth, height: blockHeight, alignment: .leading)
        .clipShape(.rect(cornerRadius: 6))
        .contentShape(.rect)
    }
}
