import Foundation
import NaturalLanguage

/// Builds, beside a dictionary's index, the index of the Chinese its entries give for their words
/// (`ChineseGloss`): what a Chinese word typed in the dictionary window is looked up in.
public enum ChineseIndexBuilder {
    /// 6: a phrase's line is not that of the word its letters make ("go on" → goon: B02) — made again.
    /// 7: words listed with "、" before a longer one are one term, the phrase they make ("公交车、出租车、急救车专用车道":
    /// no bus — B07) — made again.
    /// 8: an entry whose key comes after an expression's that leads to it is read (religion after "get religion": 宗教
    /// found no religion; 73 of the Oxford Advanced Learner's, university, system, debt among them); words of other
    /// lengths listed before a longer one are one term too ("公交车、的士、救护车专用车道": C07) — made again.
    /// 9: a word's line is its own entry's where another is spelt as it is but for its capitals ("China" said 瓷料,
    /// china's — whichever of the two the dictionary lists first; "Polish" 擦光剂, "March" 齐步走) — made again.
    /// 10: a word's line and its Chinese are its own, not those of the expressions its entry explains ("apple" said 掌上
    /// 明珠, the apple of sb's eye; 喉结 found pomme, for "Pomme d'Adam"): those are the expression's, under its own key;
    /// a word of several entries is said in their order ("heart" began with its verb); a line is filed under its
    /// spelling with plain apostrophes ("Adam's apple"); an expression no key of its own leads to is listed under its
    /// entry's word, after that word's own senses ("Papier carbone", 复写纸, under "carbone"); each expression stands,
    /// among what a Chinese word finds, where its entry comes to it (`rank`) — made again.
    /// 11: an expression of the Larousse that stands after labels or its word's origin is its key's ("SPORTS. 〔体〕
    /// Carton jaune,  …", "(ar. al-'anbar). Ambre jaune,  …", "Bonne chance!  …": such a key had no line, and its
    /// Chinese found only the word of its entry — which is no longer listed for it, unless its own line says it) —
    /// made again.
    public static let version = "11"

    /// What an index was made from: made again when the dictionary's file or its own index is another. Which making
    /// of the dictionary's index it was says so where that is recorded (`build`): the dictionary imported again —
    /// another edition in its place, as large and of the same second — has its Chinese indexed again. (An index made
    /// before that was recorded: by the file's size and second, as before.)
    public static func signature(of index: DictionaryIndex) -> String {
        let made = index.meta["build"].map { $0.isEmpty ? [] : [$0] } ?? []
        return ([version, index.meta["format"] ?? "", index.meta["mdxSize"] ?? "", index.meta["mdxMTime"] ?? "", index.meta["profile"] ?? ""] + made)
            .joined(separator: "|")
    }

    /// The dictionary's index was put aside while it was read — the dictionary imported again (dropped in twice, or
    /// again before this was done) —: what was asked of it after that found nothing, and the index of its Chinese
    /// would have been cut short (and, made from the same file, kept so). Not kept: made again from the new one.
    public struct IndexPutAside: Error {}

    public struct Stats: Sendable {
        public let keys: Int
        public let terms: Int
        public let seconds: Double
    }

    /// Reads every entry once. A dictionary with no Chinese gets an empty index (it is not read again).
    public static func build(for d: MDictDictionary, into url: URL, progress: ((Double) -> Void)? = nil) throws -> Stats {
        let t0 = Date()
        var keys = d.index.visibleKeys().filter { !ChineseGloss.hasHan($0) }
        if let only = ProcessInfo.processInfo.environment["MOT_ZH_PREFIX"], !only.isEmpty { keys = keys.filter { Fold.key($0).hasPrefix(only) } }
        // Many keys only lead to another's entry ("libraries" → "library"): what they lead to is read once.
        var links = Set<String>()
        // What a list's row says beside a word: its first senses' Chinese, each with its part of speech ("n.f. 苹果；
        // 球形心叶；苹果形物体"), under the name its entry is listed by and the key it was read by ("actif, ive" and "actif").
        // Entry by entry (`from`: the entry's place), so that a word of several is said in their order.
        var lines: [String: [(from: String, parts: [(label: String?, text: String)])]] = [:]
        // A word's entries in the dictionary's order for it, its own key's: "heart" is its noun, then its verb —
        // whichever a key read first led to (one that leads to the verb alone: its row began "v. 非常喜欢；爱").
        var order: [String: [String]] = [:]
        // What entries say of the expressions they explain (`Gist.expressionDefinitions`), and what the keys of such
        // expressions read at their places: an expression no key of its own leads to — "Papier carbone" in "carbone" —
        // is listed under the entry's word, numbered after its own senses (`Gist.indexedDefinition`).
        var unkeyed: [(name: String, own: Int, n: Int, given: Set<String>, texts: [String])] = []
        var keyed: [String: (name: String, sense: Int, n: Int, rank: Int)] = [:]
        let larousse = d.index.meta["profile"] == LarousseFC.profile
        // (Larousse.) The own senses of each entry's word that its line does not say, by entry and by where they stand
        // in its page; and what the keys of expressions read in an entry, the same way: a sense that is both is the
        // expression's (below, once all is read — an expression's key may come before or after its word's). By where
        // they stand, not by what they say: two definitions of an entry may say the same Chinese ("marine": "Puissance
        // navale, marine militaire d'un État 海军", its own, and "Marine de guerre ou marine militaire,  … 海军").
        var beyond: [String: (name: String, sense: Int)] = [:]
        var named: [(place: String, name: String, text: String)] = []
        // (And all the own senses of those entries: what another of them says too is still the word's.)
        var senses: [String: [(at: Int, text: String)]] = [:]
        func terms(of key: String, seen: inout Set<String>) -> [(name: String, term: ChineseGloss.Term, of: Int, rank: Int)] {
            let entries = d.entries(for: key, accents: .exact).filter { $0.key == key }
            guard !entries.isEmpty else { return [] }
            var own: [String] = []
            var fresh = false
            for e in entries {
                if e.length <= 400, let text = try? d.mdx.recordText(offset: e.offset, length: e.length), text.hasPrefix("@@@LINK=") {
                    own.append(text)
                    if !links.contains(text) { fresh = true }
                } else {
                    fresh = true
                }
            }
            // (An expression's key of the Larousse leads by such a link to the whole entry of one of its words, which
            // explains it in a definition that begins with it — "Pomme d'Adam.  Saillie…" in pomme's —: read for that
            // definition, whatever has read the entry.)
            let led = larousse && key.contains(where: { $0 == " " || $0 == "'" || $0 == "\u{2019}" })
            guard fresh || led else { return [] }
            var out: [(String, ChineseGloss.Term, Int, Int)] = []
            let articles = d.articles(for: key, accents: .exact)
            // (Read whole: an expression's key leads by the same links to its place in the entry of one of its words —
            // "get religion" to religion's —, which the word's own key reads whole. Religion, after it, was not read at
            // all: 宗教 found no religion.)
            // An entry is listed under its own headword, with what it says of that word — not what it says of the
            // expressions it explains ("apple" is 苹果: 掌上明珠 is the apple of sb's eye). An expression explained
            // inside another word's entry — at a place of its own, or, in the Larousse, in a definition that begins
            // with it — is read there, and listed under what it is looked up by.
            let insides = articles.map { Gist.explainsInside($0, key) }
            // (Only a link to an entry: a page that lists entries opens those the key names — "some" its three, "-some"
            // the suffix's, by the same page. Some, read after it, was not read at all: 一些 found no some.)
            // (And only where the entry was read whole: of the Larousse's "Câble coaxial", which leads by the same link
            // as "coaxial" to its entry, one definition was. Coaxial, after it, was not read at all.)
            if !articles.isEmpty, !insides.contains(true), articles.allSatisfy({ $0.anchor == nil }) {
                links.formUnion(own.filter { !DictionaryIndexBuilder.isInternal(String($0.dropFirst(8)).trimmingCharacters(in: .whitespacesAndNewlines)) })
            }
            let spelt = Set(articles.filter { $0.anchor == nil }.map(\.headword))
            for (article, inside) in zip(articles, insides) {
                var a = article
                if !inside { a.anchor = nil }
                let place = "\(a.entry.offset)#" + (inside && a.anchor == nil ? "=" + Fold.key(key) : a.anchor ?? "")
                var name = inside ? key : a.headword
                if DictionaryIndexBuilder.isInternal(name) || ChineseGloss.hasHan(name) { name = key }
                if name == key, !inside { order[name, default: []].append(place) }
                guard seen.insert(place).inserted else { continue }
                let placed = Gist.placedDefinitionTexts(for: a, as: key, max: Gist.sensesIndexed)
                let labelled = placed.map { (text: $0.text, label: $0.label) }
                let found = ChineseGloss.terms(ofDefinitions: labelled.map(\.text))
                // How much the entry says (`n`: a common word's says more, and comes first) counts what it says of its
                // expressions too, as it did when those were listed under it ("mother" says more than "mama"). An
                // expression stands where its entry comes to it (`rank`), after the senses before it: as it stood
                // under its entry's word — what a Chinese word finds keeps its order, each named as it should be.
                var n = found.filter { !$0.aside }.count, before = 0
                if larousse, inside, a.anchor == nil {
                    named += placed.map { ("\(a.entry.offset)|\($0.at)", name, $0.text) }
                } else if larousse, !inside, labelled.count > 1 {
                    let said = LookupEngine.placesInLine(ofDefinitions: labelled)
                    for (i, l) in placed.enumerated() where !said.contains(i) && beyond["\(a.entry.offset)|\(l.at)"] == nil {
                        beyond["\(a.entry.offset)|\(l.at)"] = (name, i)
                        if senses["\(a.entry.offset)"] == nil { senses["\(a.entry.offset)"] = placed.map { ($0.at, $0.text) } }
                    }
                }
                if inside {
                    before = Gist.definitionsBefore(a, as: key)
                    for (i, l) in labelled.enumerated() where keyed[l.text] == nil { keyed[l.text] = (name, i, n, before + i) }
                } else if case let more = Gist.expressionDefinitions(of: a, max: Gist.sensesIndexed, named: false), !more.isEmpty {
                    let given = Set(found.map(\.text))
                    n += ChineseGloss.terms(ofDefinitions: more.map(\.text)).filter { !$0.aside && !given.contains($0.text) }.count
                    unkeyed.append((name, labelled.count, n, given, more.map(\.text)))
                }
                out += found.map { (name, $0, n, before + $0.sense) }
                // (Of definitions that are all sentences — a saying's, an interjection's —, the first two as they are.)
                var said = LookupEngine.line(ofDefinitions: labelled)
                // (An entry that says nothing of its own word: the first expression with it, said so — "amok": "run amok
                // 发狂".)
                if labelled.isEmpty, !inside, let line = LookupEngine.expressionLine(of: a) { said = [(label: nil, text: line)] }
                // (Not under an expression's key that leads to the entry of one of its words, where it is explained:
                // "Pomme d'Adam" is no apple. "garden cities" is garden city's. Nor under words apart that lead to the
                // word their letters make: "go on" is not goon, a thug — B02.)
                // Nor under a key that has an entry of its own, spelt as it is: this one is another word's, with other
                // capitals (china's, read by "China").
                for n in Set([name, key]) where !said.isEmpty && !ChineseGloss.hasHan(n)
                    && !(n == key && LookupEngine.notOwnEntry(key, name)) && !(n == key && name != key && spelt.contains(key)) {
                    lines[n, default: []].append((place, said))
                }
            }
            return out
        }
        // A look at some three hundred entries first: a dictionary without Chinese is not read through.
        var some = false
        var sampled = Set<String>()
        for i in stride(from: 0, to: keys.count, by: max(1, keys.count / 300)) where !(autoreleasepool { terms(of: keys[i], seen: &sampled) }).isEmpty { some = true; break }
        links = []
        lines = [:]
        order = [:]
        unkeyed = []
        keyed = [:]
        beyond = [:]
        named = []
        senses = [:]
        // None among them: the dictionary may still have a little (a few entries with a translation, none of them
        // among the three hundred). Its text is looked through for Chinese characters — quick beside reading every
        // entry — and the entries that have some are the ones read.
        if !some {
            keys = keys.filter { key in
                autoreleasepool {
                    d.entries(for: key, accents: .exact).contains { e in
                        e.key == key && ((try? d.mdx.recordData(offset: e.offset, length: e.length)).map { hasHan($0, encoding: d.mdx.encoding) } ?? false)
                    }
                }
            }
            some = !keys.isEmpty
        }

        let fm = FileManager.default
        let tmp = url.appendingPathExtension("building")
        try? fm.removeItem(at: tmp)
        // (A build that fails, or is given up — its dictionary removed —, leaves nothing.)
        defer { try? fm.removeItem(at: tmp); try? fm.removeItem(atPath: tmp.path + "-journal") }
        var count = 0, listed = 0
        do {
            let db = try SQLiteDB(path: tmp.path, readOnly: false)
            try db.exec("""
                PRAGMA journal_mode=OFF; PRAGMA synchronous=OFF;
                CREATE TABLE meta(k TEXT PRIMARY KEY, v TEXT);
                CREATE TABLE zh(term TEXT NOT NULL, key TEXT NOT NULL, sense INTEGER NOT NULL, n INTEGER NOT NULL,
                                pos INTEGER NOT NULL, of INTEGER NOT NULL, rank INTEGER NOT NULL);
                CREATE TABLE gloss(key TEXT PRIMARY KEY, text TEXT NOT NULL);
                BEGIN;
                """)
            if some {
                let ins = try db.prepare("INSERT INTO zh(term, key, sense, n, pos, of, rank) VALUES(?1, ?2, ?3, ?4, ?5, ?6, ?7)")
                var seen = Set<String>()
                for (i, key) in keys.enumerated() {
                    if i % 2000 == 0 { progress?(Double(i) / Double(max(1, keys.count))) }
                    let found = autoreleasepool { terms(of: key, seen: &seen) }
                    if !found.isEmpty { listed += 1 }
                    for (name, t, n, rank) in found {
                        ins.reset(); ins.bind(1, t.text); ins.bind(2, name); ins.bind(3, t.sense); ins.bind(4, n)
                        ins.bind(5, t.place); ins.bind(6, t.pieces); ins.bind(7, rank)
                        try ins.step()
                        count += 1
                    }
                }
                // The expressions that no key of their own read, under their entry's word: each numbered by its place
                // among all the entry says of expressions, after the entry's own senses. (A term the word's own senses
                // give, or an earlier one of these, counts there.) What a key read is that key's, in whichever entry: the
                // idiom of "apple" and "tree" that one of them explains under its key is not listed under the other — the
                // key stands there too, where that entry comes to it sooner than the key's own ("never mind", which
                // mind's entry explains far down, is the second thing never's says: 没关系 finds it there, as it found
                // "never"). (Told by what is said: of two expressions explained in the same words, the one with a key.)
                for e in unkeyed {
                    for t in ChineseGloss.terms(ofDefinitions: e.texts.map { keyed[$0] != nil ? "" : $0 }) where !e.given.contains(t.text) {
                        ins.reset(); ins.bind(1, t.text); ins.bind(2, e.name); ins.bind(3, e.own + t.sense); ins.bind(4, max(e.n, 1))
                        ins.bind(5, t.place); ins.bind(6, t.pieces); ins.bind(7, e.own + t.sense)
                        try ins.step()
                        count += 1
                    }
                    for (j, text) in e.texts.enumerated() {
                        guard let k = keyed[text], e.own + j < k.rank else { continue }
                        for t in ChineseGloss.terms(ofDefinitions: [text]) {
                            ins.reset(); ins.bind(1, t.text); ins.bind(2, k.name); ins.bind(3, k.sense); ins.bind(4, max(k.n, 1))
                            ins.bind(5, t.place); ins.bind(6, t.pieces); ins.bind(7, e.own + j)
                            try ins.step()
                        }
                    }
                }
                // An own sense of a word that the key of an expression names: the expression's. (Larousse: where the
                // expression stands after labels or its word's origin, the plain reading of the entry sees none and
                // counts the definition among the word's own — "SPORTS. 〔体〕Carton jaune,  au football…", the fifth thing
                // "carton" says: 黄牌 found "carton", and then "Carton jaune".) The word is no longer listed for it,
                // unless its own line says it: "ambre" is 琥珀, by "(ar. al-'anbar). Ambre jaune,  résine fossile…".
                if !named.isEmpty, !beyond.isEmpty {
                    try db.exec("CREATE INDEX zh_term ON zh(term);")
                    let rows = try db.prepare("SELECT count(*) FROM zh")
                    let before = try rows.step() ? rows.int(0) : 0
                    let drop = try db.prepare("DELETE FROM zh WHERE term = ?1 AND key = ?2 AND sense = ?3")
                    let taken = Set(named.map(\.place))
                    for e in named {
                        guard let own = beyond[e.place], own.name != e.name else { continue }
                        // (What another of the word's own senses says too — one that no expression's key names — is
                        // still the word's: "arrêter" is 停止, by more than "Arrêter de (+ inf. ),  cesser de".)
                        let entry = String(e.place.prefix { $0 != "|" })
                        let others = (senses[entry] ?? []).filter { !taken.contains("\(entry)|\($0.at)") }.map(\.text)
                        let kept = Set(ChineseGloss.terms(ofDefinitions: others).map(\.text))
                        for t in ChineseGloss.terms(ofDefinitions: [e.text]) where !kept.contains(t.text) {
                            drop.reset(); drop.bind(1, t.text); drop.bind(2, own.name); drop.bind(3, own.sense); try drop.step()
                        }
                    }
                    rows.reset()
                    if try rows.step() { count -= before - rows.int(0) }
                }
            }
            let line = try db.prepare("INSERT OR IGNORE INTO gloss(key, text) VALUES(?1, ?2)")
            // A word's line is filed under its spelling with plain apostrophes and hyphens, what a row asks for it by
            // ("Adam’s apple" had none for "Adam's apple"); of two spelt alike but for those, the one written so.
            func plain(_ k: String) -> Bool { Fold.punctuation(k) == k }
            for (k, entries) in lines.sorted(by: { plain($0.key) != plain($1.key) ? plain($0.key) : $0.key < $1.key }) {
                var entries = entries
                if entries.count > 1, let o = order[k] {
                    let rank = Dictionary(o.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
                    entries = entries.enumerated().sorted {
                        let a = rank[$0.element.from] ?? Int.max, b = rank[$1.element.from] ?? Int.max
                        return a != b ? a < b : $0.offset < $1.offset
                    }.map(\.element)
                }
                var parts: [(label: String?, text: String)] = []
                for e in entries { for l in e.parts where parts.count < 3 && !parts.contains(where: { $0.text == l.text }) { parts.append(l) } }
                line.reset(); line.bind(1, Fold.punctuation(k)); line.bind(2, PartOfSpeech.line(parts)); try line.step()
            }
            let meta = try db.prepare("INSERT INTO meta(k, v) VALUES(?1, ?2)")
            for (k, v) in [("signature", signature(of: d.index)), ("terms", String(count)), ("keys", String(listed))] {
                meta.reset(); meta.bind(1, k); meta.bind(2, v); try meta.step()
            }
            try db.exec("COMMIT; CREATE INDEX IF NOT EXISTS zh_term ON zh(term); ANALYZE;")
        }
        guard !d.index.wasPutAside else { throw IndexPutAside() }
        progress?(1.0)
        try? fm.removeItem(at: url)
        try fm.moveItem(at: tmp, to: url)
        return Stats(keys: listed, terms: count, seconds: Date().timeIntervalSince(t0))
    }

    /// Whether a record's bytes hold a Chinese character (U+3400–U+9FFF), without making a string of them.
    static func hasHan(_ bytes: [UInt8], encoding: TextEncoding) -> Bool {
        switch encoding {
        case .utf8:
            var i = 0
            let n = bytes.count
            while i + 2 < n {
                let b = bytes[i]
                if b >= 0xE3, b <= 0xE9, bytes[i + 1] & 0xC0 == 0x80, bytes[i + 2] & 0xC0 == 0x80 {
                    let v = (UInt32(b & 0x0F) << 12) | (UInt32(bytes[i + 1] & 0x3F) << 6) | UInt32(bytes[i + 2] & 0x3F)
                    if v >= 0x3400, v <= 0x9FFF { return true }
                    i += 3
                } else { i += 1 }
            }
            return false
        case .utf16le:
            var i = 0
            while i + 1 < bytes.count {
                let v = UInt32(bytes[i]) | (UInt32(bytes[i + 1]) << 8)
                if v >= 0x3400, v <= 0x9FFF { return true }
                i += 2
            }
            return false
        default:
            return bytes.withUnsafeBytes { ChineseGloss.hasHan(encoding.decode($0)) }
        }
    }
}

/// Query side. Thread-safe via a lock.
public final class ChineseIndex: @unchecked Sendable {
    public struct Hit: Equatable, Sendable {
        public let key: String
        public let term: String
        public let sense: Int
        /// The term is the word asked for (or the word with 的 or 地 after it: "重要" finds "重要的"), not only a longer
        /// one that holds it.
        public let exact: Bool
        /// Its entry gives the word as a name for its own: one of the few a definition gives, or what a longer account
        /// begins with — not something that account goes on to speak of ("法国" in the entry of "G7").
        public let direct: Bool
        /// The word asked for is the name of a thing (`namesAThing`), and the entry gives it with 的 or 地 after it: a
        /// word for what is of the thing — "dairy": 牛奶的, "lunar": 月亮的 —, not the thing's own ("milk", "moon").
        public let attribute: Bool
        /// Where its entry comes to the definition that gives the word: after how many others (an expression explained in
        /// another word's entry, where that entry comes to it) — and how many other words that definition gives before it.
        public let rank: Int
        public let after: Int
        /// Of a dictionary of Chinese words, which of the word's own entries it is of: 0, what the word mostly is ("打" dǎ,
        /// to beat), then the others written so (dá, a dozen).
        public let reading: Int

        public init(key: String, term: String, sense: Int, exact: Bool, direct: Bool? = nil, attribute: Bool = false,
                    rank: Int? = nil, after: Int = 0, reading: Int = 0) {
            self.key = key; self.term = term; self.sense = sense; self.exact = exact; self.direct = direct ?? exact
            self.attribute = attribute; self.rank = rank ?? sense; self.after = after; self.reading = reading
        }
    }

    private let db: SQLiteDB
    private let lock = NSLock()
    private let qExact: SQLiteStatement
    private let qHolds: SQLiteStatement
    private let qLine: SQLiteStatement?
    public let signature: String
    public let terms: Int
    /// Made with what a list's row says beside each word (`line(of:)`); an index made before that was kept is not.
    public var hasLines: Bool { qLine != nil }
    /// Which file it reads (made again, another is put in its place).
    let file: Int?

    public init(url: URL) throws {
        db = try SQLiteDB(path: url.path, readOnly: true)
        // The word itself (put in order in `find`), then the longer words that hold it: the shortest first.
        // (An index made before entries' expressions had a place of their own: each stands at its definition's.)
        let rank = (try? db.prepare("SELECT rank FROM zh LIMIT 0")) != nil ? "rank" : "sense"
        qExact = try db.prepare("SELECT key, term, sense, n, pos, of, \(rank) FROM zh WHERE term IN (?1, ?2, ?3) ORDER BY (pos > 0 AND of >= \(Self.account)), \(rank), n DESC LIMIT 400")
        qHolds = try db.prepare("SELECT key, term, sense FROM zh WHERE term LIKE ?1 ESCAPE '\\' AND term NOT IN (?2, ?3, ?4) ORDER BY length(term), \(rank), n DESC, instr(key, ' ') > 0, length(key), key LIMIT ?5")
        let m = try db.prepare("SELECT k, v FROM meta")
        var meta: [String: String] = [:]
        while try m.step() { meta[m.text(0)] = m.text(1) }
        signature = meta["signature"] ?? ""
        terms = Int(meta["terms"] ?? "") ?? 0
        let t = try db.prepare("SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'gloss'")
        qLine = try t.step() ? try db.prepare("SELECT text FROM gloss WHERE key = ?1") : nil
        file = Self.file(url)
    }

    static func file(_ url: URL) -> Int? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.systemFileNumber] as? Int
    }

    /// What a list's row says beside the word: its first senses' Chinese ("pomme": 苹果；球形心叶；苹果形物体). nil: the
    /// dictionary gives none — or the index was made before this was kept.
    public func line(of key: String) -> String? {
        guard let qLine else { return nil }
        lock.lock(); defer { lock.unlock() }
        qLine.reset(); qLine.bind(1, key)
        return (try? qLine.step()) == true ? qLine.text(0) : nil
    }

    /// A definition with this many pieces of Chinese is an account of the word, not a list of names for it (of the
    /// definitions of a learner's dictionary, one in a hundred: its notes on names and places).
    static let account = 5

    /// The word as an entry may give it: itself, and with 的 or 地 after it (an adjective's or an adverb's translation:
    /// "重要" is what is typed for "important", given as "重要的") — or, typed with one, without it.
    static func forms(of word: String) -> [String] {
        if let last = word.last, "的地".contains(last) { return word.count > 2 ? [word, String(word.dropLast())] : [word] }
        return [word, word + "的", word + "地"]
    }

    /// The word typed is the name of a thing — 月亮, 热量, 积分 —, as the system's tagger reads Chinese: what an entry gives
    /// for it with 的 after it is a word for what is of the thing ("lunar": 月亮的), which does not come before all the
    /// entries that give the thing's own name ("moon": 月亮), whichever of their definitions does. (Lunar came first, from
    /// a first definition, before the moon's second: the review of 3785dec, C06.) After the first, the order is the
    /// definitions': "电" is electricity, then electric, before hydro's second definition. Not a word of what a thing is
    /// like — 重要, 美丽 —, whose entries give it with 的 for the adjective they are ("important": 重要的).
    static func namesAThing(_ word: String) -> Bool {
        guard let last = word.last, !"的地".contains(last), word.count <= 12 else { return false }
        thingsLock.lock()
        if let known = things[word] { thingsLock.unlock(); return known }
        thingsLock.unlock()
        let tagger = NLTagger(tagSchemes: [.lexicalClass])
        tagger.string = word
        tagger.setLanguage(.simplifiedChinese, range: word.startIndex..<word.endIndex)
        var nouns = 0, others = 0
        tagger.enumerateTags(in: word.startIndex..<word.endIndex, unit: .word, scheme: .lexicalClass,
                             options: [.omitWhitespace, .omitPunctuation]) { tag, _ in
            if tag == .noun { nouns += 1 } else { others += 1 }
            return others == 0
        }
        let thing = nouns > 0 && others == 0
        thingsLock.lock()
        if things.count > 500 { things.removeAll() }
        things[word] = thing
        thingsLock.unlock()
        return thing
    }
    private static var things: [String: Bool] = [:]
    private static let thingsLock = NSLock()

    /// An entry's first definitions, those a row of a list shows: one that gives a thing's name among them says it early.
    static let early = 3

    /// One word in small letters: no expression, name, abbreviation or part of a word ("-ic", "Romano-").
    static func plainWord(_ key: String) -> Bool {
        guard key.count >= 3, let first = key.first, let last = key.last, first.isLetter, first.isLowercase, last.isLetter else { return false }
        return key.allSatisfy { $0.isLetter || $0 == "-" }
    }

    /// How many of the words an entry says count for it: a long entry is a common word's, a longer one no more so.
    static let counted = 30

    /// Two words of one family, as an adjective and its noun are: they begin alike — by four letters at least and two
    /// thirds of the shorter ("forestier", "forêt"; "dramatique", "drame"; not "international", "interest"), or by all
    /// of it ("ionic", "ion"). Accents apart.
    static func akin(_ a: String, _ b: String) -> Bool {
        func letters(_ s: String) -> [Character] {
            Array(s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased().filter(\.isLetter))
        }
        let x = letters(a), y = letters(b)
        let short = min(x.count, y.count)
        guard short >= 3, x != y else { return false }
        let common = zip(x, y).prefix(while: { $0 == $1 }).count
        return common == short || (common >= 4 && common * 3 >= short * 2)
    }

    /// The entries that give the word, the best first — then, `direct` no longer, those that only speak of it, and
    /// those that give a longer word that holds it.
    ///
    /// Among those that give it: the ones that give it in their first definition before those that give it in a later
    /// one — an expression explained in another word's entry where that entry comes to it, after the senses before it
    /// (`rank`). In the same definition, the entry that says more first (a common word's is the longer one), a word
    /// given first in its definition before one given after others, and before all a definition that is the word
    /// alone ("France": 法国 — not "Franco-": 法国的；法国人的；…).
    ///
    /// Those that give a longer word are looked for through the whole index, some milliseconds of work: only where the
    /// others are fewer than `near` (`limit`, if not said), and up to so many finds.
    public func find(_ word: String, limit: Int, near: Int? = nil) -> [Hit] {
        guard terms > 0, !word.isEmpty else { return [] }
        lock.lock(); defer { lock.unlock() }
        let forms = Self.forms(of: word)
        let thing = Self.namesAThing(word)
        struct Found { let hit: Hit; let tier: Int; let rank: Int; let score: Double; let says: Int; let of: Int; var names = false }
        var found: [Found] = []
        qExact.reset()
        for i in 0..<3 { qExact.bind(Int32(i + 1), i < forms.count ? forms[i] : forms[0]) }
        while (try? qExact.step()) == true {
            let key = qExact.text(0), term = qExact.text(1), sense = qExact.int(2), n = qExact.int(3), pos = qExact.int(4), of = qExact.int(5)
            let rank = qExact.int(6)
            // (What an account begins with is the word's name — "七国集团" for "G7" —, after the names definitions give.)
            let tier = of >= Self.account ? (pos == 0 ? 1 : 2) : 0
            let score = Double(min(n, Self.counted)) / (1 + 0.5 * Double(pos)) * (of == 1 ? 3 : 1) * (term == word ? 1 : 0.6)
            found.append(Found(hit: Hit(key: key, term: term, sense: sense, exact: true, direct: tier < 2, attribute: thing && term != word,
                                        rank: rank, after: pos),
                               tier: tier, rank: rank, score: score, says: n, of: of,
                               names: term == word && pos == 0 && of <= 2 && n >= 2 && !(key.first?.isUppercase ?? true)))
        }
        found.sort { a, b in
            if a.tier != b.tier { return a.tier < b.tier }
            if a.rank != b.rank { return a.rank < b.rank }
            if a.score != b.score { return a.score > b.score }
            // (What an entry says counts up to thirty words. Two that say as much or more are not told apart by the
            // shorter word — "for", thirty, came before "give", ninety, for 给 —: the one whose definition gives fewer
            // words with it comes first ("give": 给；交给 — "for": 给，对，供; "earth": 世界；地球 before "world":
            // 世界；地球；天下 as it did), then the one that says more.)
            if min(a.says, b.says) >= Self.counted {
                if a.of != b.of { return a.of < b.of }
                if a.says != b.says { return a.says > b.says }
            }
            let pa = a.hit.key.contains(" "), pb = b.hit.key.contains(" ")
            if pa != pb { return !pa }
            return a.hit.key.count != b.hit.key.count ? a.hit.key.count < b.hit.key.count : a.hit.key < b.hit.key
        }
        // A word that gives the thing's name with 的 after it in one definition and the name itself in another —
        // "automobile": 汽车的, then 汽车; "politique": 政治的, 政治 — is its name too, not only a word of the thing: it
        // stands where it stood, and its row says the definition that gives the name.
        var naming: [String: Hit] = [:]
        if thing { for f in found where f.hit.term == word && f.tier < 2 && naming[f.hit.key] == nil { naming[f.hit.key] = f.hit } }
        // The name of a thing typed: an entry whose definition is that name (and another at most) comes first — see
        // `namesAThing`. Not one that gives no other Chinese, an expression's ("au naturel": 自然), nor a name's or an
        // abbreviation's, with its capital ("Internationale": 国际, "VHS": 系统): the plain word's.
        //
        // Or, where none is so plainly its name, the noun of a word of the thing: an entry that gives the name itself and
        // is of one family with a word found by 的 — "forêt" (林, 森林) with "forestier" (森林的), "scandale"
        // with "scandaleux", "pedagogy" with "pedagogic", "finance" with "financial". (The adjective came first from a
        // definition that is 的 alone, or of fewer words.) The noun of the first word, wherever its entry comes to the
        // name ("génie", 天才 in its fourth definition, before "génial"); of another of those words, which may be of the
        // thing in passing itself, only one that gives the name among its first definitions — "instinct" (本能, 天性)
        // comes before "involontaire" for "instinctivement", "parler" (雄辩 in its fifth) not before "éloquent" for
        // "parlant". Not a word of another family, which may give the name only in passing — "outre-Rhin" (莱茵河彼岸；
        // 德国) stays after "allemand" —, nor an expression's or a name's.
        //
        // Before such a noun, another word of the thing that is its name too, wherever its entry comes to the name:
        // "idéal" (理想的 in its third definition, 理想 in its fourth) is the word for 理想 after "rêvé", not "idéalité"
        // (理想性, 理想) that is made from it. And a first word that is the name too gives way only to the noun of a word
        // that stands with it, of the thing in the same place of its entry: "scalaire" (数量的, and 数量) to "quantité"
        // for "quantitatif" (量的, 数量的) — "light" (浅色的, and 浅色) not to "fairness" (（头发的）浅色) for "fair",
        // which is 浅色的 in its third definition.
        if let first = found.first, first.hit.term != word, thing {
            if let own = found.firstIndex(where: { $0.names && $0.tier == first.tier }) {
                found.insert(found.remove(at: own), at: 0)
            } else {
                func names(_ f: Found) -> Bool { f.hit.term == word && f.tier < 2 && Self.plainWord(f.hit.key) }
                let named = naming[first.hit.key] != nil
                let noun = found.indices.first { names(found[$0]) && Self.akin(first.hit.key, found[$0].hit.key) }
                    ?? found.indices.first { i in
                        let f = found[i]
                        return names(f) && f.hit.key != first.hit.key && found.contains { $0.hit.term != word && $0.hit.key == f.hit.key }
                    }
                    ?? found.indices.first { i in
                        let f = found[i]
                        return names(f) && f.hit.sense < Self.early
                            && found.contains { $0.hit.term != word && (!named || $0.rank == first.rank) && Self.akin($0.hit.key, f.hit.key) }
                    }
                if let noun { found.insert(found.remove(at: noun), at: 0) }
            }
        }
        var out: [Hit] = []
        var seen = Set<String>()
        for f in found where out.count < limit && seen.insert(f.hit.key).inserted { out.append(f.hit.attribute ? naming[f.hit.key] ?? f.hit : f.hit) }
        let near = min(near ?? limit, limit)
        guard out.count < near else { return out }
        let escaped = word.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "%", with: "\\%").replacingOccurrences(of: "_", with: "\\_")
        qHolds.reset(); qHolds.bind(1, "%" + escaped + "%")
        for i in 0..<3 { qHolds.bind(Int32(i + 2), i < forms.count ? forms[i] : forms[0]) }
        qHolds.bind(5, near - out.count)
        while (try? qHolds.step()) == true { out.append(Hit(key: qHolds.text(0), term: qHolds.text(1), sense: qHolds.int(2), exact: false)) }
        return out
    }
}
