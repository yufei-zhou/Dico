import Foundation

/// One line of plain text that says what an article is about: shown next to a collapsed
/// dictionary so the popup stays short without hiding what each dictionary has.
public enum Gist {
    /// Classes that mark a definition or translation in the dictionaries people actually use:
    /// Mot's own format, Apple/Oxford ("trans", "df"), Larousse, Collins, Le Robert, Merriam-Webster,
    /// Oxford Advanced Learner's ("t-def"), WordReference ("meaning"), 新世纪法汉大词典 ("fh-definition").
    /// The first pattern that occurs in an article wins.
    static let definitionClasses = [
        "m-def", "Traduction chinois", #"df(?: [^"]*)?"#, #"trans(?: [^"]*)?"#, #"cit type-translation[^"]*"#, "d_dfn", "ssens",
        "t-def", "dtText", "meaning", "fh-definition",
    ]
    /// Inside a definition, the part to show when there is one: the translation of a bilingual entry.
    static let translationClasses = ["t-chn"]

    private static func definitions(in html: String, max: Int = 3, limit: Int = 80_000) -> [String]? {
        locatedDefinitions(in: html, max: max, limit: limit)?.map(\.text)
    }

    /// The same, each with where it is in the html (in UTF-16 units: where its element opens).
    /// - Parameter whole: each definition whole — a bilingual one's own language too ("energy or speed 能量；速度"), not
    ///   its translation alone; the same definitions, in the same order.
    private static func locatedDefinitions(in html: String, max: Int = 3, limit: Int = 80_000, whole: Bool = false) -> [(text: String, at: Int)]? {
        // (Searched as a string of Foundation's own: a Swift string searched through it is read slowly, the whole of it
        // for each mark it does not have — 13 ms of "show"'s first entry, for the Larousse's and the 7 classes before
        // "t-def". Each Chinese word typed reads the definitions of the first words it finds: B07.)
        let text = NSString(string: html)
        // The Larousse French-Chinese gives French then Chinese: the Chinese of its first senses.
        if text.range(of: LarousseFC.marker, options: .literal).location != NSNotFound {
            let found = located(in: html, pattern: "<(div)[^>]*class=\"definition\"[^>]*>", max: Swift.max(12, max), limit: limit) ?? []
            var chinese = found.compactMap { f in LarousseFC.chinese(of: plain(f.inner)).map { (text: whole ? plain(f.inner) : $0, at: f.at) } }
            if chinese.isEmpty, let heading = located(in: html, pattern: "<(div)[^>]*class=\"entry-meta pos-heading\"[^>]*>", max: 1)?.first,
               let zh = LarousseFC.headingChinese(plain(heading.inner)) {
                chinese = [(whole ? plain(heading.inner) : zh, heading.at)]
            }
            if !chinese.isEmpty { return Array(chinese.prefix(max)) }
        }
        for c in definitionClasses {
            // (The plain start of the pattern must be there at all: a search of the text, not of the pattern.)
            let start = "class=\"" + c.prefix { $0 != "(" && $0 != "[" }
            guard text.range(of: start, options: .literal).location != NSNotFound else { continue }
            if let found = located(in: text as String, pattern: "<(\\w+)[^>]*class=\"" + c + "\"[^>]*>", max: max, limit: limit) {
                return found.map { piece in
                    if whole { return (piece.inner, piece.at) }
                    for t in translationClasses {
                        if let inner = elements(in: piece.inner, pattern: "<(\\w+)[^>]*class=\"" + t + "\"[^>]*>", max: 1)?.first { return (inner, piece.at) }
                    }
                    return (piece.inner, piece.at)
                }
            }
        }
        return nil
    }

    /// What an article says its word means, definition by definition in its order, as plain text (of a bilingual
    /// definition, the translation). Empty when the article marks its definitions in no way known here.
    static func definitionTexts(for article: MotDictionary.Article, max: Int) -> [String] {
        var html = article.html
        if let anchor = article.anchor {
            let id = "id=\"" + anchor + "\""
            guard let part = elements(in: html, pattern: "<(\\w+)[^>]*\\b" + NSRegularExpression.escapedPattern(for: id) + "[^>]*>", max: 1, limit: 400_000)?.first else { return [] }
            html = part
        }
        return (definitions(in: html, max: max, limit: 400_000) ?? []).map { plain($0) }
    }

    /// The same, each with its part of speech (`PartOfSpeech`): the one the article says it under — "manger"'s first
    /// senses are v.t., its last n.m.
    static func labelledDefinitionTexts(for article: MotDictionary.Article, max: Int) -> [(text: String, label: String?)] {
        guard let (html, found) = locatedDefinitions(of: article, max: max) else { return [] }
        let marks = PartOfSpeech.marks(in: html)
        return found.map { (plain($0.text), PartOfSpeech.label(before: $0.at, in: marks)) }
    }

    /// The same definitions, each whole: a bilingual one's own language too ("energy or speed 能量；速度"), not its
    /// translation alone. No part of speech.
    static func wholeDefinitionTexts(for article: MotDictionary.Article, max: Int) -> [String] {
        locatedDefinitions(of: article, max: max, whole: true)?.found.map { plain($0.text) } ?? []
    }

    /// The part of the article that is its entry (its anchor's element), and its definitions.
    private static func locatedDefinitions(of article: MotDictionary.Article, max: Int, whole: Bool = false) -> (html: String, found: [(text: String, at: Int)])? {
        var html = article.html
        if let anchor = article.anchor {
            let id = "id=\"" + anchor + "\""
            guard let part = elements(in: html, pattern: "<(\\w+)[^>]*\\b" + NSRegularExpression.escapedPattern(for: id) + "[^>]*>", max: 1, limit: 400_000)?.first else { return nil }
            html = part
        }
        return locatedDefinitions(in: html, max: max, limit: 400_000, whole: whole).map { (html, $0) }
    }

    /// What `text(for:)` reads, definition by definition as plain text, each with the part of speech it is said under.
    /// Empty where the part of the article it reads says none (an expression explained in another word's entry, a page
    /// of links); one piece, the whole, where it marks no definitions.
    static func labelledPieces(for article: MotDictionary.Article) -> [(text: String, label: String?)] {
        let html = shownPart(of: article)
        let marks = PartOfSpeech.marks(in: html)
        guard let mark = marks.first else { return [] }
        guard let found = locatedDefinitions(in: html) else { return [(plain(html), PartOfSpeech.label(mark))] }
        return found.map { (plain($0.text), PartOfSpeech.label(before: $0.at, in: marks)) }
    }

    /// The part of speech of what `text(for:)` says first.
    public static func label(for article: MotDictionary.Article) -> String? { labelledPieces(for: article).first?.label }

    /// The part of an article `text(for:)` reads: its body; of a sub-entry ("pomme de terre" inside "pomme"), what that
    /// part says — where the place is only the expression's heading ("give up" in "give"), what follows it.
    private static func shownPart(of article: MotDictionary.Article) -> String {
        var html = article.style == .system
            ? (article.html.range(of: "<body").map { String(article.html[$0.lowerBound...]) } ?? article.html)
            : article.html
        if let anchor = article.anchor {
            let id = "id=\"" + anchor + "\""
            if let part = elements(in: html, pattern: "<(\\w+)[^>]*\\b" + NSRegularExpression.escapedPattern(for: id) + "[^>]*>", max: 1, limit: 400_000)?.first {
                if definitions(in: part) == nil, let at = html.range(of: id) {
                    html = String(html[at.upperBound...].prefix(12_000))
                } else {
                    html = part
                }
            }
        }
        return html
    }

    /// (`withHead`: as it is, its headword where it opens it — WordReference's thréonine is "threonine n", the meaning.)
    public static func text(for article: MotDictionary.Article, limit: Int = 90, withHead: Bool = false) -> String {
        // A sub-entry ("pomme de terre" inside "pomme"): what that part says, not the head entry.
        let html = shownPart(of: article)
        var pieces: [String] = []
        if article.style == .native, html.contains("m-trl"), let li = elements(in: html, pattern: "<(li)>", max: 2) { pieces = li }
        if pieces.isEmpty, let found = definitions(in: html) { pieces = found }
        if pieces.isEmpty { pieces = [html] }
        var seen = Set<String>()
        var s = pieces.map { plain($0).trimmingCharacters(in: CharacterSet(charactersIn: " ;；,:.")) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }.joined(separator: "；")
        // Most articles open with their own headword: the popup's header already shows it. (The word itself, written
        // with its syllables marked or not — not the start of a longer one: "consol" is short for "consolidated".)
        let head = Fold.key(article.headword), least = article.headword.count
        for _ in 0..<2 where !withHead && !head.isEmpty && s.count >= least {
            let c = Array(s)
            guard let n = (least...min(c.count, least + 2)).first(where: { n in
                Fold.key(String(c[..<n])) == head && (n == c.count || !c[n].isLetter || WordAt.containsCJK(String(c[n])))
            }) else { break }
            s = String(c[n...]).trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "·•,;:|¹²³⁴1234-")))
        }
        if s.count > limit { s = String(s.prefix(limit)).trimmingCharacters(in: .whitespaces) + "…" }
        return s
    }

    /// Inner HTML of the first `max` elements whose opening tag matches `pattern` (capture group 1
    /// is the tag name; nested tags of the same name are balanced). nil when nothing matches.
    private static func elements(in html: String, pattern: String, max: Int, limit: Int = 80_000) -> [String]? {
        located(in: html, pattern: pattern, max: max, limit: limit)?.map(\.inner)
    }

    /// The same, each with where its opening tag is (in UTF-16 units).
    private static func located(in html: String, pattern: String, max: Int, limit: Int = 80_000) -> [(inner: String, at: Int)]? {
        guard let re = try? NSRegularExpression(pattern: pattern, options: []) else { return nil }
        let ns = html as NSString
        let limit = Swift.min(ns.length, limit)
        var out: [(inner: String, at: Int)] = []
        var from = 0
        while out.count < max, from < limit, let m = re.firstMatch(in: html, range: NSRange(location: from, length: limit - from)) {
            let tag = ns.substring(with: m.range(at: 1))
            let start = m.range.location + m.range.length
            var depth = 1, at = start, end = -1
            while depth > 0, at < limit {
                let close = ns.range(of: "</" + tag, options: [.caseInsensitive], range: NSRange(location: at, length: limit - at))
                guard close.location != NSNotFound else { break }
                let open = ns.range(of: "<" + tag, options: [.caseInsensitive], range: NSRange(location: at, length: close.location - at))
                if open.location != NSNotFound {
                    // "<span" must not match "<spanner": the next character ends the tag name.
                    let next = open.location + open.length < ns.length ? ns.character(at: open.location + open.length) : 62
                    if next == 62 || next == 32 || next == 47 || next == 10 || next == 9 { depth += 1 }
                    at = open.location + open.length
                    continue
                }
                depth -= 1
                if depth == 0 { end = close.location }
                at = close.location + close.length
            }
            guard end >= start else { break }
            out.append((ns.substring(with: NSRange(location: start, length: end - start)), m.range.location))
            from = end
        }
        return out.isEmpty ? nil : out
    }

    private static let entities: [(String, String)] = [("&nbsp;", " "), ("&amp;", "&"), ("&lt;", "<"), ("&gt;", ">"),
                                                       ("&quot;", "\""), ("&#39;", "'"), ("&apos;", "'")]

    /// Tags, style/script blocks and entities removed, whitespace collapsed.
    public static func plain(_ html: String) -> String {
        var s = String(html.prefix(40_000))
        for block in ["style", "script", "head", "title"] {
            while let a = s.range(of: "<\(block)", options: .caseInsensitive),
                  let b = s.range(of: "</\(block)>", options: .caseInsensitive, range: a.upperBound..<s.endIndex) {
                s.removeSubrange(a.lowerBound..<b.upperBound)
            }
        }
        var out = ""
        out.reserveCapacity(Swift.min(s.count, 2000))
        var inTag = false, lastSpace = true
        for ch in s {
            if ch == "<" { inTag = true; if !lastSpace { out.append(" "); lastSpace = true }; continue }
            if ch == ">" { inTag = false; continue }
            if inTag { continue }
            if ch.isWhitespace { if !lastSpace { out.append(" "); lastSpace = true } } else { out.append(ch); lastSpace = false }
            if out.count > 1200 { break }
        }
        for (e, r) in entities where out.contains(e) { out = out.replacingOccurrences(of: e, with: r) }
        return out.trimmingCharacters(in: .whitespaces)
    }
}
