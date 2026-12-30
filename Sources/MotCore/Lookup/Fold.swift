import Foundation

/// Text folding used for indexing and matching: case-, diacritic- and width-insensitive,
/// typographic apostrophes/hyphens unified, ligatures expanded, whitespace collapsed.
public enum Fold {
    static let apostrophes: Set<Character> = ["\u{2019}", "\u{2018}", "\u{02BC}", "\u{00B4}", "\u{0060}", "\u{FF07}", "\u{2032}"]
    static let hyphens: Set<Character> = ["\u{2010}", "\u{2011}", "\u{2012}", "\u{2013}", "\u{2212}", "\u{FE63}", "\u{FF0D}"]

    /// Unify apostrophes and hyphens only (keeps case and accents).
    public static func punctuation(_ s: String) -> String {
        var needs = false
        for c in s where apostrophes.contains(c) || hyphens.contains(c) || c == "\u{00A0}" { needs = true; break }
        guard needs else { return s }
        var out = ""
        out.reserveCapacity(s.utf8.count)
        for c in s {
            if apostrophes.contains(c) { out.append("'") }
            else if hyphens.contains(c) { out.append("-") }
            else if c == "\u{00A0}" { out.append(" ") }
            else { out.append(c) }
        }
        return out
    }

    /// A ligature as the two letters it is made of, and nothing else changed — of a word in lower case: "cœur" and
    /// "coeur" are one word, as a keyboard has the ligature or not. (An accent is another thing: "dès" is not "des".)
    public static func unligatured(_ s: String) -> String {
        guard s.contains(where: { $0 == "œ" || $0 == "æ" }) else { return s }
        return s.replacingOccurrences(of: "œ", with: "oe").replacingOccurrences(of: "æ", with: "ae")
    }

    /// Folded matching key. A leading "*" (Le Robert's aspirated-h marker, "*haut") is ignored.
    public static func key(_ raw: String) -> String {
        let s = raw.count > 1 && raw.hasPrefix("*") ? String(raw.dropFirst()) : raw
        // ASCII fast path.
        var ascii = true
        for b in s.utf8 where b >= 0x80 { ascii = false; break }
        if ascii {
            var bytes: [UInt8] = []
            bytes.reserveCapacity(s.utf8.count)
            var lastSpace = true
            for b in s.utf8 {
                if b == 0x20 || b == 0x09 || b == 0x0A || b == 0x0D {
                    if !lastSpace { bytes.append(0x20); lastSpace = true }
                    continue
                }
                lastSpace = false
                bytes.append(b >= 0x41 && b <= 0x5A ? b + 32 : (b == 0x60 ? 0x27 : b))
            }
            if bytes.last == 0x20 { bytes.removeLast() }
            return String(decoding: bytes, as: UTF8.self)
        }
        var t = punctuation(s)
        if t.contains(where: { "œŒæÆßẞﬁﬂ".contains($0) }) {
            t = t.replacingOccurrences(of: "œ", with: "oe").replacingOccurrences(of: "Œ", with: "oe")
                .replacingOccurrences(of: "æ", with: "ae").replacingOccurrences(of: "Æ", with: "ae")
                .replacingOccurrences(of: "ß", with: "ss").replacingOccurrences(of: "ẞ", with: "ss")
                .replacingOccurrences(of: "ﬁ", with: "fi").replacingOccurrences(of: "ﬂ", with: "fl")
        }
        t = t.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        // Collapse whitespace.
        var out = ""
        out.reserveCapacity(t.utf8.count)
        var lastSpace = true
        for ch in t {
            if ch.isWhitespace {
                if !lastSpace { out.append(" "); lastSpace = true }
            } else {
                out.append(ch); lastSpace = false
            }
        }
        if out.hasSuffix(" ") { out.removeLast() }
        return out
    }

    /// Prefix match for typed text: a letter typed with an accent must match exactly, a letter typed
    /// without one matches any accented form ("élev" matches élève and élevé, not elevate).
    public static func typedPrefix(_ word: String, matches query: String) -> Bool {
        let w = Array(unligatured(punctuation(word).lowercased())), q = Array(unligatured(punctuation(query).lowercased()))
        guard w.count >= q.count else { return false }
        for (a, b) in zip(w, q) where a != b {
            let plainB = String(b).folding(options: .diacriticInsensitive, locale: nil)
            guard plainB == String(b), String(a).folding(options: .diacriticInsensitive, locale: nil) == plainB else { return false }
        }
        return true
    }

    /// Normalized resource path for .mdd lookups: lowercase, forward slashes, no leading slash.
    public static func resourcePath(_ s: String) -> String {
        var p = s.precomposedStringWithCanonicalMapping.lowercased().replacingOccurrences(of: "\\", with: "/")
        while p.hasPrefix("/") { p.removeFirst() }
        while p.hasPrefix("./") { p.removeFirst(2) }
        return p
    }

    /// Exclusive upper bound for a prefix range scan over UTF-8 binary-collated text.
    public static func prefixUpperBound(_ prefix: String) -> String { prefix + "\u{10FFFF}" }
}
