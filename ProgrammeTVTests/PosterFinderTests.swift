import Foundation
import Testing
@testable import ProgrammeTV

struct PosterFinderTests {
    /// Répond comme TMDB : la recherche pour « search/ », sinon la fiche du numéro demandé.
    private func finder(search: String, details: [Int: String] = [:]) -> PosterFinder {
        PosterFinder(key: "test") { request in
            let path = request.url?.path() ?? ""
            if path.contains("/search/") { return Data("{\"results\":[\(search)]}".utf8) }
            let id = Int(path.split(separator: "/").last ?? "") ?? 0
            return Data((details[id] ?? "{}").utf8)
        }
    }

    private func movie(_ id: Int, _ title: String, _ date: String) -> String {
        "{\"id\":\(id),\"title\":\"\(title)\",\"original_title\":\"x\",\"release_date\":\"\(date)\",\"backdrop_path\":\"/\(id).jpg\",\"poster_path\":null}"
    }

    private func credits(director: String, cast: [String]) -> String {
        let cast = cast.map { "{\"name\":\"\($0)\"}" }.joined(separator: ",")
        return "{\"credits\":{\"cast\":[\(cast)],\"crew\":[{\"name\":\"\(director)\",\"job\":\"Director\"}]}}"
    }

    @Test func usesTheYear() async {
        let finder = finder(search: movie(1, "Le Titre !", "1950-01-01") + "," + movie(2, "Le titre", "2015-07-01"))
        let url = await finder.image(for: .init(titles: ["Le Titre"], isSeries: false, year: 2015))
        #expect(url?.absoluteString == "https://image.tmdb.org/t/p/w780/2.jpg")
        #expect(await finder.image(for: .init(titles: ["Le Titre"], isSeries: false, year: 1980)) == nil)
        #expect(await finder.image(for: .init(titles: ["Autre"], isSeries: false, year: 2015)) == nil)
    }

    @Test func comparesDirectorAndActorsWithoutYear() async {
        let finder = finder(
            search: movie(1, "Titre", "1950-01-01") + "," + movie(2, "Titre", "2015-07-01"),
            details: [1: credits(director: "Anne Un", cast: ["A", "B"]), 2: credits(director: "Zoé Deux", cast: ["C", "D"])]
        )
        let byDirector = await finder.image(for: .init(titles: ["Titre"], isSeries: false, directors: ["Zoe Deux"]))
        #expect(byDirector?.lastPathComponent == "2.jpg")
        let byActors = await finder.image(for: .init(titles: ["Titre"], isSeries: false, actors: ["A", "B", "E"]))
        #expect(byActors?.lastPathComponent == "1.jpg")
        #expect(await finder.year(for: .init(titles: ["Titre"], isSeries: false, directors: ["Zoe Deux"])) == "2015")
        #expect(await finder.year(for: .init(titles: ["Titre"], isSeries: false)) == nil)
    }

    @Test func datesTheEpisodeOfASeries() async {
        let finder = PosterFinder(key: "test") { request in
            switch request.url?.path() {
            case "/3/search/tv": Data(#"{"results":[{"id":7,"name":"Rox","first_air_date":"2008-01-14"}]}"#.utf8)
            case "/3/tv/7/season/18/episode/7": Data(#"{"air_date":"2015-10-02"}"#.utf8)
            default: throw GuideError.server(404)
            }
        }
        let series = ProgramReference(titles: ["Rox"], isSeries: true)
        #expect(await finder.year(for: series, episode: Episode("Le sourire (S18E7)")) == "2015")
        #expect(await finder.year(for: series, episode: Episode("Inconnu (S18E99)")) == "depuis 2008")
        #expect(await finder.year(for: series) == "depuis 2008")
    }

    @Test func givesNothingWhenInDoubt() async {
        let same = credits(director: "Anne Un", cast: ["A", "B"])
        let finder = finder(search: movie(1, "Titre", "2015-01-01") + "," + movie(2, "Titre", "2015-07-01"), details: [1: same, 2: same])
        #expect(await finder.image(for: .init(titles: ["Titre"], isSeries: false, year: 2015, directors: ["Anne Un"], actors: ["A", "B"])) == nil)
        #expect(await finder.image(for: .init(titles: ["Titre"], isSeries: false)) == nil)
    }

    @Test func readsTheReference() throws {
        let detail = ProgramDetail(
            title: "Terminator : Genisys", tags: ["Film", "⏱ 2 h 01", "📅 2015", "★ 3,0/5"], summary: nil,
            credits: [.init(role: "Réalisation", names: "Alan Taylor"), .init(role: "Avec", names: "A, B")], airings: []
        )
        let reference = try #require(ProgramReference(title: "Terminator Genisys", kind: nil, detail: detail))
        #expect(reference == .init(titles: ["Terminator Genisys", "Terminator : Genisys"], isSeries: false, year: 2015,
                                   directors: ["Alan Taylor"], actors: ["A", "B"]))
        #expect(ProgramReference(title: "Jeu", kind: "Jeu", detail: nil) == nil)
    }

    @MainActor @Test func savesOnlyAnAcceptedKey() async throws {
        let store = KeychainItem(service: "tests.\(UUID().uuidString)")
        defer { store.delete() }
        let finder = PosterFinder(key: nil) { request in
            guard request.url?.query()?.contains("api_key=bonne") == true else { throw GuideError.server(401) }
            return Data("{\"success\":true}".utf8)
        }
        let account = TMDBAccount(finder: finder, store: store)
        await #expect(throws: TMDBAccount.KeyError.refused) { try await account.save("mauvaise") }
        #expect(!account.hasKey && store.read() == nil)

        try await account.save(" bonne\n")
        #expect(account.hasKey && store.read() == "bonne")
        await account.removeKey()
        #expect(!account.hasKey && store.read() == nil)
    }
}
