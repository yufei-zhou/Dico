import Foundation

/// A word's part of speech, as a list's row says it before what the word means — as Frhelper does ("n.f. 苹果；苹果形物体"):
/// a French word's as Larousse writes it, closed up ("n. f." n.f., "v. pr." v.pr.; WordReference's "nf" n.f., "v pron"
/// v.pr.), an English word's as dictionaries for Chinese readers do (Oxford's "noun" n., "adjective" adj.).
public enum PartOfSpeech {
    /// How a dictionary says it: Larousse's grammar ("n. f."), WordReference's words of an entry ("thrombine nf: "), or in
    /// English words (Oxford Advanced's, the system's Oxford's, Webster's "noun").
    public enum Style: Sendable { case french, wordReference, english }

    public struct Mark: Sendable { public let at: Int; public let raw: String; public let style: Style }

    /// The markups the dictionaries in use say it in: the text they mark, and how. (Each tried only where its class is.)
    private static let kinds: [(probe: String, pattern: NSRegularExpression, style: Style)] = {
        func re(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p, options: [.caseInsensitive]) }
        return [
            ("class=\"grammar-label\"", re("<span[^>]*class=\"grammar-label\"[^>]*>([^<]*)<"), .french),
            ("class=\"word\"", re("<span[^>]*class=\"word\"[^>]*>([^<]*)</span>"), .wordReference),
            ("class=\"t-pos\"", re("<span[^>]*class=\"t-pos\"[^>]*>(?:\\s*<[^>]*>)*\\s*([^<]+)"), .english),
            ("class=\"ps\"", re("<span[^>]*class=\"ps\"[^>]*>([^<]+)"), .english),
            ("class=\"parts-of-speech\"", re("<\\w+[^>]*class=\"parts-of-speech\"[^>]*>(?:\\s*<[^>]*>)*\\s*([^<]+)"), .english),
        ]
    }()

    /// Where an article's html says a part of speech (in UTF-16 units), in its order.
    public static func marks(in html: String) -> [Mark] {
        var out: [Mark] = []
        // (A string of Foundation's own: a Swift string is searched slowly, the whole of it for each kind of mark it
        // does not have — a tenth of the time an index of a dictionary's Chinese took.)
        let ns = NSString(string: html)
        let html = ns as String
        for k in kinds where ns.range(of: k.probe, options: .literal).location != NSNotFound {
            for m in k.pattern.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
                out.append(Mark(at: m.range.location, raw: ns.substring(with: m.range(at: 1)), style: k.style))
            }
        }
        return out.count > 1 ? out.sorted { $0.at < $1.at } : out
    }

    /// The label of what is said at a place: that of the last part of speech said before it. nil: none said before it,
    /// or one no label is made of (WordReference's phrases, "expr").
    static func label(before at: Int, in marks: [Mark]) -> String? {
        marks.last { $0.at < at }.flatMap(label)
    }

    public static func label(_ m: Mark) -> String? {
        switch m.style {
        case .french: return french(m.raw)
        case .wordReference: return wordReference(m.raw)
        case .english: return english(m.raw)
        }
    }

    /// Larousse's grammar, its abbreviations closed up: "n. f." n.f., "v. t. ind." v.t.ind., "adj. et n." adj. et n.
    /// (without a register or a field after it: "v. i. T." v.i., "n. m. TR." n.m.). Two of them too long for a row's
    /// start, the first: "adj. inv. et n. m. inv." adj.inv.
    static func french(_ raw: String) -> String? {
        var s = raw.replacingOccurrences(of: "\u{00A0}", with: " ").trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: ",;:")))
        s = s.replacingOccurrences(of: "(\\s+\\p{Lu}+\\.)+$", with: "", options: .regularExpression)
        guard !s.isEmpty, s.count <= 40 else { return nil }
        let joined = s.replacingOccurrences(of: "\\.\\s+(?!(?:et|ou)\\b)(?=\\p{Ll})", with: ".", options: .regularExpression)
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return shortened(joined)
    }

    /// A label longer than a row's start allows (12 letters, "v.t. et v.i."): its first part ("v.i. et v.t.ind." v.i.).
    static func shortened(_ label: String) -> String {
        guard label.count > 12, let and = label.range(of: " et ") ?? label.range(of: " ou ") else { return label }
        return String(label[..<and.lowerBound])
    }

    /// WordReference's abbreviations after the words of an entry ("thrombine nf: ", "se manger [qch] v pron: "), as Larousse
    /// writes them: nf n.f., vtr v.t., "v pron" v.pr., "nm, nf" n. (a noun of both genders), "loc adv" loc.adv. A phrase's
    /// ("expr") has none.
    static func wordReference(_ raw: String) -> String? {
        var w = raw.replacingOccurrences(of: #"\[[^\]]*\]"#, with: " ", options: .regularExpression)
        w = w.trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: ":")))
        var tokens = w.split(whereSeparator: { $0 == " " || $0 == "\u{00A0}" }).map(String.init)
        var tail: [String] = []
        while let last = tokens.last, WordReferenceFE.partsOfSpeech.contains(last.trimmingCharacters(in: CharacterSet(charactersIn: ","))) {
            tail.insert(last.trimmingCharacters(in: CharacterSet(charactersIn: ",")), at: 0)
            tokens.removeLast()
        }
        guard !tail.isEmpty, !tail.contains("expr") else { return nil }
        // (What it is constructed with: "vtr + prép" is v.t.)
        if let plus = tail.firstIndex(of: "+") { tail = Array(tail[..<plus]) }
        // "nm, nf", "nmf": a noun of both genders; "adj mf": an adjective of both. A name: n.pr. ("Achille nm propre").
        if tail.contains("propre") { return "n.pr." }
        if Set(tail).isSuperset(of: ["nm", "nf"]) || tail == ["nmf"] { return "n." }
        tail.removeAll { $0 == "mf" || WordReferenceFE.prepositions.contains($0) }
        let names: [String: String] = [
            "nm": "n.m.", "nf": "n.f.", "nmf": "n.", "n": "n.", "nmpl": "n.m.pl.", "nfpl": "n.f.pl.", "npl": "n.pl.",
            "vtr": "v.t.", "vi": "v.i.", "v": "v.", "adj": "adj.", "adv": "adv.", "prép": "prép.", "prep": "prép.",
            "conj": "conj.", "interj": "interj.", "pron": "pron.", "art": "art.", "dét": "dét.", "det": "dét.", "déf": "déf.",
            "inv": "inv.", "pl": "pl.", "mpl": "m.pl.", "fpl": "f.pl.", "m": "m.", "f": "f.", "loc": "loc.", "ind": "ind.",
            "impers": "impers.", "aux": "aux.", "abr": "abr.", "abrév": "abr.", "propre": "pr.", "préf": "préf.",
            "suff": "suff.", "num": "num.", "sing": "sing.",
        ]
        var out = ""
        for (i, t) in tail.enumerated() {
            // ("v pron": the verb's own "pron", v.pr.)
            if t == "pron", i > 0, tail[i - 1] == "v" { out += "pr."; continue }
            guard let n = names[t] else { return nil }
            out += n
        }
        return out.isEmpty ? nil : out
    }

    /// An English dictionary's part of speech, as dictionaries for Chinese readers write it: noun n., verb v.,
    /// "transitive verb" vt., adjective adj. nil for what has no such abbreviation ("geographical name").
    static func english(_ raw: String) -> String? {
        let s = raw.lowercased().replacingOccurrences(of: "\\([^)]*\\)", with: " ", options: .regularExpression)
            .split(whereSeparator: { $0.isWhitespace || $0 == "," }).joined(separator: " ")
        let names: [(String, String)] = [
            ("transitive verb", "vt."), ("intransitive verb", "vi."), ("phrasal verb", "phr.v."), ("modal verb", "modal v."),
            ("auxiliary verb", "aux.v."), ("linking verb", "v."), ("reflexive verb", "v."), ("transitive or intransitive verb", "v."),
            ("intransitive or transitive verb", "v."), ("plural noun", "n.pl."), ("noun plural", "n.pl."), ("proper noun", "n."),
            ("ordinal number", "num."), ("definite article", "art."), ("indefinite article", "art."),
            ("combining form", "comb.form"), ("noun", "n."), ("verb", "v."), ("adjective", "adj."), ("adverb", "adv."),
            ("preposition", "prep."), ("conjunction", "conj."), ("pronoun", "pron."), ("determiner", "det."),
            ("exclamation", "exclam."), ("interjection", "int."), ("abbreviation", "abbr."), ("number", "num."),
            ("numeral", "num."), ("article", "art."), ("prefix", "pref."), ("suffix", "suf."), ("symbol", "symb."),
        ]
        for (name, label) in names where s == name || s.hasPrefix(name + " ") { return label }
        return nil
    }

    /// Where a row's line (`line`) says a part of speech: at its start and after a part's end ("；", "; "), a label and a
    /// space after it. (A row cut short is not cut after one: "烟抽得很多；adj.…" says nothing of the adjective.)
    public static func labelRanges(in line: String) -> [NSRange] {
        labelPattern.matches(in: line, range: NSRange(location: 0, length: (line as NSString).length)).map { $0.range(at: 1) }
    }
    private static let labelPattern = try! NSRegularExpression(
        pattern: "(?:^|；|; )((?:\\p{L}+\\.)+(?: (?:et|ou) (?:\\p{L}+\\.)+)?|modal v\\.|comb\\.form)(?= )")

    /// A row's line of parts each said under its part of speech: the label before the first, and again where it changes
    /// ("v.t. 吃, 食；进餐, 吃饭；n.m. 食物").
    static func line(_ parts: [(label: String?, text: String)], separator: String = "；") -> String {
        var out = "", said: String?
        for p in parts {
            if !out.isEmpty { out += separator }
            if let l = p.label, l != said { out += l + " " }
            said = p.label ?? said
            out += p.text
        }
        return out
    }
}
