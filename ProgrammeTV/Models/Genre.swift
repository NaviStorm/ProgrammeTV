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
            (.culture, ["documentaire", "decouverte", "culture", "histoire", "magazine", "societe", "nature", "art"]),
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
