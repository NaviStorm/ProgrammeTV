import Foundation

/// Traduit les pages de guidetvplus.com en modèles. Tout ce qui dépend de la
/// mise en page du site est ici : si elle change, c'est le seul fichier à revoir.
enum GuideParser {
    static let baseURL = URL(string: "https://guidetvplus.com")!

    // MARK: Pages

    /// Page « /programme-tv/ » : le programme en cours sur chaque chaîne.
    static func nowPlaying(_ html: String) -> [NowPlaying] {
        HTMLNode.parse(html).all("li", class: "onair-card").compactMap { card in
            guard let channel = channel(from: card) else { return nil }
            let next = card.first(class: "onair-next")
            let nextText = next?.text() ?? ""
            return NowPlaying(
                channel: channel,
                current: broadcast(from: card),
                nextTitle: nextText.range(of: " · ").map { String(nextText[$0.upperBound...]) },
                nextStart: next.flatMap(times)?.first
            )
        }
    }

    /// Page « /programme-tv/colonnes/ » : une colonne de programmes par chaîne.
    static func evenings(_ html: String) -> [Evening] {
        HTMLNode.parse(html).all("section", class: "tv-col").compactMap { column in
            guard let head = column.first(class: "tv-col-head"),
                  let slug = slug(in: head.first("a"), after: "programme-tv") else { return nil }
            let channel = Channel(
                slug: slug,
                name: head.text(),
                number: nil,
                logoURL: url(head.first("img")?.attributes["src"])
            )
            var broadcasts = column.all("li", class: "tv-cell").compactMap { cell -> Broadcast? in
                guard let start = times(cell).first,
                      let title = (cell.first("a") ?? cell.children.first { $0.tag == "span" && $0.classes.isEmpty })?.text(),
                      !title.isEmpty else { return nil }
                return Broadcast(
                    title: title,
                    category: nonEmpty(cell.first("small")?.text()),
                    start: start,
                    imageURL: url(cell.first("img", class: "tv-cell-img")?.attributes["src"]),
                    programSlug: self.slug(in: cell.first("a"), after: "programmes")
                )
            }
            broadcasts.sort { $0.start < $1.start }
            for index in broadcasts.indices.dropLast() {
                broadcasts[index].end = broadcasts[index + 1].start
            }
            return Evening(channel: channel, broadcasts: broadcasts)
        }
    }

    /// Page « /programme-tv/<chaîne>/ » ou « …/demain/ » : la grille d'une journée.
    static func schedule(_ html: String) -> ChannelSchedule {
        let page = HTMLNode.parse(html)
        let broadcasts = page.all("li", class: "schedule-item").compactMap { item -> Broadcast? in
            guard let start = times(item).first,
                  let titleNode = item.first(class: "schedule-title") else { return nil }
            let title = titleNode.text(excluding: ["live-badge", "age-badge", "badge-pick"])
            guard !title.isEmpty else { return nil }

            // « Science-fiction · 155 min »
            var categories: [String] = []
            var end: Date?
            for part in (item.first(class: "schedule-meta")?.text() ?? "").components(separatedBy: " · ") where !part.isEmpty {
                if part.hasSuffix(" min"), let minutes = Double(part.dropLast(4)) {
                    end = start.addingTimeInterval(minutes * 60)
                } else {
                    categories.append(part)
                }
            }
            return Broadcast(
                title: title,
                subtitle: nonEmpty(item.first(class: "schedule-sub")?.text()),
                category: nonEmpty(categories.joined(separator: " · ")),
                summary: nonEmpty(item.first(class: "schedule-desc").map { SummaryCleaner.story(in: $0.text()) }),
                start: start,
                end: end,
                imageURL: url(item.first("img", class: "schedule-thumb")?.attributes["src"]),
                programSlug: slug(in: titleNode.first("a"), after: "programmes")
            )
        }
        let evenings = (page.first(id: "semaine")?.first("ul")?.all("li") ?? []).compactMap { item -> UpcomingEvening? in
            guard let when = item.first("strong")?.text() else { return nil }
            var title = item.text()
            if title.hasPrefix(when) { title.removeFirst(when.count) }
            title = title.trimmingCharacters(in: CharacterSet(charactersIn: " :"))
            return UpcomingEvening(when: when, title: title, programSlug: slug(in: item.first("a"), after: "programmes"))
        }
        // Le site range les programmes de la nuit suivante en tête de page.
        return ChannelSchedule(broadcasts: broadcasts.sorted { $0.start < $1.start }, upcomingEvenings: evenings)
    }

    /// Page « /programmes/<programme>/ ».
    static func program(_ html: String) -> ProgramDetail? {
        let page = HTMLNode.parse(html)
        guard let title = nonEmpty(page.first("h1")?.text()) else { return nil }
        let summary = page.first(id: "resume")?.all("p").map { $0.text() }.filter { !$0.isEmpty }.joined(separator: "\n\n")

        var credits: [ProgramDetail.Credit] = []
        var role = ""
        for node in page.first(class: "title-credits")?.children ?? [] {
            if node.tag == "dt" { role = node.text() }
            if node.tag == "dd" { credits.append(.init(role: role, names: node.text())) }
        }
        let airings = (page.first(id: "ou-regarder")?.all("li", class: "guide-row") ?? []).compactMap { row -> ProgramDetail.Airing? in
            guard let when = row.first("strong")?.text() else { return nil }
            return .init(when: when, details: row.first("small")?.text() ?? "")
        }
        return ProgramDetail(
            title: title,
            imageURL: url(page.first(class: "title-visual")?.first("img")?.attributes["src"]),
            tags: (page.first(class: "title-chips")?.all("li") ?? []).map { $0.text() }.filter { !$0.isEmpty },
            summary: nonEmpty(summary.map(SummaryCleaner.story)),
            credits: credits,
            airings: airings
        )
    }

    // MARK: Fragments

    private static func channel(from card: HTMLNode) -> Channel? {
        guard let link = card.first("a", class: "onair-channel"),
              let slug = slug(in: link, after: "programme-tv"),
              let nameNode = link.first(class: "onair-channel-name") else { return nil }
        return Channel(
            slug: slug,
            name: nameNode.text(excluding: ["channel-num"]),
            number: nameNode.first(class: "channel-num").flatMap { Int($0.text()) },
            logoURL: url(link.first("img")?.attributes["src"])
        )
    }

    /// Les cartes existent en deux formes : complète (avec horaire de fin) et compacte.
    private static func broadcast(from card: HTMLNode) -> Broadcast? {
        guard let body = card.first(class: "onair-body"),
              let titleNode = body.first(class: "onair-title"),
              let timeNode = body.first(class: "onair-time") else { return nil }
        let dates = timeNode.tag == "time"
            ? [timeNode.attributes["datetime"].flatMap(ParisTime.parse)].compactMap { $0 }
            : times(timeNode)
        guard let start = dates.first else { return nil }
        let title = titleNode.text(excluding: ["onair-sub", "onair-time", "age-badge", "badge-pick"])
        guard !title.isEmpty else { return nil }

        // « — Épisode », « · Catégorie » ou « — Épisode · Catégorie »
        var subtitle: String?
        var category = nonEmpty(body.first(class: "onair-cat")?.text())
        for node in titleNode.all(class: "onair-sub") {
            let text = node.text()
            let value = text.trimmingCharacters(in: CharacterSet(charactersIn: " —·"))
            if text.hasPrefix("·") {
                category = nonEmpty(value)
            } else if category == nil, let separator = value.range(of: " · ", options: .backwards) {
                subtitle = String(value[..<separator.lowerBound])
                category = String(value[separator.upperBound...])
            } else {
                subtitle = nonEmpty(value)
            }
        }
        return Broadcast(
            title: title,
            subtitle: subtitle,
            category: category,
            start: start,
            end: dates.count > 1 ? dates[1] : nil,
            imageURL: url(card.first(class: "onair-thumb")?.first("img")?.attributes["src"]),
            programSlug: slug(in: titleNode.first("a"), after: "programmes")
        )
    }

    private static func times(_ node: HTMLNode) -> [Date] {
        node.all("time").compactMap { $0.attributes["datetime"].flatMap(ParisTime.parse) }
    }

    private static func slug(in link: HTMLNode?, after section: String) -> String? {
        guard let parts = link?.attributes["href"]?.split(separator: "/"),
              parts.count >= 2, parts[0] == section else { return nil }
        return String(parts[1])
    }

    /// N'accepte que des adresses https, relatives au site ou absolues.
    private static func url(_ string: String?) -> URL? {
        guard let string, let url = URL(string: string, relativeTo: baseURL)?.absoluteURL,
              url.scheme == "https" else { return nil }
        return url
    }

    private static func nonEmpty(_ string: String?) -> String? {
        guard let string, !string.isEmpty else { return nil }
        return string
    }
}
