import Foundation

/// Choix des programmes montrés sur la page d'accueil.
enum HomeDay {
    enum Moment: String, CaseIterable, Identifiable {
        case now = "En ce moment"
        case morning = "Matin"
        case noon = "Midi"
        case afternoon = "Après-midi"
        case evening = "Ce soir"
        case night = "Nuit"
        var id: Self { self }

        func date(now: Date) -> Date {
            let hours: Double = switch self {
            case .now: 0
            case .morning: 7
            case .noon: 12
            case .afternoon: 14
            case .evening: 21.25
            case .night: 23.75
            }
            return self == .now ? now : ParisTime.calendar.startOfDay(for: now).addingTimeInterval(hours * 3600)
        }
    }

    /// Écarte la météo et les programmes de dix minutes ou moins, sauf pendant leur diffusion.
    static func cards(_ broadcasts: [Broadcast], now: Date) -> [Broadcast] {
        broadcasts.filter { broadcast in
            guard let end = broadcast.end else { return true }
            return end.timeIntervalSince(broadcast.start) > 10 * 60 || broadcast.isLive(at: now)
        }
    }

    /// Le programme diffusé à cette heure, sinon le suivant, sinon le dernier.
    static func target(in cards: [Broadcast], at date: Date) -> Broadcast? {
        cards.first { ($0.end ?? $0.start) > date } ?? cards.last
    }
}
