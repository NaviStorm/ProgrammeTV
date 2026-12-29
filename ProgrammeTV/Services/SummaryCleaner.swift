import Foundation

/// Certaines chaînes placent toute l'équipe (création, réalisation, production, acteurs) avant l'histoire.
enum SummaryCleaner {
    /// Rend l'histoire seule. Le texte reste entier si la fin de la liste n'est pas certaine.
    static func story(in rawText: String) -> String {
        let text = rawText.replacing("\\\"", with: "\"") // Le site laisse parfois « \" » à la place de « " ».
        // « Avec : Prénom Nom (Rôle) Prénom Nom (Rôle) », puis parfois « Avec la participation de : … ».
        let name = #"\p{Lu}[\p{L}'’.\-]*(?:\s+(?:\p{Lu}[\p{L}'’.\-]*|de|du|des|d'|la|le|van|von|di|da|el))*"#
        let cast = #"Avec(?:\s+la\s+participation\s+de)?\s*:\s*(?:"# + name + #"\s*\([^()]{1,80}\)[\s,]*)+"#
        let season = #"(?:Saison\s+\d+[\s,.\-–]*)?(?:[ÉE]pisode\s+\d+[\s,.\-–]*)?"#
        guard let list = text.range(of: "(?:" + cast + ")+" + season, options: .regularExpression) else { return text }

        // Avant les acteurs, il faut bien une fiche technique, et non une histoire.
        let opening = text[..<list.lowerBound]
        guard opening.range(of: #"(?:Réalisé(?:e)? par|Réalisation\s*:|Scénario\s*:|Une production)"#, options: .regularExpression) != nil else { return text }

        let story = text[list.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = story.first, first.isUppercase || "«\"“".contains(first), story.count >= 30 else { return text }
        return story
    }
}
