import Foundation

/// A text file of Anki's notes or cards, as Anki writes one ("Notes in Plain Text") and reads one: before them, lines that
/// say how they are written — "#separator:tab", "#html:true", "#guid column:1", "#tags column:6", "#columns:Front⇥Back" —
/// each a "#", a name, a colon and what it is; a line that begins with "#" anywhere is no note, but a remark. Then a note a
/// line, its fields in quotes as a CSV's: the first is what the note is about — a word —, after the columns said to hold
/// its identifier, its type, its deck. (Read as a list, the lines about it were saved as words, "#separator:tab", and,
/// where the notes have an identifier, that instead of any word. The review of 5114d87, C8. As Anki's manual says it,
/// "Text Files: File Headers", and its source, rslib/src/import_export/text/csv.)
struct AnkiText {
    /// The mark that parts the fields.
    let mark: Character
    /// The fields are HTML: "<b>ice</b>&nbsp;cream".
    let html: Bool
    /// The columns that are no field: the note's identifier, its type, its deck, its tags.
    let aside: Set<Int>
    /// The names of the columns, where it says them.
    let names: [String]?
    /// The notes: the text after the lines about them.
    let notes: String

    private static let marks: [String: Character] = ["comma": ",", "semicolon": ";", "tab": "\t", "space": " ", "pipe": "|", "colon": ":"]
    private static let known: Set<String> = ["separator", "html", "tags", "columns", "notetype", "deck", "guid column", "notetype column",
                                             "deck column", "tags column", "match scope", "if matches"]

    /// Nil: a text whose first lines say nothing Anki's do. ("#fyp" may be a word of a list, "# Words" the title of one.)
    init?(_ text: String) {
        var rest = text.unicodeScalars.first?.value == 0xFEFF ? text.dropFirst() : text[...]
        guard rest.first == "#" else { return nil }
        var said: [String: Substring] = [:]
        while rest.first == "#" {
            let end = rest.firstIndex(where: \.isNewline) ?? rest.endIndex
            let line = rest[..<end].dropFirst()
            if let colon = line.firstIndex(of: ":") {
                let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
                if Self.known.contains(key) { said[key] = line[line.index(after: colon)...] }
            }
            rest = end < rest.endIndex ? rest[rest.index(after: end)...] : ""
        }
        guard !said.isEmpty else { return nil }
        notes = String(rest)
        // (By its name, or itself: "#separator:;". What a spreadsheet that kept the file put after it, "tab,,,", is not of it.)
        let separator = said["separator"] ?? ""
        mark = Self.marks[String(separator.trimmingCharacters(in: .whitespaces).lowercased().prefix(while: \.isLetter))]
            ?? separator.first.flatMap { Self.marks.values.contains($0) ? $0 : nil }
            ?? (notes.contains("\t") ? "\t" : WordList.csvMark(of: notes))
        html = said["html"]?.trimmingCharacters(in: .whitespaces).lowercased().hasPrefix("true") ?? false
        aside = Set(["guid column", "notetype column", "deck column", "tags column"].compactMap { key in
            said[key].flatMap { Int($0.trimmingCharacters(in: .whitespaces).prefix(while: \.isNumber)) }.map { $0 - 1 }
        })
        names = said["columns"].map { [mark] in WordList.fields(of: String($0), marks: [mark]).map { $0.trimmingCharacters(in: .whitespaces) } }
    }

    /// A field as the text it shows: of HTML, its tags aside — a line's end as a space —, its entities as the characters they
    /// stand for; and no sound ("apple [sound:apple.mp3]").
    func shown(_ field: String) -> String {
        guard field.contains(where: { $0 == "<" || $0 == "&" || $0 == "[" }) else { return field }
        var s = field
        while let r = s.range(of: "[sound:"), let end = s[r.upperBound...].firstIndex(of: "]") { s.replaceSubrange(r.lowerBound...end, with: "") }
        if html {
            var out = "", rest = s[...]
            while let open = rest.firstIndex(of: "<") {
                out += rest[..<open]
                let tag = rest[open...].dropFirst().drop { $0 == "/" }
                if ["br", "div", "p", "li", "tr", "td"].contains(tag.prefix(while: \.isLetter).lowercased()) { out += " " }
                rest = tag.firstIndex(of: ">").map { tag[tag.index(after: $0)...] } ?? ""
            }
            s = LarousseFC.decoded(out + rest)
        }
        return s.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
