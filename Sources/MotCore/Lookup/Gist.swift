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
    /// Classes that open a part of an entry which explains another expression than the entry's own word, under a
    /// heading of its own — an idiom, a phrasal verb, a derivative, a run-on: the Oxford Advanced Learner's ("t-idm-g",
    /// "t-pv-g", "t-dr-g"), the Larousse French-Chinese ("locution-block"), Merriam-Webster ("dro …"), Apple's Oxford
    /// dictionaries ("subEntryBlock …") —, WordReference's compound forms as they are folded here ("mot-phrases") and,
    /// in Apple's bilingual dictionaries, an example with its translation ("exg …").
    /// What such a part says is not what the entry's word means: "apple" is 苹果, not 掌上明珠 — the apple of sb's eye.
    /// (A list's row said both, and "tree" 发疯: out of your tree.)
    static let expressionClasses = ["t-idm-g", "t-pv-g", "t-dr-g", "locution-block", "mot-phrases", #"dro(?: [^"]*)?"#,
                                    #"subEntryBlock[^"]*"#, #"exg(?: [^"]*)?"#]
    private static let expressionOpen = try! NSRegularExpression(
        pattern: "<(\\w+)[^>]*class=\"(?:" + expressionClasses.joined(separator: "|") + ")\"[^>]*>")
    /// The plain start of each: an entry that has none of them marks no such part (a search of its text, not of a pattern).
    private static let expressionProbes = expressionClasses.map { "class=\"" + $0.prefix { $0 != "(" && $0 != "[" } }

    /// Which of an entry's definitions are read.
    enum Scope {
        /// What it says of its own word: not what its parts on other expressions say (`expressionClasses`). None where
        /// it says nothing but those (an entry that is only an idiom's: "Adam", not know sb from Adam).
        case own
        /// The same; where it says nothing of its own word, what it says of those expressions ("amok": run amok).
        case ownElseAll
        /// All of them, in their order.
        case all
    }

    /// The parts of an entry that explain another expression than its word (`expressionClasses`): each from where it
    /// opens to where it closes (in UTF-16 units), in their order — one inside another counts once, with it.
    static func expressionParts(in html: String, limit: Int = 80_000) -> [NSRange] {
        let ns = NSString(string: html)
        let html = ns as String
        guard expressionProbes.contains(where: { ns.range(of: $0, options: .literal).location != NSNotFound }) else { return [] }
        let limit = Swift.min(ns.length, limit)
        var out: [NSRange] = []
        var from = 0
        while from < limit, let m = expressionOpen.firstMatch(in: html, range: NSRange(location: from, length: limit - from)) {
            let start = m.range.location + m.range.length
            // (One that does not close in what is read: to its end.)
            let end = close(of: ns.substring(with: m.range(at: 1)), from: start, in: ns, limit: limit) ?? limit
            out.append(NSRange(location: m.range.location, length: end - m.range.location))
            from = Swift.max(end, start)
        }
        return out
    }

    /// The part of an entry on another expression than its word that holds a place in it (in UTF-16 units) — the
    /// innermost, without the tag that opens it. nil: the place is in none.
    private static func expressionPart(holding at: Int, in ns: NSString, limit: Int = 400_000) -> String? {
        let html = ns as String
        let limit = Swift.min(ns.length, limit)
        guard at < limit else { return nil }
        // (From the place back: the part's opening is near, a little before its heading — looked for in what stands
        // just before, then further back. Not through the whole of a long entry for each mark it does not have, nor
        // through every part before the place: a third of the time an index of the dictionary's Chinese took.)
        var before = at, looked = 0, reach = 4_000
        while before > 0, looked < 40 {
            let from = Swift.max(0, before - reach)
            var nearest = NSNotFound
            for probe in expressionProbes {
                let r = ns.range(of: probe, options: [.backwards, .literal], range: NSRange(location: from, length: before - from))
                if r.location != NSNotFound, nearest == NSNotFound || r.location > nearest { nearest = r.location }
            }
            guard nearest != NSNotFound else {
                if from == 0 { return nil }
                reach *= 8
                continue
            }
            looked += 1
            let open = ns.range(of: "<", options: [.backwards, .literal], range: NSRange(location: 0, length: nearest))
            guard open.location != NSNotFound else { return nil }
            if let m = expressionOpen.firstMatch(in: html, options: .anchored, range: NSRange(location: open.location, length: limit - open.location)) {
                let start = m.range.location + m.range.length
                let end = close(of: ns.substring(with: m.range(at: 1)), from: start, in: ns, limit: limit) ?? limit
                if start <= at, at < end { return ns.substring(with: NSRange(location: start, length: end - start)) }
            }
            before = open.location
        }
        return nil
    }

    private static func definitions(in html: String, max: Int = 3, limit: Int = 80_000, scope: Scope = .ownElseAll) -> [String]? {
        locatedDefinitions(in: html, max: max, limit: limit, scope: scope)?.map(\.text)
    }

    /// The same, each with where it is in the html (in UTF-16 units: where its element opens).
    /// - Parameter whole: each definition whole — a bilingual one's own language too ("energy or speed 能量；速度"), not
    ///   its translation alone; the same definitions, in the same order.
    /// - Parameter scope: which of them (`Scope`): those of the entry's own word, unless asked for all.
    private static func locatedDefinitions(in html: String, max: Int = 3, limit: Int = 80_000, whole: Bool = false,
                                           scope: Scope = .ownElseAll) -> [(text: String, at: Int)]? {
        if scope == .ownElseAll {
            return locatedDefinitions(in: html, max: max, limit: limit, whole: whole, scope: .own)
                ?? locatedDefinitions(in: html, max: max, limit: limit, whole: whole, scope: .all)
        }
        // (Searched as a string of Foundation's own: a Swift string searched through it is read slowly, the whole of it
        // for each mark it does not have — 13 ms of "show"'s first entry, for the Larousse's and the 7 classes before
        // "t-def". Each Chinese word typed reads the definitions of the first words it finds: B07.)
        let text = NSString(string: html)
        // (What the entry says of other expressions is passed over, not counted: read on after each such part.)
        let own = scope != .all
        // The Larousse French-Chinese gives French then Chinese: the Chinese of its first senses that have some.
        if text.range(of: LarousseFC.marker, options: .literal).location != NSNotFound {
            // (A sense of the Larousse's may begin with an expression it goes on to explain — "Pomme de discorde,  sujet
            // de querelle…" —: not the word's own either.)
            var texts: [String] = []
            let found = located(in: text as String, pattern: "<(div)[^>]*class=\"definition\"[^>]*>", max: max, limit: limit, own: own) { inner in
                if own, LarousseFC.leadsWithExpression(inner) { return false }
                let said = plain(inner)
                guard let zh = LarousseFC.chinese(of: said) else { return false }
                texts.append(whole ? said : zh)
                return true
            } ?? []
            var chinese = zip(texts, found).map { (text: $0, at: $1.at) }
            if chinese.isEmpty, let heading = located(in: text as String, pattern: "<(div)[^>]*class=\"entry-meta pos-heading\"[^>]*>", max: 1)?.first,
               let zh = LarousseFC.headingChinese(plain(heading.inner)) {
                chinese = [(whole ? plain(heading.inner) : zh, heading.at)]
            }
            if !chinese.isEmpty { return chinese }
            if own, located(in: text as String, pattern: "<(div)[^>]*class=\"definition\"[^>]*>", max: 1, limit: limit) != nil { return nil }
        }
        for c in definitionClasses {
            // (The plain start of the pattern must be there at all: a search of the text, not of the pattern.)
            let start = "class=\"" + c.prefix { $0 != "(" && $0 != "[" }
            guard text.range(of: start, options: .literal).location != NSNotFound else { continue }
            if let found = located(in: text as String, pattern: "<(\\w+)[^>]*class=\"" + c + "\"[^>]*>", max: max, limit: limit, own: own) {
                return found.map { piece in
                    if whole { return (piece.inner, piece.at) }
                    for t in translationClasses {
                        if let inner = elements(in: piece.inner, pattern: "<(\\w+)[^>]*class=\"" + t + "\"[^>]*>", max: 1)?.first { return (inner, piece.at) }
                    }
                    return (piece.inner, piece.at)
                }
            }
            // (It marks its definitions so, and all of them are other expressions': none of its own — not what another
            // class further down may mark.)
            if own, located(in: text as String, pattern: "<(\\w+)[^>]*class=\"" + c + "\"[^>]*>", max: 1, limit: limit) != nil { return nil }
        }
        return nil
    }

    /// What an article says its word means, definition by definition in its order, as plain text (of a bilingual
    /// definition, the translation): the word's own, not those of other expressions the entry explains (`Scope.own`).
    /// Of an expression's place inside another word's entry (the article's anchor; in the Larousse, the definition that
    /// begins with the expression `word`, the key it was reached by), that expression's.
    /// Empty when the article marks its definitions in no way known here, or says nothing of its own word.
    static func definitionTexts(for article: MotDictionary.Article, as word: String? = nil, max: Int) -> [String] {
        locatedDefinitions(of: article, as: word, max: max)?.found.map { plain($0.text) } ?? []
    }

    /// The same, each with its part of speech (`PartOfSpeech`): the one the article says it under — "manger"'s first
    /// senses are v.t., its last n.m. (An expression's inside another word's entry has none: that word's is not its.)
    static func labelledDefinitionTexts(for article: MotDictionary.Article, as word: String? = nil, max: Int) -> [(text: String, label: String?)] {
        placedDefinitionTexts(for: article, as: word, max: max).map { ($0.text, $0.label) }
    }

    /// The same, each with where its element opens in the entry's page (of an expression's place by an anchor: in that
    /// part). Two definitions of one entry may say the same Chinese and are not the same definition: marine's "Puissance
    /// navale, marine militaire d'un État" and its "Marine de guerre ou marine militaire,  ensemble des forces…" are
    /// both 海军.
    static func placedDefinitionTexts(for article: MotDictionary.Article, as word: String? = nil, max: Int)
        -> [(text: String, label: String?, at: Int)] {
        guard let (html, found) = locatedDefinitions(of: article, as: word, max: max) else { return [] }
        let marks = PartOfSpeech.marks(in: html)
        // (The definition a Larousse expression's key names is read alone: where it stands in the entry.)
        let led = article.anchor == nil ? word.flatMap { ledDefinition(of: article, by: $0)?.at } : nil
        return found.map { (plain($0.text), PartOfSpeech.label(before: $0.at, in: marks), led ?? $0.at) }
    }

    /// The same definitions, each whole: a bilingual one's own language too ("energy or speed 能量；速度"), not its
    /// translation alone. No part of speech.
    static func wholeDefinitionTexts(for article: MotDictionary.Article, as word: String? = nil, max: Int) -> [String] {
        locatedDefinitions(of: article, as: word, max: max, whole: true)?.found.map { plain($0.text) } ?? []
    }

    /// Whether the article, reached by `word`, explains it as an expression inside the entry of another word: at a
    /// place of its own (an anchor), or — the Larousse, which marks no places — in a definition that begins with it
    /// ("Pomme d'Adam.  Saillie…" in "pomme").
    static func explainsInside(_ article: MotDictionary.Article, _ word: String) -> Bool {
        guard Fold.key(article.headword) != Fold.key(word) else { return false }
        return article.anchor != nil || ledDefinition(of: article, by: word) != nil
    }

    /// The definition of a Larousse entry that begins with the expression `word` (`LarousseFC.definition(_:explains:)`).
    private static func ledDefinition(of article: MotDictionary.Article, by word: String) -> (inner: String, at: Int)? {
        let key = Fold.key(word)
        guard word.contains(where: { $0 == " " || $0 == "'" || $0 == "\u{2019}" }), !key.isEmpty, Fold.key(article.headword) != key,
              (article.html as NSString).range(of: LarousseFC.marker, options: .literal).location != NSNotFound else { return nil }
        // (A key longer than what is kept of each definition's start: asked of each definition whole.)
        guard key.count <= Leads.kept / 2 else {
            return located(in: article.html, pattern: Leads.pattern, max: 1, limit: 400_000) { LarousseFC.definition($0, explains: word) }?.first
        }
        let definitions = leads.of(article)
        return (definitions.first { LarousseFC.lead($0.lead, explains: key) } ?? definitions.first { LarousseFC.lead($0.past, explains: key) })
            .map { ($0.inner, $0.at) }
    }

    /// The definitions of the Larousse entries last asked about, each with what it begins with (`LarousseFC.lead(of:)`,
    /// and `leadPastLabels(of:)` where that passes more; folded as a key is): an entry of hundreds explains dozens of
    /// expressions, and each of their keys asks which definition is its own — through all of them each time, it was a
    /// quarter of the time an index took.
    private static let leads = Leads()
    private final class Leads {
        typealias Definition = (lead: String, past: String, inner: String, at: Int)
        static let pattern = "<(div)[^>]*class=\"definition\"[^>]*>"
        /// How much of each definition's start is kept, in characters: an expression is a few words.
        static let kept = 160
        private let lock = NSLock()
        private var entries: [(entry: String, definitions: [Definition])] = []

        func of(_ article: MotDictionary.Article) -> [Definition] {
            let entry = "\(article.entry.offset)/\(article.html.utf8.count)/\(article.headword)"
            lock.lock()
            if let i = entries.firstIndex(where: { $0.entry == entry }) {
                let hit = entries.remove(at: i)
                entries.insert(hit, at: 0)
                lock.unlock()
                return hit.definitions
            }
            lock.unlock()
            let read = (Gist.located(in: article.html, pattern: Leads.pattern, max: 4_000, limit: 400_000) ?? [])
                .map { d -> Definition in
                    let lead = Fold.key(String(LarousseFC.lead(of: d.inner).prefix(Leads.kept)))
                    let past = Fold.key(String(LarousseFC.leadPastLabels(of: d.inner).prefix(Leads.kept)))
                    return (lead: lead, past: past == lead ? "" : past, inner: d.inner, at: d.at)
                }
            lock.lock()
            entries.insert((entry, read), at: 0)
            if entries.count > 24 { entries.removeLast() }
            lock.unlock()
            return read
        }
    }

    /// The first expressions an entry explains, each as the dictionary writes it, with what it says it means: of an
    /// entry that says nothing of its own word, what there is to say of it — "amok" is "run amok", （尤指在公共场所）发狂;
    /// "Adam", "not know sb from Adam"; "consist", "consist in sth" and "consist of sb/sth". None: it explains none, or
    /// how the dictionary heads its expressions is not known here (the Oxford Advanced Learner's and the Larousse
    /// French-Chinese's are).
    static func firstExpressions(of article: MotDictionary.Article, max: Int = 2) -> [(expression: String, texts: [String])] {
        guard article.anchor == nil else { return [] }
        let ns = NSString(string: article.html)
        let html = ns as String
        var said: [(expression: String, texts: [String])] = []
        if ns.range(of: LarousseFC.marker, options: .literal).location != NSNotFound {
            _ = located(in: html, pattern: "<(div)[^>]*class=\"definition\"[^>]*>", max: max, limit: 400_000) { inner in
                guard let e = LarousseFC.leadingExpression(of: inner), let zh = LarousseFC.chinese(of: plain(inner)) else { return false }
                said.append((e, [zh]))
                return true
            }
            return said
        }
        for range in expressionParts(in: html, limit: 400_000) where said.count < max {
            let part = ns.substring(with: range)
            guard let open = part.firstIndex(of: ">") else { continue }
            let inner = String(part[part.index(after: open)...])
            guard let expression = heading(ofPart: inner), let found = locatedDefinitions(in: inner, max: 3, limit: 400_000) else { continue }
            said.append((expression, found.map { plain($0.text) }))
        }
        return said
    }

    /// The expression a part of an entry explains (`expressionClasses`), as the dictionary heads it — the Oxford
    /// Advanced Learner's idioms, phrasal verbs and derivatives. nil: headed in no way known here.
    private static func heading(ofPart inner: String) -> String? {
        guard let caption = located(in: inner, pattern: "<(span)[^>]*class=\"t-(?:idm|pv|dr)\"[^>]*>", max: 1, limit: 400_000)?.first else { return nil }
        let expression = OxfordPages.plain(caption.inner)
        return expression.isEmpty ? nil : expression
    }

    /// How many definitions an entry gives before the place where it explains an expression (`explainsInside`): where
    /// what it says of the expression stood among all it says, when that was listed under the entry's own word — and
    /// where the expression stands among what a Chinese word finds (`ChineseIndexBuilder`: 哭 is "cry" before "shed
    /// tears", which shed's entry comes to after its own senses). 0: not explained inside another's entry, or before
    /// any definition. (Counted by their mark, not read: asked of every expression's key.)
    static func definitionsBefore(_ article: MotDictionary.Article, as word: String) -> Int {
        let ns = NSString(string: article.html)
        let larousse = ns.range(of: LarousseFC.marker, options: .literal).location != NSNotFound
        var place: Int?
        if let anchor = article.anchor { place = element(withId: anchor, in: ns)?.at }
        else if larousse { place = ledDefinition(of: article, by: word)?.at }
        guard let place, place > 0 else { return 0 }
        let mark = larousse ? "class=\"definition\"" : "class=\"t-def\""
        var n = 0, from = 0
        while from < place {
            let hit = ns.range(of: mark, options: .literal, range: NSRange(location: from, length: place - from))
            if hit.location == NSNotFound { break }
            n += 1
            from = hit.location + hit.length
        }
        return n
    }

    /// The most of an entry's own definitions that an index of the dictionary's Chinese numbers (`ChineseIndexBuilder`);
    /// what the entry says of the expressions it explains is numbered after them (`indexedDefinition`).
    static let sensesIndexed = 30

    /// What an entry says of the expressions it explains — idioms, phrasal verbs, locutions (`expressionClasses`; of the
    /// Larousse, also a definition that begins with one) —, definition by definition in its order: each with the
    /// expression as the dictionary writes it, where that is known (`named`). One that has a key of its own is found by
    /// it and read at its place; the others are found only here: "Papier carbone", 复写纸, is in "carbone" and under no
    /// key. (They were counted among carbone's own senses — 复写纸 found "carbone", whose row said "n.m. 复写纸".)
    static func expressionDefinitions(of article: MotDictionary.Article, max: Int, whole: Bool = false, named: Bool = true)
        -> [(expression: String?, text: String)] {
        guard article.anchor == nil, max > 0 else { return [] }
        let ns = NSString(string: article.html)
        let html = ns as String
        func has(_ s: String) -> Bool { ns.range(of: s, options: .literal).location != NSNotFound }
        var out: [(expression: String?, text: String)] = []
        if has(LarousseFC.marker) {
            // (Most entries explain none: told by a search of the text, before any definition is read.)
            guard has("locution-separator") || has(",  ") || has(".  ") || has("&nbsp;") else { return [] }
            let parts = has("locution-block") ? expressionParts(in: html, limit: 400_000) : []
            for d in located(in: html, pattern: Leads.pattern, max: 4_000, limit: 400_000) ?? [] {
                if out.count >= max { break }
                guard parts.contains(where: { NSLocationInRange(d.at, $0) }) || LarousseFC.leadsWithExpression(d.inner) else { continue }
                let said = plain(d.inner)
                guard let zh = LarousseFC.chinese(of: said) else { continue }
                out.append((named ? LarousseFC.expression(of: d.inner) : nil, whole ? said : zh))
            }
            return out
        }
        guard expressionProbes.contains(where: has) else { return [] }
        let limit = Swift.min(ns.length, 400_000)
        var from = 0
        while out.count < max, from < limit, let m = expressionOpen.firstMatch(in: html, range: NSRange(location: from, length: limit - from)) {
            let start = m.range.location + m.range.length
            let end = close(of: ns.substring(with: m.range(at: 1)), from: start, in: ns, limit: limit) ?? limit
            from = Swift.max(end, start)
            let inner = ns.substring(with: NSRange(location: start, length: end - start))
            guard let found = locatedDefinitions(in: inner, max: max - out.count, limit: 400_000, whole: whole, scope: .all) else { continue }
            let expression = named ? heading(ofPart: inner) : nil
            out += found.map { (expression, plain($0.text)) }
        }
        return out
    }

    /// The definition that an index of the dictionary's Chinese numbers `sense` in an article reached by `word`
    /// (`ChineseIndexBuilder`): one of its own in their order — an expression's own, read at its place —; past the
    /// entry's own (`sensesIndexed` of them at most), what it says of the expressions it explains
    /// (`expressionDefinitions`), each with its expression. nil: it has none numbered so.
    ///
    /// Of one of its own, `level` is how common the dictionary marks it, 1 the commonest: the Oxford Advanced Learner's
    /// gives the senses of its commonest 5,000 words a level each, A1 to C1. nil: not marked, or an expression's.
    static func indexedDefinition(_ sense: Int, of article: MotDictionary.Article, as word: String, whole: Bool = false)
        -> (text: String, label: String?, expression: String?, level: Int?)? {
        guard sense >= 0 else { return nil }
        let own = locatedDefinitions(of: article, as: word, max: Swift.min(sense + 1, sensesIndexed), whole: whole)
        let count = own?.found.count ?? 0
        if let own, sense < count {
            let text = own.found[sense].text, at = own.found[sense].at
            return (plain(text), whole ? nil : PartOfSpeech.label(before: at, in: PartOfSpeech.marks(in: own.html)), nil,
                    article.anchor == nil && !explainsInside(article, word) ? level(ofDefinitionAt: at, in: own.html) : nil)
        }
        // (It has fewer of its own than were asked for: all of them, or all an index numbers.)
        guard article.anchor == nil, !explainsInside(article, word) else { return nil }
        let more = expressionDefinitions(of: article, max: sense - count + 1, whole: whole)
        return sense - count < more.count ? (more[sense - count].text, nil, more[sense - count].expression, nil) : nil
    }

    /// The level said before a definition, in its own item of the list; an entry of one sense, which has no list, says it
    /// at its head.
    private static func level(ofDefinitionAt at: Int, in html: String) -> Int? {
        let ns = NSString(string: html)
        let item = ns.range(of: "<li", options: [.backwards, .literal], range: NSRange(location: 0, length: at))
        let from = item.location == NSNotFound ? 0 : item.location
        return level(at: ns.range(of: levelMark, options: [.backwards, .literal], range: NSRange(location: from, length: at - from)), in: ns)
    }

    /// How common the dictionary marks a word, at the head of its entry: as its commonest sense.
    static func level(of article: MotDictionary.Article) -> Int? {
        let ns = NSString(string: article.html)
        return article.anchor == nil ? level(at: ns.range(of: levelMark, options: .literal), in: ns) : nil
    }

    private static func level(at mark: NSRange, in ns: NSString) -> Int? {
        guard mark.location != NSNotFound, NSMaxRange(mark) + 2 <= ns.length else { return nil }
        return ["A1", "A2", "B1", "B2", "C1", "C2"].firstIndex(of: ns.substring(with: NSRange(location: NSMaxRange(mark), length: 2))).map { $0 + 1 }
    }
    private static let levelMark = "type=\"cefr\" class=\"t-boxtag\">"

    /// The part of an entry that explains the expression whose place is `anchor` (an element's id): that element, where
    /// it holds definitions; where it is only the expression's heading — the Oxford Advanced's: "give up" in "give" —,
    /// the part of the entry that heading opens (`expressionClasses`). nil: neither.
    private static func part(at anchor: String, of html: String) -> String? {
        // (A string of Foundation's own, made once: searched as a Swift string, each search reads it slowly.)
        let text = NSString(string: html)
        guard let found = element(withId: anchor, in: text) else { return nil }
        if locatedDefinitions(in: found.inner, max: 1, limit: 400_000, scope: .all) != nil { return found.inner }
        return expressionPart(holding: found.at, in: text)
    }

    /// The element of this id: its inner html, and where its tag opens. (Looked for by its text, then read as a tag:
    /// a pattern tried at every tag of an entry of hundreds of thousands of characters takes milliseconds, and every
    /// expression's row reads its place.)
    private static func element(withId id: String, in ns: NSString, limit: Int = 400_000) -> (inner: String, at: Int)? {
        let html = ns as String
        let limit = Swift.min(ns.length, limit)
        let attribute = "id=\"" + id + "\""
        var from = 0
        while from < limit {
            let hit = ns.range(of: attribute, options: .literal, range: NSRange(location: from, length: limit - from))
            guard hit.location != NSNotFound else { return nil }
            from = hit.location + hit.length
            let open = ns.range(of: "<", options: [.backwards, .literal], range: NSRange(location: 0, length: hit.location))
            guard open.location != NSNotFound,
                  ns.range(of: ">", options: .literal, range: NSRange(location: open.location, length: hit.location - open.location)).location == NSNotFound,
                  let m = tagWithId.firstMatch(in: html, options: .anchored, range: NSRange(location: open.location, length: limit - open.location)),
                  ns.substring(with: m.range(at: 2)) == id else { continue }
            let start = m.range.location + m.range.length
            guard let end = close(of: ns.substring(with: m.range(at: 1)), from: start, in: ns, limit: limit) else { return nil }
            return (ns.substring(with: NSRange(location: start, length: end - start)), open.location)
        }
        return nil
    }
    private static let tagWithId = try! NSRegularExpression(pattern: "<(\\w+)[^>]*\\bid=\"([^\"]*)\"[^>]*>")

    /// The part of the article that says what it was looked up for, and its definitions: its entry's own (`Scope.own`);
    /// of an expression explained inside another word's entry (`explainsInside`), that expression's.
    private static func locatedDefinitions(of article: MotDictionary.Article, as word: String? = nil, max: Int, whole: Bool = false)
        -> (html: String, found: [(text: String, at: Int)])? {
        if let anchor = article.anchor {
            guard let html = part(at: anchor, of: article.html) else { return nil }
            // (The expression's own, not those of another inside it — an idiom under a phrasal verb —, unless it has none.)
            return locatedDefinitions(in: html, max: max, limit: 400_000, whole: whole).map { (html, $0) }
        }
        if let word, let led = ledDefinition(of: article, by: word) {
            let text = plain(led.inner)
            return LarousseFC.chinese(of: text).map { (led.inner, [(text: whole ? text : $0, at: 0)]) }
        }
        return locatedDefinitions(in: article.html, max: max, limit: 400_000, whole: whole, scope: .own).map { (article.html, $0) }
    }

    /// What `text(for:)` reads, definition by definition as plain text, each with the part of speech it is said under.
    /// Empty where the part of the article it reads says none (an expression explained in another word's entry, a page
    /// of links); one piece, the whole, where it marks no definitions.
    static func labelledPieces(for article: MotDictionary.Article) -> [(text: String, label: String?)] {
        let html = shownPart(of: article)
        let marks = PartOfSpeech.marks(in: html)
        guard let mark = marks.first else { return [] }
        if let found = locatedDefinitions(in: html, scope: .own) { return found.map { (plain($0.text), PartOfSpeech.label(before: $0.at, in: marks)) } }
        // (All it says is of other expressions than its word — "amok": run amok —: under no part of speech, the word's
        // is not theirs.)
        if let found = locatedDefinitions(in: html, scope: .all) { return found.map { (plain($0.text), nil) } }
        return [(plain(html), PartOfSpeech.label(mark))]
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
            if let part = element(withId: anchor, in: NSString(string: html))?.inner {
                if definitions(in: part) == nil, let at = html.range(of: id) {
                    // (The part of the entry that heading opens, where it marks one: what follows it goes on to the
                    // next expression's — "the apple of sb's eye" said 心肝宝贝, then apples and oranges' 截然不同.)
                    html = Gist.part(at: anchor, of: html) ?? String(html[at.upperBound...].prefix(12_000))
                } else {
                    html = part
                }
            }
        }
        return html
    }

    /// (`withHead`: as it is, its headword where it opens it — WordReference's thréonine is "threonine n", the meaning.)
    /// What the entry says of its own word, not of the other expressions it explains ("apple": 苹果, not the apple of
    /// sb's eye's 掌上明珠); of an entry that says nothing else, those — unless `own`: then nothing ("").
    public static func text(for article: MotDictionary.Article, limit: Int = 90, withHead: Bool = false, own: Bool = false) -> String {
        // A sub-entry ("pomme de terre" inside "pomme"): what that part says, not the head entry.
        let html = shownPart(of: article)
        var pieces: [String] = []
        if article.style == .native, html.contains("m-trl"), let li = elements(in: html, pattern: "<(li)>", max: 2) { pieces = li }
        if pieces.isEmpty, let found = definitions(in: html, scope: .own) { pieces = found }
        if pieces.isEmpty, own, definitions(in: html, max: 1, scope: .all) != nil { return "" }
        if pieces.isEmpty, let found = definitions(in: html, scope: .all) { pieces = found }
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
    /// - Parameter own: the elements inside a part of the html on another expression than the entry's word
    ///   (`expressionClasses`) are passed over, not counted. (Those parts are looked for as far as is read, no further:
    ///   an entry runs to hundreds of thousands of characters, and a row wants its first three definitions.)
    /// - Parameter keeping: only the elements whose inner html this accepts — the others not counted either.
    private static func located(in html: String, pattern: String, max: Int, limit: Int = 80_000, own: Bool = false,
                                keeping: ((String) -> Bool)? = nil) -> [(inner: String, at: Int)]? {
        guard let re = try? NSRegularExpression(pattern: pattern, options: []) else { return nil }
        // (As a string of Foundation's own — no copy of one that is already: see `locatedDefinitions(in:)`.)
        let ns = NSString(string: html)
        let html = ns as String
        let limit = Swift.min(ns.length, limit)
        var out: [(inner: String, at: Int)] = []
        var from = 0
        // The parts on other expressions: found up to `looked`; `part` is the last of them.
        var passing = own && expressionProbes.contains { ns.range(of: $0, options: .literal).location != NSNotFound }
        var looked = 0, part: NSRange?
        while out.count < max, from < limit, let m = re.firstMatch(in: html, range: NSRange(location: from, length: limit - from)) {
            let at = m.range.location
            while passing, looked < at {
                if let p = part, at < p.location + p.length { break }
                guard let o = expressionOpen.firstMatch(in: html, range: NSRange(location: looked, length: at - looked)) else { looked = at; break }
                let start = o.range.location + o.range.length
                // (One that does not close in what is read: to its end.)
                let end = close(of: ns.substring(with: o.range(at: 1)), from: start, in: ns, limit: limit) ?? limit
                part = NSRange(location: o.range.location, length: end - o.range.location)
                looked = Swift.max(end, start)
                if end >= limit { passing = looked < limit }
            }
            if let p = part, p.location <= at, at < p.location + p.length { from = p.location + p.length; continue }
            let start = at + m.range.length
            guard let end = close(of: ns.substring(with: m.range(at: 1)), from: start, in: ns, limit: limit) else { break }
            let inner = ns.substring(with: NSRange(location: start, length: end - start))
            if keeping?(inner) ?? true { out.append((inner, at)) }
            from = end
        }
        return out.isEmpty ? nil : out
    }

    /// Where the element of this tag name whose opening tag ends at `start` closes: the place of its closing tag,
    /// nested tags of the same name balanced. nil: not within `limit`.
    private static func close(of tag: String, from start: Int, in ns: NSString, limit: Int) -> Int? {
        var depth = 1, at = start
        while depth > 0, at < limit {
            let close = ns.range(of: "</" + tag, options: [.caseInsensitive], range: NSRange(location: at, length: limit - at))
            guard close.location != NSNotFound else { return nil }
            let open = ns.range(of: "<" + tag, options: [.caseInsensitive], range: NSRange(location: at, length: close.location - at))
            if open.location != NSNotFound {
                // "<span" must not match "<spanner": the next character ends the tag name.
                let next = open.location + open.length < ns.length ? ns.character(at: open.location + open.length) : 62
                if next == 62 || next == 32 || next == 47 || next == 10 || next == 9 { depth += 1 }
                at = open.location + open.length
                continue
            }
            depth -= 1
            if depth == 0 { return close.location }
            at = close.location + close.length
        }
        return nil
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
