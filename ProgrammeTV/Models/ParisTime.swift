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

    static func range(_ broadcast: Broadcast) -> String {
        guard let end = broadcast.end else { return hour(broadcast.start) }
        return "\(hour(broadcast.start)) – \(hour(end))"
    }
}
