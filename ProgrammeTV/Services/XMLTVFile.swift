import Compression
import Foundation

/// Un programme du fichier XML TV Fr, réduit à ce qui complète guidetvplus.com.
struct XMLTVEntry: Codable, Hashable, Sendable {
    var start: Date
    var title: String
    var subtitle: String?
    /// « S1E10 »
    var number: String?
    /// « Film » ou « Série », si le fichier le dit clairement.
    var kind: String?
    var imageURL: URL?
    var year: Int?
    var directors: [String] = []
    var actors: [String] = []
}

/// Lecture du fichier « xmltv_fr.xml.gz ».
enum XMLTVFile {
    struct Contents: Sendable {
        /// Noms possibles de chaque chaîne, par identifiant du fichier.
        var names: [String: [String]] = [:]
        var entries: [String: [XMLTVEntry]] = [:]
    }

    /// Décompresse par morceaux : le fichier fait près de 90 Mo une fois ouvert.
    static func gunzip(_ source: URL, to destination: URL) throws {
        let input = try FileHandle(forReadingFrom: source)
        defer { try? input.close() }
        FileManager.default.createFile(atPath: destination.path, contents: nil)
        let output = try FileHandle(forWritingTo: destination)
        defer { try? output.close() }

        let head = try input.read(upToCount: 4096) ?? Data()
        guard let start = headerLength(head) else { throw CocoaError(.fileReadCorruptFile) }
        let filter = try OutputFilter(.decompress, using: .zlib) { data in
            if let data { try output.write(contentsOf: data) }
        }
        try filter.write(head.dropFirst(start))
        while let data = try input.read(upToCount: 1 << 18), !data.isEmpty {
            try filter.write(data)
        }
        try filter.finalize()
    }

    private static func headerLength(_ head: Data) -> Int? {
        let bytes = [UInt8](head)
        guard bytes.count > 18, bytes[0] == 0x1f, bytes[1] == 0x8b, bytes[2] == 8 else { return nil }
        let flags = bytes[3]
        var index = 10
        if flags & 4 != 0 { index += 2 + Int(bytes[10]) + Int(bytes[11]) << 8 }
        for flag: UInt8 in [8, 16] where flags & flag != 0 { // Nom du fichier, commentaire.
            while index < bytes.count, bytes[index] != 0 { index += 1 }
            index += 1
        }
        if flags & 2 != 0 { index += 2 }
        return index < bytes.count ? index : nil
    }

    /// Ne garde que les programmes qui commencent dans `period`.
    static func read(_ stream: InputStream, period: Range<Date>) throws -> Contents {
        let reader = Reader(period: period)
        let parser = XMLParser(stream: stream)
        parser.delegate = reader
        guard parser.parse(), !reader.contents.names.isEmpty else {
            throw parser.parserError ?? CocoaError(.fileReadCorruptFile)
        }
        return reader.contents
    }

    /// « 20261229211000 +0100 »
    static func date(_ text: String) -> Date? {
        let digits = text.utf8.prefix(14).map { Int($0) - 48 }
        guard digits.count == 14, digits.allSatisfy({ (0...9).contains($0) }) else { return nil }
        func number(_ range: Range<Int>) -> Int { digits[range].reduce(0) { $0 * 10 + $1 } }
        var offset = 0
        if let zone = text.split(separator: " ").last, zone.count == 5, let value = Int(zone.dropFirst()) {
            offset = (value / 100 * 60 + value % 100) * (zone.hasPrefix("-") ? -60 : 60)
        }
        // Jours depuis 1970, sans passer par un calendrier : il y a plus de 100 000 dates à lire.
        let year = number(0..<4), month = number(4..<6), day = number(6..<8)
        let y = month <= 2 ? year - 1 : year
        let dayOfYear = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1
        let days = 365 * y + y / 4 - y / 100 + y / 400 + dayOfYear - 719_468
        return Date(timeIntervalSince1970: Double(days * 86400 + number(8..<10) * 3600 + number(10..<12) * 60 + number(12..<14) - offset))
    }

    /// Saison et épisode sont comptés à partir de zéro : « 0.9. » est S1E10.
    static func number(_ text: String) -> String? {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false).map { part in
            Int(part.prefix { $0 != "/" }.trimmingCharacters(in: .whitespaces))
        }
        guard parts.count >= 2, let season = parts[0], let episode = parts[1] else { return nil }
        return "S\(season + 1)E\(episode + 1)"
    }

    static func kind(_ categories: [String]) -> String? {
        let names = categories.map { $0.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased() }
        guard !names.contains(where: { $0.contains("document") || $0.contains("jeunesse") }) else { return nil }
        if names.contains(where: { $0.hasPrefix("film") || $0.hasPrefix("telefilm") }) { return "Film" }
        guard !names.contains(where: { $0.contains("anim") }) else { return nil }
        return names.contains { $0.hasPrefix("serie") || $0.hasPrefix("feuilleton") } ? "Série" : nil
    }
}

private final class Reader: NSObject, XMLParserDelegate {
    var contents = XMLTVFile.Contents()
    private let period: Range<Date>
    private var channel = ""
    private var entry: XMLTVEntry?
    private var categories: [String] = []
    private var text = ""
    private var isReading = false

    init(period: Range<Date>) { self.period = period }

    func parser(_: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
        switch name {
        case "channel":
            channel = attributes["id"] ?? ""
            contents.names[channel] = [String(channel.prefix { $0 != "." })]
        case "programme":
            channel = attributes["channel"] ?? ""
            categories = []
            entry = attributes["start"].flatMap(XMLTVFile.date).flatMap { period.contains($0) ? XMLTVEntry(start: $0, title: "") : nil }
        case "icon" where entry != nil && entry?.imageURL == nil:
            // iOS refuse les adresses non chiffrées ; ces serveurs répondent aussi en https.
            if var address = attributes["src"] {
                if address.hasPrefix("http:") { address = "https:" + address.dropFirst(5) }
                entry?.imageURL = URL(string: address)
            }
        case "display-name", "title", "sub-title", "category", "date", "director", "actor", "episode-num":
            isReading = name == "display-name" || entry != nil
            text = ""
        default: break
        }
    }

    func parser(_: XMLParser, foundCharacters string: String) {
        if isReading { text += string }
    }

    func parser(_: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        if name == "programme", var entry {
            entry.kind = XMLTVFile.kind(categories)
            if !entry.title.isEmpty { contents.entries[channel, default: []].append(entry) }
            self.entry = nil
        }
        guard isReading else { return }
        isReading = false
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        switch name {
        case "display-name": contents.names[channel]?.append(value)
        case "title": if entry?.title.isEmpty == true { entry?.title = value }
        case "sub-title": if entry?.subtitle == nil { entry?.subtitle = value }
        case "category": categories.append(value)
        case "date": entry?.year = Int(value.prefix(4))
        case "director": entry?.directors.append(value)
        case "actor": if (entry?.actors.count ?? 0) < 12 { entry?.actors.append(value) }
        case "episode-num": entry?.number = XMLTVFile.number(value)
        default: break
        }
    }
}
