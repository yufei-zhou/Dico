import Foundation
import CoreServices

/// The DictionaryServices calls Dictionary.app and Look Up use. They are not in the public
/// headers, so they are resolved at run time; when one is missing, system dictionaries are
/// simply unavailable.
enum DCS {
    typealias CopySet = @convention(c) () -> Unmanaged<CFTypeRef>?
    typealias GetString = @convention(c) (CFTypeRef) -> Unmanaged<CFString>?
    typealias GetObject = @convention(c) (CFTypeRef) -> Unmanaged<CFTypeRef>?
    typealias CopyRecords = @convention(c) (CFTypeRef, CFString, Int, Int) -> Unmanaged<CFArray>?
    typealias CopyData = @convention(c) (CFTypeRef, Int) -> Unmanaged<CFString>?

    private static let handle = dlopen("/System/Library/Frameworks/CoreServices.framework/Frameworks/DictionaryServices.framework/DictionaryServices", RTLD_NOW)
    private static func load<T>(_ name: String, _ type: T.Type) -> T? {
        guard let handle, let p = dlsym(handle, name) else { return nil }
        return unsafeBitCast(p, to: type)
    }

    static let copyAvailable = load("DCSCopyAvailableDictionaries", CopySet.self)
    static let name = load("DCSDictionaryGetName", GetString.self)
    static let identifier = load("DCSDictionaryGetIdentifier", GetString.self)
    static let url = load("DCSDictionaryGetURL", GetObject.self)
    static let languages = load("DCSDictionaryGetLanguages", GetObject.self)
    static let records = load("DCSCopyRecordsForSearchString", CopyRecords.self)
    static let headword = load("DCSRecordGetHeadword", GetString.self)
    static let title = load("DCSRecordGetTitle", GetString.self)
    static let anchor = load("DCSRecordGetAnchor", GetString.self)
    static let data = load("DCSRecordCopyData", CopyData.self)

    static var isUsable: Bool {
        copyAvailable != nil && name != nil && identifier != nil && records != nil && headword != nil && data != nil
    }

    /// DictionaryServices is not documented as thread-safe: one call at a time.
    static let lock = NSRecursiveLock()

    static func string(_ f: GetString?, _ object: CFTypeRef) -> String? {
        f?(object)?.takeUnretainedValue() as String?
    }

    static func all() -> [CFTypeRef] {
        lock.lock(); defer { lock.unlock() }
        guard isUsable, let set = copyAvailable?()?.takeRetainedValue() as? NSSet else { return [] }
        return set.allObjects as [CFTypeRef]
    }
}

public struct SystemDictionaryInfo: Sendable, Equatable {
    public let identifier: String
    public let name: String
    /// Headword languages ("fr", "en", "zh").
    public let languages: [String]
    public let bundle: URL
}

/// A dictionary that ships with macOS (New Oxford American, Oxford-Hachette…), queried live
/// through DictionaryServices; nothing is copied out of it.
public final class SystemDictionary: MotDictionary, @unchecked Sendable {
    public override var kind: Kind { .system }
    /// The Oxford English–Chinese (zh-Hans, en) gives its English words in Chinese: one Han character is enough
    /// ("hydrogen": 氢). One without Chinese among its languages explains in none.
    public override var explainsInChinese: Bool? { languages.isEmpty ? nil : languages.contains { $0.hasPrefix("zh") } }
    public let identifier: String
    public let bundle: URL
    private let ref: CFTypeRef

    private struct Hit {
        let headword: String
        /// Title of the entry the record belongs to ("give" for "gave", "pomme" for "pomme de terre").
        let lemma: String
        let anchor: String?
        let record: CFTypeRef
    }
    private var searches: [String: [Hit]] = [:]
    private var searchOrder: [String] = []
    private var articles: [String: Article] = [:]
    private var articleOrder: [String] = []
    /// The entries a word was found to have, and where its object stands: one lookup asks both several times over, and a verb's
    /// page is long — "get off", "go over" took 20 to 40 ms a time.
    private var found: [String: [IndexEntry]] = [:]
    private var foundOrder: [String] = []
    private var objects: [String: ObjectPlaces] = [:]
    private let lock = NSLock()

    /// Not dictionaries of words.
    static let ignored: Set<String> = ["com.apple.dictionary.Wikipedia", "com.apple.dictionary.AppleDictionary",
                                       "com.apple.accessibility.dictionary.TTY"]

    private static func info(_ d: CFTypeRef) -> SystemDictionaryInfo? {
        guard let id = DCS.string(DCS.identifier, d), !ignored.contains(id), let name = DCS.string(DCS.name, d),
              let url = DCS.url?(d)?.takeUnretainedValue() as? URL, FileManager.default.fileExists(atPath: url.path) else { return nil }
        var langs: [String] = []
        if let list = DCS.languages?(d)?.takeUnretainedValue() as? [[String: Any]] {
            for item in list {
                guard let raw = item["DCSDictionaryIndexLanguage"] as? String, raw != "*" else { continue }
                let code = languageCode(raw)
                if !code.isEmpty, !langs.contains(code) { langs.append(code) }
            }
        }
        return SystemDictionaryInfo(identifier: id, name: name, languages: langs, bundle: url)
    }

    /// "en_US" → "en"; Chinese keeps its script, as NaturalLanguage names it ("zh-Hans").
    static func languageCode(_ raw: String) -> String {
        let parts = raw.split(whereSeparator: { $0 == "_" || $0 == "-" }).map(String.init)
        guard let first = parts.first else { return "" }
        if first == "zh" || first == "yue" {
            return parts.contains("Hant") || parts.contains("TW") || parts.contains("HK") ? "zh-Hant" : "zh-Hans"
        }
        return first
    }

    /// The system dictionaries that are downloaded on this Mac.
    public static func installed() -> [SystemDictionaryInfo] {
        DCS.lock.lock(); defer { DCS.lock.unlock() }
        return DCS.all().compactMap(info).sorted { $0.name < $1.name }
    }

    public static func recordID(for identifier: String) -> String { "sys." + identifier }

    public init?(id: String, identifier: String, title: String?, shortTitle: String?) {
        DCS.lock.lock(); defer { DCS.lock.unlock() }
        guard let d = DCS.all().first(where: { DCS.string(DCS.identifier, $0) == identifier }),
              let info = Self.info(d) else { return nil }
        ref = d
        self.identifier = identifier
        bundle = info.bundle
        super.init(id: id, title: title ?? info.name, shortTitle: shortTitle, languages: info.languages)
    }

    // MARK: Search

    private static func anchorID(_ xpointer: String?) -> String? {
        // "xpointer(//*[@id='f_b-fr-en0030082_13'])"
        guard let x = xpointer, let a = x.range(of: "@id='"), let b = x.range(of: "'", range: a.upperBound..<x.endIndex) else { return nil }
        let id = String(x[a.upperBound..<b.lowerBound])
        return id.isEmpty ? nil : id
    }

    private func search(_ word: String) -> [Hit] {
        lock.lock()
        if let cached = searches[word] { lock.unlock(); return cached }
        lock.unlock()
        DCS.lock.lock()
        let list = DCS.records?(ref, word as CFString, 0, 0)?.takeRetainedValue() as? [CFTypeRef] ?? []
        let hits = list.compactMap { r -> Hit? in
            guard let h = DCS.string(DCS.headword, r), !h.isEmpty else { return nil }
            let title = DCS.string(DCS.title, r).flatMap { $0.isEmpty ? nil : $0 }
            return Hit(headword: h, lemma: title ?? h, anchor: Self.anchorID(DCS.string(DCS.anchor, r)), record: r)
        }
        DCS.lock.unlock()
        lock.lock()
        searches[word] = hits
        searchOrder.append(word)
        if searchOrder.count > 300 { searches[searchOrder.removeFirst()] = nil }
        lock.unlock()
        return hits
    }

    /// Records for the word itself: its own entry, or a sub-entry (phrase) inside another one.
    /// Inflection redirects ("gave" → give) are left to the engine's base-form candidates.
    private func direct(_ w: String) -> [Hit] {
        let fw = Fold.key(w)
        return search(w).filter { Fold.key($0.headword) == fw && ($0.anchor != nil || Fold.key($0.lemma) == fw) }
    }

    private static func hash(_ s: Substring) -> Int {
        var h: UInt64 = 0xcbf29ce484222325
        for b in s.utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
        return Int(h & 0x3fff_ffff_ffff_ffff)
    }

    public override func entries(for word: String, accents: AccentMatch = .typed) -> [IndexEntry] {
        let w = Fold.punctuation(word).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !w.isEmpty else { return [] }
        let asked = "\(accents)|\(w)"
        lock.lock()
        if let known = found[asked], known.allSatisfy({ articles["\($0.offset)|\($0.key)"] != nil }) { lock.unlock(); return known }
        lock.unlock()
        let chosen = Self.choose(direct(w), word: w, accents: accents) { $0.headword }
        var out: [IndexEntry] = []
        for hit in chosen.sorted(by: { a, b in (a.headword == w ? 0 : 1) < (b.headword == w ? 0 : 1) }) {
            DCS.lock.lock()
            let page = DCS.data?(hit.record, 2)?.takeRetainedValue() as String?
            DCS.lock.unlock()
            guard var xhtml = page, !xhtml.isEmpty else { continue }
            // (As a string of the system's, going through it takes many times as long.)
            xhtml.makeContiguousUTF8()
            // The same entry is reached from several records (itself, each sub-entry): identify it by its body.
            let body = xhtml.range(of: "<body").map { xhtml[$0.lowerBound...] } ?? xhtml[...]
            let entry = IndexEntry(key: hit.headword, offset: Self.hash(body), length: 0)
            guard !out.contains(entry) else { continue }
            out.append(entry)
            let key = "\(entry.offset)|\(entry.key)"
            lock.lock()
            if articles[key] == nil {
                articles[key] = Article(headword: hit.headword, entry: entry, html: xhtml, style: .system,
                                        ipa: hit.anchor == nil ? Self.pronunciation(in: body) : nil, anchor: hit.anchor)
                articleOrder.append(key)
                if articleOrder.count > 200 { articles[articleOrder.removeFirst()] = nil }
            }
            lock.unlock()
        }
        lock.lock()
        if found.updateValue(out, forKey: asked) == nil {
            foundOrder.append(asked)
            if foundOrder.count > 300 { found[foundOrder.removeFirst()] = nil }
        }
        lock.unlock()
        return out
    }

    /// The entry's pronunciation (`<span class="ph">mɑ̃ʒe</span>`), written as IPA: the first, or where the entry
    /// gives a British and an American one (Oxford Chinese marks them `dialect="BrE"`, `dialect="AmE"`), the
    /// American one, as Webster's recordings are.
    static func pronunciation(in body: Substring) -> String? {
        var first: String?
        var from = body.startIndex
        for _ in 0..<8 {
            guard let a = body.range(of: "class=\"ph\"", range: from..<body.endIndex),
                  body.distance(from: body.startIndex, to: a.lowerBound) < 8000,
                  let open = body.range(of: ">", range: a.upperBound..<body.endIndex),
                  let close = body.range(of: "<", range: open.upperBound..<body.endIndex) else { break }
            from = close.lowerBound
            let text = body[open.upperBound..<close.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty, text.count <= 40 else { continue }
            let tag = body[(body[..<a.lowerBound].lastIndex(of: "<") ?? a.lowerBound)..<a.lowerBound]
            if tag.contains("dialect=\"AmE\"") { return "/" + text + "/" }
            if tag.contains("dialect=") && first != nil { continue }
            if first == nil { first = text }
            // (No dialects named: the first is the headword's.)
            if !tag.contains("dialect=") { break }
        }
        return first.map { "/" + $0 + "/" }
    }

    public override func contains(_ word: String) -> Bool {
        let w = Fold.punctuation(word).trimmingCharacters(in: .whitespacesAndNewlines)
        return !w.isEmpty && !direct(w).isEmpty
    }

    /// The index has the word as written — an entry, or a form filed under another ("gave").
    public override func lists(_ word: String) -> Bool {
        let w = Fold.punctuation(word).trimmingCharacters(in: .whitespacesAndNewlines)
        return !w.isEmpty && search(w).contains { Self.same($0.headword, as: w) }
    }

    public override func spells(_ word: String) -> Bool {
        let w = Fold.punctuation(word).trimmingCharacters(in: .whitespacesAndNewlines)
        return !w.isEmpty && direct(w).contains { Self.same($0.headword, as: w) }
    }

    public override func article(for entry: IndexEntry, depth: Int = 0) -> Article? {
        lock.lock(); defer { lock.unlock() }
        return articles["\(entry.offset)|\(entry.key)"]
    }

    /// By the labels of the expression's own part of its verb's entry ("paint in — transitive verb [paint sth in, paint in sth]").
    public override func objectPlaces(of verb: String, with particle: String) -> ObjectPlaces {
        let particle = Fold.key(particle), asked = Fold.key(verb) + " " + particle
        lock.lock()
        let known = objects[asked]
        lock.unlock()
        if let known { return known }
        let places: ObjectPlaces = articles(for: asked, accents: .exact).prefix(3).reduce(into: []) { all, a in
            guard let anchor = a.anchor, let start = a.html.range(of: "id=\"\(anchor)\"") else { return }
            let end = a.html.range(of: "class=\"pvsec", range: (a.html.index(start.upperBound, offsetBy: 20, limitedBy: a.html.endIndex) ?? a.html.endIndex)..<a.html.endIndex)
            all.formUnion(ObjectPlaces.said(byPart: a.html[start.upperBound..<(end?.lowerBound ?? a.html.endIndex)].prefix(20000), particle: particle))
        }
        lock.lock()
        objects[asked] = places
        lock.unlock()
        return places
    }

    // MARK: Chinese typed

    /// The words the dictionary's own entry for a Chinese word gives for it — "牛奶": milk; "电场": electric field —, in
    /// the entry's order: a dictionary of Chinese words too (the system's Oxford, English–Chinese and Chinese–English)
    /// is asked for its entry, as one with an index of its entries' Chinese is asked for the entries that give the word.
    /// (It was not: "牛奶" found "dairy", by 牛奶的, in a library whose own dictionary says "牛奶 milk"; "电场" only wind
    /// farms. The review of 002d542, G10.) Its Chinese entries are filed with how they are said after them ("牛奶
    /// niúnǎi"), under the word as their title. What it gives is not looked up here: a translation no dictionary lists
    /// ("speed of sound") is no word to open (`LookupEngine.headwords(forChinese:)`).
    public override func headwords(forChinese word: String, limit: Int) -> [ChineseIndex.Hit] {
        Self.names(in: chineseEntries(of: word), of: word.trimmingCharacters(in: .whitespacesAndNewlines), limit: limit)
    }

    /// The words its entries for a Chinese word give for it, each once, with where they come to it: which entry
    /// (`reading`), and how many senses of that one before the one that says it — an account of the word, a sentence long,
    /// which gives no word for it, is not counted before the first that does.
    static func names(in entries: [ChineseEntry], of word: String, limit: Int) -> [ChineseIndex.Hit] {
        var out: [ChineseIndex.Hit] = []
        var seen = Set<String>()
        for (reading, entry) in entries.enumerated() {
            let first = entry.translations.first?.sense ?? 0
            for t in entry.translations where out.count < limit && seen.insert(Fold.key(t.text)).inserted {
                out.append(ChineseIndex.Hit(key: t.text, term: word, sense: t.sense, exact: true, rank: t.sense - first, reading: reading))
            }
        }
        return out
    }

    /// Its own entry for the Chinese word says the word is a noun, the name of a thing — "牛奶  niúnǎi noun" —: by the
    /// part of speech the entry gives first; where several words are written so, each of theirs ("陆" lù is dry land, liù
    /// six). nil: it has no entry for the word.
    public override func namesAThing(chinese word: String) -> Bool? { Self.nameAThing(chineseEntries(of: word)) }
    static func nameAThing(_ entries: [ChineseEntry]) -> Bool? {
        entries.isEmpty ? nil : entries.allSatisfy { $0.partsOfSpeech.first?.hasPrefix("noun") == true }
    }

    struct ChineseEntry {
        var translations: [(text: String, sense: Int)] = []
        var partsOfSpeech: [String] = []
    }

    private func chineseEntries(of word: String) -> [ChineseEntry] { Self.chineseEntries(chinesePages(of: word)) }

    /// - Parameter title: what the entry is titled, where that is not the word it is filed under.
    private func chinesePages(of word: String, titled title: String? = nil) -> [String] {
        let w = word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard languages.contains(where: { $0.hasPrefix("zh") }), ChineseGloss.hasHan(w), w.count <= 12 else { return [] }
        return search(w).filter { $0.lemma == title ?? w && $0.anchor == nil && ChineseGloss.hasHan($0.headword) }.compactMap(page)
    }

    /// Its entries for a Chinese word, one for each way it is said: the one that says the most first — what the word mostly
    /// is. (They are filed in the order of the sounds: "打" was dá, a dozen, before dǎ, to beat, "后" 后, an empress, before
    /// 後, behind, "结" jiē, to bear fruit, before jié, a knot.)
    static func chineseEntries(_ pages: [String]) -> [ChineseEntry] {
        pages.map { ($0, $0.utf8.count) }.enumerated()
            .sorted { $0.element.1 != $1.element.1 ? $0.element.1 > $1.element.1 : $0.offset < $1.offset }
            .map { chineseEntry($0.element.0) }
    }

    // MARK: A Chinese word its own entry gives no name

    /// The names of the entries that are the same word's: the one titled as it is said, with 儿 ("模特" is filed under
    /// itself and titled 模特儿: model), and those its own sends to in its place ("冰淇淋 = 冰激凌", "舅舅 = 舅父") — one step, not
    /// where they send in their turn.
    public override func headwords(forTheSameAs word: String, limit: Int) -> [ChineseIndex.Hit] {
        Self.names(inTheSame: pagesOfTheSame(as: word), limit: limit)
    }

    /// (`term`: the word as that entry has it, which the name's own entry gives back, "ice cream" 冰激凌.)
    static func names(inTheSame pages: [(title: String, page: String)], limit: Int) -> [ChineseIndex.Hit] {
        var out: [ChineseIndex.Hit] = []
        for (reading, same) in pages.enumerated() {
            for h in names(in: [chineseEntry(same.page)], of: same.title, limit: limit) where !out.contains(where: { $0.key == h.key }) {
                out.append(ChineseIndex.Hit(key: h.key, term: h.term, sense: h.sense, exact: true, rank: h.rank, reading: reading))
            }
        }
        return Array(out.prefix(limit))
    }

    private func pagesOfTheSame(as word: String) -> [(title: String, page: String)] {
        let w = word.trimmingCharacters(in: .whitespacesAndNewlines)
        return chinesePages(of: w, titled: w + "儿").map { (w + "儿", $0) } + chinesePages(of: w).flatMap(Self.sameWords).flatMap { same in
            search(same.title).filter { $0.lemma == same.title && $0.anchor == nil }.compactMap { page(of: $0, holding: "id=\"\(same.id)\"") }.map { (same.title, $0) }
        }
    }

    /// The entries a Chinese one gives in the place of its own word, in its order: "冰淇淋 = 冰激凌", "獭 ① = 水獭 ② = 旱獭 ③ = 海獭".
    /// Not those it says to see: "凰 → 凤凰" is no phoenix.
    static func sameWords(_ xhtml: String) -> [(id: String, title: String)] {
        func between(_ a: String, _ b: String, in s: Substring) -> String? {
            guard let from = s.range(of: a), let to = s.range(of: b, range: from.upperBound..<s.endIndex) else { return nil }
            return String(s[from.upperBound..<to.lowerBound])
        }
        var out: [(id: String, title: String)] = []
        for said in xhtml.components(separatedBy: "tg_xrg\">= </span>").dropFirst() {
            // (One sign, and what it says one after the other: "沈 = 沉 1, 沉 2".)
            var rest = said[...]
            while rest.hasPrefix("<span class=\"xr\"><a "), let end = rest.range(of: "</a></span>") {
                if let id = between("x-dictionary:r:", ":", in: rest[..<end.lowerBound]), let title = between("title=\"", "\"", in: rest[..<end.lowerBound]) { out.append((id, title)) }
                rest = rest[end.upperBound...]
            }
        }
        return out
    }

    /// The nouns that its entry, or one of the same word's, says it is.
    public override func nouns(forChinese word: String) -> [ChineseIndex.Hit] {
        Self.nouns(inPages: chinesePages(of: word) + pagesOfTheSame(as: word).map(\.page), of: word) { sense(of: $0, giving: word) != nil }
    }

    /// Each once; of two joined, the one that is not shown to say the word alone as a sense further down.
    static func nouns(inPages pages: [String], of word: String, givenBack back: (String) -> Bool) -> [ChineseIndex.Hit] {
        var out: [ChineseIndex.Hit] = []
        for (reading, page) in pages.enumerated() {
            for n in nouns(in: page, givenBack: back) where !out.contains(where: { $0.key == n.word }) {
                out.append(ChineseIndex.Hit(key: n.word, term: word, sense: n.sense, exact: true, rank: n.sense + (n.shown ? 0 : 1), reading: reading))
            }
        }
        return out
    }

    /// The nouns a Chinese entry says its word is, of a noun's translation that is no word itself: what the phrase is about
    /// ("tree leaf", "foot of a hill"), or the two it joins ("science and technology").
    ///
    /// Only where that is shown to say the word: the phrase says no more ("whole world"), an example of the entry's says the
    /// noun alone ("一片树叶: a leaf", "科技园: technology park"), or the noun's own entry in the other half gives the word
    /// `back` ("islands and islets": island, 岛屿). A foreign language (外语) is not a language, nor is next year (明年) a year:
    /// what the examples say for those is the phrase.
    static func nouns(in xhtml: String, givenBack back: (String) -> Bool) -> [(word: String, sense: Int, shown: Bool)] {
        var phrases: [(words: [String], sense: Int)] = [], examples: [[String]] = []
        var isNoun = false
        read(xhtml, beside: ["exg", "xrg"], example: { examples.append(Self.words(of: $0).map { $0.lowercased() }) }) { text, sense in
            if let sense { if isNoun, let phrase = word(ofTranslation: text) { phrases.append((Self.words(of: phrase), sense)) } }
            else { isNoun = text.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("noun") }
            return true
        }
        var out: [(word: String, sense: Int, shown: Bool)] = []
        for (words, sense) in phrases {
            let phrase = words.prefix { !afterNoun.contains($0.lowercased()) }
            // (Joined: "words and expressions", not what two words say of one, "printed or written words".)
            var parts = phrase.split(whereSeparator: joining.contains)
            if let last = parts.last, parts[0].count < last.count { parts = [last] }
            // (Not a name: the Eiffel Tower is not a tower.)
            let about = parts.compactMap(\.last).filter { $0.first?.isLowercase == true }
            let shown = about.map { noun in
                // (Something said after it is said of it: "life in old age" is not life.)
                saysNoMore(words, than: noun) || phrase.count == words.count && isSaid(noun, for: words, in: examples) || back(noun)
            }
            guard shown.contains(true) else { continue }
            out += zip(about, shown).map { ($0, sense, $1) }.sorted { $0.2 && !$1.2 }
        }
        return out
    }

    private static let joining: Set<String> = ["and", "or"]
    private static let prepositions: Set<String> = ["of", "in", "for", "with", "on", "at", "from", "to", "by", "about", "between", "among", "through", "under",
                                                    "over", "above", "without", "within", "into", "onto", "after", "before", "during", "as"]
    /// What comes after the noun a phrase is about.
    private static let afterNoun = prepositions.union(["that", "which", "who", "whom", "whose", "where", "when", "used", "made", ","])
    private static let articles: Set<String> = ["a", "an", "the", "one's", "sb's"]
    /// What comes before a noun that nothing else is said of.
    private static let beforeNoun = prepositions.union(articles).union(["my", "your", "his", "her", "its", "our", "their", "this", "that", "these", "those",
                                                                        "some", "all", "every", "each"])

    /// Whether a phrase says a noun and nothing about it: "whole world", "one's preferences".
    private static func saysNoMore(_ phrase: [String], than noun: String) -> Bool {
        phrase.allSatisfy { $0 == noun || articles.contains($0.lowercased()) || ["whole", "entire"].contains($0) }
    }

    /// Whether the examples of an entry say, for its word, the noun of a translation without the rest of it: "eat in a
    /// restaurant" for "small restaurant" — as often as with it, and never the rest without the noun, which is then what
    /// matters: "last summer", "a year ago today" for last year. A noun something else is said of is not said alone:
    /// "underdeveloped country".
    private static func isSaid(_ noun: String, for phrase: [String], in examples: [[String]]) -> Bool {
        let rest = phrase.map { $0.lowercased() }.filter { $0 != noun && !articles.contains($0) && !joining.contains($0) }
        var alone = 0, whole = 0
        for example in examples {
            let restSaid = example.contains { w in !isForm(w, of: noun) && rest.contains { isLike(w, $0) } }
            guard let i = example.firstIndex(where: { isForm($0, of: noun) }) else {
                if restSaid, !example.contains(where: { isLike($0, noun) }) { return false }
                continue
            }
            if restSaid { whole += 1 }
            else if i == 0 || beforeNoun.contains(example[i - 1]), i + 1 == example.count || !["and", "or", "nor", "but", "of"].contains(example[i + 1]) { alone += 1 }
        }
        return alone > 0 && alone >= whole
    }

    /// One noun, one and several: "leaf", "leaves".
    private static func isForm(_ a: String, of b: String) -> Bool {
        guard a != b else { return true }
        let (one, more) = a.count < b.count ? (a, b) : (b, a)
        return more == one + "s" || more == one + "es" || one.hasSuffix("y") && more == one.dropLast() + "ies"
            || one.hasSuffix("f") && more == one.dropLast() + "ves" || one.hasSuffix("fe") && more == one.dropLast(2) + "ves"
    }
    /// The same word, or one made from it: "technology", "technical".
    private static func isLike(_ a: String, _ b: String) -> Bool { isForm(a, of: b) || a.count >= 5 && b.count >= 5 && a.prefix(5) == b.prefix(5) }

    /// The words of a line, and its marks each as one: "Smoke , and the clouds".
    private static func words(of line: String) -> [String] {
        var out: [String] = []
        for piece in line.replacingOccurrences(of: "’", with: "'").split(whereSeparator: \.isWhitespace) {
            var word = ""
            for c in piece {
                if c.isLetter || c.isNumber || !word.isEmpty && "'-".contains(c) { word.append(c); continue }
                if !word.isEmpty { out.append(word); word = "" }
                out.append(String(c))
            }
            if !word.isEmpty { out.append(word) }
        }
        return out
    }

    private func page(of hit: Hit) -> String? { page(of: hit, holding: nil) }

    /// An entry as the system gives it, without the styles before its text — nil where `holding` is said and is nowhere in
    /// it, which is told at a glance.
    private func page(of hit: Hit, holding text: String?) -> String? {
        DCS.lock.lock(); defer { DCS.lock.unlock() }
        guard let page = DCS.data?(hit.record, 2)?.takeRetainedValue(), CFStringGetLength(page) > 0 else { return nil }
        if let text, CFStringFind(page, text as CFString, []).location == kCFNotFound { return nil }
        let body = CFStringFind(page, "<body" as CFString, []).location, from = body == kCFNotFound ? 0 : body
        // (Read through character by character: as a string of the system's, that takes many times as long.)
        var xhtml = (page as NSString).substring(from: from)
        xhtml.makeContiguousUTF8()
        return xhtml
    }

    /// The first sense of its entries for a word of its other language that gives the Chinese word, itself or with 的 or 地
    /// after it, as a translation of its own: "answer" gives 回答, "respond" 答复 and 回应 — not 回答.
    public override func sense(of word: String, giving chinese: String) -> Int? {
        let w = Fold.punctuation(word).trimmingCharacters(in: .whitespacesAndNewlines)
        guard languages.contains(where: { $0.hasPrefix("zh") }), !w.isEmpty, !ChineseGloss.hasHan(w), ChineseGloss.hasHan(chinese) else { return nil }
        return search(w).filter { $0.anchor == nil && !ChineseGloss.hasHan($0.headword) }.compactMap { page(of: $0, holding: chinese) }
            .compactMap { Self.sense(giving: chinese, in: $0) }.min()
    }

    /// What a Chinese entry says of its word: the parts of speech it gives, in its order, and its translations, sense
    /// by sense (0 is the first) — the entry's own, not those of its examples ("挤牛奶: milk a cow"), nor the words it
    /// sends to ("→ 微积分") —, each without what it adds in brackets ("aluminium (Al)"); not an account of the word
    /// in a sentence's length.
    ///
    /// As the system's Oxford marks them: a part of speech is `ps`, a sense `semb`, an example `exg`, a reference `xrg`,
    /// a translation `trans`.
    static func chineseEntry(_ xhtml: String) -> ChineseEntry {
        var out = ChineseEntry()
        read(xhtml, beside: ["exg", "xrg"]) { text, sense in
            if let sense { if let word = word(ofTranslation: text) { out.translations.append((word, sense)) } }
            else if case let said = text.trimmingCharacters(in: .whitespacesAndNewlines), !said.isEmpty { out.partsOfSpeech.append(said) }
            return true
        }
        return out
    }

    /// Which sense of an entry for a word of the other language gives a Chinese word (`sense(of:giving:)`): one of the
    /// word's own, not of the expressions the entry explains with it (`pvsec`, `idmsec`, `subEntryBlock`), nor of an
    /// example.
    static func sense(giving chinese: String, in xhtml: String) -> Int? {
        let forms = [chinese, chinese + "的", chinese + "地"]
        var found: Int?
        read(xhtml, beside: ["exg", "xrg", "pvsec", "idmsec", "subEntryBlock"]) { text, sense in
            guard let sense else { return true }
            var t = text
            while let a = t.firstIndex(where: { "(（".contains($0) }), let b = t[a...].firstIndex(where: { ")）".contains($0) }) { t.removeSubrange(a...b) }
            if forms.contains(t.trimmingCharacters(in: .whitespacesAndNewlines)) { found = sense }
            return found == nil
        }
        return found
    }

    /// Reads an entry through: hands over each part of speech it names before its senses, then each translation, with
    /// the sense that gives it — but for those inside an element of one of the classes `beside` —, until `said` has
    /// enough. The translations of its examples, to `example`, where it is asked for them.
    private static func read(_ xhtml: String, beside: Set<Substring>, example: ((String) -> Void)? = nil, _ said: (_ text: String, _ sense: Int?) -> Bool) {
        let body = xhtml.range(of: "<body").map { xhtml[$0.lowerBound...] } ?? xhtml[...]
        // What is open, outermost first: 1 a sense, 2 an example or a reference, 0 anything else.
        var open: [Int] = []
        var senses = 0, asides = 0, sense = -1
        // The element whose text is taken, by how many are open with it, whether it is a translation, and an example's.
        var taking: (depth: Int, translation: Bool, example: Bool)?
        var text = ""
        var i = body.startIndex
        while i < body.endIndex {
            guard body[i] == "<" else {
                let next = body[i...].firstIndex(of: "<") ?? body.endIndex
                if taking != nil { text += body[i..<next] }
                i = next
                continue
            }
            guard let end = body[i...].firstIndex(of: ">") else { break }
            let tag = body[body.index(after: i)..<end]
            i = body.index(after: end)
            if tag.hasPrefix("/") {
                if let t = taking, t.depth == open.count {
                    taking = nil
                    if t.example { example?(text) } else { guard said(text, t.translation ? max(sense, 0) : nil) else { return } }
                }
                if let kind = open.popLast() { if kind == 1 { senses -= 1 } else if kind == 2 { asides -= 1 } }
                continue
            }
            if tag.hasPrefix("!") || tag.hasPrefix("?") || tag.hasSuffix("/") { continue }
            let classes = Self.classes(of: tag)
            let kind = classes.contains("semb") ? 1 : classes.contains(where: beside.contains) ? 2 : 0
            open.append(kind)
            if kind == 1 { senses += 1; sense += 1 } else if kind == 2 { asides += 1 }
            guard taking == nil else { continue }
            if classes.contains("trans"), senses > 0, asides == 0 { taking = (open.count, true, false); text = "" }
            else if classes.contains("trans"), asides > 0, example != nil { taking = (open.count, true, true); text = "" }
            else if classes.contains("ps"), senses == 0 { taking = (open.count, false, false); text = "" }
        }
    }

    private static func classes(of tag: Substring) -> [Substring] {
        guard let a = tag.range(of: "class=\""), let b = tag[a.upperBound...].firstIndex(of: "\"") else { return [] }
        return tag[a.upperBound..<b].split(separator: " ")
    }

    static func word(ofTranslation raw: String) -> String? {
        var t = raw
        for (entity, character) in [("&amp;", "&"), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&apos;", "'"), ("&#39;", "'"), ("&nbsp;", " ")] {
            t = t.replacingOccurrences(of: entity, with: character)
        }
        while let a = t.firstIndex(of: "("), let b = t[a...].firstIndex(of: ")") { t.removeSubrange(a...b) }
        t = t.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        t = t.trimmingCharacters(in: CharacterSet(charactersIn: " ;,.!?:"))
        guard !t.isEmpty, t.count <= 60, t.split(separator: " ").count <= 8, t.contains(where: \.isLetter),
              !ChineseGloss.hasHan(t), !t.contains("("), !t.contains("…") else { return nil }
        return t
    }

    /// Files of the dictionary bundle referenced by an entry (images), never outside it.
    public override func resource(_ rawPath: String) -> Data? {
        let path = rawPath.removingPercentEncoding ?? rawPath
        let root = bundle.appendingPathComponent("Contents/Resources", isDirectory: true).standardizedFileURL
        let file = root.appendingPathComponent(path).standardizedFileURL
        guard file.path.hasPrefix(root.path + "/") else { return nil }
        return try? Data(contentsOf: file)
    }

    public override func keys(withPrefix prefix: String, limit: Int) -> [String] {
        let p = Fold.punctuation(prefix).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !p.isEmpty else { return [] }
        DCS.lock.lock()
        let list = DCS.records?(ref, p as CFString, 1, limit)?.takeRetainedValue() as? [CFTypeRef] ?? []
        var out: [String] = []
        for r in list {
            if let h = DCS.string(DCS.headword, r), !h.isEmpty, !out.contains(h) { out.append(h) }
            if out.count >= limit { break }
        }
        DCS.lock.unlock()
        return out
    }
}
