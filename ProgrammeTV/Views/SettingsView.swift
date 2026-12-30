import SwiftUI

/// Réglages : la vue d'ouverture, la clé TMDB de l'utilisateur et les sources de l'app.
struct SettingsView: View {
    @Environment(TMDBAccount.self) private var account
    @Environment(\.dismiss) private var dismiss
    @AppStorage(StartView.key) private var startView = StartView.home
    @State private var key = ""
    @State private var message: String?
    @State private var isChecking = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Ouvrir l'app sur", selection: $startView) {
                        ForEach(StartView.allCases) { Text($0.title).tag($0) }
                    }
                } header: {
                    Text("Au démarrage")
                }

                Section {
                    if account.hasKey {
                        Label("Clé enregistrée", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                        Button("Supprimer la clé", role: .destructive) {
                            Task { await account.removeKey() }
                        }
                    } else {
                        SecureField("Votre clé TMDB", text: $key)
                            .textContentType(nil)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .submitLabel(.done)
                            .onSubmit(save)
                        Button(action: save) {
                            HStack {
                                Text("Vérifier et enregistrer")
                                Spacer()
                                if isChecking { ProgressView() }
                            }
                        }
                        .disabled(isChecking || key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        if let message {
                            Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                        }
                    }
                } header: {
                    Text("Images de films et de séries")
                } footer: {
                    Text("Quand le guide n'a pas d'image, l'app peut la chercher sur TMDB avec votre clé personnelle, gratuite pour un usage non commercial. La clé reste dans le trousseau de cet iPhone et n'est envoyée qu'à TMDB.")
                }

                if !account.hasKey {
                    Section("Obtenir une clé") {
                        Link("1. Créer un compte TMDB", destination: URL(string: "https://www.themoviedb.org/signup")!)
                        Link("2. Demander une clé d'API", destination: URL(string: "https://www.themoviedb.org/settings/api")!)
                        Text("3. Copier la clé d'API ou le jeton de lecture, puis le coller ci-dessus.")
                    }
                }

                Section("Informations") {
                    NavigationLink("Mentions légales") { LegalNoticeView() }
                    NavigationLink("Confidentialité") { PrivacyView() }
                }

                Section("Sources") { SourceFooter() }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Text(AppVersion.text)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(.bar)
            }
            .navigationTitle("Réglages")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Fermer") { dismiss() } }
            }
        }
    }

    private func save() {
        guard !isChecking else { return }
        isChecking = true
        message = nil
        Task {
            do {
                try await account.save(key)
                key = ""
            } catch {
                message = error.localizedDescription
            }
            isChecking = false
        }
    }
}

/// Proposition affichée sur l'accueil tant que l'utilisateur n'a pas répondu.
struct TMDBInvitation: View {
    let openSettings: () -> Void
    let dismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Des images manquent ?", systemImage: "photo.badge.plus").font(.headline)
            Text("Avec votre clé TMDB gratuite, l'app cherche l'image des films et des séries que le guide n'illustre pas.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            HStack(spacing: 20) {
                Button("Ajouter ma clé", action: openSettings).fontWeight(.semibold)
                Button("Plus tard", action: dismiss).foregroundStyle(.secondary)
            }
            .font(.subheadline)
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 14))
        .padding(.horizontal)
    }
}
