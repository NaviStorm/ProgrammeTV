import SwiftUI

/// Grille d'une chaîne : aujourd'hui, demain, et les soirées de la semaine.
struct ChannelView: View {
    private enum Page: String, CaseIterable, Identifiable {
        case today = "Aujourd'hui"
        case tomorrow = "Demain"
        case week = "Soirées"
        var id: Self { self }
    }

    let channel: Channel
    @State private var page = Page.today
    @State private var today = Loadable<ChannelSchedule>.loading
    @State private var tomorrow = Loadable<ChannelSchedule>.loading

    var body: some View {
        VStack(spacing: 0) {
            Picker("Période", selection: $page) {
                ForEach(Page.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            .padding(.vertical, 8)

            LoadableView(state: page == .tomorrow ? tomorrow : today, retry: { await load() }) { schedule in
                if page == .week {
                    WeekList(evenings: schedule.upcomingEvenings)
                } else {
                    DayList(broadcasts: schedule.broadcasts, scrollsToLive: page == .today)
                        .id(page)
                        .refreshable { await load(refresh: true) }
                }
            }
        }
        .navigationTitle(channel.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { FavoriteButton(channel: channel).labelStyle(.iconOnly) }
        .task(id: page) { await load() }
    }

    private func load(refresh: Bool = false) async {
        let slug = channel.slug
        if page == .tomorrow {
            tomorrow.update(with: await capture {
                try await GuideService.shared.schedule(channel: slug, day: .tomorrow, refresh: refresh)
            })
        } else {
            today.update(with: await capture {
                try await GuideService.shared.schedule(channel: slug, day: .today, refresh: refresh)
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
                description: Text("guidetvplus.com ne publie pas la grille de cette chaîne pour ce jour.")
            )
        } else {
            ScrollViewReader { proxy in
                TimelineView(.everyMinute) { context in
                    List(broadcasts) { broadcast in
                        row(broadcast, now: context.date)
                    }
                    .listStyle(.plain)
                }
                .onAppear {
                    if scrollsToLive, let live = broadcasts.first(where: { $0.isLive(at: .now) }) {
                        proxy.scrollTo(live.id, anchor: .top)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func row(_ broadcast: Broadcast, now: Date) -> some View {
        if let slug = broadcast.programSlug {
            NavigationLink {
                ProgramView(slug: slug, title: broadcast.title, imageURL: broadcast.imageURL)
            } label: {
                BroadcastRow(broadcast: broadcast, now: now)
            }
        } else {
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
                Thumbnail(url: broadcast.imageURL)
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

private struct WeekList: View {
    let evenings: [UpcomingEvening]

    var body: some View {
        if evenings.isEmpty {
            ContentUnavailableView(
                "Pas de soirée annoncée",
                systemImage: "calendar",
                description: Text("guidetvplus.com ne publie pas les prochaines soirées de cette chaîne.")
            )
        } else {
            List(evenings) { evening in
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
