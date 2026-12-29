import SwiftUI

/// État d'un contenu téléchargé.
enum Loadable<Value: Sendable> {
    case loading
    case loaded(Value)
    case failed(String)

    var value: Value? {
        if case .loaded(let value) = self { value } else { nil }
    }

    /// Exécute un chargement. Une actualisation qui échoue garde le contenu déjà affiché.
    @MainActor
    mutating func update(with result: Result<Value, any Error>) {
        switch result {
        case .success(let value):
            self = .loaded(value)
        case .failure(let error):
            if error is CancellationError || (error as? URLError)?.code == .cancelled { return }
            if value == nil { self = .failed(error.localizedDescription) }
        }
    }
}

@MainActor
func capture<Value: Sendable>(_ work: () async throws -> Value) async -> Result<Value, any Error> {
    do { return .success(try await work()) } catch { return .failure(error) }
}

/// Affiche l'attente, l'erreur avec un bouton pour réessayer, ou le contenu.
struct LoadableView<Value: Sendable, Content: View>: View {
    let state: Loadable<Value>
    let retry: () async -> Void
    @ViewBuilder let content: (Value) -> Content

    var body: some View {
        switch state {
        case .loading:
            ProgressView("Chargement…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let message):
            ContentUnavailableView {
                Label("Programme indisponible", systemImage: "wifi.exclamationmark")
            } description: {
                Text(message)
            } actions: {
                Button("Réessayer") { Task { await retry() } }
                    .buttonStyle(.borderedProminent)
            }
        case .loaded(let value):
            content(value)
        }
    }
}
