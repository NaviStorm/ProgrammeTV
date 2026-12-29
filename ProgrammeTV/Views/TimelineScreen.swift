import SwiftUI

/// Page d'accueil : les chaînes en lignes, les heures en colonnes.
struct TimelineScreen: View {
    private enum Filter: String, CaseIterable, Identifiable {
        case tnt = "TNT"
        case favorites = "Favoris"
        case all = "Toutes"
        var id: Self { self }
    }

    private enum Period: String, CaseIterable, Identifiable {
        case now = "Maintenant"
        case morning = "Matin"
        case afternoon = "Après-midi"
        case evening = "Soirée"
        var id: Self { self }

        /// Heure affichée au bord gauche ; `nil` pour l'heure actuelle.
        var hour: Double? {
            switch self {
            case .now: nil
            case .morning: 6
            case .afternoon: 13
            case .evening: 20.75
            }
        }
    }

    @Environment(Favorites.self) private var favorites
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @AppStorage("timelineFilter") private var filter = Filter.tnt
    @State private var state = Loadable<DayGrid>.loading
    @State private var period: Period? = .now
    @State private var position = ScrollPosition()
    @State private var verticalOffset: CGFloat = 0
    @State private var isRefreshing = false

    private struct LoadKey: Equatable {
        let phase: ScenePhase
        let favorites: Set<String>
    }

    var body: some View {
        NavigationStack {
            LoadableView(state: state, retry: { await load() }) { grid in
                // En paysage, la hauteur manque : tout tient sur une ligne au-dessus de la grille.
                let isShort = verticalSizeClass == .compact
                VStack(spacing: 0) {
                    HStack(spacing: 16) {
                        filterMenu
                        if isShort { periodBar(grid) } else { Spacer() }
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 8)
                    let rows = visibleRows(grid)
                    if rows.isEmpty {
                        NoFavoritesView()
                    } else {
                        TimelineView(.everyMinute) { context in
                            TimelineGrid(dayStart: grid.dayStart, rows: rows, now: context.date, position: $position)
                        }
                        .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { _, offset in
                            verticalOffset = offset
                        }
                        .onScrollPhaseChange { _, phase in
                            if phase == .interacting { period = nil }
                        }
                        .onAppear { scroll(to: period ?? .now, in: grid) }
                    }
                    if !isShort {
                        periodBar(grid)
                            .padding(.horizontal)
                            .padding(.vertical, 8)
                    }
                }
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Timeline")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: Channel.self) { ChannelView(channel: $0) }
            .navigationDestination(for: Broadcast.self) { broadcast in
                ProgramView(slug: broadcast.programSlug ?? "", title: broadcast.title, imageURL: broadcast.imageURL)
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Actualiser", systemImage: "arrow.clockwise") {
                        Task {
                            isRefreshing = true
                            await load(refresh: true)
                            isRefreshing = false
                        }
                    }
                    .disabled(isRefreshing)
                }
            }
        }
        .task(id: LoadKey(phase: scenePhase, favorites: favorites.slugs)) {
            if scenePhase == .active { await load() }
        }
    }

    private var filterMenu: some View {
        Menu {
            Picker("Chaînes", selection: $filter) {
                ForEach(Filter.allCases) { Text($0.rawValue).tag($0) }
            }
        } label: {
            HStack(spacing: 8) {
                Text(filter.rawValue)
                Image(systemName: "chevron.down").imageScale(.small)
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Color(.systemBackground))
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(Color.accentColor, in: .capsule)
        }
        .accessibilityLabel("Chaînes affichées : \(filter.rawValue)")
    }

    private func periodBar(_ grid: DayGrid) -> some View {
        HStack(spacing: 0) {
            ForEach(Period.allCases) { item in
                let isSelected = item == period
                Button {
                    withAnimation { scroll(to: item, in: grid) }
                    period = item
                } label: {
                    Text(item.rawValue)
                        .font(.subheadline.weight(isSelected ? .semibold : .regular))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .foregroundStyle(isSelected ? Color(.systemBackground) : Color.primary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(isSelected ? Color.accentColor : .clear, in: .capsule)
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(2)
        .background(Color(.systemFill), in: .capsule)
    }

    private func visibleRows(_ grid: DayGrid) -> [Evening] {
        switch filter {
        case .tnt: grid.rows.filter { $0.channel.number != nil }
        case .favorites: grid.rows.filter { favorites.contains($0.channel) }
        case .all: grid.rows
        }
    }

    private func scroll(to period: Period, in grid: DayGrid) {
        let offset: CGFloat
        if let hour = period.hour {
            offset = hour * 60 * TimelineGrid.pointsPerMinute
        } else {
            // Laisse voir un peu de ce qui précède la ligne rouge.
            offset = TimelineGrid.x(.now, from: grid.dayStart) - 100
        }
        // La hauteur est redonnée, sinon la liste des chaînes repartirait du haut.
        position.scrollTo(point: CGPoint(x: max(0, offset), y: max(0, verticalOffset)))
    }

    private func load(refresh: Bool = false) async {
        let slugs = favorites.slugs
        state.update(with: await capture {
            try await GuideService.shared.dayGrid(favorites: slugs, refresh: refresh)
        })
    }
}

/// La grille défile dans les deux sens. Les heures restent en haut (en-tête épinglé)
/// et les logos à gauche (décalés de la valeur du défilement).
private struct TimelineGrid: View {
    static let pointsPerMinute: CGFloat = 4
    static let width = CGFloat(DayGrid.duration / 60) * pointsPerMinute

    static func x(_ date: Date, from dayStart: Date) -> CGFloat {
        CGFloat(date.timeIntervalSince(dayStart) / 60) * pointsPerMinute
    }

    let dayStart: Date
    let rows: [Evening]
    let now: Date
    @Binding var position: ScrollPosition
    @ScaledMetric private var rowHeight: CGFloat = 78
    @ScaledMetric private var headerHeight: CGFloat = 26
    private let logoWidth: CGFloat = 64

    var body: some View {
        ScrollView([.horizontal, .vertical]) {
            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionHeaders) {
                Section {
                    ForEach(rows) { row in
                        ChannelLane(
                            row: row, dayStart: dayStart, now: now,
                            logoWidth: logoWidth, height: rowHeight
                        )
                    }
                } header: {
                    hours
                }
            }
            .frame(width: logoWidth + Self.width)
        }
        .scrollPosition($position)
        .scrollIndicators(.hidden)
        .defaultScrollAnchor(.topLeading)
        // Sans cela, les blocs dépassent à gauche des logos en paysage.
        .clipped()
    }

    private var hours: some View {
        ZStack(alignment: .leading) {
            Color(.systemGroupedBackground)
            ForEach(0..<Int(DayGrid.duration / 1800), id: \.self) { half in
                let date = dayStart.addingTimeInterval(Double(half) * 1800)
                HStack(spacing: 6) {
                    Rectangle().fill(.quaternary).frame(width: 1)
                    Text(ParisTime.hour(date))
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                .offset(x: logoWidth + Self.x(date, from: dayStart))
            }
            Color(.systemGroupedBackground)
                .frame(width: logoWidth)
                .stickyLeading()
        }
        .frame(width: logoWidth + Self.width, height: headerHeight)
        .accessibilityHidden(true)
    }
}

private struct ChannelLane: View {
    let row: Evening
    let dayStart: Date
    let now: Date
    let logoWidth: CGFloat
    let height: CGFloat

    var body: some View {
        ZStack(alignment: .leading) {
            ForEach(row.broadcasts) { broadcast in
                block(broadcast)
            }
            ForEach(0..<Int(DayGrid.duration / 3600), id: \.self) { hour in
                Rectangle()
                    .fill(.primary.opacity(0.08))
                    .frame(width: 1)
                    .offset(x: logoWidth + CGFloat(hour) * 60 * TimelineGrid.pointsPerMinute)
            }
            .allowsHitTesting(false)
            Rectangle()
                .fill(.red.opacity(0.8))
                .frame(width: 2)
                .offset(x: logoWidth + TimelineGrid.x(now, from: dayStart))
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            logo.stickyLeading()
        }
        .frame(width: logoWidth + TimelineGrid.width, height: height, alignment: .leading)
        .clipped()
    }

    private var logo: some View {
        NavigationLink(value: row.channel) {
            VStack(spacing: 2) {
                ChannelLogo(channel: row.channel, width: 52)
                if let number = row.channel.number {
                    Text("(\(number))").font(.caption2).foregroundStyle(.black.opacity(0.6))
                }
            }
            .frame(width: logoWidth, height: height - 6)
            .background(.white, in: .rect(cornerRadius: 10))
            .frame(height: height)
            .background(Color(.systemGroupedBackground))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(row.channel.name)
    }

    @ViewBuilder
    private func block(_ broadcast: Broadcast) -> some View {
        let start = max(0, TimelineGrid.x(broadcast.start, from: dayStart))
        let end = min(TimelineGrid.width, TimelineGrid.x(broadcast.end ?? broadcast.start, from: dayStart))
        if end > start {
            let width = end - start
            Group {
                if broadcast.programSlug != nil {
                    NavigationLink(value: broadcast) { blockLabel(broadcast, width: width) }
                } else {
                    NavigationLink(value: row.channel) { blockLabel(broadcast, width: width) }
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(row.channel.name), \(ParisTime.range(broadcast)), \(broadcast.title)")
            .offset(x: logoWidth + start)
        }
    }

    private func blockLabel(_ broadcast: Broadcast, width: CGFloat) -> some View {
        let isPast = broadcast.end.map { $0 <= now } ?? false
        let isLive = broadcast.isLive(at: now)
        let blockWidth = max(1, width - 3)
        let logoWidth = logoWidth
        return ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 10)
                .fill(isLive ? AnyShapeStyle(Color.accentColor.opacity(0.22)) : AnyShapeStyle(Color(.secondarySystemGroupedBackground)))
            // Trop court pour un texte lisible : le bloc reste touchable.
            if blockWidth >= 44 {
                VStack(alignment: .leading, spacing: 6) {
                    Text(ParisTime.hour(broadcast.start))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Text(broadcast.title)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(2)
                }
                .padding(.horizontal, 8)
                .frame(maxWidth: min(blockWidth, 240), alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                // Le titre d'un programme déjà commencé reste visible à côté du logo.
                .visualEffect { content, proxy in
                    let hidden = logoWidth - proxy.frame(in: .scrollView).minX
                    return content.offset(x: min(max(0, hidden), max(0, blockWidth - proxy.size.width)))
                }
            }
        }
        .frame(width: blockWidth, height: height - 6)
        .clipShape(.rect(cornerRadius: 10))
        .opacity(isPast ? 0.5 : 1)
        .contentShape(.rect)
    }
}

private extension View {
    /// Garde la vue au bord gauche pendant le défilement horizontal.
    func stickyLeading() -> some View {
        visualEffect { content, proxy in
            content.offset(x: max(0, -proxy.frame(in: .scrollView).minX))
        }
    }
}
