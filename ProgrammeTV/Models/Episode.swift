import Foundation

/// Épisode lu dans le sous-titre de la grille : « Astronomie et plus (S1E10) » ou « La fête S2 (10/20) ».
struct Episode: Equatable {
    var name: String?
    /// « Saison 1, épisode 10 »
    var number: String?

    init?(_ subtitle: String?) {
        guard let subtitle, !subtitle.isEmpty else { return nil }
        if let match = subtitle.firstMatch(of: /\s*\(S(\d+)\s?E(\d+)\)\s*$/) ?? subtitle.firstMatch(of: /\s*\bS(\d+) \((\d+)\/\d+\)\s*$/),
           let season = Int(match.1), let episode = Int(match.2) {
            number = "Saison \(season), épisode \(episode)"
            name = String(subtitle[..<match.range.lowerBound])
            if name?.isEmpty == true { name = nil }
        } else {
            name = subtitle
        }
    }
}
