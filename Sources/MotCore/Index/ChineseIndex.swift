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
    public static let version = "9"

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
        var lines: [String: [(label: String?, text: String)]] = [:]
        func terms(of key: String, seen: inout Set<String>) -> [(name: String, term: ChineseGloss.Term, of: Int)] {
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
            guard fresh else { return [] }
            var out: [(String, ChineseGloss.Term, Int)] = []
            let articles = d.articles(for: key, accents: .exact)
            // (Read whole: an expression's key leads by the same links to its place in the entry of one of its words —
            // "get religion" to religion's —, which the word's own key reads whole. Religion, after it, was not read at
            // all: 宗教 found no religion.)
            if !articles.isEmpty, articles.allSatisfy({ $0.anchor == nil }) { links.formUnion(own) }
            let spelt = Set(articles.filter { $0.anchor == nil }.map(\.headword))
            for a in articles {
                guard seen.insert("\(a.entry.offset)#\(a.anchor ?? "")").inserted else { continue }
                // An entry is listed under its own headword; an expression explained inside another word's entry,
                // under what it is looked up by.
                var name = a.anchor != nil && Fold.key(a.headword) != Fold.key(key) ? key : a.headword
                if DictionaryIndexBuilder.isInternal(name) || ChineseGloss.hasHan(name) { name = key }
                let labelled = Gist.labelledDefinitionTexts(for: a, max: 30)
                let found = ChineseGloss.terms(ofDefinitions: labelled.map(\.text))
                out += found.map { (name, $0, found.count) }
                let said = labelled.prefix(8).map { (label: $0.label, text: LookupEngine.chineseGloss($0.text)) }.filter { !$0.text.isEmpty }
                // (Not under an expression's key that leads to the entry of one of its words, where it is explained:
                // "Pomme d'Adam" is no apple. "garden cities" is garden city's. Nor under words apart that lead to the
                // word their letters make: "go on" is not goon, a thug — B02.)
                // Nor under a key that has an entry of its own, spelt as it is: this one is another word's, with other
                // capitals (china's, read by "China").
                for n in Set([name, key]) where !said.isEmpty && !ChineseGloss.hasHan(n)
                    && !(n == key && LookupEngine.notOwnEntry(key, name)) && !(n == key && name != key && spelt.contains(key)) {
                    var have = lines[n, default: []]
                    for l in said where have.count < 3 && !have.contains(where: { $0.text == l.text }) { have.append(l) }
                    lines[n] = have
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
                                pos INTEGER NOT NULL, of INTEGER NOT NULL);
                CREATE TABLE gloss(key TEXT PRIMARY KEY, text TEXT NOT NULL);
                BEGIN;
                """)
            if some {
                let ins = try db.prepare("INSERT INTO zh(term, key, sense, n, pos, of) VALUES(?1, ?2, ?3, ?4, ?5, ?6)")
                var seen = Set<String>()
                for (i, key) in keys.enumerated() {
                    if i % 2000 == 0 { progress?(Double(i) / Double(max(1, keys.count))) }
                    let found = autoreleasepool { terms(of: key, seen: &seen) }
                    if !found.isEmpty { listed += 1 }
                    for (name, t, n) in found {
                        ins.reset(); ins.bind(1, t.text); ins.bind(2, name); ins.bind(3, t.sense); ins.bind(4, n)
                        ins.bind(5, t.place); ins.bind(6, t.pieces)
                        try ins.step()
                        count += 1
                    }
                }
            }
            let line = try db.prepare("INSERT OR IGNORE INTO gloss(key, text) VALUES(?1, ?2)")
            for (k, l) in lines {
                line.reset(); line.bind(1, k); line.bind(2, PartOfSpeech.line(l)); try line.step()
            }
            let meta = try db.prepare("INSERT INTO meta(k, v) VALUES(?1, ?2)")
            for (k, v) in [("signature", signature(of: d.index)), ("terms", String(count)), ("keys", String(listed))] {
                meta.reset(); meta.bind(1, k); meta.bind(2, v); try meta.step()
            }
            try db.exec("COMMIT; CREATE INDEX zh_term ON zh(term); ANALYZE;")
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

        public init(key: String, term: String, sense: Int, exact: Bool, direct: Bool? = nil) {
            self.key = key; self.term = term; self.sense = sense; self.exact = exact; self.direct = direct ?? exact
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
        qExact = try db.prepare("SELECT key, term, sense, n, pos, of FROM zh WHERE term IN (?1, ?2, ?3) ORDER BY (pos > 0 AND of >= \(Self.account)), sense, n DESC LIMIT 400")
        qHolds = try db.prepare("SELECT key, term, sense FROM zh WHERE term LIKE ?1 ESCAPE '\\' AND term NOT IN (?2, ?3, ?4) ORDER BY length(term), sense, n DESC, instr(key, ' ') > 0, length(key), key LIMIT ?5")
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

    /// The entries that give the word, the best first — then, `direct` no longer, those that only speak of it, and
    /// those that give a longer word that holds it.
    ///
    /// Among those that give it: the ones that give it in their first definition before those that give it in a later
    /// one. In the same definition, the entry that says more first (a common word's is the longer one), a word given
    /// first in its definition before one given after others, and before all a definition that is the word alone
    /// ("France": 法国 — not "Franco-": 法国的；法国人的；…).
    public func find(_ word: String, limit: Int) -> [Hit] {
        guard terms > 0, !word.isEmpty else { return [] }
        lock.lock(); defer { lock.unlock() }
        let forms = Self.forms(of: word)
        struct Found { let hit: Hit; let tier: Int; let score: Double; var names = false }
        var found: [Found] = []
        qExact.reset()
        for i in 0..<3 { qExact.bind(Int32(i + 1), i < forms.count ? forms[i] : forms[0]) }
        while (try? qExact.step()) == true {
            let key = qExact.text(0), term = qExact.text(1), sense = qExact.int(2), n = qExact.int(3), pos = qExact.int(4), of = qExact.int(5)
            // (What an account begins with is the word's name — "七国集团" for "G7" —, after the names definitions give.)
            let tier = of >= Self.account ? (pos == 0 ? 1 : 2) : 0
            let score = Double(min(n, 30)) / (1 + 0.5 * Double(pos)) * (of == 1 ? 3 : 1) * (term == word ? 1 : 0.6)
            found.append(Found(hit: Hit(key: key, term: term, sense: sense, exact: true, direct: tier < 2), tier: tier, score: score,
                               names: term == word && pos == 0 && of <= 2 && n >= 2 && !(key.first?.isUppercase ?? true)))
        }
        found.sort { a, b in
            if a.tier != b.tier { return a.tier < b.tier }
            if a.hit.sense != b.hit.sense { return a.hit.sense < b.hit.sense }
            if a.score != b.score { return a.score > b.score }
            let pa = a.hit.key.contains(" "), pb = b.hit.key.contains(" ")
            if pa != pb { return !pa }
            return a.hit.key.count != b.hit.key.count ? a.hit.key.count < b.hit.key.count : a.hit.key < b.hit.key
        }
        // The name of a thing typed: an entry whose definition is that name (and another at most) comes first — see
        // `namesAThing`. Not one that gives no other Chinese, an expression's ("au naturel": 自然), nor a name's or an
        // abbreviation's, with its capital ("Internationale": 国际, "VHS": 系统): the plain word's.
        if let first = found.first, first.hit.term != word, Self.namesAThing(word),
           let own = found.firstIndex(where: { $0.names && $0.tier == first.tier }) {
            found.insert(found.remove(at: own), at: 0)
        }
        var out: [Hit] = []
        var seen = Set<String>()
        for f in found where out.count < limit && seen.insert(f.hit.key).inserted { out.append(f.hit) }
        guard out.count < limit else { return out }
        let escaped = word.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "%", with: "\\%").replacingOccurrences(of: "_", with: "\\_")
        qHolds.reset(); qHolds.bind(1, "%" + escaped + "%")
        for i in 0..<3 { qHolds.bind(Int32(i + 2), i < forms.count ? forms[i] : forms[0]) }
        qHolds.bind(5, limit - out.count)
        while (try? qHolds.step()) == true { out.append(Hit(key: qHolds.text(0), term: qHolds.text(1), sense: qHolds.int(2), exact: false)) }
        return out
    }
}
