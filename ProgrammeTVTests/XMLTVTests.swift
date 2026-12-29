import Foundation
import Testing
@testable import ProgrammeTV

struct XMLTVTests {
    private let xml = """
    <?xml version="1.0" encoding="UTF-8"?><tv>
    <channel id="CinePlusTest.fr"><display-name>Ciné+ Test</display-name></channel>
    <programme start="20261229223500 +0100" stop="20261230000500 +0100" channel="CinePlusTest.fr">
      <title lang="fr">Le Chien &amp; moi</title><desc lang="fr">Un chien arrive.</desc><credits><director>Ana Roy</director><actor>Zoé Blanc</actor></credits>
      <date>1992</date><category lang="fr">Film</category><icon src="http://images.test/chien.jpg" /></programme>
    <programme start="20261230000500 +0100" stop="20261230005500 +0100" channel="CinePlusTest.fr">
      <title>Rox</title><sub-title>Le sourire</sub-title><category>Série policière</category>
      <episode-num system="xmltv_ns">17.6.</episode-num></programme>
    <programme start="20270120000500 +0100" channel="CinePlusTest.fr"><title>Trop tard</title></programme></tv>
    """
    private let evening = ParisTime.parse("2026-12-29T22:35:00+01:00")!

    private func entries() throws -> [XMLTVEntry] {
        let period = evening.addingTimeInterval(-86400)..<evening.addingTimeInterval(86400)
        return try #require(XMLTVFile.read(InputStream(data: Data(xml.utf8)), period: period).entries["CinePlusTest.fr"])
    }

    @Test func readsPrograms() throws {
        #expect(try entries() == [
            XMLTVEntry(start: evening, end: evening.addingTimeInterval(5400), title: "Le Chien & moi", summary: "Un chien arrive.",
                       category: "Film", kind: "Film", imageURL: URL(string: "https://images.test/chien.jpg"),
                       year: 1992, directors: ["Ana Roy"], actors: ["Zoé Blanc"]),
            XMLTVEntry(start: evening.addingTimeInterval(5400), end: evening.addingTimeInterval(8400), title: "Rox", subtitle: "Le sourire",
                       category: "Série policière", number: "S18E7", kind: "Série"),
        ])
        #expect(XMLTVFile.date("20240229120000 +0000") == ParisTime.parse("2024-02-29T12:00:00Z"))
        #expect(XMLTVFile.number(".5.") == nil && XMLTVFile.number("1.0/12.") == "S2E1")
        #expect(XMLTVFile.kind(["Série documentaire", "Société"]) == "Documentaire" && XMLTVFile.kind(["Série", "Série d'animation"]) == nil)
    }

    @Test func matchesSameTitleAroundTheSameTime() throws {
        let grid = [
            Broadcast(title: "Le chien et moi", start: evening),
            Broadcast(title: "Le Chien & Moi", category: "Comédie", start: evening.addingTimeInterval(300), end: evening.addingTimeInterval(1800)),
            Broadcast(title: "Rox", category: "Policier", start: evening.addingTimeInterval(5400)),
            Broadcast(title: "Rox", subtitle: "Autre (S1E2)", start: evening.addingTimeInterval(5400)),
            Broadcast(title: "Rox", start: evening.addingTimeInterval(9000)),
        ]
        let (result, matches) = XMLTVGuide.complete(grid, with: try entries())
        #expect(matches == 3)
        #expect(result.map { $0.complement != nil } == [false, true, true, true, false])
        #expect(result[1].kind == "Film")
        #expect(result[2].subtitle == "Le sourire (S18E7)")
        #expect(result[3].subtitle == "Autre (S1E2)")
    }

    @Test func fillsTheNightBeforeTheGridStarts() {
        let midnight = ParisTime.parse("2026-12-30T00:00:00+01:00")!
        func entry(_ title: String, _ start: Double, _ end: Double) -> XMLTVEntry {
            XMLTVEntry(start: midnight.addingTimeInterval(start * 60), end: midnight.addingTimeInterval(end * 60), title: title)
        }
        let grid = [Broadcast(title: "Matinale", start: midnight.addingTimeInterval(300 * 60))]
        let entries = [entry("Soirée", -120, -15), entry("Film", -15, 90), entry("Nuit", 90, 305), entry("Matinale", 295, 360), entry("Midi", 720, 780)]
        let night = XMLTVGuide.night(before: grid, day: midnight.addingTimeInterval(120), in: entries)
        #expect(night.map(\.title) == ["Film", "Nuit"])
        #expect(night.last?.end == grid[0].start)
        #expect(HomeDay.target(in: night + grid, at: midnight.addingTimeInterval(120))?.title == "Film")
    }

    @Test func recognizesChannelNames() {
        #expect(["canal-plus-sport", "Canal+ Sport", "CanalPlusSport"].map(XMLTVGuide.key) == Array(repeating: "canalsport", count: 3))
        #expect(XMLTVGuide.key("cine-frisson") == XMLTVGuide.key("Ciné+ Frisson"))
    }

    @Test func buildsADayFromTheFile() throws {
        let broadcasts = try entries().map { Broadcast($0, programSlug: nil) }
        #expect(broadcasts.map(\.kind) == ["Film", "Série"])
        #expect(broadcasts[0].summary == "Un chien arrive." && broadcasts[1].subtitle == "Le sourire (S18E7)")
        let weather = Broadcast(title: "Météo", start: evening.addingTimeInterval(-600), end: evening)
        let day = GuideDay(date: ParisTime.calendar.startOfDay(for: evening), broadcasts: [weather, broadcasts[0]])
        #expect(day.evening.map(\.title) == ["Le Chien & moi"])
        #expect(ParisTime.shortDay(evening) == "Mar. 29")
        #expect(XMLTVFile.category(["Magazine", "Magazine culinaire"]) == "Magazine culinaire" && XMLTVFile.category(["Autre"]) == nil)
    }

    /// Deux chaînes dont les identifiants ne diffèrent que par une majuscule, comme dans le vrai fichier.
    @Test func installsCompressedFile() async throws {
        let archive = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).xz")
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { for url in [archive, folder] { try? FileManager.default.removeItem(at: url) } }
        try #require(Data(base64Encoded: "/Td6WFoAAAFpIt42AgAhARYAAAB0L+Wj4AFsAJ9dAB4dCsPg978Q0cMd0om+3sQquG5YDTfqHEF0WOwFk3YMk7xBOOROuENNLlQDlHZyA/XxoPysNRAAP21dv9reJi5SgNOoz2Ntqcj/FAqOE6UIZbJDMSoQbWuPG9AZisrmCRlIHHcO1+PzqOlGD30So1LCpIoIbiPC8Vt1nhuA5bsjnqvqSGbLkLfr67ByPeW2/4XmEKxY+uuEbOw5W1j70AAAUdCGCgABtwHtAgAAK5Nr3j4wDYsCAAAAAAFZWg==")).write(to: archive)
        try XMLTVGuide.install(archive, into: folder, now: evening)

        let grid = ChannelSchedule(broadcasts: [Broadcast(title: "Film", start: evening)], upcomingEvenings: [])
        let guide = XMLTVGuide(folder: folder)
        #expect(await guide.complete(grid, channel: "test-1").broadcasts[0].complement != nil)
        let days = await guide.days(like: grid, channel: "test-1", now: evening)
        #expect(days.first?.date == ParisTime.calendar.startOfDay(for: evening) && days.first?.broadcasts.first?.title == "Film")
        #expect(await guide.days(like: grid, channel: "autre", now: evening).isEmpty)
        #expect(await guide.complete(grid, channel: "autre").broadcasts[0].complement == nil)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).count == 4)

        let channel = Channel(slug: "test-1", name: "Test 1", number: 1, logoURL: nil)
        #expect(await guide.dates(now: evening) == [ParisTime.calendar.startOfDay(for: evening)])
        let films = await guide.fictions(.film, span: .week, channels: [channel], playing: [], now: evening.addingTimeInterval(-60))
        #expect(films.flatMap(\.showings).map(\.channel) == [channel])
        #expect(await guide.fictions(.series, span: .week, channels: [channel], playing: [], now: evening).isEmpty)
        #expect(await guide.fictions(.film, span: .week, channels: [], playing: [], now: evening).isEmpty)
    }

    @Test func skipsVeryShortDocumentaries() {
        func documentary(_ minutes: Double) -> Broadcast {
            Broadcast(title: "Terre", category: "Découvertes", start: evening, end: evening.addingTimeInterval(minutes * 60))
        }
        #expect(!FictionKind.documentary.includes(documentary(2)) && FictionKind.documentary.includes(documentary(52)))
        #expect(!FictionKind.film.includes(documentary(90)))
    }

    @Test func recognizesSeriesShownInARow() {
        func entry(_ title: String, _ minutes: Double, kind: String? = nil) -> XMLTVEntry {
            XMLTVEntry(start: evening, end: evening.addingTimeInterval(minutes * 60), title: title, category: "Comédie", kind: kind)
        }
        let result = XMLTVGuide.recognizingSeries([
            "a": [entry("Kaa", 90), entry("Le Chien", 90), entry("Double", 90)],
            "b": [entry("Kaa", 30), entry("Double", 30), entry("Double", 95, kind: "Film")],
        ])
        #expect(result["a"]?.map { Broadcast($0, programSlug: nil).kind } == ["Série", "Film", "Film"])
    }

    @Test func groupsEpisodesOfTheSameDay() {
        let channels = ["a", "b"].map { Channel(slug: $0, name: $0, number: nil, logoURL: nil) }
        func item(_ channel: Int, _ title: String, _ hour: Double, _ category: String) -> (channel: Channel, broadcast: Broadcast) {
            (channels[channel], Broadcast(title: title, category: category, start: evening.addingTimeInterval(hour * 3600)))
        }
        let showings = Showing.group([item(0, "Rox", 2, "Série"), item(0, "Rox", 0, "Série"), item(1, "Rox", 1, "Série"),
                                      item(0, "Le Chien", 3, "Film"), item(0, "Le Chien", 5, "Film")])
        #expect(showings.map(\.broadcasts.count) == [2, 1, 1, 1])
        #expect(showings.map(\.channel.slug) == ["a", "b", "a", "a"])
    }
}
