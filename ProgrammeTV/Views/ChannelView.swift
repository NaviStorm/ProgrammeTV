import SwiftUI

/// Grille d'une chaîne : ses soirées, puis chaque jour disponible.
/// Le site publie aujourd'hui et demain ; les jours suivants viennent du fichier XML TV Fr.
struct ChannelView: View {
    private enum Page: Hashable {
        case evenings
        case day(Date)
    }

    let channel: Channel
    @State private var firstDay: Date
    @State private var page: Page
    @State private var today = Loadable<ChannelSchedule>.loading
    @State private var tomorrow = Loadable<ChannelSchedule>.loading
    @State private var days: [GuideDay] = []

    init(channel: Channel) {
        self.channel = channel
        let day = ParisTime.calendar.startOfDay(for: .now)
        _firstDay = State(initialValue: day)
        _page = State(initialValue: .day(day))
    }

    private var secondDay: Date { ParisTime.calendar.date(byAdding: .day, value: 1, to: firstDay) ?? firstDay }

    private var pages: [Page] {
        [.evenings, .day(firstDay), .day(secondDay)] + days.filter { $0.date > secondDay }.map { .day($0.date) }
    }

    var body: some View {
        VStack(spacing: 0) {
            ChoiceBar(choices: pages, selection: page, title: { title($0) }, spokenTitle: { title($0, isShort: false) }) { page = $0 }
            switch page {
            case .evenings:
                LoadableView(state: today, retry: { await load() }) { schedule in
                    EveningsList(days: evenings(schedule), announced: schedule.upcomingEvenings)
                }
            case .day(firstDay):
                LoadableView(state: today, retry: { await load() }) { list($0.broadcasts, date: firstDay) }
            case .day(secondDay):
                LoadableView(state: tomorrow, retry: { await load() }) { list($0.broadcasts, date: secondDay) }
            case .day(let date):
                list([], date: date)
            }
        }
        .navigationTitle(channel.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { FavoriteButton(channel: channel).labelStyle(.iconOnly) }
        .task(id: page) { await load() }
        .task {
            // Au premier lancement, le fichier des jours suivants peut arriver après la page.
            if await XMLTVGuide.shared.update() { await load() }
        }
    }

    private func title(_ page: Page, isShort: Bool = true) -> String {
        switch page {
        case .evenings: "Soirées"
        case .day(let date): isShort && date > secondDay ? ParisTime.shortDay(date) : ParisTime.day(date)
        }
    }

    /// La grille du site, ou celle du fichier XML TV Fr si le site n'a rien pour ce jour.
    private func list(_ broadcasts: [Broadcast], date: Date) -> some View {
        DayList(
            broadcasts: broadcasts.isEmpty ? days.first { $0.date == date }?.broadcasts ?? [] : broadcasts,
            scrollsToLive: date == firstDay
        )
        .id(date)
        .refreshable { await load(refresh: true) }
    }

    private func evenings(_ schedule: ChannelSchedule) -> [GuideDay] {
        guard !days.isEmpty else { return [] }
        // La grille peut commencer par un programme de la veille, encore en cours après minuit.
        let tonight = GuideDay(date: firstDay, broadcasts: schedule.broadcasts.filter { $0.start >= firstDay })
        let all = schedule.broadcasts.isEmpty ? days : [tonight] + days.filter { $0.date > firstDay }
        return all.filter { !$0.evening.isEmpty }
    }

    private func load(refresh: Bool = false) async {
        let slug = channel.slug
        let day = ParisTime.calendar.startOfDay(for: .now)
        if day != firstDay {
            // L'app est restée ouverte après minuit.
            firstDay = day
            if case .day(let date) = page, date < day { page = .day(day) }
        }
        today.update(with: await capture {
            try await GuideService.shared.schedule(channel: slug, day: .today, refresh: refresh)
        })
        if let schedule = today.value {
            days = await XMLTVGuide.shared.days(like: schedule, channel: slug)
        }
        if page == .day(secondDay) {
            tomorrow.update(with: await capture {
                try await GuideService.shared.schedule(channel: slug, day: .tomorrow, refresh: refresh)
            })
        }
    }
}

private struct DayList: View {
    let broadcasts: [Broadcast]
    let scrollsToLive: Bool

    var body: some View {
        if broadcasts.isEmpty {
            ContentUnavailableView(
                "Pas de programme",
                systemImage: "tv.slash",
                description: Text("La grille de cette chaîne n'est pas publiée pour ce jour.")
            )
        } else {
            ScrollViewReader { proxy in
                TimelineView(.everyMinute) { context in
                    List {
                        ForEach(broadcasts) { BroadcastLink(broadcast: $0, now: context.date) }
                        SourceFooter().listRowSeparator(.hidden)
                    }
                    .listStyle(.plain)
                }
                .task { await prepareImages() }
                .onAppear {
                    if scrollsToLive, let live = broadcasts.first(where: { $0.isLive(at: .now) }) {
                        proxy.scrollTo(live.id, anchor: .top)
                    }
                }
            }
        }
    }

    /// Prépare les vignettes de la suite de la journée, sans interroger les fiches du site.
    private func prepareImages() async {
        let coming = scrollsToLive ? Array(broadcasts.drop { ($0.end ?? $0.start) < .now }) : broadcasts
        for broadcast in coming.prefix(25) {
            guard !Task.isCancelled else { return }
            if let url = broadcast.imageURL ?? broadcast.complement?.imageURL { _ = try? await ImageStore.shared.image(url, size: .thumbnail) }
        }
    }
}

private struct BroadcastLink: View {
    let broadcast: Broadcast
    let now: Date

    var body: some View {
        NavigationLink {
            ProgramView(slug: broadcast.programSlug, title: broadcast.title, imageURL: broadcast.imageURL, broadcast: broadcast)
        } label: {
            BroadcastRow(broadcast: broadcast, now: now)
        }
    }
}

private struct BroadcastRow: View {
    let broadcast: Broadcast
    let now: Date

    var body: some View {
        let isPast = broadcast.end.map { $0 <= now } ?? false
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(ParisTime.range(broadcast))
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(.secondary)
                        if broadcast.isLive(at: now) {
                            Text("En direct").font(.caption.bold()).foregroundStyle(Color.accentColor)
                        }
                    }
                    Text(broadcast.title).font(.headline)
                    if let subtitle = broadcast.subtitle { Text(subtitle).font(.subheadline) }
                    if let category = broadcast.category {
                        Text(category).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
                Thumbnail(request: broadcast.imageRequest)
            }
            if let progress = broadcast.progress(at: now) {
                ProgressView(value: progress).accessibilityLabel("Avancement")
            }
            if let summary = broadcast.summary {
                Text(summary).font(.footnote).foregroundStyle(.secondary).lineLimit(3)
            }
        }
        .padding(.vertical, 4)
        .opacity(isPast ? 0.5 : 1)
        .accessibilityElement(children: .combine)
    }
}

/// Les soirées, jour par jour. Sans le fichier XML TV Fr, seulement les titres annoncés par le site.
private struct EveningsList: View {
    let days: [GuideDay]
    let announced: [UpcomingEvening]

    var body: some View {
        if !days.isEmpty {
            TimelineView(.everyMinute) { context in
                List {
                    ForEach(days) { day in
                        Section(ParisTime.day(day.date)) {
                            ForEach(day.evening) { BroadcastLink(broadcast: $0, now: context.date) }
                        }
                    }
                    SourceFooter().listRowSeparator(.hidden)
                }
                .listStyle(.plain)
            }
        } else if announced.isEmpty {
            ContentUnavailableView(
                "Pas de soirée annoncée",
                systemImage: "calendar",
                description: Text("guidetvplus.com ne publie pas les prochaines soirées de cette chaîne.")
            )
        } else {
            List(announced) { evening in
                if let slug = evening.programSlug {
                    NavigationLink {
                        ProgramView(slug: slug, title: evening.title, imageURL: nil)
                    } label: {
                        row(evening)
                    }
                } else {
                    row(evening)
                }
            }
            .listStyle(.plain)
        }
    }

    private func row(_ evening: UpcomingEvening) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(evening.when).font(.subheadline).foregroundStyle(.secondary)
            Text(evening.title).font(.headline)
        }
        .padding(.vertical, 4)
    }
}
