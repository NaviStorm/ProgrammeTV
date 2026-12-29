import Foundation
import Testing
@testable import ProgrammeTV

/// Pages d'exemple inventées, qui reprennent la structure de guidetvplus.com.
struct GuideParserTests {
    @Test func readsFullAndCompactCards() throws {
        let items = GuideParser.nowPlaying("""
        <ul class="onair-grid">
        <li class="onair-card"><a class="onair-channel" href="/programme-tv/une/"><span class="channel-logo"><img src="/logo.webp" alt="Une"></span>
        <span class="onair-channel-name"><span class="channel-num">1</span> Une</span></a>
        <span class="onair-thumb"><img src="https://example.com/a.jpg"></span>
        <div class="onair-body"><p class="onair-time"><time datetime="2026-12-29T21:10:00+01:00">21:10</time> – <time datetime="2026-12-29T23:45:00+01:00">23:45</time> · <span class="onair-cat">Jeu</span></p>
        <p class="onair-title"><a href="/programmes/le-jeu/">Le jeu de l&apos;&eacute;té</a> <span class="onair-sub">— La finale</span></p>
        <p class="onair-next">Ensuite <time datetime="2026-12-29T23:45:00+01:00">23:45</time> · Le film</p></div></li>
        <li class="onair-card onair-compact"><a class="onair-channel" href="/programme-tv/deux/"><span class="onair-channel-name">Deux</span></a>
        <div class="onair-body"><p class="onair-title"><time class="onair-time" datetime="2026-12-29T21:40:00+01:00">21:40</time> Horizon <span class="onair-sub">— Partie 2 · Documentaire</span></p></div></li>
        <li class="onair-card onair-compact"><a class="onair-channel" href="/programme-tv/trois/"><span class="onair-channel-name">Trois</span></a>
        <div class="onair-body"><p class="onair-title muted">Programme non disponible</p></div></li>
        </ul>
        """)
        try #require(items.count == 3)

        #expect(items[0].channel == Channel(slug: "une", name: "Une", number: 1, logoURL: URL(string: "https://guidetvplus.com/logo.webp")))
        let first = try #require(items[0].current)
        #expect(first.title == "Le jeu de l'été")
        #expect(first.subtitle == "La finale")
        #expect(first.category == "Jeu")
        #expect(first.programSlug == "le-jeu")
        #expect(ParisTime.range(first) == "21:10 – 23:45")
        #expect(items[0].nextTitle == "Le film")

        let second = try #require(items[1].current)
        #expect(second.title == "Horizon")
        #expect(second.subtitle == "Partie 2")
        #expect(second.category == "Documentaire")
        #expect(second.end == nil)

        #expect(items[2].current == nil)
    }

    @Test func picksTheMainEveningProgram() throws {
        func cell(_ time: String, _ title: String) -> String {
            "<li class=\"tv-cell\"><time datetime=\"\(time)+01:00\"></time><span>\(title)</span><small>Genre</small></li>"
        }
        let evenings = GuideParser.evenings("""
        <section class="tv-col"><h2 class="tv-col-head"><a href="/programme-tv/une/"><img src="/l.webp"><span>Une</span></a></h2><ol>
        \(cell("2026-12-29T20:55:00", "Météo"))\(cell("2026-12-29T21:10:00", "Grand film"))
        \(cell("2026-12-29T23:45:00", "Débat"))\(cell("2026-12-30T03:00:00", "Nuit"))</ol></section>
        """)
        #expect(evenings.first?.main?.title == "Grand film")
        #expect(evenings.first?.main.map(ParisTime.range) == "21:10 – 23:45")
    }

    @Test func readsChannelDayInOrder() throws {
        let schedule = GuideParser.schedule("""
        <li class="schedule-item"><time class="schedule-time" datetime="2026-12-30T02:00:00+01:00">02:00</time><p class="schedule-title">Nuit</p></li>
        <li class="schedule-item is-live"><time class="schedule-time" datetime="2026-12-29T21:10:00+01:00">21:10</time>
        <p class="schedule-title">Film <span class="live-badge">En direct</span></p><p class="schedule-meta">Comédie · 95 min</p><p class="schedule-desc">Résumé</p></li>
        <section id="semaine"><ul><li><strong>Jeudi 31 décembre 2026, 21h10</strong> : <a href="/programmes/gala/">Gala</a> (divertissement)</li></ul></section>
        """)
        #expect(schedule.broadcasts.map(\.title) == ["Film", "Nuit"])
        #expect(ParisTime.range(schedule.broadcasts[0]) == "21:10 – 22:45")
        #expect(schedule.broadcasts[0].category == "Comédie")
        #expect(schedule.upcomingEvenings == [
            UpcomingEvening(when: "Jeudi 31 décembre 2026, 21h10", title: "Gala (divertissement)", programSlug: "gala"),
        ])
    }

    @Test func readsProgramPage() throws {
        let detail = try #require(GuideParser.program("""
        <div class="title-visual"><img src="https://images.test/gala.jpg"></div>
        <h1>Gala</h1><ul class="title-chips"><li>Émission</li><li>2 h</li></ul>
        <section id="resume"><h2>Résumé</h2><p>Un &laquo; gala &raquo;.</p></section>
        <dl class="title-credits"><dt>Avec</dt><dd>A, B</dd></dl>
        <section id="ou-regarder"><li class="guide-row"><strong>Demain à 21h10</strong><small>Une</small></li></section>
        """))
        #expect(detail.imageURL?.absoluteString == "https://images.test/gala.jpg")
        #expect(detail.summary == "Un « gala ».")
        #expect(detail.credits == [.init(role: "Avec", names: "A, B")])
        #expect(detail.airings == [.init(when: "Demain à 21h10", details: "Une")])
    }

    @Test func picksCardForEachMoment() throws {
        let day = try #require(ParisTime.parse("2026-12-29T00:00:00+01:00"))
        func show(_ title: String, _ from: Double, _ to: Double) -> Broadcast {
            Broadcast(title: title, start: day.addingTimeInterval(from * 3600), end: day.addingTimeInterval(to * 3600))
        }
        let list = [show("Jeu", 19, 20.9), show("Météo", 20.9, 21), show("Film", 21, 23), show("Nuit", 25, 26)]
        #expect(HomeDay.cards(list, now: day.addingTimeInterval(22 * 3600)).map(\.title) == ["Jeu", "Film", "Nuit"])
        // Un programme court reste affiché pendant sa diffusion.
        #expect(HomeDay.cards(list, now: day.addingTimeInterval(20.95 * 3600)).map(\.title) == ["Jeu", "Météo", "Film", "Nuit"])
        #expect(HomeDay.target(in: list, at: day.addingTimeInterval(22 * 3600))?.title == "Film")
        #expect(HomeDay.target(in: list, at: day.addingTimeInterval(24 * 3600))?.title == "Nuit")
        #expect(HomeDay.target(in: list, at: day.addingTimeInterval(30 * 3600))?.title == "Nuit")
    }

    @Test(arguments: [
        ("Science-fiction", Genre.fiction), ("Série policière", .fiction), ("Journal", .news), ("Météo", .news),
        ("Découvertes", .culture), ("Magazine sportif", .sport), ("Dessin animé", .youth), ("Jeu", .entertainment),
        ("Art de vivre", .culture), ("Programme indéterminé", .other),
    ])
    func sortsCategories(category: String, genre: Genre) {
        #expect(Genre(category) == genre)
    }

    @Test(arguments: [
        ("Science-fiction", nil, 155, "Film"), ("Policier", "Hors la loi", 50, "Série"), ("Drame", nil, 30, "Série"),
        ("Policier", "Épisode long", 95, "Série"), ("Animation", nil, 90, "Film"), ("Jeunesse", nil, 25, "Jeunesse"),
        ("Divertissement", nil, 135, "Émission"), ("Téléréalité", nil, 60, "Émission"), ("Jeu", nil, 50, "Jeu"),
        ("Documentaire de société", nil, 90, "Documentaire"), ("Magazine de services", nil, 90, "Magazine"),
        ("Information", nil, 60, "Info"), ("Film d'aventures", nil, 60, "Film"), ("Sciences et technique", nil, 50, "Documentaire"),
        ("Culture", nil, 70, "Documentaire"), ("Culture", nil, 15, "Magazine"),
        ("Programme indéterminé", nil, 60, nil), (nil, nil, 60, nil),
    ] as [(String?, String?, Double, String?)])
    func namesKinds(category: String?, subtitle: String?, minutes: Double, kind: String?) {
        let broadcast = Broadcast(title: "Titre", subtitle: subtitle, category: category,
                                  start: .now, end: .now.addingTimeInterval(minutes * 60))
        #expect(broadcast.kind == kind)
    }

    @Test func keepsOnlyTheStoryInSummaries() {
        let story = "Le patron d'un club (fermé) disparaît. Pour le retrouver, Zoé n'a pas le choix : elle doit s'infiltrer."
        let crew = "Film de télévision, Policier Une série créée par Ana Roy Réalisé par Jean-Luc Petit Scénario : Léa Blanc "
            + "Une production ABC (Groupe) Avec la participation de France Test "
        let cast = "Avec : Zoé Martin (Zoé) Pierre-Yves Le Bon (Tom) Évelyne El Garb Klaï (Suzanne) "
        #expect(SummaryCleaner.story(in: crew + cast + "Avec la participation de : Tom Mars (Gabriel Krem) Saison 3 " + story) == story)
        #expect(SummaryCleaner.story(in: crew + cast + story) == story)
        #expect(SummaryCleaner.story(in: "La vague \\\"folle\\\".") == "La vague \"folle\".")
        // Dans le doute, rien n'est retiré.
        for text in [story, crew + story, crew + "Avec : Zoé Martin, Tom Mars " + story, crew + cast, "Zoé enquête. " + cast + story] {
            #expect(SummaryCleaner.story(in: text) == text)
        }
    }

    @Test(arguments: [
        ("Astronomie (partie 2) (S1E10)", "Astronomie (partie 2)", "Saison 1, épisode 10"), ("(S1E1404)", nil, "Saison 1, épisode 1404"),
        ("La fête (suite) S2 (10/20)", "La fête (suite)", "Saison 2, épisode 10"), ("La danse", "La danse", nil),
        ("Le sourire (S18 E7)", "Le sourire", "Saison 18, épisode 7"), ("(0.38.)", nil, "Saison 1, épisode 39"),
    ] as [(String, String?, String?)])
    func readsSeasonAndEpisode(subtitle: String, name: String?, number: String?) {
        #expect(Episode(subtitle)?.name == name)
        #expect(Episode(subtitle)?.number == number)
    }

    @Test func describesTheRightBroadcast() {
        func page(_ summary: String?, _ tags: [String]) -> ProgramDetail {
            ProgramDetail(title: "T", tags: tags, summary: summary, credits: [], airings: [])
        }
        let film = Broadcast(title: "T", category: "Comédie", summary: "Court.", start: .now, end: .now.addingTimeInterval(5400))
        #expect(film.tags(with: page(nil, ["Émission", "1992"])) == ["Film", "1992"])
        #expect(film.tags(with: page(nil, ["Série"])) == ["Série"])
        #expect(film.tags(with: page(nil, ["Film", "⏱ 1 h 30", "📅 1992"]), foundYear: "2015") == ["Film", "⏱ 1 h 30", "📅 1992"])
        #expect(film.tags(with: page(nil, ["Film", "⏱ 1 h 30", "français"]), foundYear: "2015") == ["Film", "⏱ 1 h 30", "📅 2015", "français"])
        #expect(film.summary(with: page("Le texte long.", [])) == "Le texte long.")

        let start = "Un éclair aveugle les observateurs, puis un cri retentit"
        let episode = Broadcast(title: "T", subtitle: "Nuit (S1E10)", category: "Policier", summary: start + "…", start: .now, end: .now.addingTimeInterval(3300))
        #expect(episode.summary(with: page("L'histoire d'un autre épisode.", [])) == start + "…")
        #expect(episode.summary(with: page(start + " dans la nuit.", [])) == start + " dans la nuit.")
    }

    @Test func toleratesBrokenPages() {
        #expect(GuideParser.nowPlaying("<html><p class=\"x\">Oups & <b").isEmpty)
        #expect(GuideParser.program("") == nil)
    }
}
