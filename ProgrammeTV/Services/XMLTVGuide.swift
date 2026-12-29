import Foundation
import os

/// Complète les grilles de guidetvplus.com avec le fichier de XML TV Fr, et donne les jours que le site ne publie pas.
/// Le fichier est téléchargé au plus une fois par jour, en Wi-Fi, puis rangé chaîne par chaîne sur l'iPhone.
actor XMLTVGuide {
    static let shared = XMLTVGuide(folder: URL.cachesDirectory.appending(path: "xmltv"))
    static let website = URL(string: "https://xmltvfr.fr")!
    private static let source = URL(string: "https://xmltvfr.fr/xmltv/xmltv_fr.xz")!
    private static let log = Logger(subsystem: "com.tandreuperouges.programmetv", category: "XMLTV")

    /// Un nom peut désigner plusieurs chaînes du fichier (« Arte.fr », « Arte.be »).
    private struct Index: Codable {
        /// Absente des fichiers rangés par une ancienne version de l'app, qui sont alors téléchargés à nouveau.
        var version = 5
        var date: Date
        /// Numéros des fichiers de chaînes, par nom simplifié, les chaînes françaises d'abord.
        var channels: [String: [Int]]
    }

    private let folder: URL
    private var index: Index?
    private var entries: [Int: [XMLTVEntry]] = [:]
    private var running: Task<Bool, Never>?
    private var lastAttempt = Date.distantPast

    init(folder: URL) {
        self.folder = folder
        index = Self.readIndex(in: folder)
    }

    private static func readIndex(in folder: URL) -> Index? {
        let index = try? JSONDecoder().decode(Index.self, from: Data(contentsOf: folder.appending(path: "index.json")))
        return index?.version == 5 ? index : nil
    }

    // MARK: Rapprochement

    /// `day` : le jour de la grille, pour ajouter aussi les programmes de la nuit qui manquent au début.
    func complete(_ schedule: ChannelSchedule, channel slug: String, fillingNightOf day: Date? = nil) -> ChannelSchedule {
        guard let best = best(for: schedule.broadcasts, channel: slug) else { return schedule }
        let night = day.map { Self.night(before: best.broadcasts, day: $0, in: load(best.id)) } ?? []
        return ChannelSchedule(broadcasts: night + best.broadcasts, upcomingEvenings: schedule.upcomingEvenings)
    }

    /// La grille du site commence souvent vers cinq heures : après minuit, le programme en cours n'y est plus.
    static func night(before broadcasts: [Broadcast], day: Date, in entries: [XMLTVEntry]) -> [Broadcast] {
        guard let first = broadcasts.first else { return [] }
        let midnight = ParisTime.calendar.startOfDay(for: day)
        let margin: TimeInterval = 15 * 60
        var seen = Set<Broadcast.ID>()
        return entries.sorted { $0.start < $1.start }.compactMap { entry in
            guard let end = entry.end, end > midnight, entry.start < first.start, end <= first.start.addingTimeInterval(margin),
                  // Le premier programme du site, annoncé quelques minutes plus tôt.
                  key(entry.title) != key(first.title) || first.start.timeIntervalSince(entry.start) > margin else { return nil }
            var broadcast = Broadcast(entry, programSlug: nil)
            broadcast.end = min(end, first.start)
            return seen.insert(broadcast.id).inserted ? broadcast : nil
        }
    }

    /// Tous les jours connus de la chaîne, à partir d'aujourd'hui. `today` sert à reconnaître la chaîne.
    func days(like today: ChannelSchedule, channel slug: String, now: Date = .now) -> [GuideDay] {
        let id: Int
        if today.broadcasts.isEmpty {
            // Rien à comparer : on ne se fie au nom que s'il ne désigne qu'une chaîne.
            guard let ids = index?.channels[Self.key(slug)], ids.count == 1 else { return [] }
            id = ids[0]
        } else {
            guard let best = best(for: today.broadcasts, channel: slug) else { return [] }
            id = best.id
        }
        // Les fiches du site connues par la grille du jour et les soirées annoncées.
        let pages = today.broadcasts.map { ($0.title, $0.programSlug) } + today.upcomingEvenings.map { ($0.title, $0.programSlug) }
        let slugs = Dictionary(pages.compactMap { title, slug in slug.map { (Self.key(title), $0) } }, uniquingKeysWith: { first, _ in first })
        let start = ParisTime.calendar.startOfDay(for: now)
        var seen = Set<Broadcast.ID>()
        let broadcasts = load(id).filter { $0.start >= start }.sorted { $0.start < $1.start }
            .map { Broadcast($0, programSlug: slugs[Self.key($0.title)]) }
            .filter { seen.insert($0.id).inserted }
        return Dictionary(grouping: broadcasts) { ParisTime.calendar.startOfDay(for: $0.start) }
            .map { GuideDay(date: $0, broadcasts: $1) }.sorted { $0.date < $1.date }
    }

    /// Les deux grilles doivent vraiment se ressembler, sinon ce n'est pas la même chaîne.
    private func best(for broadcasts: [Broadcast], channel slug: String) -> (id: Int, broadcasts: [Broadcast])? {
        let results = (index?.channels[Self.key(slug)] ?? []).map { ($0, Self.complete(broadcasts, with: load($0))) }
        guard let (id, best) = results.max(by: { $0.1.matches < $1.1.matches }), best.matches * 2 >= broadcasts.count else { return nil }
        return (id, best.broadcasts)
    }

    /// Même titre, à un quart d'heure près.
    static func complete(_ broadcasts: [Broadcast], with entries: [XMLTVEntry]) -> (broadcasts: [Broadcast], matches: Int) {
        let candidates = entries.map { (entry: $0, title: key($0.title)) }
        var matches = 0
        let result = broadcasts.map { broadcast in
            let title = key(broadcast.title)
            let near = candidates.filter { candidate in
                guard abs(candidate.entry.start.timeIntervalSince(broadcast.start)) <= 15 * 60 else { return false }
                if candidate.title == title { return true }
                return min(candidate.title.count, title.count) > 4 && (candidate.title.contains(title) || title.contains(candidate.title))
            }
            guard let entry = near.min(by: {
                abs($0.entry.start.timeIntervalSince(broadcast.start)) < abs($1.entry.start.timeIntervalSince(broadcast.start))
            })?.entry else { return broadcast }
            matches += 1
            var completed = broadcast
            completed.complement = entry
            if Episode(broadcast.subtitle)?.number == nil, let number = entry.number {
                completed.subtitle = [broadcast.subtitle ?? entry.subtitle, "(\(number))"].compactMap { $0 }.joined(separator: " ")
            } else if broadcast.subtitle == nil {
                completed.subtitle = entry.subtitle
            }
            return completed
        }
        return (result, matches)
    }

    /// « canal-plus-sport », « Canal+ Sport » et « CanalPlusSport » deviennent « canalsport ».
    static func key(_ name: String) -> String {
        name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased()
            .replacing("plus", with: "").filter { $0.isLetter || $0.isNumber }
    }

    private func load(_ id: Int) -> [XMLTVEntry] {
        if let known = entries[id] { return known }
        let read = (try? JSONDecoder().decode([XMLTVEntry].self, from: Data(contentsOf: Self.file(id, in: folder)))) ?? []
        entries[id] = read
        return read
    }

    /// Un numéro plutôt que l'identifiant : deux chaînes ne diffèrent parfois que par une majuscule.
    private static func file(_ id: Int, in folder: URL) -> URL {
        folder.appending(path: "\(id).json")
    }

    // MARK: Films, séries et documentaires

    /// Les films, les séries et les documentaires sont aussi rangés par jour, pour les lister sans ouvrir chaque chaîne.
    private struct FictionEntry: Codable, Sendable {
        let channel: Int
        let entry: XMLTVEntry
    }

    private static func fictionFile(_ day: Date, in folder: URL) -> URL {
        folder.appending(path: "fictions-\(Int(day.timeIntervalSince1970)).json")
    }

    /// Les jours connus, à partir d'aujourd'hui.
    func dates(now: Date = .now) -> [Date] {
        guard index != nil else { return [] }
        let today = ParisTime.calendar.startOfDay(for: now)
        return (0..<15).compactMap { ParisTime.calendar.date(byAdding: .day, value: $0, to: today) }
            .filter { FileManager.default.fileExists(atPath: Self.fictionFile($0, in: folder).path) }
    }

    /// `playing` : ce que le site annonce en ce moment, pour les chaînes absentes du fichier.
    func fictions(_ kind: FictionKind, span: FictionSpan, channels: [Channel], playing: [NowPlaying], now: Date = .now) async -> [FictionDay] {
        var known: [Int: Channel] = [:]
        for channel in channels {
            if let id = index?.channels[Self.key(channel.slug)]?.first { known[id] = channel }
        }
        let today = ParisTime.calendar.startOfDay(for: now)
        let yesterday = ParisTime.calendar.date(byAdding: .day, value: -1, to: today) ?? today
        let days: [Date] = switch span {
        case .now: [yesterday, today]
        case .week: dates(now: now)
        case .day(let date): [date]
        }
        var found = await Self.read(days, kind: kind, channels: known, in: folder)
        if span == .now {
            let selected = Set(channels.map(\.slug)), covered = Set(known.values.map(\.slug))
            let others = playing.filter { selected.contains($0.channel.slug) && !covered.contains($0.channel.slug) }
                .compactMap { item in item.current.map { (channel: item.channel, broadcast: $0) } }
                .filter { kind.includes($0.broadcast) }
            let live = (found.values.flatMap { $0 } + others).filter { $0.broadcast.isLive(at: now) }
            return live.isEmpty ? [] : [FictionDay(date: today, showings: Showing.group(live))]
        }
        // Aujourd'hui, les programmes terminés ne servent plus.
        found[today]?.removeAll { ($0.broadcast.end ?? $0.broadcast.start) <= now }
        return found.map { FictionDay(date: $0, showings: Showing.group($1)) }
            .filter { !$0.showings.isEmpty }.sorted { $0.date < $1.date }
    }

    /// Lit plusieurs jours à la fois, sans retenir les grilles qui attendent.
    private nonisolated static func read(
        _ days: [Date], kind: FictionKind, channels: [Int: Channel], in folder: URL
    ) async -> [Date: [(channel: Channel, broadcast: Broadcast)]] {
        await withTaskGroup(of: (Date, [(channel: Channel, broadcast: Broadcast)]).self) { group in
            for day in days {
                group.addTask {
                    let list = (try? JSONDecoder().decode([FictionEntry].self, from: Data(contentsOf: fictionFile(day, in: folder)))) ?? []
                    return (day, list.compactMap { item in
                        guard let channel = channels[item.channel] else { return nil }
                        let broadcast = Broadcast(item.entry, programSlug: nil)
                        return kind.includes(broadcast) ? (channel, broadcast) : nil
                    })
                }
            }
            return await group.reduce(into: [:]) { $0[$1.0] = $1.1 }
        }
    }

    // MARK: Mise à jour

    /// Télécharge le fichier du jour si besoin. Vrai si de nouvelles données sont prêtes.
    func update(now: Date = .now) async -> Bool {
        if let running { return await running.value }
        // Le fichier est refait chaque nuit, un peu après quatre heures.
        let calendar = ParisTime.calendar
        let morning = calendar.date(bySettingHour: 5, minute: 0, second: 0, of: now) ?? now
        let expected = morning <= now ? morning : morning.addingTimeInterval(-86400)
        if let date = index?.date, date >= expected { return false }
        guard now.timeIntervalSince(lastAttempt) > 30 * 60 else { return false }
        lastAttempt = now

        let folder = folder
        let task = Task.detached(priority: .utility) {
            do {
                try await Self.download(into: folder, now: now)
                return true
            } catch {
                Self.log.notice("Fichier XML TV non mis à jour : \(error.localizedDescription, privacy: .public)")
                return false
            }
        }
        running = task
        let isNew = await task.value
        running = nil
        if isNew {
            entries = [:]
            index = Self.readIndex(in: folder)
        }
        return isNew
    }

    private static func download(into folder: URL, now: Date) async throws {
        var request = URLRequest(url: source, timeoutInterval: 60)
        request.allowsExpensiveNetworkAccess = false // Plus de 5 Mo : pas en données mobiles.
        request.allowsConstrainedNetworkAccess = false
        request.httpShouldHandleCookies = false
        let (archive, response) = try await URLSession.shared.download(for: request)
        defer { try? FileManager.default.removeItem(at: archive) }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        try install(archive, into: folder, now: now)
    }

    /// Plusieurs épisodes d'affilée ont la durée d'un film. Si le même titre est une série ailleurs
    /// dans le fichier, et n'y est jamais annoncé comme film, c'est une série partout.
    static func recognizingSeries(_ entries: [String: [XMLTVEntry]]) -> [String: [XMLTVEntry]] {
        var series: Set<String> = [], films: Set<String> = []
        for entry in entries.values.joined() {
            if entry.kind == FictionKind.film.rawValue {
                films.insert(key(entry.title))
            } else if Broadcast(entry, programSlug: nil).kind == FictionKind.series.rawValue {
                series.insert(key(entry.title))
            }
        }
        series.subtract(films)
        return entries.mapValues { list in
            list.map { entry in
                guard entry.kind == nil, Broadcast(entry, programSlug: nil).kind == FictionKind.film.rawValue,
                      series.contains(key(entry.title)) else { return entry }
                var series = entry
                series.kind = FictionKind.series.rawValue
                return series
            }
        }
    }

    static func install(_ archive: URL, into folder: URL, now: Date) throws {
        let files = FileManager.default
        let work = files.temporaryDirectory.appending(path: UUID().uuidString)
        try files.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: work) }

        let xml = work.appending(path: "guide.xml")
        try XMLTVFile.decompress(archive, to: xml)
        guard let stream = InputStream(url: xml) else { throw CocoaError(.fileReadUnknown) }
        // D'hier au dernier jour du fichier, qui couvre un peu plus d'une semaine.
        var contents = try XMLTVFile.read(stream, period: now.addingTimeInterval(-36 * 3600)..<now.addingTimeInterval(15 * 86400))

        contents.entries = recognizingSeries(contents.entries)

        let new = work.appending(path: "new")
        try files.createDirectory(at: new, withIntermediateDirectories: true)
        var channels: [String: [Int]] = [:]
        var fictions: [Date: [FictionEntry]] = [:]
        let items = contents.entries.sorted { ($0.key.hasSuffix(".fr") ? 0 : 1, $0.key) < ($1.key.hasSuffix(".fr") ? 0 : 1, $1.key) }
        for (id, item) in items.enumerated() {
            for entry in item.value where FictionKind(rawValue: Broadcast(entry, programSlug: nil).kind ?? "") != nil {
                fictions[ParisTime.calendar.startOfDay(for: entry.start), default: []].append(FictionEntry(channel: id, entry: entry))
            }
            try JSONEncoder().encode(item.value).write(to: file(id, in: new))
            for name in Set((contents.names[item.key] ?? []).map(key)) where !name.isEmpty { channels[name, default: []].append(id) }
        }
        for (day, list) in fictions { try JSONEncoder().encode(list).write(to: fictionFile(day, in: new)) }
        try JSONEncoder().encode(Index(date: now, channels: channels)).write(to: new.appending(path: "index.json"))
        try? files.removeItem(at: folder)
        try files.createDirectory(at: folder.deletingLastPathComponent(), withIntermediateDirectories: true)
        try files.moveItem(at: new, to: folder)
    }
}
