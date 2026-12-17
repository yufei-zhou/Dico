import Foundation

/// Turns a converter's output (see scripts/convert) into a dictionary in Mot's own format.
///
/// Converter output:  meta(k, v) · entry(id, headword, html, ipa, audio) · key(entry, key) · form(form, lemma, tags)
/// Mot's format:      meta · entries(norm, key, off = body id, len, vis) · res (empty) · body · forms(norm, …)
public enum NativeDictionaryBuilder {
    public struct Result: Sendable {
        public let meta: [String: String]
        public let entries: Int
        public let forms: Int
    }

    public static func build(from source: URL, into dbURL: URL, progress: ((Double) -> Void)? = nil) throws -> Result {
        let src = try SQLiteDB(path: source.path, readOnly: true)
        var meta: [String: String] = [:]
        let m = try src.prepare("SELECT k, v FROM meta")
        while try m.step() { meta[m.text(0)] = m.text(1) }
        let total = max(1, try count(src, "entry"))
        // Chinese text from zh.wiktionary mixes Traditional and Simplified.
        let simplify = meta["hans"] == "1"
        let hans = StringTransform("Hant-Hans")

        let fm = FileManager.default
        try fm.createDirectory(at: dbURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let tmp = dbURL.appendingPathExtension("building")
        try? fm.removeItem(at: tmp)
        var entries = 0, forms = 0
        do {
            let db = try SQLiteDB(path: tmp.path, readOnly: false)
            try db.exec("""
                PRAGMA journal_mode=OFF; PRAGMA synchronous=OFF; PRAGMA page_size=8192;
                CREATE TABLE meta(k TEXT PRIMARY KEY, v TEXT);
                CREATE TABLE entries(norm TEXT NOT NULL, key TEXT NOT NULL, off INTEGER NOT NULL, len INTEGER NOT NULL, vis INTEGER NOT NULL);
                CREATE TABLE res(file INTEGER NOT NULL, path TEXT NOT NULL, off INTEGER NOT NULL, len INTEGER NOT NULL);
                CREATE TABLE body(id INTEGER PRIMARY KEY, headword TEXT NOT NULL, html TEXT NOT NULL, ipa TEXT, audio TEXT);
                CREATE TABLE forms(norm TEXT NOT NULL, form TEXT NOT NULL, lemma TEXT NOT NULL, tags TEXT NOT NULL);
                BEGIN;
                """)
            let insEntry = try db.prepare("INSERT INTO entries(norm, key, off, len, vis) VALUES(?1, ?2, ?3, 0, ?4)")
            let insBody = try db.prepare("INSERT INTO body(id, headword, html, ipa, audio) VALUES(?1, ?2, ?3, ?4, ?5)")
            let q = try src.prepare("SELECT id, headword, html, ipa, audio FROM entry")
            while try q.step() {
                let id = q.int(0), headword = q.text(1)
                var html = q.text(2)
                if simplify { html = html.applyingTransform(hans, reverse: false) ?? html }
                insBody.reset()
                insBody.bind(1, id); insBody.bind(2, headword); insBody.bind(3, html)
                insBody.bind(4, q.optionalText(3)); insBody.bind(5, q.optionalText(4))
                try insBody.step()
                insEntry.reset()
                insEntry.bind(1, Fold.key(headword)); insEntry.bind(2, headword); insEntry.bind(3, id); insEntry.bind(4, 1)
                try insEntry.step()
                entries += 1
                if entries % 20000 == 0 { progress?(0.8 * Double(entries) / Double(total)) }
            }
            let k = try src.prepare("SELECT entry, key FROM key")
            while try k.step() {
                let key = k.text(1)
                guard !key.isEmpty else { continue }
                insEntry.reset()
                insEntry.bind(1, Fold.key(key)); insEntry.bind(2, key); insEntry.bind(3, k.int(0)); insEntry.bind(4, 0)
                try insEntry.step()
            }
            progress?(0.85)
            let insForm = try db.prepare("INSERT INTO forms(norm, form, lemma, tags) VALUES(?1, ?2, ?3, ?4)")
            let f = try src.prepare("SELECT form, lemma, tags FROM form")
            while try f.step() {
                let form = f.text(0), lemma = f.text(1)
                guard !form.isEmpty, !lemma.isEmpty, form != lemma else { continue }
                insForm.reset()
                insForm.bind(1, Fold.key(form)); insForm.bind(2, form); insForm.bind(3, lemma); insForm.bind(4, f.text(2))
                try insForm.step()
                forms += 1
            }
            meta["format"] = DictionaryIndexBuilder.formatVersion
            meta["kind"] = "native"
            meta["entries"] = String(entries)
            let insMeta = try db.prepare("INSERT INTO meta(k, v) VALUES(?1, ?2)")
            for (key, value) in meta { insMeta.reset(); insMeta.bind(1, key); insMeta.bind(2, value); try insMeta.step() }
            try db.exec("""
                COMMIT;
                CREATE INDEX entries_norm ON entries(norm);
                CREATE INDEX res_path ON res(path);
                CREATE INDEX forms_norm ON forms(norm);
                """)
        }
        try? fm.removeItem(at: dbURL)
        try fm.moveItem(at: tmp, to: dbURL)
        progress?(1)
        return Result(meta: meta, entries: entries, forms: forms)
    }

    private static func count(_ db: SQLiteDB, _ table: String) throws -> Int {
        let q = try db.prepare("SELECT COUNT(*) FROM \(table)")
        return try q.step() ? q.int(0) : 0
    }
}

/// A dictionary in Mot's own format: structured entries with IPA, recordings and an
/// inflected-form table.
public final class NativeDictionary: MotDictionary, @unchecked Sendable {
    public override var kind: Kind { .native }
    public let index: DictionaryIndex
    private let db: SQLiteDB
    private let qBody: SQLiteStatement
    private let qForms: SQLiteStatement
    private let lock = NSLock()
    private let phrases: Bool
    public override var trustsPhrases: Bool { phrases }
    public override var explainsInChinese: Bool? { target.map { $0.hasPrefix("zh") } }
    /// Language of the definitions ("zh", "en").
    public let target: String?

    public init(id: String, title: String?, shortTitle: String?, indexURL: URL) throws {
        index = try DictionaryIndex(url: indexURL)
        db = try SQLiteDB(path: indexURL.path, readOnly: true)
        qBody = try db.prepare("SELECT headword, html, ipa, audio FROM body WHERE id = ?1")
        qForms = try db.prepare("SELECT form, lemma, tags FROM forms WHERE norm = ?1")
        phrases = index.meta["phrases"] != "0"
        target = index.meta["target"]
        super.init(id: id, title: title ?? index.meta["title"] ?? id, shortTitle: shortTitle ?? index.meta["short"],
                   languages: (index.meta["langs"] ?? "").split(separator: ",").map(String.init))
    }

    public override func entries(for word: String, accents: AccentMatch = .typed) -> [IndexEntry] {
        let w = Fold.punctuation(word).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !w.isEmpty else { return [] }
        let chosen = Self.choose(index.entries(folded: Fold.key(w)), word: w, accents: accents) { $0.key }
        return chosen.sorted { a, b in
            let ea = Fold.punctuation(a.key) == w, eb = Fold.punctuation(b.key) == w
            if ea != eb { return ea }
            return a.offset < b.offset
        }
    }

    public override func contains(_ word: String) -> Bool {
        index.contains(folded: Fold.key(Fold.punctuation(word)))
    }

    public override func article(for entry: IndexEntry, depth: Int = 0) -> Article? {
        lock.lock(); defer { lock.unlock() }
        qBody.reset(); qBody.bind(1, entry.offset)
        guard (try? qBody.step()) == true else { return nil }
        return Article(headword: qBody.text(0), entry: entry, html: qBody.text(1), style: .native,
                       ipa: qBody.optionalText(2), audio: qBody.optionalText(3))
    }

    public override func keys(withPrefix prefix: String, limit: Int) -> [String] {
        index.keys(withPrefix: Fold.key(prefix), limit: limit)
    }

    /// Base forms recorded for exactly this spelling (case aside): "vécu" → vivre, never "vecu".
    public override func lemmas(for form: String) -> [Lemma] {
        let w = Fold.punctuation(form).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !w.isEmpty else { return [] }
        let lower = w.lowercased()
        lock.lock(); defer { lock.unlock() }
        qForms.reset(); qForms.bind(1, Fold.key(w))
        var out: [Lemma] = []
        while (try? qForms.step()) == true {
            guard Fold.punctuation(qForms.text(0)).lowercased() == lower else { continue }
            let l = Lemma(lemma: qForms.text(1), tags: qForms.text(2))
            if !out.contains(l) { out.append(l) }
        }
        return out
    }
}
