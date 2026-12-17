import Foundation
import NaturalLanguage
import CryptoKit

/// What a file holds, told without reading all of it: its size, and a digest of its beginning, its end and places
/// spread between them (all of a small file). Another edition saved in a file's place — as large, and written in the
/// same second or with the time of the first kept — is told from it by this.
public enum FilePrint {
    public static func of(_ url: URL) -> String? {
        guard let h = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? h.close() }
        guard let size = try? h.seekToEnd() else { return nil }
        var sha = SHA256()
        sha.update(data: Data(String(size).utf8))
        func part(_ at: UInt64, _ n: UInt64) {
            guard (try? h.seek(toOffset: at)) != nil, let d = try? h.read(upToCount: Int(n)) else { return }
            sha.update(data: d)
        }
        let edge: UInt64 = 256 * 1024, piece: UInt64 = 16 * 1024, pieces: UInt64 = 32
        if size <= 2 * edge + pieces * piece {
            part(0, size)
        } else {
            part(0, edge)
            let span = size - 2 * edge
            for i in 0..<pieces { part(edge + span * i / pieces, piece) }
            part(size - edge, edge)
        }
        return "\(size):" + sha.finalize().prefix(12).map { String(format: "%02x", $0) }.joined()
    }

    /// Which file is at that place and when it was last written, as the file system keeps them: its number on the
    /// disk, its size, the time it was written, and the time anything of it last changed — set by the system at any
    /// writing, the written time set back included —, to the nanosecond. Another file put in its place, or the file
    /// written again, has another: within the same second, or with its written time kept.
    public static func stamp(_ path: String) -> String? {
        var st = stat()
        guard stat(path, &st) == 0 else { return nil }
        return "\(st.st_ino):\(st.st_size):\(st.st_mtimespec.tv_sec).\(st.st_mtimespec.tv_nsec):\(st.st_ctimespec.tv_sec).\(st.st_ctimespec.tv_nsec)"
    }

    /// Whether `of` reads all of a file of that size (else its beginning, its end and pieces between).
    public static func readsAll(size: UInt64) -> Bool { size <= 2 * 256 * 1024 + 32 * 16 * 1024 }

    /// What all of a file holds: a digest of every byte of it (read through once).
    public static func whole(_ url: URL) -> String? {
        guard let h = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? h.close() }
        var sha = SHA256()
        var size = 0
        while let d = try? h.read(upToCount: 1 << 20), !d.isEmpty { sha.update(data: d); size += d.count }
        return "\(size):" + sha.finalize().prefix(16).map { String(format: "%02x", $0) }.joined()
    }
}

public struct IndexEntry: Hashable, Sendable {
    public let key: String
    public let offset: Int
    public let length: Int
}

public struct ResourceRef: Sendable {
    public let file: Int
    public let offset: Int
    public let length: Int
}

public struct IndexStats: Sendable {
    public let entries: Int
    public let resources: Int
    public let seconds: Double
    public let languages: [String]
}

/// Builds the per-dictionary SQLite index (keys → record offsets, resource paths → mdd offsets).
public enum DictionaryIndexBuilder {
    public static let formatVersion = "3"

    /// Record lengths derived from the sorted set of distinct record offsets.
    /// Where a file of sounds and pictures says its files are — their names, the places they begin, how much there is
    /// —: all an index takes of it.
    static func resourcesPrint(paths: [String], offsets: [Int], total: Int) -> String {
        var sha = SHA256()
        for (p, o) in zip(paths, offsets) { sha.update(data: Data("\(p)\u{0}\(o)\n".utf8)) }
        sha.update(data: Data(String(total).utf8))
        return "\(paths.count):" + sha.finalize().prefix(12).map { String(format: "%02x", $0) }.joined()
    }

    public static func resourcesPrint(ofMDD url: URL) -> String? {
        guard let mdd = try? MDictFile(url: url) else { return nil }
        var paths: [String] = [], offs: [Int] = []
        guard (try? mdd.enumerateKeys({ k, o in paths.append(k); offs.append(o) })) != nil else { return nil }
        return resourcesPrint(paths: paths, offsets: offs, total: mdd.totalRecordSize)
    }

    static func lengths(for offsets: [Int], total: Int) -> [Int: Int] {
        let sorted = Array(Set(offsets)).sorted()
        var result: [Int: Int] = [:]
        result.reserveCapacity(sorted.count)
        for (i, o) in sorted.enumerated() {
            let end = i + 1 < sorted.count ? sorted[i + 1] : total
            result[o] = max(0, end - o)
        }
        return result
    }

    public static func build(mdx: URL, mdds: [URL], into dbURL: URL,
                             progress: ((Double) -> Void)? = nil) throws -> IndexStats {
        let t0 = Date()
        let file = try MDictFile(url: mdx)
        var keys: [String] = []
        var offsets: [Int] = []
        keys.reserveCapacity(file.entryCount)
        offsets.reserveCapacity(file.entryCount)
        let total = max(1, file.entryCount)
        try file.enumerateKeys { k, o in
            keys.append(k); offsets.append(o)
            if keys.count % 20000 == 0 { progress?(0.6 * Double(keys.count) / Double(total)) }
        }
        let lengthByOffset = lengths(for: offsets, total: file.totalRecordSize)

        let fm = FileManager.default
        try fm.createDirectory(at: dbURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let tmp = dbURL.appendingPathExtension("building")
        try? fm.removeItem(at: tmp)
        // (A build that fails leaves nothing: a whole dictionary's index stayed in the folder, for no dictionary.)
        defer { try? fm.removeItem(at: tmp); try? fm.removeItem(atPath: tmp.path + "-journal") }
        var resourceCount = 0
        var languages: [String] = []
        do {
        let db = try SQLiteDB(path: tmp.path, readOnly: false)
        try db.exec("""
            PRAGMA journal_mode=OFF; PRAGMA synchronous=OFF; PRAGMA page_size=8192;
            CREATE TABLE meta(k TEXT PRIMARY KEY, v TEXT);
            CREATE TABLE entries(norm TEXT NOT NULL, key TEXT NOT NULL, off INTEGER NOT NULL, len INTEGER NOT NULL, vis INTEGER NOT NULL);
            CREATE TABLE res(file INTEGER NOT NULL, path TEXT NOT NULL, off INTEGER NOT NULL, len INTEGER NOT NULL);
            BEGIN;
            """)
        let ins = try db.prepare("INSERT INTO entries(norm, key, off, len, vis) VALUES(?1, ?2, ?3, ?4, ?5)")
        func insert(_ key: String, _ off: Int, _ len: Int, visible: Bool) throws {
            ins.reset()
            ins.bind(1, Fold.key(key)); ins.bind(2, key); ins.bind(3, off); ins.bind(4, len); ins.bind(5, visible ? 1 : 0)
            try ins.step()
        }
        let splitVariants = usesVariantHeadwords(keys)
        // The Larousse French-Chinese: its keys as `LarousseFC` reads them.
        let larousse = LarousseFC.recognizes(file, keys: keys, offsets: offsets, lengths: lengthByOffset)
        let plan = larousse ? LarousseFC.plan(file, keys: keys, offsets: offsets, lengths: lengthByOffset) : LarousseFC.Plan()
        for i in 0..<keys.count {
            if i % 20000 == 0 { progress?(0.6 + 0.25 * Double(i) / Double(total)) }
            guard !plan.skip.contains(i) else { continue }
            let len = lengthByOffset[offsets[i]] ?? 0
            if larousse {
                try insert(plan.spelling[i] ?? keys[i], offsets[i], len, visible: !plan.hide.contains(i))
                for e in plan.extra[i] ?? [] { try insert(e.word, offsets[i], len, visible: e.visible) }
                continue
            }
            let key = displayKey(keys[i])
            // "abattu, abattue" / "cheval, chevaux" / "œil, yeux": each form becomes a key of its own;
            // the combined key stays for exact lookups but is hidden from suggestions.
            if let parts = variantParts(key), splitVariants || isInflectionPair(parts[0], parts[1]) {
                var seen = Set<String>()
                for p in parts where seen.insert(Fold.key(p)).inserted { try insert(p, offsets[i], len, visible: true) }
                try insert(key, offsets[i], len, visible: false)
            } else {
                try insert(key, offsets[i], len, visible: !isInternal(key))
                // "look forward to sth" is also found as a text has it: "look forward to".
                for plain in plainForms(of: key) { try insert(plain, offsets[i], len, visible: false) }
            }
        }

        let insRes = try db.prepare("INSERT INTO res(file, path, off, len) VALUES(?1, ?2, ?3, ?4)")
        var resourcePrints: [String] = []
        for (fi, mddURL) in mdds.enumerated() {
            // (What is wrong with a dictionary's pictures and sounds is said of their file — "Oxford.mdd: Corrupt: …" —,
            // not of the .mdx the import was asked for.)
            let mdd: MDictFile
            var paths: [String] = []
            var offs: [Int] = []
            do {
                mdd = try MDictFile(url: mddURL)
                try mdd.enumerateKeys { k, o in paths.append(k); offs.append(o) }
            } catch { throw CompanionFileError(file: mddURL.lastPathComponent, underlying: error) }
            resourcePrints.append(resourcesPrint(paths: paths, offsets: offs, total: mdd.totalRecordSize))
            let lens = lengths(for: offs, total: mdd.totalRecordSize)
            for i in 0..<paths.count {
                insRes.reset()
                insRes.bind(1, fi); insRes.bind(2, Fold.resourcePath(paths[i]))
                insRes.bind(3, offs[i]); insRes.bind(4, lens[offs[i]] ?? 0)
                try insRes.step()
            }
            resourceCount += paths.count
            progress?(0.85 + 0.1 * Double(fi + 1) / Double(max(1, mdds.count)))
        }

        languages = detectLanguages(keys)
        let meta = try db.prepare("INSERT INTO meta(k, v) VALUES(?1, ?2)")
        let attrs = (try? fm.attributesOfItem(atPath: mdx.path)) ?? [:]
        // Which making of the index this is (what the index of its Chinese is made from): the same files indexed again —
        // dropped in again — keep the one they had, and the index of its Chinese stands (made again, a large dictionary's
        // Chinese wasn't found for a minute or more). Another edition in its place, told by the digest of all of it, is
        // another making; so are other files of pictures and sounds beside it (an Oxford dictionary's places of its
        // expressions, which its Chinese is filed under, are in them: one dropped in again with its .mdd back).
        let whole = FilePrint.whole(mdx) ?? ""
        let mddPrints = mdds.map { FilePrint.of($0) ?? "" }.joined(separator: "\n"), mddKeys = resourcePrints.joined(separator: "\n")
        var making = UUID().uuidString
        if !whole.isEmpty, let old = try? DictionaryIndex(url: dbURL), old.meta["mdxWhole"] == whole,
           old.meta["format"] == formatVersion, old.meta["mddPrints"] == mddPrints, old.meta["mddKeys"] == mddKeys,
           let b = old.meta["build"], !b.isEmpty { making = b }
        var pairs: [(String, String)] = [
            ("format", formatVersion),
            ("mdx", mdx.path),
            ("mdxSize", String((attrs[.size] as? NSNumber)?.intValue ?? 0)),
            ("mdxMTime", String(Int((attrs[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0))),
            ("mdds", mdds.map(\.path).joined(separator: "\n")),
            ("mddStamps", mdds.map { u -> String in
                let a = (try? fm.attributesOfItem(atPath: u.path)) ?? [:]
                return "\((a[.size] as? NSNumber)?.intValue ?? 0):\(Int((a[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0))"
            }.joined(separator: "\n")),
            // What the files hold (their size and time can be those of another edition); and which making of the
            // index this is: what is made from it — the index of its Chinese — is made again with it.
            ("mdxPrint", FilePrint.of(mdx) ?? ""),
            // (All of it: a large file written since — its time another — is told by this from another edition that
            // differs only between the pieces the print reads.)
            ("mdxWhole", whole),
            ("mddPrints", mddPrints),
            // Which files they are, as the file system has them (`FilePrint.stamp`): one written since — within the
            // same second too — is read through to tell; and where the files of sounds and pictures say theirs are.
            ("mdxFileStamp", FilePrint.stamp(mdx.path) ?? ""),
            ("mddFileStamps", mdds.map { FilePrint.stamp($0.path) ?? "" }.joined(separator: "\n")),
            ("mddKeys", mddKeys),
            ("build", making),
            ("entries", String(keys.count)),
            ("title", file.title),
            ("langs", languages.joined(separator: ",")),
        ]
        if larousse { pairs.append(("profile", LarousseFC.profile)) }
        for (k, v) in pairs { meta.reset(); meta.bind(1, k); meta.bind(2, v); try meta.step() }
        try db.exec("""
            COMMIT;
            CREATE INDEX entries_norm ON entries(norm);
            CREATE INDEX res_path ON res(path);
            ANALYZE;
            """)
        }
        progress?(1.0)
        try? fm.removeItem(at: dbURL)
        try fm.moveItem(at: tmp, to: dbURL)
        return IndexStats(entries: keys.count, resources: resourceCount,
                          seconds: Date().timeIntervalSince(t0), languages: languages)
    }

    /// A key of the dictionary's own rather than a headword: found by the links that lead to it,
    /// never suggested. ("HKOUPLINK-oalecd10-sc-21418", "oalecd10-list-g-ger", "_Tabs_fdig_L2_2 (Pt 01)",
    /// "MORE LIKE THIS … (154e26b669d.13d)" — but "helium-3", "7-Eleven", "type 1 diabetes", "MP3".)
    static func isInternal(_ key: String) -> Bool {
        if key.hasPrefix("_") { return true }
        guard key.contains(where: \.isNumber) else { return false }
        if !key.contains(" ") {
            return key.count >= 24 || key.split(whereSeparator: { $0 == "-" || $0 == "_" }).count >= 3
        }
        // A phrase that ends in an identifier in brackets.
        guard key.hasSuffix(")"), let open = key.lastIndex(of: "(") else { return false }
        let inside = key[key.index(after: open)...].dropLast()
        return inside.count >= 8 && inside.contains(where: \.isNumber)
            && inside.allSatisfy { $0.isHexDigit || $0 == "." || $0 == "-" || $0 == "u" }
    }

    private static let placeholders: Set<String> = ["sb", "sth", "sb's", "sth's"]

    /// An expression written the way learner's dictionaries do — with words that stand for any
    /// person or thing, and optional words in brackets ("give sth↔up", "look forward to sth",
    /// "as well (as sb/sth)", "a (new) lease of life") — as a text may have it: "give up",
    /// "look forward to", "as well" and "as well as", "a lease of life" and "a new lease of life".
    /// Empty when the key is not written that way.
    static func plainForms(of key: String) -> [String] {
        guard key.contains(" ") || key.contains("↔"),
              key.contains("sb") || key.contains("sth") || key.contains("↔") || key.contains("(") else { return [] }
        var short: [String] = [], long: [String] = []
        var found = key.contains("↔")
        var depth = 0
        var word = ""
        func flush() {
            let w = word
            word = ""
            guard !w.isEmpty else { return }
            let forms = Fold.punctuation(w).lowercased().split(separator: "/").map(String.init)
            if forms.contains(where: placeholders.contains) { found = true; return }
            long.append(w)
            if depth == 0 { short.append(w) } else { found = true }
        }
        for c in key.replacingOccurrences(of: "↔", with: " ") {
            if c == "(" { flush(); depth += 1 }
            else if c == ")" { flush(); depth = max(0, depth - 1) }
            else if c == " " { flush() }
            else { word.append(c) }
        }
        flush()
        guard found else { return [] }
        var out: [String] = []
        for words in [short, long] where words.count >= 2 {
            let plain = words.joined(separator: " ")
            if plain != key, !plain.contains("etc"), !out.contains(plain) { out.append(plain) }
        }
        return out
    }

    /// Key as shown to the user: Le Robert's "*haut" (aspirated h) → "haut".
    static func displayKey(_ k: String) -> String {
        k.count > 1 && k.hasPrefix("*") ? String(k.dropFirst()) : k
    }

    /// Parts of a headword that lists its forms, "abattu, abattue" → ["abattu", "abattue"].
    static func variantParts(_ key: String) -> [String]? {
        guard key.contains(", ") else { return nil }
        let parts = key.components(separatedBy: ", ")
        guard (2...4).contains(parts.count) else { return nil }
        let allowed = CharacterSet.letters.union(.decimalDigits).union(.nonBaseCharacters)
            .union(CharacterSet(charactersIn: "-'\u{2019}"))
        for p in parts where p.isEmpty || p.count > 40 || !p.unicodeScalars.allSatisfy({ allowed.contains($0) }) {
            return nil
        }
        return parts
    }

    /// "abattu/abattue", "cheval/chevaux", "beau/belle", "acteur/actrice": forms differing only in the ending.
    static func isInflectionPair(_ a: String, _ b: String) -> Bool {
        let x = Array(a.lowercased()), y = Array(b.lowercased())
        var common = 0
        while common < min(x.count, y.count), x[common] == y[common] { common += 1 }
        return common >= 2 && common >= x.count - 3
    }

    /// True when the dictionary writes headwords as form lists (Larousse: "abattu, abattue"),
    /// so irregular lists ("œil, yeux") are split too.
    static func usesVariantHeadwords(_ keys: [String]) -> Bool {
        var pairs = 0
        for k in keys {
            if let p = variantParts(k), p.count == 2, isInflectionPair(p[0], p[1]) { pairs += 1 }
        }
        return pairs >= 50 && Double(pairs) >= 0.01 * Double(keys.count)
    }

    /// Dominant headword languages (sample of keys), e.g. ["fr", "en"].
    static func detectLanguages(_ keys: [String]) -> [String] {
        guard !keys.isEmpty else { return [] }
        let step = max(1, keys.count / 1500)
        var sample: [String] = []
        var i = 0
        while i < keys.count, sample.count < 1500 {
            let k = keys[i]
            if k.count >= 4, k.count <= 24, k.unicodeScalars.allSatisfy({ CharacterSet.letters.contains($0) || $0 == "-" || $0 == "'" }) {
                sample.append(k)
            }
            i += step
        }
        guard !sample.isEmpty else { return [] }
        // Vote per word so one language's long words don't dominate.
        var votes: [NLLanguage: Int] = [:]
        let rec = NLLanguageRecognizer()
        for w in sample {
            rec.reset()
            rec.processString(w)
            if let lang = rec.dominantLanguage { votes[lang, default: 0] += 1 }
        }
        let total = Double(sample.count)
        return votes.sorted { $0.value > $1.value }
            .filter { Double($0.value) / total >= 0.12 }
            .prefix(3)
            .map { $0.key.rawValue }
    }
}

/// Query side of a dictionary index. Thread-safe via a lock (SQLite connection is not shared).
public final class DictionaryIndex: @unchecked Sendable {
    private let db: SQLiteDB
    private let lock = NSLock()
    private let qExact: SQLiteStatement
    private let qExists: SQLiteStatement
    private let qPrefix: SQLiteStatement
    private let qResource: SQLiteStatement
    public let meta: [String: String]

    public init(url: URL) throws {
        db = try SQLiteDB(path: url.path, readOnly: true)
        qExact = try db.prepare("SELECT key, off, len FROM entries WHERE norm = ?1")
        qExists = try db.prepare("SELECT 1 FROM entries WHERE norm = ?1 LIMIT 1")
        qPrefix = try db.prepare("SELECT key FROM entries WHERE norm >= ?1 AND norm < ?2 AND vis = 1 ORDER BY norm, key LIMIT ?3")
        qResource = try db.prepare("SELECT file, off, len FROM res WHERE path = ?1 ORDER BY file LIMIT 1")
        let m = try db.prepare("SELECT k, v FROM meta")
        var meta: [String: String] = [:]
        while try m.step() { meta[m.text(0)] = m.text(1) }
        self.meta = meta
    }

    public var isCurrentFormat: Bool { meta["format"] == DictionaryIndexBuilder.formatVersion }

    /// Its file was put aside since it was opened — the dictionary imported again, another index in its place: what
    /// is asked of it now finds nothing.
    public var wasPutAside: Bool { lock.lock(); defer { lock.unlock() }; return db.fileWasPutAside }

    /// The index was made from the file at that place as it is now. Another edition put in its place has its entries
    /// elsewhere in it: read through this index, one word would show another's entry. What the file holds tells
    /// (`FilePrint`) — its size and the second it was written can be the same. Its files of pictures and sounds
    /// likewise: one put in another's place has them elsewhere in it. An index made before the files' stamps were
    /// recorded is held against all of the dictionary's file (the digest the index has of it; none: made again) and
    /// against where its sounds and pictures are, before `adopt` records them.
    public func describes(mdx url: URL) -> Bool { check(mdx: url).describes }

    /// `describes`, and what is to be recorded (`note`) where a file was written since the index was made — copied,
    /// restored — and found to be what it was, so that it is not read through again.
    public func check(mdx url: URL) -> (describes: Bool, notes: [String: String]) {
        var notes: [String: String] = [:]
        let describes = check(mdx: url, notes: &notes)
        return (describes, notes)
    }

    private func check(mdx url: URL, notes: inout [String: String]) -> Bool {
        func now(_ path: String) -> (size: Int, time: Int)? {
            guard let a = try? FileManager.default.attributesOfItem(atPath: path), let size = a[.size] as? NSNumber else { return nil }
            return (size.intValue, Int((a[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0))
        }
        guard let size = meta["mdxSize"].flatMap(Int.init), size > 0, let file = now(url.path) else { return true }
        if let print = meta["mdxPrint"], !print.isEmpty {
            guard file.size == size, FilePrint.of(url) == print else { return false }
            // Written since the index was made: the print of a large file reads pieces of it, and another edition as
            // large that differs between them passes it. All of the file tells, where the index has it; where it has
            // not, the index is made again. Written since: the file's stamp another — within the same second as the
            // one indexed, or with its time kept (the review of d647276, R09: a second's fraction later, one meaning
            // changed for another as long, and the old index stood: "苹果" opened an entry that said "橙子") —; in an
            // index made before stamps were recorded, its time neither the one it was made at nor one it was found
            // whole at.
            if !FilePrint.readsAll(size: UInt64(size)) {
                if let known = meta["mdxFileStamp"], !known.isEmpty {
                    let stamp = FilePrint.stamp(url.path) ?? ""
                    if stamp != known {
                        guard let whole = meta["mdxWhole"], !whole.isEmpty, FilePrint.whole(url) == whole else { return false }
                        notes["mdxFileStamp"] = stamp
                    }
                } else {
                    // An index made before the files' stamps were recorded (the review of 7fa7382, A05): its second
                    // cannot tell another edition saved in it — as large, of the same print, its time kept —, which
                    // `adopt` would then record as the file indexed, for good. All of the file tells, once, before
                    // anything is recorded; an index with no digest of all of it is made again.
                    guard let whole = meta["mdxWhole"], !whole.isEmpty, FilePrint.whole(url) == whole else { return false }
                }
            }
        } else {
            // (Older still: nothing of what the file held was recorded — its size and second tell no other edition. A05)
            return false
        }
        guard let paths = meta["mdds"]?.split(separator: "\n", omittingEmptySubsequences: false) else { return true }
        let known = meta["mddFileStamps"]?.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        let keys = meta["mddKeys"]?.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        let recorded = known?.count == paths.count && keys?.count == paths.count
        if let prints = meta["mddPrints"]?.split(separator: "\n", omittingEmptySubsequences: false), prints.count == paths.count {
            var stamps = known
            // (A file taken away has nothing to show wrongly.)
            for (i, (path, print)) in zip(paths, prints).enumerated() where !print.isEmpty && FileManager.default.fileExists(atPath: String(path)) {
                let url = URL(fileURLWithPath: String(path))
                if FilePrint.of(url) != String(print) { return false }
                // A large one written since (its stamp another): what it holds can have moved within it, the print the
                // same (the review of d647276, R10: two sounds side by side, one 12 bytes longer and the other as much
                // shorter — the second read from the first's last bytes). Where its keys say they are tells.
                guard let size = UInt64(print.prefix { $0 != ":" }), !FilePrint.readsAll(size: size) else { continue }
                guard recorded, let k = known, let keys else {
                    // (Made before they were recorded: where the file says they are is held against where the index
                    // has them, before they are recorded — it was taken for the file indexed. A05)
                    if !resourcesAgree(file: i, mdd: url) { return false }
                    continue
                }
                guard !keys[i].isEmpty else { continue }
                let stamp = FilePrint.stamp(url.path) ?? ""
                if stamp != k[i] {
                    guard DictionaryIndexBuilder.resourcesPrint(ofMDD: url) == keys[i] else { return false }
                    stamps?[i] = stamp
                }
            }
            if let stamps, stamps != known { notes["mddFileStamps"] = stamps.joined(separator: "\n") }
            return true
        }
        // (No print of them either: each held against the index so. Their size and second told no file written in the
        // same second, nor one with its time kept.)
        for (i, path) in paths.enumerated() where !path.isEmpty && FileManager.default.fileExists(atPath: String(path)) {
            if !resourcesAgree(file: i, mdd: URL(fileURLWithPath: String(path))) { return false }
        }
        return true
    }

    /// Whether a file of sounds and pictures has its files where the index has them — each name, the place it begins and
    /// how much of it there is —: all the index takes of it, read through its keys. (`mddKeys` records this of an index
    /// made since; one made before is held against its file so before it is recorded.)
    func resourcesAgree(file i: Int, mdd url: URL) -> Bool {
        guard let mdd = try? MDictFile(url: url) else { return false }
        var paths: [String] = [], offs: [Int] = []
        guard (try? mdd.enumerateKeys({ k, o in paths.append(k); offs.append(o) })) != nil else { return false }
        let lens = DictionaryIndexBuilder.lengths(for: offs, total: mdd.totalRecordSize)
        struct Place: Comparable {
            let path: String, off: Int, len: Int
            static func < (a: Place, b: Place) -> Bool { (a.off, a.len, a.path) < (b.off, b.len, b.path) }
        }
        let file = paths.indices.map { Place(path: Fold.resourcePath(paths[$0]), off: offs[$0], len: lens[offs[$0]] ?? 0) }
        lock.lock(); defer { lock.unlock() }
        guard let q = try? db.prepare("SELECT path, off, len FROM res WHERE file = ?1") else { return false }
        q.bind(1, i)
        var index: [Place] = []
        index.reserveCapacity(file.count)
        while (try? q.step()) == true { index.append(Place(path: q.text(0), off: q.int(1), len: q.int(2))) }
        return index.count == file.count && index.sorted() == file.sorted()
    }

    /// What `check` found of files written since and found to be what they were: recorded, so that they are not read
    /// through again at the next opening.
    @discardableResult
    public static func note(index: URL, _ notes: [String: String]) -> Bool {
        guard !notes.isEmpty else { return true }
        guard let db = try? SQLiteDB(path: index.path, readOnly: false),
              let put = try? db.prepare("INSERT OR REPLACE INTO meta(k, v) VALUES(?1, ?2)") else { return false }
        for (k, v) in notes.sorted(by: { $0.key < $1.key }) {
            put.reset(); put.bind(1, k); put.bind(2, v)
            guard (try? put.step()) != nil else { return false }
        }
        return true
    }

    /// What its files hold, which files they are, and where its files of sounds and pictures say theirs are: recorded.
    public var knowsItsFiles: Bool {
        meta["mdxPrint"].map { !$0.isEmpty } == true && meta["mddPrints"] != nil
            && meta["mdxFileStamp"] != nil && meta["mddFileStamps"] != nil && meta["mddKeys"] != nil
    }

    /// An index made before what its files hold was recorded: recorded now, as they are (`check` found them to be the
    /// files it was made from), so that another put in their place from here on is told.
    /// The index is to be opened again to know it. False where the index's file cannot be written.
    public static func adopt(index: URL, mdx: URL, mdds: [String]) -> Bool {
        guard let print = FilePrint.of(mdx), let db = try? SQLiteDB(path: index.path, readOnly: false),
              let put = try? db.prepare("INSERT OR REPLACE INTO meta(k, v) VALUES(?1, ?2)") else { return false }
        let prints = mdds.map { FilePrint.of(URL(fileURLWithPath: $0)) ?? "" }.joined(separator: "\n")
        for (k, v) in [("mdxPrint", print), ("mddPrints", prints), ("mdxFileStamp", FilePrint.stamp(mdx.path) ?? ""),
                       ("mddFileStamps", mdds.map { FilePrint.stamp($0) ?? "" }.joined(separator: "\n")),
                       ("mddKeys", mdds.map { DictionaryIndexBuilder.resourcesPrint(ofMDD: URL(fileURLWithPath: $0)) ?? "" }.joined(separator: "\n"))] {
            put.reset(); put.bind(1, k); put.bind(2, v)
            guard (try? put.step()) != nil else { return false }
        }
        return true
    }

    /// All entries whose folded key equals the folded word.
    public func entries(folded: String) -> [IndexEntry] {
        lock.lock(); defer { lock.unlock() }
        qExact.reset(); qExact.bind(1, folded)
        var out: [IndexEntry] = []
        while (try? qExact.step()) == true {
            out.append(IndexEntry(key: qExact.text(0), offset: qExact.int(1), length: qExact.int(2)))
        }
        return out
    }

    public func contains(folded: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        qExists.reset(); qExists.bind(1, folded)
        return (try? qExists.step()) == true
    }

    /// Keys starting with the folded prefix, in folded order.
    public func keys(withPrefix folded: String, limit: Int) -> [String] {
        lock.lock(); defer { lock.unlock() }
        qPrefix.reset()
        qPrefix.bind(1, folded); qPrefix.bind(2, Fold.prefixUpperBound(folded)); qPrefix.bind(3, limit)
        var out: [String] = []
        while (try? qPrefix.step()) == true { out.append(qPrefix.text(0)) }
        return out
    }

    /// Every headword that is suggested, in folded order.
    public func visibleKeys() -> [String] {
        lock.lock(); defer { lock.unlock() }
        guard let q = try? db.prepare("SELECT DISTINCT key FROM entries WHERE vis = 1 ORDER BY norm, key") else { return [] }
        var out: [String] = []
        while (try? q.step()) == true { out.append(q.text(0)) }
        return out
    }

    public func resource(path normalized: String) -> ResourceRef? {
        lock.lock(); defer { lock.unlock() }
        qResource.reset(); qResource.bind(1, normalized)
        guard (try? qResource.step()) == true else { return nil }
        return ResourceRef(file: qResource.int(0), offset: qResource.int(1), length: qResource.int(2))
    }
}

/// What went wrong in one of a dictionary's other files (its .mdd), said with that file's name.
public struct CompanionFileError: LocalizedError, CustomStringConvertible {
    public let file: String
    public let underlying: Error
    public var description: String { "\(file): " + ((underlying as? LocalizedError)?.errorDescription ?? "\(underlying)") }
    public var errorDescription: String? { description }
}
