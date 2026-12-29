import SwiftUI

/// Informations sur l'éditeur, communes aux deux pages.
enum Publisher {
    static let name = "Andreu-Ascensio Thierry"
    static let email = "app@perouges.eu"
    static let sourceCode = URL(string: "https://github.com/NaviStorm/ProgrammeTV")!
}

struct LegalNoticeView: View {
    var body: some View {
        Form {
            Section("Éditeur") {
                LabeledContent("Nom", value: Publisher.name)
                ContactRow()
            }
            Section("Application") {
                LabeledContent("Nom", value: "Programme TV")
                if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String {
                    LabeledContent("Version", value: version)
                }
                LabeledContent("Licence", value: "Open source / GPL v3")
                Link("Code source sur GitHub", destination: Publisher.sourceCode)
                Text("Application développée à l'aide de Claude, l'assistant IA d'Anthropic.")
            }
            Section("Hébergement") {
                Text("L'application fonctionne sur votre appareil. L'éditeur n'exploite aucun serveur et n'héberge aucun contenu.")
            }
            Section("Contenus et marques") {
                Text("Les programmes, résumés et images viennent des sources citées ci-dessous et des sites vers lesquels elles renvoient. Ils restent la propriété de leurs auteurs, tout comme les logos et les noms des chaînes.")
                Text("L'application est indépendante des chaînes de télévision et de ces sources.")
                SourceFooter()
            }
            Section("Exactitude des informations") {
                Text("Les horaires et les descriptions sont donnés à titre indicatif. Une chaîne peut modifier ses programmes à tout moment.")
            }
        }
        .navigationTitle("Mentions légales")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// À mettre à jour dès que l'app contacte un nouveau service ou enregistre une nouvelle donnée.
struct PrivacyView: View {
    private let absences = [
        "Aucun traqueur ni suivi", "Aucune publicité", "Aucune mesure d'audience", "Aucun compte à créer",
        "Aucun cookie enregistré", "Aucun accès à votre position, vos contacts ou vos photos", "Aucune donnée vendue",
    ]

    var body: some View {
        Form {
            Section {
                ForEach(absences, id: \.self) { text in
                    Label {
                        Text(text)
                    } icon: {
                        Image(systemName: "checkmark.shield.fill").foregroundStyle(.green)
                    }
                }
            } header: {
                Text("En bref")
            } footer: {
                Text("L'application n'envoie à l'éditeur aucune donnée sur vous ni sur ce que vous consultez.")
            }
            Section("Ce qui reste sur votre appareil") {
                Text("Vos chaînes favorites, vos réglages, ainsi que le guide et les images déjà téléchargés. Vos favoris et vos réglages peuvent figurer dans les sauvegardes de votre appareil.")
                Text("Votre clé TMDB, si vous en ajoutez une, est gardée dans le trousseau de l'appareil. Supprimez-la dans les réglages avant de désinstaller l'application, car iOS peut la conserver.")
                Text("Le reste est effacé quand vous supprimez l'application.")
            }
            Section {
                Text("guidetvplus.com : les pages du guide, des chaînes et des programmes affichés ou préparés à l'avance.")
                Text("xmltvfr.fr : le guide de la semaine, le même fichier pour tous.")
                Text("Les sites qui hébergent les images des programmes et les logos des chaînes.")
                Text("TMDB, seulement si vous avez ajouté votre clé : cette clé et le titre des films et des séries à compléter.")
            } header: {
                Text("Les services contactés")
            } footer: {
                Text("Comme pour toute page web, ces services reçoivent votre adresse IP et des informations techniques sur la connexion. Ils les traitent selon leurs propres règles.")
            }
            Section("Rapports d'Apple") {
                Text("Si vous avez accepté, dans les réglages d'iOS, de partager des données avec les développeurs, Apple peut transmettre à l'éditeur des rapports de panne et des statistiques qui ne vous identifient pas.")
            }
            Section {
                ContactRow()
            } header: {
                Text("Une question ?")
            } footer: {
                Text("Si vous écrivez à l'éditeur, votre adresse et votre message ne servent qu'à vous répondre. Vous pouvez demander à les consulter ou à les faire supprimer, et saisir la CNIL en cas de désaccord.\n\nDernière mise à jour : 30 décembre 2026")
            }
        }
        .navigationTitle("Confidentialité")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct ContactRow: View {
    var body: some View {
        LabeledContent("Contact") {
            Link(Publisher.email, destination: URL(string: "mailto:\(Publisher.email)")!)
        }
    }
}
