import SwiftUI

/// Grandes familles de programmes, déduites du libellé donné par le site.
enum Genre: CaseIterable {
    case fiction, sport, youth, news, entertainment, culture, other

    init(_ category: String?) {
        let text = (category ?? "").folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR"))
        // L'ordre compte : « Magazine sportif » est du sport, « Film documentaire » de la culture.
        let keywords: [(Genre, [String])] = [
            (.sport, ["sport", "football", "rugby", "tennis", "cyclisme"]),
            (.youth, ["jeunesse", "animation", "anime", "enfant"]),
            (.news, ["information", "journal", "meteo", "actualite", "politique", "debat", "services"]),
            (.culture, ["documentaire", "decouverte", "culture", "histoire", "magazine", "societe", "nature", "sciences", "art"]),
            (.fiction, ["film", "serie", "feuilleton", "fiction", "comedie", "drame", "policier", "thriller", "aventure",
                        "action", "fantastique", "horreur", "western", "romance", "cinema", "telefilm", "suspense"]),
            (.entertainment, ["divertissement", "jeu", "concert", "musique", "spectacle", "tele-realite", "variete", "humour"]),
        ]
        self = keywords.first { $0.1.contains(where: text.contains) }?.0 ?? .other
    }

    var color: Color {
        switch self {
        case .fiction: .indigo
        case .sport: .green
        case .youth: .orange
        case .news: .blue
        case .entertainment: .pink
        case .culture: .brown
        case .other: .gray
        }
    }

    var symbol: String {
        switch self {
        case .fiction: "film"
        case .sport: "sportscourt"
        case .youth: "teddybear"
        case .news: "newspaper"
        case .entertainment: "music.mic"
        case .culture: "globe.europe.africa"
        case .other: "tv"
        }
    }
}

extension Broadcast {
    /// « Film », « Série », « Émission »… `nil` si le site n'indique rien d'exploitable.
    ///
    /// Le site donne un genre (« Comédie », « Policier ») sans dire s'il s'agit d'un film ou d'une série :
    /// un nom d'épisode ou une durée courte désigne une série, le reste est un film.
    /// Le fichier XML TV Fr, plus explicite, passe devant pour les fictions.
    var kind: String? {
        guard let category else { return complement?.kind }
        if complement?.kind == FictionKind.documentary.rawValue { return complement?.kind }
        if let kind = complement?.kind, [.fiction, .other].contains(Genre(category)) { return kind }
        let text = category.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR"))
        func has(_ words: String...) -> Bool { words.contains(where: text.contains) }

        if has("documentaire") { return "Documentaire" }
        if has("magazine") { return "Magazine" }
        if has("meteo") { return "Météo" }
        if has("journal") { return "Journal" }

        let isLong = end.map { $0.timeIntervalSince(start) >= 70 * 60 } ?? false
        let isFilm = subtitle == nil && isLong
        switch Genre(category) {
        case .fiction:
            if has("film") { return "Film" }
            if has("serie", "feuilleton") { return "Série" }
            return isFilm ? "Film" : "Série"
        case .youth: return has("animation") && isFilm ? "Film" : "Jeunesse"
        case .sport: return "Sport"
        case .news: return has("services") ? "Services" : "Info"
        case .entertainment:
            if has("jeu") { return "Jeu" }
            return has("concert", "musique") ? "Musique" : "Émission"
        case .culture:
            if has("decouverte", "nature", "histoire", "sciences") { return "Documentaire" }
            // « Culture » couvre des documentaires longs et de courtes chroniques.
            let isShort = end.map { $0.timeIntervalSince(start) < 45 * 60 } ?? true
            return text == "culture" && !isShort ? "Documentaire" : "Magazine"
        case .other: return has("realite") ? "Émission" : nil
        }
    }
}
