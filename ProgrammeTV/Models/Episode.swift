import Foundation

/// Épisode lu dans le sous-titre de la grille : « Astronomie et plus (S1E10) », « La fête S2 (10/20) »
/// ou « (0.38.) », où saison et épisode sont comptés à partir de zéro.
struct Episode: Equatable {
    var name: String?
    var season: Int?
    var episode: Int?

    /// « Saison 1, épisode 10 »
    var number: String? {
        guard let season, let episode else { return nil }
        return "Saison \(season), épisode \(episode)"
    }

    init?(_ subtitle: String?) {
        guard let subtitle, !subtitle.isEmpty else { return nil }
        if let match = subtitle.firstMatch(of: /\s*\(S(\d+)\s?E(\d+)\)\s*$/) ?? subtitle.firstMatch(of: /\s*\bS(\d+) \((\d+)\/\d+\)\s*$/),
           let season = Int(match.1), let episode = Int(match.2) {
            self.season = season
            self.episode = episode
            name = String(subtitle[..<match.range.lowerBound])
            if name?.isEmpty == true { name = nil }
        } else if let match = subtitle.firstMatch(of: /\s*\((\d+)\.(\d+)\.\d*\)\s*$/), let season = Int(match.1), let episode = Int(match.2) {
            self.season = season + 1
            self.episode = episode + 1
            name = String(subtitle[..<match.range.lowerBound])
            if name?.isEmpty == true { name = nil }
        } else {
            name = subtitle
        }
    }
}

extension Broadcast {
    /// La fiche du site ne décrit qu'un épisode, pas toujours celui de cette diffusion :
    /// pour une série, le résumé de la grille passe devant, sauf si la fiche en donne la version complète.
    func summary(with detail: ProgramDetail) -> String? {
        guard let summary, subtitle != nil || kind == "Série" else { return detail.summary ?? self.summary }
        if let full = detail.summary, full.hasPrefix(summary.prefix(40)), full.count > summary.count { return full }
        return summary
    }

    /// Le site range beaucoup de films et de séries sous « Émission » : la grille est plus précise.
    /// `foundYear` vient de TMDB et ne sert que si aucune des deux sources ne donne l'année.
    func tags(with detail: ProgramDetail, foundYear: String? = nil) -> [String] {
        var tags = detail.tags
        if tags.first == "Émission", let kind, ["Film", "Série"].contains(kind) { tags[0] = kind }
        if detail.year == nil, let year = complement?.year.map(String.init) ?? foundYear { tags.insert("📅 \(year)", at: min(2, tags.count)) }
        return tags
    }
}
