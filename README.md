# Programme TV

Application iPhone (Swift, SwiftUI, iOS 18 et plus) qui affiche les programmes de [guidetvplus.com](https://guidetvplus.com).

## Ouvrir et compiler

Ouvrir `ProgrammeTV.xcodeproj` dans Xcode, choisir le schéma `ProgrammeTV` et un iPhone, puis ⌘R. Les tests se lancent avec ⌘U. Aucune dépendance externe.

La version affichée en bas des réglages est de la forme `1.0.0 (build)`. Le premier nombre se change dans Xcode (Marketing Version) ; le build est calculé à chaque compilation avec `git rev-list --count HEAD`.

## Organisation

- `ProgrammeTV/Models` : chaînes, diffusions, heure de Paris
- `ProgrammeTV/Services/GuideParser.swift` : lecture des pages du site ; à revoir si sa présentation change
- `ProgrammeTV/Services/GuideService.swift` : téléchargement, cache de cinq minutes
- `ProgrammeTV/Services/XMLTVGuide.swift` : rapproche les grilles du fichier quotidien de [XML TV Fr](https://xmltvfr.fr) (images, saison et épisode, film ou série, année, équipe) et donne les jours après demain ; `XMLTVFile.swift` lit ce fichier
- `ProgrammeTV/Services/ImageStore.swift` et `ScheduleStore.swift` : images et grilles gardées en mémoire et préparées à l'avance, pour un défilement fluide
- `ProgrammeTV/Views/FictionView.swift` : page Films/Séries/Documentaires, en ce moment et jusqu'à la fin de la semaine ; `Models/AppTab.swift` : onglets et vue d'ouverture
- `ProgrammeTV/Views/LegalViews.swift` et `PrivacyInfo.xcprivacy` : mentions légales et confidentialité, à tenir à jour si l'app contacte un nouveau service
- `ProgrammeTV/Services/PosterFinder.swift` : image d'un film ou d'une série, ou son année, cherchées sur TMDB quand les deux sources ne la donnent pas
- `ProgrammeTV/Views` : écrans ; `HomeView` est l'accueil, `SplitScreen` place liste et fiche côte à côte sur l'iPhone Duo ouvert
- `ProgrammeTVTests` : tests sur des pages d'exemple inventées

## Clé TMDB

Chaque utilisateur saisit sa propre clé [TMDB](https://www.themoviedb.org/settings/api) dans l'app (menu de l'accueil, Réglages). Elle est vérifiée, puis gardée dans le trousseau de l'iPhone ; le projet n'en contient aucune. Sans clé, l'application marche, mais sans ces images. TMDB est gratuit pour un usage non commercial et demande d'être cité.

## Source des données

L'API payante du site ne fournit que les audiences : l'application lit donc ses pages publiques. Les textes du site sont protégés ; demander l'accord de l'éditeur (contact@guidetvplus.com) avant toute diffusion publique, par exemple sur l'App Store.

## Licence

Copyright © 2026 Andreu-Ascensio Thierry

Le code de cette application est distribué sous la [licence publique générale GNU, version 3](LICENSE) (GPL-3.0-only), sans aucune garantie.

Cette licence ne couvre que le code. Les programmes, résumés, images, logos et noms de chaînes affichés par l'application appartiennent à leurs propriétaires respectifs.
