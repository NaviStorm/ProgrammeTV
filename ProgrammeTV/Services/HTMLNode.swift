import Foundation

/// Analyseur HTML minimal, suffisant pour lire les pages de guidetvplus.com
/// sans dépendance externe. Il construit un arbre et tolère les balises mal fermées.
final class HTMLNode {
    let tag: String
    let attributes: [String: String]
    private(set) var children: [HTMLNode] = []
    private let ownText: String
    let classes: Set<String>

    private init(tag: String, attributes: [String: String] = [:], text: String = "") {
        self.tag = tag
        self.attributes = attributes
        self.ownText = text
        self.classes = Set((attributes["class"] ?? "").split(whereSeparator: \.isWhitespace).map(String.init))
    }

    // MARK: Recherche

    /// Descendants correspondant à la balise et/ou à la classe, dans l'ordre du document.
    func all(_ tag: String? = nil, class className: String? = nil) -> [HTMLNode] {
        var found: [HTMLNode] = []
        collect(tag, className, into: &found)
        return found
    }

    func first(_ tag: String? = nil, class className: String? = nil) -> HTMLNode? {
        for child in children {
            if child.matches(tag, className) { return child }
            if let match = child.first(tag, class: className) { return match }
        }
        return nil
    }

    func first(id: String) -> HTMLNode? {
        for child in children {
            if child.attributes["id"] == id { return child }
            if let match = child.first(id: id) { return match }
        }
        return nil
    }

    /// Texte du nœud, espaces normalisés, en ignorant les descendants portant une classe donnée.
    func text(excluding excluded: Set<String> = []) -> String {
        var raw = ""
        appendText(to: &raw, excluding: excluded)
        return raw.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private func matches(_ tag: String?, _ className: String?) -> Bool {
        (tag == nil || tag == self.tag) && (className == nil || classes.contains(className!)) && self.tag != "#text"
    }

    private func collect(_ tag: String?, _ className: String?, into found: inout [HTMLNode]) {
        for child in children {
            if child.matches(tag, className) { found.append(child) }
            child.collect(tag, className, into: &found)
        }
    }

    private func appendText(to raw: inout String, excluding excluded: Set<String>) {
        if tag == "#text" { raw += ownText; return }
        for child in children where child.classes.isDisjoint(with: excluded) {
            child.appendText(to: &raw, excluding: excluded)
        }
    }

    // MARK: Analyse

    private static let voidTags: Set<String> = [
        "area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "source", "track", "wbr",
    ]
    private static let rawTags: Set<String> = ["script", "style"]

    static func parse(_ html: String) -> HTMLNode {
        let bytes = Array(html.utf8)
        let root = HTMLNode(tag: "#root")
        var stack = [root]
        var index = 0

        func string(_ range: Range<Int>) -> String { String(decoding: bytes[range], as: UTF8.self) }
        func find(_ needle: String, from start: Int) -> Int? {
            let target = Array(needle.utf8)
            guard start + target.count <= bytes.count else { return nil }
            var position = start
            while position + target.count <= bytes.count {
                if bytes[position] == target[0], bytes[position..<position + target.count].elementsEqual(target) {
                    return position
                }
                position += 1
            }
            return nil
        }
        func addText(_ range: Range<Int>) {
            guard !range.isEmpty else { return }
            stack[stack.count - 1].children.append(HTMLNode(tag: "#text", text: decodeEntities(string(range))))
        }

        while index < bytes.count {
            guard bytes[index] == UInt8(ascii: "<") else {
                let end = bytes[index...].firstIndex(of: UInt8(ascii: "<")) ?? bytes.count
                addText(index..<end)
                index = end
                continue
            }
            if bytes[index...].starts(with: Array("<!--".utf8)) {
                index = find("-->", from: index + 4).map { $0 + 3 } ?? bytes.count
                continue
            }
            // Fin de la balise, sans se laisser tromper par un « > » entre guillemets.
            var end = index + 1
            var quote: UInt8?
            while end < bytes.count {
                let byte = bytes[end]
                if let open = quote {
                    if byte == open { quote = nil }
                } else if byte == UInt8(ascii: "\"") || byte == UInt8(ascii: "'") {
                    quote = byte
                } else if byte == UInt8(ascii: ">") {
                    break
                }
                end += 1
            }
            guard end < bytes.count else { break }
            let content = string(index + 1..<end)
            index = end + 1

            if content.hasPrefix("!") || content.hasPrefix("?") { continue }
            if content.hasPrefix("/") {
                let name = content.dropFirst().trimmingCharacters(in: .whitespaces).lowercased()
                if let position = stack.lastIndex(where: { $0.tag == name }), position > 0 {
                    stack.removeSubrange(position...)
                }
                continue
            }

            let (name, attributes) = parseTag(content)
            let node = HTMLNode(tag: name, attributes: attributes)
            stack[stack.count - 1].children.append(node)
            if rawTags.contains(name) {
                let close = find("</\(name)", from: index) ?? bytes.count
                index = bytes[close...].firstIndex(of: UInt8(ascii: ">")).map { $0 + 1 } ?? bytes.count
            } else if !voidTags.contains(name), !content.hasSuffix("/") {
                stack.append(node)
            }
        }
        return root
    }

    private static func parseTag(_ content: String) -> (String, [String: String]) {
        let characters = Array(content)
        var index = 0
        while index < characters.count, !characters[index].isWhitespace, characters[index] != "/" { index += 1 }
        let name = String(characters[..<index]).lowercased()
        var attributes: [String: String] = [:]

        while index < characters.count {
            while index < characters.count, characters[index].isWhitespace || characters[index] == "/" { index += 1 }
            let keyStart = index
            while index < characters.count, !characters[index].isWhitespace, characters[index] != "=" { index += 1 }
            guard index > keyStart else { index += 1; continue }
            let key = String(characters[keyStart..<index]).lowercased()
            guard index < characters.count, characters[index] == "=" else { attributes[key] = ""; continue }
            index += 1
            var value = ""
            if index < characters.count, characters[index] == "\"" || characters[index] == "'" {
                let quote = characters[index]
                index += 1
                let start = index
                while index < characters.count, characters[index] != quote { index += 1 }
                value = String(characters[start..<index])
                index += 1
            } else {
                let start = index
                while index < characters.count, !characters[index].isWhitespace { index += 1 }
                value = String(characters[start..<index])
            }
            attributes[key] = decodeEntities(value)
        }
        return (name, attributes)
    }

    private static let entities: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": "\u{00A0}",
        "laquo": "«", "raquo": "»", "hellip": "…", "ndash": "–", "mdash": "—",
        "rsquo": "’", "lsquo": "‘", "eacute": "é", "egrave": "è", "agrave": "à", "ccedil": "ç",
    ]

    static func decodeEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        var result = ""
        var rest = Substring(text)
        while let ampersand = rest.firstIndex(of: "&") {
            result += rest[..<ampersand]
            rest = rest[ampersand...]
            guard let semicolon = rest.prefix(12).firstIndex(of: ";") else {
                result += "&"
                rest = rest.dropFirst()
                continue
            }
            let name = rest[rest.index(after: rest.startIndex)..<semicolon]
            if let decoded = decodeEntity(name) {
                result += decoded
                rest = rest[rest.index(after: semicolon)...]
            } else {
                result += "&"
                rest = rest.dropFirst()
            }
        }
        return result + rest
    }

    private static func decodeEntity(_ name: Substring) -> String? {
        guard name.hasPrefix("#") else { return entities[String(name)] }
        let digits = name.dropFirst()
        let code = digits.lowercased().hasPrefix("x") ? UInt32(digits.dropFirst(), radix: 16) : UInt32(digits)
        return code.flatMap(Unicode.Scalar.init).map { String(Character($0)) }
    }
}
