import Foundation

/// « Version 1.0.0 (30) » : le build est le nombre de commits, écrit à la compilation par la phase « Numéro de build ».
enum AppVersion {
    static var text: String { text(Bundle.main.infoDictionary ?? [:]) }

    static func text(_ info: [String: Any]) -> String {
        let version = info["CFBundleShortVersionString"] as? String ?? "?"
        let build = info["CFBundleVersion"] as? String ?? "?"
        return "Version \(version) (\(build))"
    }
}
