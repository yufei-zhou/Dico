import Foundation

/// A dictionary the lookup engine can query. Three kinds exist:
/// `MDictDictionary` (.mdx/.mdd files), `SystemDictionary` (the dictionaries that ship with macOS)
/// and `NativeDictionary` (open data converted into Mot's own format).
public class MotDictionary: @unchecked Sendable {
    public enum Kind: String, Codable, Sendable { case mdict, system, native }

    public let id: String
    public let title: String
    /// A label short enough for a chip ("拉鲁斯法汉").
    public let shortTitle: String
    /// Languages of the headwords.
    public let languages: [String]
    public var kind: Kind { .mdict }
    /// Multi-word headwords are real lexical entries (a phrase found here is a phrase).
    public var trustsPhrases: Bool { true }
    /// CSS added to the dictionary's own for its pages.
    public var extraCSS: String { "" }
    /// Whether the dictionary explains its words in Chinese; nil while that is not known.
    public var explainsInChinese: Bool? { nil }

    init(id: String, title: String, shortTitle: String?, languages: [String]) {
        self.id = id
        self.title = title
        self.shortTitle = shortTitle.flatMap { $0.isEmpty ? nil : $0 } ?? title
        self.languages = languages
    }

    /// How accents must agree between a word and a headword (case never matters).
    public enum AccentMatch: Sendable {
        /// Text read from a page: "des" must not become "dès".
        case exact
        /// Typed by the user: an unaccented query also finds accented headwords ("eleve" → élève).
        case typed
        /// Last resort: accents ignored.
        case loose
    }

    public struct Article: Sendable {
        public enum Style: String, Sendable { case mdict, system, native }
        /// Key whose record was finally rendered (after redirects).
        public let headword: String
        public let entry: IndexEntry
        /// An HTML fragment (`mdict`, `native`) or a complete XHTML document (`system`).
        public let html: String
        public var style: Style = .mdict
        public var ipa: String?
        /// A `sound://…` URL for the headword's recording.
        public var audio: String?
        /// Id of the element inside `html` that holds the looked-up expression (a sub-entry).
        public var anchor: String?
        /// Whether that element is marked as what was looked up, or only the place to start reading
        /// at (where a link leads).
        public var marksAnchor = true

        public init(headword: String, entry: IndexEntry, html: String, style: Style = .mdict,
                    ipa: String? = nil, audio: String? = nil, anchor: String? = nil) {
            self.headword = headword; self.entry = entry; self.html = html
            self.style = style; self.ipa = ipa; self.audio = audio; self.anchor = anchor
        }

        /// Whether this article repeats another one: a form's page that copies its base form's
        /// entry ("mangeons" with all of "manger" in it). Told by the second half of the other
        /// one's text standing in this one, letter for letter.
        public func holds(_ other: Article) -> Bool {
            let needle = Array(other.html.utf8)
            let tail = needle.count / 2
            guard needle.count - tail >= 200, html.utf8.count >= needle.count - tail else { return false }
            // (As bytes: the half may begin inside a letter with an accent.)
            return OxfordPages.find(bytes: Array(needle[tail...]), in: Array(html.utf8)) != nil
        }

        /// What an entry says of the word it is filed under, besides describing it.
        ///
        /// Some entries are no entry at all: "went" says only "past tense of go", and a page of verb
        /// forms ("trouve") lists the verb's entries under the verb's name and nothing under its
        /// own. Others are a word and a form at once: "gare", the station, also lists "garer";
        /// "found" has senses of its own and ends with "past tense of find".
        public struct Reference: Sendable {
            /// The other words the entry names as what its word is a form of, in its order.
            public var bases: [String] = []
            /// Nothing in the entry is about the word itself.
            public var formOnly = false
            /// The entry is known to have a part under the word's own name: a page of sub-entries
            /// has one that begins with it ("tous, toutes pron" for "tous" — not for "toutes").
            public var isWord = false
            /// A few lines at most.
            public var brief = false
            /// Base forms worth trying even if nothing else suggests them.
            public var offered: [String] = []
            var words: Set<String> = []

            /// Whether the entry sends the reader to that word: names it as its base form, or is
            /// a few lines with the word in them ("is ➡ be").
            public func names(_ word: String) -> Bool {
                let w = Fold.punctuation(word).lowercased()
                return bases.contains { $0.lowercased() == w } || (brief && words.contains(Fold.key(word)))
            }
        }

        public var reference: Reference {
            // (A system entry is a whole document with its stylesheet: only its body counts.)
            let body = style == .system ? (html.range(of: "<body").map { String(html[$0.lowerBound...]) } ?? html) : html
            let own = Fold.key(headword)
            var r = Reference()
            // A page of sub-entries, each under the word it is about.
            let heads = Self.subentryHeads(in: body)
            if !heads.isEmpty {
                let word = Fold.punctuation(headword)
                var isWord = false
                for names in heads {
                    for (n, spellings) in names.enumerated() {
                        // The word first in a head is an entry of its own; after another name
                        // ("grand, grande nm, nf") it is that one's other form.
                        if spellings.contains(where: { MotDictionary.same($0, as: word) }) {
                            if n == 0 { isWord = true }
                            continue
                        }
                        // (Another accent is another word, not a base form; a compound is neither.)
                        for h in spellings where Fold.key(h) != own && !h.contains(" ") && h.contains("-") == word.contains("-")
                            && !r.bases.contains(where: { $0.caseInsensitiveCompare(h) == .orderedSame }) {
                            r.bases.append(h)
                        }
                    }
                }
                r.formOnly = !isWord
                r.isWord = isWord
                // (The first one is what the page is of; the tagger may know of the others.)
                if r.formOnly { r.offered = Array(r.bases.prefix(1)) }
                return r
            }
            // (Only the start of a long entry is read for this.)
            let text = body.utf8.count <= 12_000 ? Self.text(of: body, output: 1_300) : ""
            // (A page of the Larousse French-Chinese is an entry of its own, however short: "du (= de le)"
            // does not stand for de. Its pages that only point to another are read as that one.)
            r.brief = body.utf8.count <= 12_000 && text.count <= 300 && !body.contains(LarousseFC.marker)
            for f in Self.formsNamed(in: body) where Fold.key(f.base) != own && !r.bases.contains(f.base) {
                r.bases.append(f.base)
                // ("building: present participle of build" is no reason to show "build" under the
                // noun; the text around an -ing form says when it is the verb.)
                if !f.continuous, r.offered.count < 3 { r.offered.append(f.base) }
            }
            r.formOnly = r.brief && !r.bases.isEmpty
            if r.brief { r.words = Set(WordAt.tokens(in: text).map { Fold.key($0.text) }) }
            return r
        }

        /// The words a page of sub-entries is about: what stands before the part of speech in each
        /// `<span class="word">se garer v pron: </span>` — "garer". One list of names for each head.
        static func subentryHeads(in html: String) -> [[[String]]] {
            // (Such a page says so at its top; no other is searched.)
            let bytes = Array(html.utf8)
            guard OxfordPages.find("class=\"headword\"", in: bytes, to: 600) != nil else { return [] }
            let open = "<span class=\"word\">"
            var out: [[[String]]] = []
            var at = 0, n = 0
            // (A page begins with what it is of; its expressions come after.)
            while n < 150, let a = OxfordPages.find(open, in: bytes, from: at),
                  let b = OxfordPages.find("</span>", in: bytes, from: a + open.utf8.count) {
                n += 1
                at = b + 7
                guard b - a < 400 else { continue }
                let head = String(decoding: bytes[(a + open.utf8.count)..<b], as: UTF8.self)
                let names = subentryNames(ofHead: head)
                if !names.isEmpty, !out.contains(names) { out.append(names) }
            }
            return out
        }

        private static let partsOfSpeech: Set<String> = [
            "v", "vtr", "vi", "expr", "adv", "nm", "nf", "nmf", "nmpl", "nfpl", "npl", "n", "prép", "prep", "adj", "pron",
            "interj", "conj", "inv", "ind", "propre", "article", "art", "impers", "poss", "m", "f", "contraction", "loc",
            "aux", "abr", "préf", "préfixe", "suff", "suffixe", "pl", "indéf", "déf", "comp", "rel", "pers", "dém",
            "interr", "excl", "num", "COI", "COD", "sigle", "symb", "+",
        ]

        /// A head's names, each as written and — after an article or "se" — without it:
        /// "se garer v pron:" → [se garer, garer]; "beau, bel adj:" → [beau], [bel]; "grand, grande nm, nf:" →
        /// [grand], [grande]; "œil, plural: yeux nm:" → [œil]; "porter [qch] à [qqn] vtr:" → [porter à] (an
        /// expression, as it stands).
        static func subentryNames(ofHead raw: String) -> [[String]] {
            let whole = text(of: raw, output: 400)
            // ("(être) à [prix]:" is about neither word.)
            guard whole.hasSuffix(":"), let start = whole.first, start.isLetter else { return [] }
            // Without its placeholders and notes: "[qch]", "(à [qqn])".
            var s = ""
            var depth = 0
            for ch in whole.dropLast() {
                if ch == "[" || ch == "(" { depth += 1; s.append(" ") }
                else if ch == "]" || ch == ")" { depth = Swift.max(0, depth - 1) }
                else if depth == 0 { s.append(ch) }
            }
            var tokens = s.split(separator: " ").map(String.init)
            // ("nm, nf": one after the other.)
            while tokens.count > 1, let last = tokens.last,
                  partsOfSpeech.contains(last.hasSuffix(",") ? String(last.dropLast()) : last) { tokens.removeLast() }
            var out: [[String]] = []
            for part in tokens.joined(separator: " ").split(separator: ",") {
                let alt = Fold.punctuation(part.trimmingCharacters(in: .whitespaces))
                guard let first = alt.first, first.isLetter, !alt.contains(":") else { continue }   // "plural: yeux"
                // ("la plupart" is about "la plupart"; "la livre" about "livre" too.)
                var spellings = [alt]
                for lead in ["se ", "s'", "le ", "la ", "les ", "l'"] where alt.count > lead.count && alt.lowercased().hasPrefix(lead) {
                    spellings.append(String(alt.dropFirst(lead.count)))
                    break
                }
                out.append(spellings)
            }
            return out
        }

        // (A word's history is no base form: "from past participle of Middle English thrawen" is not middle's, "singular
        // of New Latin Actinomycetes" not new's, "plural of Latin …" not Latin's.)
        private static let languages = "English|Latin|French|Greek|German|Germanic|Norse|Dutch|Flemish|Spanish|Italian|Portuguese|Scots|"
            + "Scottish|Irish|Welsh|Gaelic|Celtic|Breton|Saxon|Frankish|Gothic|Hebrew|Aramaic|Arabic|Persian|Sanskrit|Provençal|"
            + "Occitan|Anglo-French|Anglo-Norman"
        private static let formOf = try! NSRegularExpression(
            pattern: "\\b(present participle|tense|participle|plural|comparative|superlative|singular|past)\\s+of\\s+(?:the\\s+)?"
                + "([\\p{L}][\\p{L}'\\-]*+)(?!\\s+(?:Low\\s+|High\\s+)?(?:\(languages))\\b)"
                + "|\\bdu verbe\\s+([\\p{L}][\\p{L}'\\-]*)",
            options: [.caseInsensitive])
        private static let notABase: Set<String> = Set(["a", "an", "the", "this", "that", "these", "those", "some", "any", "most", "such",
                                                        "each", "all", "it", "them", "which", "what", "noun", "nouns", "verb", "verbs",
                                                        "adjective", "adjectives", "word", "words", "or", "and"]
                                                       + languages.lowercased().split(separator: "|").map(String.init))

        /// An entry's text without its tags, blanks collapsed — read as bytes, which costs nothing
        /// on a long page. (Entities stay as they are written.)
        static func plainBytes(of html: String, output: Int) -> [UInt8] {
            var bytes: [UInt8] = []
            bytes.reserveCapacity(Swift.min(html.utf8.count, output))
            var inTag = false, lastSpace = true
            for b in html.utf8 {
                if b == 0x3C { inTag = true; if !lastSpace { bytes.append(0x20); lastSpace = true }; continue }
                if b == 0x3E { inTag = false; continue }
                if inTag { continue }
                if b == 0x20 || b == 0x09 || b == 0x0A || b == 0x0D { if !lastSpace { bytes.append(0x20); lastSpace = true } }
                else { bytes.append(b); lastSpace = false }
                if bytes.count >= output { break }
            }
            return bytes
        }

        static func text(of html: String, output: Int) -> String {
            String(decoding: plainBytes(of: html, output: output), as: UTF8.self).trimmingCharacters(in: .whitespaces)
        }

        /// The words an entry gives as what its own is a form of: "past tense, past participle of
        /// find", "plural of leaf", "du verbe garer".
        static func formsNamed(in html: String) -> [(base: String, continuous: Bool)] {
            // (A long entry is a word in its own right; what it may say of forms at its end is not read.)
            guard html.utf8.count <= 60_000 else { return [] }
            let bytes = plainBytes(of: html, output: 30_000)
            guard OxfordPages.find(" of ", in: bytes) != nil || OxfordPages.find("u verbe ", in: bytes) != nil else { return [] }
            let text = String(decoding: bytes, as: UTF8.self)
            let ns = text as NSString
            var out: [(base: String, continuous: Bool)] = []
            for m in formOf.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                let r = m.range(at: 2).location != NSNotFound ? m.range(at: 2) : m.range(at: 3)
                guard r.location != NSNotFound else { continue }
                let w = Fold.punctuation(ns.substring(with: r))
                let kind = m.range(at: 1).location != NSNotFound ? ns.substring(with: m.range(at: 1)).lowercased() : ""
                if !notABase.contains(w.lowercased()), !out.contains(where: { $0.base == w }) {
                    out.append((w, kind == "present participle"))
                }
                if out.count == 6 { break }
            }
            return out
        }
    }

    /// An inflected form's base form, as recorded by the dictionary's data.
    public struct Lemma: Hashable, Sendable {
        public let lemma: String
        /// Space-separated grammatical tags ("first-person plural present indicative").
        public let tags: String
        public init(lemma: String, tags: String) { self.lemma = lemma; self.tags = tags }
    }

    // MARK: Overridden by each kind

    /// Entries matching a word, exact spellings first.
    public func entries(for word: String, accents: AccentMatch = .typed) -> [IndexEntry] { [] }
    public func contains(_ word: String) -> Bool { !entries(for: word, accents: .loose).isEmpty }
    /// Whether one of its keys is written as this is, marks and all, whatever its capitals ("Bonne chance!",
    /// "account for sth (to sb)"): `contains` asks by the letters, and finds "Tant pis!" for "tant pis".
    public func writes(_ written: String) -> Bool {
        let key = Fold.key(written)
        return entries(for: written, accents: .exact).contains { Fold.key(Fold.punctuation($0.key)) == key }
    }
    public func article(for entry: IndexEntry, depth: Int = 0) -> Article? { nil }
    /// Resource bytes by path as referenced in an article.
    public func resource(_ rawPath: String) -> Data? { nil }
    /// Headwords starting with a prefix.
    public func keys(withPrefix prefix: String, limit: Int) -> [String] { [] }
    /// Where this dictionary says an English verb with a particle has its object — "live in" none, "check sth↔in" after the
    /// particle too, "break sb/sth in" between them only. Empty: it says nothing of it.
    public func objectPlaces(of verb: String, with particle: String) -> ObjectPlaces { [] }
    /// Headwords whose entries give this Chinese word for theirs (see `ChineseIndex`).
    public func headwords(forChinese word: String, limit: Int) -> [ChineseIndex.Hit] { [] }
    /// The same, those only near the word asked for no more than `near` finds in all: they are the slow part.
    func headwords(forChinese word: String, limit: Int, near: Int) -> [ChineseIndex.Hit] { headwords(forChinese: word, limit: limit) }
    /// A dictionary of Chinese words says, in its own entry for the word, that it is the name of a thing (a noun). nil:
    /// it has no entry for the word — a dictionary that explains other languages' words has none.
    public func namesAThing(chinese word: String) -> Bool? { nil }
    /// A dictionary of Chinese words that is one of another language's too (the system's Oxford, both ways) says which
    /// sense of its entry for a word of that language gives a Chinese one: "answer", 回答, the first (0). nil: none does,
    /// or it is no such dictionary.
    public func sense(of word: String, giving chinese: String) -> Int? { nil }
    /// For a Chinese word whose own entry, in a dictionary of Chinese words, gives no name for it that any dictionary lists
    /// — asked only then —: the names given by the entries that are the same word's ("冰淇淋 = 冰激凌").
    public func headwords(forTheSameAs word: String, limit: Int) -> [ChineseIndex.Hit] { [] }
    /// The same, where those give none either: the nouns its entry says the word is ("树叶": a leaf, of "tree leaf").
    public func nouns(forChinese word: String) -> [ChineseIndex.Hit] { [] }
    /// What a list's row says beside the word, from the index of the dictionary's Chinese: its first senses' Chinese.
    public func chineseLine(of word: String) -> String? { nil }
    /// Base forms this dictionary's data records for an inflected form (accents must agree).
    public func lemmas(for form: String) -> [Lemma] { [] }
    /// The dictionary has the word as it is written, accents and all: an entry of its own, or a
    /// form that leads to one ("houses", "ont"). Not a guess at a base form, not "these" for "thèse".
    public func lists(_ word: String) -> Bool {
        spells(word) || !lemmas(for: word).isEmpty
    }

    /// An entry of its own for the word as it is written: the same accents, and not capitals
    /// that spell something else ("CES" for "ces", "IT" for "it").
    public func spells(_ word: String) -> Bool {
        let w = Fold.punctuation(word).trimmingCharacters(in: .whitespacesAndNewlines)
        return !w.isEmpty && entries(for: w, accents: .exact).contains { Self.same($0.key, as: w) }
    }

    /// The words of the entries a word leads to: the word itself for an entry of its own, the entries' words for a
    /// form that only leads to others ("manquait" → manquer); none if the dictionary does not have the word.
    public func entryWords(for word: String) -> [String] {
        let w = Fold.punctuation(word).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !w.isEmpty else { return [] }
        if spells(w) { return [w] }
        var out: [String] = []
        for l in lemmas(for: w) where !out.contains(l.lemma) { out.append(l.lemma) }
        if out.isEmpty, contains(w) { out = [w] }
        return out
    }

    /// The key is the word: its letters and accents, in capitals throughout only if the word is too. A ligature is its two
    /// letters: "soeur" is sœur — a dictionary that has French words with the ligature only had nothing for a text written
    /// without it, and a page filed under both ("oeuf") was taken for a form of another word on it (lompe).
    static func same(_ key: String, as word: String) -> Bool {
        let k = Fold.punctuation(key)
        if k == word { return true }
        guard Fold.unligatured(k.lowercased()) == Fold.unligatured(word.lowercased()) else { return false }
        return !(k.count > 1 && k == k.uppercased()) || word == word.uppercased()
    }

    /// Articles for a word, de-duplicated (several keys can lead to the same record).
    public func articles(for word: String, accents: AccentMatch = .typed) -> [Article] {
        var seen = Set<Int>()
        var result: [Article] = []
        for e in entries(for: word, accents: accents) {
            guard let a = article(for: e), !seen.contains(a.entry.offset) else { continue }
            seen.insert(a.entry.offset)
            result.append(a)
        }
        return result
    }

    /// Shared accent rule: among candidates whose folded key equals the folded word, keep exact
    /// spellings — else those that write a ligature where the word has two letters, or the other way round ("coeur" is
    /// cœur: `same`) —; otherwise fall back according to `accents`.
    static func choose<T>(_ candidates: [T], word w: String, accents: AccentMatch, key: (T) -> String) -> [T] {
        guard !candidates.isEmpty else { return [] }
        let lower = w.lowercased()
        let chosen = candidates.filter { Fold.punctuation(key($0)).lowercased() == lower }
        if !chosen.isEmpty { return chosen }
        let letters = Fold.unligatured(lower)
        let written = candidates.filter { Fold.unligatured(Fold.punctuation(key($0)).lowercased()) == letters }
        if !written.isEmpty { return written }
        switch accents {
        case .exact: return []
        case .typed: if lower.folding(options: .diacriticInsensitive, locale: nil) != lower { return [] }
        case .loose: break
        }
        return candidates
    }
}

/// A loaded MDict dictionary: .mdx + companion .mdd files + same-folder assets + SQLite index.
public final class MDictDictionary: MotDictionary, @unchecked Sendable {
    public let mdxURL: URL
    public let folder: URL
    /// Whether the disk the dictionary's folder is on tells "Style.css" from "style.css" (the Mac's own doesn't).
    let folderTellsCase: Bool
    /// The stylesheet named as the dictionary, beside it ("Le Robert French-French.css" by its .mdx): the one its
    /// maker meant for every entry — as other MDict readers use it —, where its entries ask for another it hasn't got.
    public let folderStyleSheet: String?
    public let mdx: MDictFile
    public let mdds: [MDictFile]
    public let index: DictionaryIndex
    let chineseURL: URL
    /// The Larousse French-Chinese (see `LarousseFC`).
    let larousse: Bool
    /// WordReference's French–English (see `WordReferenceFE`).
    let wordReference: Bool
    override public var extraCSS: String { larousse ? LarousseFC.css : wordReference ? WordReferenceFE.css : "" }

    public init(id: String, title: String?, shortTitle: String? = nil, mdxURL: URL, mddURLs: [URL], indexURL: URL) throws {
        self.mdxURL = mdxURL
        self.folder = mdxURL.deletingLastPathComponent()
        folderTellsCase = (try? folder.resourceValues(forKeys: [.volumeSupportsCaseSensitiveNamesKey]))?.volumeSupportsCaseSensitiveNames ?? true
        let sheet = mdxURL.deletingPathExtension().lastPathComponent + ".css"
        folderStyleSheet = FileManager.default.fileExists(atPath: folder.appendingPathComponent(sheet).path) ? sheet : nil
        mdx = try MDictFile(url: mdxURL)
        mdds = try mddURLs.map { try MDictFile(url: $0) }
        index = try DictionaryIndex(url: indexURL)
        chineseURL = Self.chineseIndexURL(beside: indexURL)
        larousse = index.meta["profile"] == LarousseFC.profile
        wordReference = !larousse && (WordReferenceFE.isOne(title: mdx.title) || title.map(WordReferenceFE.isOne) == true)
        super.init(id: id, title: title ?? mdx.title, shortTitle: shortTitle,
                   languages: (index.meta["langs"] ?? "").split(separator: ",").map(String.init))
    }

    /// Companion .mdd files: "name.mdd", "name.1.mdd", "name.2.mdd", … (in that order).
    public static func companionMDDs(for mdx: URL) -> [URL] {
        let fm = FileManager.default
        let base = mdx.deletingPathExtension()
        var result: [URL] = []
        let first = base.appendingPathExtension("mdd")
        if fm.fileExists(atPath: first.path) { result.append(first) }
        var i = 1
        while true {
            let u = URL(fileURLWithPath: base.path + ".\(i).mdd")
            guard fm.fileExists(atPath: u.path) else { break }
            result.append(u); i += 1
        }
        return result
    }

    // MARK: Lookup

    public override func entries(for word: String, accents: AccentMatch = .typed) -> [IndexEntry] {
        let w = Fold.punctuation(word).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !w.isEmpty else { return [] }
        let chosen = Self.choose(index.entries(folded: Fold.key(w)), word: w, accents: accents) { $0.key }
        // Exact-case match first, stable otherwise.
        return chosen.sorted { a, b in
            let ea = Fold.punctuation(a.key) == w, eb = Fold.punctuation(b.key) == w
            if ea != eb { return ea }
            return a.offset < b.offset
        }
    }

    public override func contains(_ word: String) -> Bool {
        index.contains(folded: Fold.key(Fold.punctuation(word)))
    }

    /// A key whose record only redirects ("@@@LINK=manquer", a Larousse page that only points to another) leads to
    /// the entry it names; a page that is only a form's (WordReference's "manquait": manquer's senses) to its bases.
    public override func entryWords(for word: String) -> [String] {
        let w = Fold.punctuation(word).trimmingCharacters(in: .whitespacesAndNewlines)
        // (Each letter typed asks again about much the same words: what a page was found to be is kept.)
        wordsLock.lock()
        if let known = entryWordsKnown[w] { wordsLock.unlock(); return known }
        wordsLock.unlock()
        let out = readEntryWords(w)
        wordsLock.lock()
        if entryWordsKnown.count > 4000 { entryWordsKnown.removeAll() }
        entryWordsKnown[w] = out
        wordsLock.unlock()
        return out
    }
    private let wordsLock = NSLock()
    private var entryWordsKnown: [String: [String]] = [:]

    private func readEntryWords(_ w: String) -> [String] {
        let found = entries(for: w, accents: .exact).filter { Self.same($0.key, as: w) }
        guard !found.isEmpty else { return [] }
        var bases: [String] = []
        for e in found.prefix(3) {
            guard let r = record(for: e) else { continue }
            if r.entry != e {
                // (The word of the page it leads to, as the page names it: an Oxford page filed under a name of its own —
                // the Oxford Advanced's "pre" leads to "HKOUPLINK-oalecd10-sc-33977", the page of "pre-". Never such a
                // name, which no one types: a number in it where the word has none.)
                let h = OxfordPages.marks(r.text) ? OxfordPages.headword(of: r.text) ?? r.entry.key : headword(r.entry, r.text)
                if h.contains(where: \.isNumber), !w.contains(where: \.isNumber) { continue }
                if !bases.contains(h) { bases.append(h) }
                continue
            }
            if let a = page(e, r.text), case let ref = a.reference, ref.formOnly {
                var named = ref.bases
                // (A page that names only expressions — "appartenir à" for "appartient": the verb the form is of.)
                if named.isEmpty {
                    named = Morphology.candidates(for: w, languages: languages).map(\.form).filter { !$0.contains(" ") && spells($0) }
                }
                if !named.isEmpty {
                    for b in named where !bases.contains(b) { bases.append(b) }
                    continue
                }
            }
            return [w]
        }
        return bases.isEmpty ? [w] : bases
    }

    /// The record an entry leads to, following @@@LINK redirects (bounded), and the entry it is filed under.
    private func record(for entry: IndexEntry, depth: Int = 0) -> (entry: IndexEntry, text: String)? {
        guard let text = try? mdx.recordText(offset: entry.offset, length: entry.length) else { return nil }
        guard text.hasPrefix("@@@LINK=") else {
            // A Larousse page that only points to another ("copine n. f. → copain"): that one.
            if larousse, depth < 6, let target = LarousseFC.pointer(in: text), let next = destination(target, from: entry),
               let found = record(for: next, depth: depth + 1) { return found }
            return (entry, text)
        }
        guard depth < 6 else { return nil }
        let target = text.dropFirst("@@@LINK=".count)
            .split(whereSeparator: \.isNewline).first.map(String.init)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !target.isEmpty, let next = destination(target, from: entry) else { return nil }
        return record(for: next, depth: depth + 1)
    }

    /// The entry a redirect names. In the Larousse a key can be both a page and redirects ("du"):
    /// the page.
    private func destination(_ target: String, from entry: IndexEntry) -> IndexEntry? {
        let found = entries(for: target, accents: .loose).filter { $0 != entry }
        guard larousse else { return found.first }
        return found.first { $0.key == target && $0.length > 300 } ?? found.first { $0.length > 300 } ?? found.first
    }

    /// The headword of a record: the Larousse's as its page shows it ("1. manger" → "manger").
    private func headword(_ entry: IndexEntry, _ text: String) -> String {
        larousse ? LarousseFC.headword(of: text) ?? entry.key : entry.key
    }

    /// A record as an article. nil for a page that only lists entries (see `OxfordPages`).
    private func page(_ entry: IndexEntry, _ text: String) -> Article? {
        guard OxfordPages.marks(text) else {
            let head = headword(entry, text)
            return Article(headword: head, entry: entry,
                           html: larousse ? LarousseFC.tidied(text) : wordReference ? WordReferenceFE.folded(text) : text,
                           ipa: PagePronunciation.of(text, headword: head))
        }
        if OxfordPages.isList(text) { return nil }
        return Article(headword: OxfordPages.headword(of: text) ?? entry.key, entry: entry,
                       html: OxfordPages.single(text, traditional: OxfordPages.traditional),
                       ipa: OxfordPages.pronunciation(of: text))
    }

    /// Resolve an entry to its HTML.
    public override func article(for entry: IndexEntry, depth: Int = 0) -> Article? {
        record(for: entry, depth: depth).flatMap { page($0.entry, $0.text) }
    }

    /// The entries a list page names for a word: those headed by the word itself ("house" noun and
    /// verb, not "house music"); when none is, those of the first word it names ("houses" → "house",
    /// "give up" → "give").
    private func listed(in text: String, for word: String) -> [(key: String, headword: String)] {
        let items = OxfordPages.listed(in: text)
        let wanted = Fold.key(word)
        let same = items.filter { Fold.key($0.headword) == wanted }
        if !same.isEmpty { return same }
        guard let first = items.first else { return [] }
        return items.filter { Fold.key($0.headword) == Fold.key(first.headword) }
    }

    private var indexFiles: [String: Any] = [:]
    private var indexFileOrder: [String] = []
    private let indexFileLock = NSLock()

    /// A file of the dictionary's own index of expressions (see `OxfordPages`), parsed.
    private func indexFile(_ name: String) -> Any? {
        indexFileLock.lock(); defer { indexFileLock.unlock() }
        if let known = indexFiles[name] { return known is NSNull ? nil : known }
        let parsed = resource("hkoup-index/\(name).js").flatMap(OxfordPages.indexData)
        indexFiles[name] = parsed ?? NSNull()
        indexFileOrder.append(name)
        if indexFileOrder.count > 16, let old = indexFileOrder.first(where: { $0 != "manifest" }) {
            indexFiles[old] = nil
            indexFileOrder.removeAll { $0 == old }
        }
        return parsed
    }

    /// Where the dictionary's index says the expressions of one of its pages are explained: how it
    /// writes each ("give sth↔up"), the key of the entry, and the id of the place inside it, in
    /// either script.
    private func places(onPage page: Int) -> [(caption: String, key: String, simplified: String, traditional: String)] {
        guard page >= 0, let manifest = indexFile("manifest") as? [String: Any], (manifest["version"] as? Int) == 2,
              let pageSize = manifest["pageSize"] as? Int, let rowSize = manifest["rowSize"] as? Int, pageSize > 0, rowSize > 0,
              let pages = indexFile("phrases-\(page / pageSize)") as? [Any], page % pageSize < pages.count,
              let lists = pages[page % pageSize] as? [[Int]] else { return [] }
        var out: [(caption: String, key: String, simplified: String, traditional: String)] = []
        var files = Set<Int>()
        for id in lists.joined().prefix(60) where id >= 0 {
            // (Rows are in alphabetical order: the ways of writing one expression sit together.)
            guard files.contains(id / rowSize) || files.count < 4 else { continue }
            files.insert(id / rowSize)
            guard let rows = indexFile("rows-\(id / rowSize)") as? [Any], id % rowSize < rows.count,
                  let row = rows[id % rowSize] as? [String], row.count >= 4 else { continue }
            out.append((row[0], row[1], row[2], row[3]))
        }
        return out
    }

    public override func articles(for word: String, accents: AccentMatch = .typed) -> [Article] {
        var result: [Article] = []
        func add(_ article: Article) {
            var a = article
            // Several keys can lead to one record.
            guard !result.contains(where: { $0.entry.offset == a.entry.offset }) else { return }
            // An entry reached by its own headword is the entry, not a place inside it: "big deal" is not the idiom its
            // entry heads "big deal!".
            if a.anchor != nil, Fold.key(a.headword) == Fold.key(word) { a.anchor = nil }
            // An expression explained inside the entry of one of its words: where.
            if a.anchor == nil, word.contains(" "), Fold.key(a.headword) != Fold.key(word), OxfordPages.marks(a.html) {
                a.anchor = OxfordPages.anchor(for: word, in: a.html)
            }
            // The same text filed twice ("maison" and "Maison"): once, under the plainer spelling.
            if let twin = result.firstIndex(where: { ($0.html.utf8.count == a.html.utf8.count && $0.html == a.html) || ($0.holds(a) && a.holds($0)) }) {
                func capitals(_ s: String) -> Int { s.unicodeScalars.reduce(0) { $0 + ($1.properties.isUppercase ? 1 : 0) } }
                if capitals(a.headword) < capitals(result[twin].headword) { result[twin] = a }
                return
            }
            result.append(a)
        }
        // What list pages name: an expression written just so ("give up"), its other forms
        // ("give sb up", "give sth↔up"), then the entries of the words. (Several keys may lead
        // to list pages for one expression — its own, and those of its other forms.)
        var exact: [(key: String, anchor: String?)] = []
        var forms: [(key: String, anchor: String?)] = []
        var words: [(key: String, anchor: String?)] = []
        // The entries the word's own records are, or lead straight to.
        var pages: [Article] = []
        for e in entries(for: word, accents: accents) {
            guard let (entry, text) = record(for: e) else { continue }
            if OxfordPages.marks(text), OxfordPages.isList(text) {
                // An expression: the entries that explain it, opened where they do.
                if word.contains(" "), let page = OxfordPages.phrasePage(of: text) {
                    for place in places(onPage: page) where OxfordPages.heading(place.caption, is: word) {
                        let target = (place.key, OxfordPages.traditional ? place.traditional : place.simplified)
                        if Fold.key(OxfordPages.plain(place.caption)) == Fold.key(word) { exact.append(target) } else { forms.append(target) }
                    }
                }
                words += listed(in: text, for: word).map { ($0.key, nil) }
            } else if let a = page(entry, text) {
                pages.append(a)
            }
        }
        // The word's own entry first; then, of an expression, where the dictionary says it is explained — before an
        // entry its records lead to whole (that of one of its words, which shows it too, further down: "look like sth the
        // cat brought/dragged in" opened cat's entry at its top, and was read as cat); then those; then the list's.
        let explained = !exact.isEmpty || !forms.isEmpty
        for a in pages where !explained || Fold.key(a.headword) == Fold.key(word) { add(a) }
        var opened = 0
        func open(_ targets: [(key: String, anchor: String?)]) {
            for t in targets where opened < 8 {
                guard let target = entries(for: t.key, accents: .loose).first, var a = article(for: target) else { continue }
                if let anchor = t.anchor, !anchor.isEmpty { a.anchor = anchor }
                let before = result.count
                add(a)
                if result.count > before { opened += 1 }
            }
        }
        open(exact + forms)
        if explained { for a in pages { add(a) } }
        open(words)
        return result
    }

    /// Base forms the dictionary itself gives for a form: where its key only leads to another
    /// word's entry ("houses" → "house"), and the other words a list page names for it
    /// ("went" → "go", "left" → "leave").
    public override func lemmas(for form: String) -> [Lemma] {
        let w = Fold.punctuation(form).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !w.isEmpty, !w.contains(" ") else { return [] }
        let wanted = Fold.key(w)
        var out: [Lemma] = []
        func add(_ s: String) {
            let l = Fold.punctuation(s)
            guard Fold.key(l) != wanted, !l.contains(" "), !LookupResult.isInternalKey(l),
                  !out.contains(where: { $0.lemma == l }) else { return }
            out.append(Lemma(lemma: l, tags: ""))
        }
        // A redirect is a few bytes long: nothing longer is read for this.
        for e in entries(for: w, accents: .exact) where e.length <= 400 {
            guard let (entry, text) = record(for: e), entry != e else { continue }
            if OxfordPages.marks(text) {
                if OxfordPages.isList(text) { OxfordPages.listed(in: text).forEach { add($0.headword) } }
                else if let h = OxfordPages.headword(of: text) { add(h) }
            } else {
                add(headword(entry, text))
            }
        }
        return Array(out.prefix(3))
    }

    // MARK: Resources

    /// Looks in the .mdd files first, then the dictionary's folder (never outside it).
    public override func resource(_ rawPath: String) -> Data? {
        var path = rawPath.removingPercentEncoding ?? rawPath
        if let q = path.firstIndex(where: { $0 == "?" || $0 == "#" }) { path = String(path[..<q]) }
        let norm = Fold.resourcePath(path)
        guard !norm.isEmpty else { return nil }
        if let ref = index.resource(path: norm), ref.file < mdds.count,
           let bytes = try? mdds[ref.file].recordData(offset: ref.offset, length: ref.length), !bytes.isEmpty {
            return Data(bytes)
        }
        // Folder lookup, case-insensitive on the last component. (Of the files a page is made of alone — a style, a script,
        // a font, a picture, a sound —: a dictionary's script could read whatever else is in its folder, the Downloads
        // folder an .mdx is often left in.)
        guard Self.pageFileTypes.contains((path as NSString).pathExtension.lowercased()) else { return nil }
        let candidate = folder.appendingPathComponent(path.replacingOccurrences(of: "\\", with: "/")).standardizedFileURL
        guard candidate.path.hasPrefix(folder.standardizedFileURL.path + "/") else { return nil }
        if let d = try? Data(contentsOf: candidate) { return d }
        // (Where names differ by case alone — not on the Mac's own disk, where the file was looked for so —: "Style.CSS"
        // for "style.css" among the folder's names. Read for each picture a page lacks, the 3,000 names of a Downloads
        // folder an .mdx is left in held up the app.)
        guard folderTellsCase else { return nil }
        let dir = candidate.deletingLastPathComponent()
        if let names = try? FileManager.default.contentsOfDirectory(atPath: dir.path),
           let match = names.first(where: { $0.lowercased() == candidate.lastPathComponent.lowercased() }) {
            return try? Data(contentsOf: dir.appendingPathComponent(match))
        }
        return nil
    }

    public override func keys(withPrefix prefix: String, limit: Int) -> [String] {
        index.keys(withPrefix: Fold.key(prefix), limit: limit)
    }

    /// Whether its keys are written with their objects (see `ObjectPlaces.areWritten`), once it is known.
    private var writesObjects: Bool?
    private let writesObjectsLock = NSLock()

    public override func objectPlaces(of verb: String, with particle: String) -> ObjectPlaces {
        func keys(_ verb: String) -> [String] { index.keys(withPrefix: verb + " ", limit: 2000) }
        let writes = writesObjectsLock.withLock {
            if let known = writesObjects { return known }
            let now = ObjectPlaces.areWritten(keys: keys)
            writesObjects = now
            return now
        }
        let verb = Fold.key(verb), particle = Fold.key(particle)
        if writes { return ObjectPlaces.said(by: keys(verb), verb: verb, particle: particle) }
        // (By the pages of the expression itself, or of its two words joined: Webster's "live in" is a part of its "live-in".)
        return articles(for: verb + " " + particle, accents: .exact).filter { $0.anchor == nil }.prefix(3)
            .reduce(into: []) { $0.formUnion(ObjectPlaces.said(byPage: $1.html)) }
    }

    /// The files of a dictionary's folder its pages may have: styles, scripts, fonts, pictures, sounds.
    static let pageFileTypes: Set<String> = ["css", "js", "ttf", "otf", "woff", "woff2", "eot", "png", "jpg", "jpeg", "gif", "svg",
                                             "webp", "bmp", "ico", "mp3", "wav", "ogg", "oga", "opus", "spx", "m4a", "aac"]

    /// Where the index of this dictionary's Chinese is (made by the library, after the dictionary's own).
    public static func chineseIndexURL(beside indexURL: URL) -> URL {
        indexURL.deletingPathExtension().appendingPathExtension("zh.sqlite")
    }
    private let chineseLock = NSLock()
    private var chinese: ChineseIndex?

    private var chineseLooked = Date.distantPast

    private func chineseIndex() -> ChineseIndex? {
        chineseLock.lock(); defer { chineseLock.unlock() }
        // (One made before a row's line was kept is made again at launch, in its place: then that one is read.)
        if let c = chinese, !c.hasLines, Date().timeIntervalSince(chineseLooked) > 2 {
            chineseLooked = Date()
            if ChineseIndex.file(chineseURL) != c.file { chinese = nil }
        }
        if chinese == nil, FileManager.default.fileExists(atPath: chineseURL.path),
           let found = try? ChineseIndex(url: chineseURL), found.signature == ChineseIndexBuilder.signature(of: index) {
            chinese = found
        }
        return chinese
    }

    public override func headwords(forChinese word: String, limit: Int) -> [ChineseIndex.Hit] {
        chineseIndex()?.find(word, limit: limit) ?? []
    }

    override func headwords(forChinese word: String, limit: Int, near: Int) -> [ChineseIndex.Hit] {
        chineseIndex()?.find(word, limit: limit, near: near) ?? []
    }

    public override func chineseLine(of word: String) -> String? {
        guard let c = chineseIndex(), c.hasLines else { return nil }
        let w = Fold.punctuation(word)
        return c.line(of: w) ?? (w.lowercased() != w ? c.line(of: w.lowercased()) : nil)
    }

    /// How many Chinese terms the dictionary is indexed by; nil while its index of them is not made yet.
    public var chineseTerms: Int? { chineseIndex()?.terms }

    /// Known once its index of Chinese is made and has some. An index with none says nothing: an English–English or a
    /// French–English dictionary, but also one whose entries are marked up in a way not read for their Chinese (an
    /// imported file) — taken for one without Chinese, every word only it explains would go to Claude at once.
    public override var explainsInChinese: Bool? { chineseTerms.flatMap { $0 > 0 ? true : nil } }
}
