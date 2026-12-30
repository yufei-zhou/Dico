import Foundation

/// Where an English verb with a particle has its object, as a dictionary says it: by how it writes the expression — "live
/// in", "check sth↔in", "break sb/sth in", "go off sb/sth" — or by its label, "intransitive verb". A sentence that has a
/// thing's name right after the particle, where the expression has no object, uses the particle as a preposition: "The kids
/// stayed in the car" is staying, in the car — no "stay in", not to go out.
public struct ObjectPlaces: OptionSet, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    /// No object: "live in", "cut in (on sb/sth)" — what the brackets hold has a preposition of its own.
    public static let none = ObjectPlaces(rawValue: 1)
    /// Between the two, and only there: "break sb/sth in".
    public static let between = ObjectPlaces(rawValue: 2)
    /// After the particle: "check sth↔in" (on either side of it), "go off sb/sth", "pass by (sb/sth)", "hang around (…)".
    public static let after = ObjectPlaces(rawValue: 4)
    /// One between the two and one after the particle: "involve sb in sth".
    public static let both = ObjectPlaces(rawValue: 8)

    /// The words that stand for any person or thing in a learner's dictionary's expressions.
    private static let stands: Set<String> = ["sb", "sth", "somebody", "something", "someone", "yourself", "oneself", "…", "..."]

    /// A word of an expression as it is written stands for its object: "sb/sth", "yourself/sb/sth", "(sth)", "(…)".
    private static func object(_ word: String) -> Bool {
        word.trimmingCharacters(in: CharacterSet(charactersIn: "()[]")).split(separator: "/").contains { stands.contains(String($0)) }
    }

    /// Where a dictionary's key says the object of this verb and particle is: "check sth↔in (to sth)" for "check", "in" is
    /// after. nil: the key is another expression's ("check in on sb", "set sth in motion").
    static func said(by key: String, verb: String, particle: String) -> ObjectPlaces? {
        var plain = key
        plain.unicodeScalars.removeAll { $0 == "\u{02C8}" || $0 == "\u{02CC}" }
        let moves = plain.contains("↔")
        let words = Fold.punctuation(plain).lowercased().replacingOccurrences(of: "↔", with: " ").split(separator: " ").map(String.init)
        guard words.count >= 2, words[0].split(separator: "/").contains(Substring(verb)) else { return nil }
        let first = object(words[1])
        let p = first ? 2 : 1
        guard p < words.count else { return nil }
        // ("march on…": what the particle takes is left open.)
        let open = words[p].count > 1 && words[p].hasSuffix("…")
        guard words[p].split(separator: "/").contains(where: { $0 == particle || (open && $0.dropLast() == particle) }) else { return nil }
        if open { return first ? .both : .after }
        let rest = words.dropFirst(p + 1)
        // (Whatever goes on after it: "look on sb/sth as sb/sth", "join in (sth/doing sth)" — and with a word before it that
        // may be left out: "ease off (on) sth".)
        if let next = rest.first(where: { !($0.hasPrefix("(") && $0.hasSuffix(")") && !object($0)) }), object(next),
           rest.first == next || rest.first?.hasSuffix(")") == true { return first ? .both : .after }
        // (What goes on in brackets may be left out: "(to sb)", "(on sth)"; any other word makes another expression.)
        var depth = 0
        for w in rest {
            if w.hasPrefix("(") { depth += 1 }
            guard depth > 0 else { return nil }
            if w.hasSuffix(")") { depth -= 1 }
        }
        return first ? (moves ? .after : .between) : ObjectPlaces.none
    }

    /// Where a dictionary's keys say it is, all those of the verb given.
    static func said(by keys: [String], verb: String, particle: String) -> ObjectPlaces {
        keys.reduce(into: []) { all, key in if let one = said(by: key, verb: verb, particle: particle) { all.formUnion(one) } }
    }
    /// Whether a dictionary writes its expressions' objects at all: the commonest verbs that have one — "put sth↔on", "pick
    /// sb/sth↔up" — are written with it, wherever it has them. (Webster's "put on" and "call off" are written with none,
    /// though it has a "show someone in": what it writes without says nothing.)
    static func areWritten(keys: (_ verb: String) -> [String]) -> Bool {
        let common = [("put", "on"), ("take", "off"), ("pick", "up"), ("carry", "out"), ("give", "up"), ("fill", "in"), ("cut", "off"), ("bring", "up")]
        let said = common.map { ObjectPlaces.said(by: keys($0.0), verb: $0.0, particle: $0.1) }.filter { !$0.isEmpty }
        return said.count >= 3 && said.allSatisfy { $0 != ObjectPlaces.none }
    }

    private static let part = try! NSRegularExpression(pattern: "\\b(in)?transitive verb\\b\\s*(?:\\[([^\\]]*)\\])?")
    /// What an expression's own part of an entry says, as the system's Oxford writes it — "intransitive verb", "transitive
    /// verb [paint sth in, paint in sth]", "[talk sb over]" —: `html` from the part's name to the next one's.
    static func said(byPart html: Substring, particle: String) -> ObjectPlaces {
        guard html.contains("transitive verb") else { return [] }
        var text = "", tag = false
        for c in html { if c == "<" { tag = true } else if c == ">" { tag = false } else if !tag { text.append(c) } }
        let ns = text as NSString
        return part.matches(in: text, range: NSRange(location: 0, length: ns.length)).reduce(into: []) { all, m in
            guard m.range(at: 1).location == NSNotFound else { all.formUnion(ObjectPlaces.none); return }
            let words = m.range(at: 2).location == NSNotFound ? [] : ns.substring(with: m.range(at: 2)).lowercased()
                .split(whereSeparator: { $0 == " " || $0 == "," || $0 == "\u{00A0}" }).map(String.init)
            let at = words.indices.filter { words[$0] == particle }
            // (No pattern: it has an object, wherever.)
            if at.isEmpty || at.contains(where: { $0 + 1 < words.count && object(words[$0 + 1]) }) { all.formUnion(.after) }
            else { all.formUnion(.between) }
        }
    }

    private static let label = try! NSRegularExpression(pattern: ">\\s*(in)?transitive verb\\s*<")
    /// What an expression's page labels it: "intransitive verb", "transitive verb" (Webster's), or both.
    static func said(byPage html: String) -> ObjectPlaces {
        guard html.contains("transitive verb") else { return [] }
        let ns = html as NSString
        return label.matches(in: html, range: NSRange(location: 0, length: ns.length)).reduce(into: []) { all, m in
            all.formUnion(m.range(at: 1).location == NSNotFound ? .after : ObjectPlaces.none)
        }
    }
}
