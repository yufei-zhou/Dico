import Foundation

/// WordReference's French–English dictionary as an MDX file ("WordReference French-English"). An entry is its
/// headword (`<div class="headword">`), its recordings, then blocks each after a rule (`<hr>`): the words of a sense
/// with their part of speech (`<span class="word">manger vtr: </span>`), a French gloss, the English meanings and
/// examples.
///
/// The blocks of the word itself come first — the website's "Principal" and "Additional Translations", where a
/// phrase may stand between them — then, to the end, the phrases with the word in them, its "Compound Forms"
/// ("salle à manger", "après manger"…): three quarters of an entry and more (manger: 11 blocks of its own and
/// 49 phrases; prendre 27 and 111; maison 6 and 73). Those are folded into one line ("49 phrases ▸") that opens
/// in place; each phrase is also an entry of its own, found as it is typed.
public enum WordReferenceFE {
    /// A dictionary's title says it is this one.
    public static func isOne(title: String) -> Bool { title.range(of: "WordReference", options: .caseInsensitive) != nil }

    /// Fewer phrases than this stay as they are.
    static let fewest = 4

    /// Added to the dictionary's stylesheet: the line of the folded phrases (a click opens it; a highlighted
    /// phrase or a place a link names inside opens it too, as any folded part). Its speakers in the middle of the
    /// capitals beside them, not on the line they stand on. Its rules halfway between the lines of text over and under
    /// them: with the same margin on both sides a rule stood 10 px under the letters and 15 over the next.
    public static let css = "details.mot-phrases>summary{list-style:none;cursor:pointer;color:#2b63c6;padding:3px 0;-webkit-user-select:none}"
        + "details.mot-phrases>summary::-webkit-details-marker{display:none}"
        + "details.mot-phrases>summary::after{content:\" \\25B8\"}"
        + "details.mot-phrases[open]>summary::after{content:\" \\25BE\"}"
        + "details.mot-phrases>summary:hover{text-decoration:underline}"
        + "details.mot-phrases{margin-top:-3px}"
        + "img.spkr{vertical-align:-2px}"
        + "hr{margin:10.25px 0 4.75px}"

    /// The entry with its phrases at the end folded (as it is when they are fewer than `fewest`, or when it is not
    /// laid out as described above).
    ///
    /// A form's record is a copy of its base form's entry under the form's name ("mangeons": all of "manger" but its
    /// recordings): it is folded as that entry is, its word taken from its first block. (The lookup shows such a copy
    /// once, telling it by the base form's text standing in it letter for letter: `Article.holds`.)
    public static func folded(_ html: String) -> String {
        guard var head = firstMatch(#"<div class="headword">(.*?)</div>"#, in: html).map(plain), !head.isEmpty else { return html }
        let rules = ranges(of: "<hr>", in: html)
        guard !rules.isEmpty else { return html }
        // The words of each block after a rule (none for its recordings).
        let words: [String?] = rules.indices.map { i in
            let end = i + 1 < rules.count ? rules[i + 1].lowerBound : html.endIndex
            return firstMatch(#"<span class="word">(.*?)</span>"#, in: String(html[rules[i].upperBound..<end])).map(plain)
        }
        if !words.contains(where: { $0.map { isOwn($0, headword: head) } == true }),
           let firstWords = words.compactMap({ $0 }).first, let base = word(of: firstWords) { head = base }
        // What each block is: the word's own (true), a phrase (false), or neither (nil).
        let kinds: [Bool?] = words.map { $0.map { isOwn($0, headword: head) } }
        // The phrases that end the entry, after the last block of its own.
        var first = kinds.count
        while first > 0, kinds[first - 1] == false { first -= 1 }
        let count = kinds.count - first
        guard count >= fewest, kinds[..<first].contains(true) else { return html }
        let at = rules[first]
        return String(html[..<at.lowerBound]) + "<hr><details class=\"mot-phrases\"><summary>\(count) phrases</summary>"
            + String(html[at.upperBound...]) + "</details>"
    }

    /// The words of a block are the entry's own when, without their placeholders ("[qch]", "[qqn]") and a reflexive
    /// "se", they are the headword and a part of speech: "se manger [qch] v pron", "grand, grande nm, nf" (the word
    /// and its feminine), "porter [qch] à [qqn] vtr + prép" (a construction: its preposition). "manger à sa faim
    /// loc v" is a phrase of "manger" — and the own words of the entry "manger à sa faim".
    static func isOwn(_ words: String, headword: String) -> Bool {
        var w = words.replacingOccurrences(of: #"\s*\[[^\]]*\]"#, with: "", options: .regularExpression)
        w = normalized(w)
        while w.hasSuffix(":") { w.removeLast(); w = w.trimmingCharacters(in: .whitespaces) }
        for se in ["se ", "s'"] where w.hasPrefix(se) && !headword.hasPrefix(se) { w.removeFirst(se.count); break }
        guard w.hasPrefix(headword) else { return false }
        let rest = w.dropFirst(headword.count)
        guard rest.isEmpty || rest.hasPrefix(" ") || rest.hasPrefix(",") else { return false }
        var tokens = rest.split(whereSeparator: { $0 == " " || $0 == "," }).map(String.init)
        if rest.hasPrefix(","), let other = tokens.first, !partsOfSpeech.contains(other) { tokens.removeFirst() }
        let construction = tokens.contains("+") || tokens.contains("ind")
        return tokens.allSatisfy { partsOfSpeech.contains($0) || construction && prepositions.contains($0) }
    }

    static let prepositions: Set<String> = ["à", "au", "aux", "de", "du", "des", "d'", "en", "sur", "pour", "avec", "par",
                                            "contre", "dans", "chez", "sous", "vers", "entre", "après", "avant", "sans"]

    /// The abbreviations WordReference writes after a word ("vtr", "v pron", "nm, nf", "loc adv", "vtr + prép").
    static let partsOfSpeech: Set<String> = [
        "vtr", "vi", "v", "pron", "impers", "ind", "aux", "nm", "nf", "nmf", "n", "adj", "adv", "prép", "prep", "conj",
        "interj", "inv", "pl", "mpl", "fpl", "nmpl", "nfpl", "mf", "m", "f", "loc", "expr", "art", "dét", "det", "déf",
        "abr", "abrév", "propre", "préf", "suff", "num", "sing", "+",
    ]

    /// The word a block's words are about, without its part of speech: "se manger [qch] v pron" → "manger",
    /// "grand, grande nm, nf" → "grand".
    static func word(of words: String) -> String? {
        var w = normalized(words.replacingOccurrences(of: #"\s*\[[^\]]*\]"#, with: "", options: .regularExpression))
        while w.hasSuffix(":") { w.removeLast(); w = w.trimmingCharacters(in: .whitespaces) }
        for se in ["se ", "s'"] where w.hasPrefix(se) { w.removeFirst(se.count); break }
        var tokens = w.split(separator: " ").map(String.init)
        while let last = tokens.last, partsOfSpeech.contains(last.trimmingCharacters(in: CharacterSet(charactersIn: ","))) { tokens.removeLast() }
        let word = tokens.joined(separator: " ").components(separatedBy: ", ")[0].trimmingCharacters(in: .whitespaces)
        return word.isEmpty ? nil : word
    }

    static func normalized(_ s: String) -> String {
        s.replacingOccurrences(of: "\u{2019}", with: "'").lowercased()
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static func plain(_ s: String) -> String {
        let text = s.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: "&nbsp;", with: " ").replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&#39;", with: "'").replacingOccurrences(of: "&apos;", with: "'")
        return normalized(text)
    }

    private static func firstMatch(_ pattern: String, in s: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]),
              let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)), let r = Range(m.range(at: 1), in: s) else { return nil }
        return String(s[r])
    }

    private static func ranges(of needle: String, in s: String) -> [Range<String.Index>] {
        var out: [Range<String.Index>] = []
        var from = s.startIndex
        while let r = s.range(of: needle, range: from..<s.endIndex) { out.append(r); from = r.upperBound }
        return out
    }
}
