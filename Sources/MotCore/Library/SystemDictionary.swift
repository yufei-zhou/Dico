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
        let chosen = Self.choose(direct(w), word: w, accents: accents) { $0.headword }
        var out: [IndexEntry] = []
        for hit in chosen.sorted(by: { a, b in (a.headword == w ? 0 : 1) < (b.headword == w ? 0 : 1) }) {
            DCS.lock.lock()
            let xhtml = DCS.data?(hit.record, 2)?.takeRetainedValue() as String?
            DCS.lock.unlock()
            guard let xhtml, !xhtml.isEmpty else { continue }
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
