import Foundation

/// Les horaires sont ceux de la télévision française : on les affiche à
/// l'heure de Paris, quel que soit le fuseau de l'iPhone.
enum ParisTime {
    static let timeZone = TimeZone(identifier: "Europe/Paris")!

    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        calendar.locale = Locale(identifier: "fr_FR")
        return calendar
    }()

    static func parse(_ iso: String) -> Date? {
        try? Date(iso, strategy: .iso8601)
    }

    static func minutesOfDay(_ date: Date) -> Int {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }

    static func hour(_ date: Date) -> String {
        let minutes = minutesOfDay(date)
        return String(format: "%02d:%02d", minutes / 60, minutes % 60)
    }

    /// « Aujourd'hui », « Demain » ou « Jeudi 31 décembre »
    static func day(_ date: Date, now: Date = .now) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
        switch days {
        case -1: return "Hier"
        case 0: return "Aujourd'hui"
        case 1: return "Demain"
        default:
            let style = Date.FormatStyle(locale: Locale(identifier: "fr_FR"), calendar: calendar, timeZone: timeZone)
            let text = date.formatted(style.weekday(.wide).day().month(.wide))
            return text.prefix(1).uppercased() + text.dropFirst()
        }
    }

    /// « Jeu. 31 »
    static func shortDay(_ date: Date) -> String {
        let style = Date.FormatStyle(locale: Locale(identifier: "fr_FR"), calendar: calendar, timeZone: timeZone)
        let weekday = date.formatted(style.weekday(.abbreviated))
        return "\(weekday.prefix(1).uppercased())\(weekday.dropFirst()) \(calendar.component(.day, from: date))"
    }

    static func range(_ broadcast: Broadcast) -> String {
        guard let end = broadcast.end else { return hour(broadcast.start) }
        return "\(hour(broadcast.start)) – \(hour(end))"
    }
}
