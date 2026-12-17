import Foundation
import CryptoKit

public struct DictionaryRecord: Codable, Identifiable, Equatable, Sendable {
    public var id: String
    public var title: String
    /// Label for chips and section headers; nil → `title`.
    public var shortTitle: String?
    public var kind: MotDictionary.Kind
    /// .mdx path (mdict), bundle identifier (system) or "" (native).
    public var mdxPath: String
    public var mddPaths: [String]
    public var inPanel: Bool
    public var inPopup: Bool
    public var entries: Int
    public var languages: [String]
    public var addedAt: Date
    public var source: String?
    public var license: String?

    public var label: String {
        shortTitle.flatMap { $0.isEmpty ? nil : $0 }
            ?? ShortTitle.guess(title: title, systemIdentifier: kind == .system ? mdxPath : nil)
            ?? ShortTitle.direction(title: title, languages: languages) ?? ShortTitle.shortened(title)
    }

    /// The dictionary's name as the settings list it: a known English one where its own is Chinese (nothing in
    /// the interface is Chinese but the dictionaries' own text) or a file name.
    public var displayTitle: String {
        ShortTitle.displayName(for: title, systemIdentifier: kind == .system ? mdxPath : nil) ?? title
    }

    public init(id: String, title: String, shortTitle: String? = nil, kind: MotDictionary.Kind = .mdict, mdxPath: String,
                mddPaths: [String] = [], inPanel: Bool = true, inPopup: Bool = true, entries: Int, languages: [String],
                addedAt: Date = Date(), source: String? = nil, license: String? = nil) {
        self.id = id; self.title = title; self.shortTitle = shortTitle; self.kind = kind; self.mdxPath = mdxPath
        self.mddPaths = mddPaths; self.inPanel = inPanel; self.inPopup = inPopup; self.entries = entries
        self.languages = languages; self.addedAt = addedAt; self.source = source; self.license = license
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        shortTitle = try c.decodeIfPresent(String.self, forKey: .shortTitle)
        kind = try c.decodeIfPresent(MotDictionary.Kind.self, forKey: .kind) ?? .mdict
        mdxPath = try c.decodeIfPresent(String.self, forKey: .mdxPath) ?? ""
        mddPaths = try c.decodeIfPresent([String].self, forKey: .mddPaths) ?? []
        inPanel = try c.decodeIfPresent(Bool.self, forKey: .inPanel) ?? true
        inPopup = try c.decodeIfPresent(Bool.self, forKey: .inPopup) ?? true
        entries = try c.decodeIfPresent(Int.self, forKey: .entries) ?? 0
        languages = try c.decodeIfPresent([String].self, forKey: .languages) ?? []
        addedAt = try c.decodeIfPresent(Date.self, forKey: .addedAt) ?? Date()
        source = try c.decodeIfPresent(String.self, forKey: .source)
        license = try c.decodeIfPresent(String.self, forKey: .license)
    }
}

/// Short labels for well-known dictionaries (tabs have little room): the name people know a dictionary by — its
/// publisher's, or its series' where one publisher has several (Oxford Chinese, Oxford Advanced) — as dictionary
/// apps that show several dictionaries of one language side by side name them (Youdao, WordReference, Eudic's
/// added dictionaries). Only a dictionary with a Chinese name and no known English one is labelled by its
/// languages ("FR–ZH"): the interface has no Chinese but the dictionaries' own text.
public enum ShortTitle {
    static let bySystemIdentifier: [String: String] = [
        "com.apple.dictionary.NOAD": "Oxford American",
        "com.apple.dictionary.ODE": "Oxford English",
        "com.apple.dictionary.OxfordFrench": "Oxford-Hachette",
        "com.apple.dictionary.zh_CN-en.OCD": "Oxford Chinese",
        "com.apple.dictionary.OAWT": "Thesaurus",
        "com.apple.dictionary.OTE": "Thesaurus UK",
        "com.apple.dictionary.fr.Multi": "Multidictionnaire",
        "com.apple.dictionary.zh_CN.SDCC": "Modern Chinese",
        "com.apple.dictionary.zh_CN.idioms": "Chinese Idioms",
        "com.apple.dictionary.zh_CN.thes": "Chinese Thesaurus",
    ]

    /// English names of dictionaries whose own name is Chinese.
    static let englishBySystemIdentifier: [String: String] = [
        "com.apple.dictionary.zh_CN-en.OCD": "Oxford Chinese Dictionary",
        "com.apple.dictionary.zh_CN.SDCC": "Modern Chinese Dictionary",
        "com.apple.dictionary.zh_CN.idioms": "Chinese Idioms",
        "com.apple.dictionary.zh_CN.thes": "Chinese Thesaurus",
    ]

    static func hasHan(_ s: String) -> Bool {
        s.unicodeScalars.contains { (0x3400...0x9FFF).contains($0.value) || (0xF900...0xFAFF).contains($0.value) }
    }

    /// A dictionary's name in English, where its own is Chinese or a file name and a better one is known.
    public static func displayName(for title: String, systemIdentifier: String? = nil) -> String? {
        let t = title.lowercased()
        if systemIdentifier == nil, t.contains("collegiate"), t.contains("mw") || t.contains("merriam") {
            return "Merriam-Webster's Collegiate Dictionary"
        }
        guard hasHan(title) else { return nil }
        if let id = systemIdentifier { return englishBySystemIdentifier[id] }
        if title.contains("拉鲁斯"), title.contains("法汉") { return "Larousse French–Chinese Dictionary" }
        if title.contains("新世纪"), title.contains("法汉") { return "New Century French–Chinese Dictionary" }
        if title.contains("牛津高阶") { return "Oxford Advanced Learner's English–Chinese Dictionary" }
        if title.contains("牛津"), title.contains("英汉") { return "Oxford English–Chinese Dictionary" }
        if title.contains("柯林斯"), title.contains("英汉") { return "Collins English–Chinese Dictionary" }
        return nil
    }

    /// The labels the first versions gave, for the library's one-time move to the present ones.
    static func formerLabel(title: String, systemIdentifier: String?) -> String? {
        if let id = systemIdentifier {
            return ["com.apple.dictionary.NOAD": "Oxford American", "com.apple.dictionary.ODE": "Oxford English",
                    "com.apple.dictionary.OxfordFrench": "Oxford-Hachette", "com.apple.dictionary.zh_CN-en.OCD": "Oxford Chinese",
                    "com.apple.dictionary.OAWT": "Oxford Thesaurus", "com.apple.dictionary.OTE": "Oxford Thesaurus",
                    "com.apple.dictionary.fr.Multi": "Multidictionnaire", "com.apple.dictionary.zh_CN.SDCC": "Modern Chinese",
                    "com.apple.dictionary.zh_CN.idioms": "Chinese Idioms", "com.apple.dictionary.zh_CN.thes": "Chinese Thesaurus"][id]
        }
        let t = title.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased()
        if t.contains("larousse"), t.contains("chinois") { return "Larousse" }
        if t.contains("拉鲁斯"), t.contains("法汉") { return "Larousse" }
        if t.contains("oxford advanced learner") || t.contains("牛津高阶") { return "Oxford" }
        if t.contains("牛津"), t.contains("英汉") { return "Oxford EC" }
        if t.contains("collins"), t.contains("french") { return "Collins" }
        if t.contains("collegiate") { return "Webster" }
        if t.contains("merriam") { return "Merriam-Webster" }
        if t.contains("wordreference"), t.contains("french") { return "WR Fr-En" }
        if t.contains("le robert") { return "Le Robert" }
        return nil
    }

    /// The labels the version before gave — what a dictionary gives for what ("EN–ZH" is English words explained in
    /// Chinese) — for the library's one-time move to the present ones.
    static func languageLabel(title: String, systemIdentifier: String?) -> String? {
        if let id = systemIdentifier {
            return ["com.apple.dictionary.NOAD": "EN–EN Oxford", "com.apple.dictionary.ODE": "EN–EN Oxford UK",
                    "com.apple.dictionary.OxfordFrench": "FR–EN Oxford", "com.apple.dictionary.zh_CN-en.OCD": "EN–ZH",
                    "com.apple.dictionary.OAWT": "Thesaurus", "com.apple.dictionary.OTE": "Thesaurus UK",
                    "com.apple.dictionary.fr.Multi": "FR–FR", "com.apple.dictionary.zh_CN.SDCC": "ZH–ZH",
                    "com.apple.dictionary.zh_CN.idioms": "ZH Idioms", "com.apple.dictionary.zh_CN.thes": "ZH Thesaurus"][id]
        }
        let t = title.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased()
        if t.contains("larousse"), t.contains("chinois") { return "FR–ZH" }
        if t.contains("拉鲁斯"), t.contains("法汉") { return "FR–ZH" }
        if t.contains("新世纪"), t.contains("法汉") { return "FR–ZH NC" }
        if t.contains("oxford advanced learner") || t.contains("牛津高阶") {
            return t.contains("chinese") || t.contains("英汉") ? "EN–ZH OALD" : "EN–EN OALD"
        }
        if t.contains("牛津"), t.contains("英汉") { return "EN–ZH Oxford" }
        if t.contains("collins"), t.contains("french") { return "FR–EN Collins" }
        if t.contains("collegiate") { return "EN–EN" }
        if t.contains("merriam") { return "EN–EN MW" }
        if t.contains("wordreference"), t.contains("french") { return "FR–EN" }
        if t.contains("le robert") { return "FR–FR" }
        return nil
    }

    /// A dictionary no label is known for, whose name is Chinese: its words' language explained in Chinese.
    public static func direction(title: String, languages: [String]) -> String? {
        guard hasHan(title), let l = languages.first(where: { ["en", "fr"].contains($0) }) else { return nil }
        return l.uppercased() + "–ZH"
    }

    /// A title no label is known for, cut to what a tab has room for: without what stands in brackets, file-name
    /// underscores and runs of digits (dates, versions), and no longer than a few words ("MW Collegiate…").
    public static func shortened(_ title: String, limit: Int = 14) -> String {
        var t = title.replacingOccurrences(of: #"[\[(（【][^\])）】]*[\])）】]"#, with: " ", options: .regularExpression)
        t = t.replacingOccurrences(of: "_", with: " ")
        t = t.replacingOccurrences(of: #"\b[vV]?\d[\d.]{3,}\b"#, with: " ", options: .regularExpression)
        t = t.replacingOccurrences(of: #"\s+[-–—:|]\s+.*$"#, with: "", options: .regularExpression)
        t = t.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        if t.isEmpty { t = title.trimmingCharacters(in: .whitespaces) }
        guard t.count > limit else { return t }
        var cut = String(t.prefix(limit))
        if let space = cut.lastIndex(of: " "), cut.distance(from: cut.startIndex, to: space) >= limit / 2 { cut = String(cut[..<space]) }
        return cut.trimmingCharacters(in: .whitespaces) + "…"
    }

    public static func guess(title: String, systemIdentifier: String? = nil) -> String? {
        if let id = systemIdentifier { return bySystemIdentifier[id] }
        let t = title.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased()
        if t.contains("larousse") || t.contains("拉鲁斯") { return "Larousse" }
        if t.contains("新世纪"), t.contains("法汉") { return "New Century" }
        // (牛津高阶: the name Chinese learners know it by.)
        if t.contains("oxford advanced learner") || t.contains("牛津高阶") { return "Oxford Advanced" }
        if t.contains("牛津"), t.contains("英汉") { return "Oxford Chinese" }
        if t.contains("collins") || t.contains("柯林斯") { return "Collins" }
        // (The popup's button for its website says Webster too; the full name leaves the window's tabs no room.)
        if t.contains("collegiate") { return "Webster" }
        if t.contains("merriam") { return "Merriam-Webster" }
        if t.contains("wordreference") { return "WordReference" }
        if t.contains("le robert") { return "Le Robert" }
        return nil
    }

    /// A new dictionary's label where another dictionary's is the same (three Larousse were three tabs "Larousse"): its
    /// languages, where its title says other ones than theirs ("Larousse FR–EN"), else its year ("Larousse 2019"), else
    /// a number ("Webster 2"). Nil: the label is no other's. (Theirs stay as they are.)
    public static func distinct(_ label: String, title: String, from others: [DictionaryRecord]) -> String? {
        func same(_ a: String, _ b: String) -> Bool { a.caseInsensitiveCompare(b) == .orderedSame }
        func taken(_ l: String) -> Bool { others.contains { same($0.label, l) } }
        guard taken(label) else { return nil }
        let alike = others.filter { same($0.label, label) }
        var tries: [String] = []
        if let p = languagePair(in: title), !alike.contains(where: { languagePair(in: $0.title) == p }) { tries.append("\(label) \(p)") }
        if let y = year(in: title), !alike.contains(where: { year(in: $0.title) == y }) { tries.append("\(label) \(y)") }
        let base = tries.first ?? label
        tries += (2...99).map { "\(base) \($0)" }
        return tries.first { !taken($0) }
    }

    /// The languages a title names, in its order: "Larousse French-English" FR–EN, "拉鲁斯法汉双解词典" FR–ZH.
    static func languagePair(in title: String) -> String? {
        for (k, v) in [("英汉", "EN–ZH"), ("法汉", "FR–ZH"), ("汉英", "ZH–EN"), ("汉法", "ZH–FR")] where title.contains(k) { return v }
        let names = ["english": "EN", "anglais": "EN", "french": "FR", "francais": "FR", "chinese": "ZH", "chinois": "ZH"]
        let t = title.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased()
        let found = t.split(whereSeparator: { !$0.isLetter }).compactMap { names[String($0)] }
        return found.count >= 2 ? found.prefix(2).joined(separator: "–") : nil
    }

    /// A year a title gives ("AHD5 2017", "…FRANÇAIS-CHINOIS, 2019"), not a part of a longer number (a date, 20260928).
    static func year(in title: String) -> String? {
        title.range(of: #"(?<!\d)(19|20)\d\d(?!\d)"#, options: .regularExpression).map { String(title[$0]) }
    }
}

extension Notification.Name {
    public static let motLibraryChanged = Notification.Name("MotLibraryChanged")
}

/// Why a dictionary was not added: the list of dictionaries on the disk could not be read, or written.
public enum LibraryError: LocalizedError {
    /// (`removedMeanwhile`: removed while it was being imported again — not put back. Nothing to tell.)
    case listUnreadable, listNotSaved, removedMeanwhile
    public var errorDescription: String? {
        switch self {
        case .listUnreadable: return "Dico could not read its list of dictionaries on the disk, so nothing was added. Try again once the disk allows it."
        case .listNotSaved: return "Dico could not save its list of dictionaries on the disk, so the dictionary was not added."
        case .removedMeanwhile: return "It was removed while it was being imported."
        }
    }
}

/// The user's dictionaries: an ordered list persisted as JSON, plus lazily opened `Dictionary` objects.
public final class Library: @unchecked Sendable {
    public let root: URL
    private var _records: [DictionaryRecord] = []
    private var _problems: [String: String] = [:]
    /// The dictionaries in display order (a snapshot; safe from any thread).
    public var records: [DictionaryRecord] { lock.lock(); defer { lock.unlock() }; _ = readAgain(soon: true); return _records }
    /// id → why it can't be opened.
    public var problems: [String: String] { lock.lock(); defer { lock.unlock() }; return _problems }
    private var cache: [String: MotDictionary] = [:]
    private let lock = NSRecursiveLock()
    /// The dictionaries being imported, and those of them removed meanwhile: not put back when their import ends.
    private var importing: [String: Int] = [:], removedWhileImporting: Set<String> = []
    /// One import after another — those asked for and the launch's of outdated indexes: the same file imported twice at
    /// once would build its index into the same place at the same time.
    public static let importQueue = DispatchQueue(label: "mot.import", qos: .userInitiated)
    private let chineseBuilding = NSLock()
    private let chineseState = NSLock()
    private var chineseMaking = 0

    /// Posted on the main thread when an index of a dictionary's Chinese was made, and when the making of them is over.
    public static let chineseIndexesChanged = Notification.Name("MotChineseIndexesChanged")

    /// The indexes of the dictionaries' Chinese are being made (at launch, after an import): a word typed in Chinese
    /// that is not found may be in one of them a moment later.
    public var isMakingChineseIndexes: Bool { chineseState.lock(); defer { chineseState.unlock() }; return chineseMaking > 0 }

    /// `buildChineseIndexes` off the main thread, after `first` (the dictionaries to be read again).
    public func makeChineseIndexes(after first: (@Sendable () -> Void)? = nil) {
        chineseState.lock(); chineseMaking += 1; chineseState.unlock()
        DispatchQueue.global(qos: .utility).async {
            first?()
            // (Tests: the indexes are a while in coming.)
            if let wait = ProcessInfo.processInfo.environment["MOT_ZH_WAIT"].flatMap(Double.init) { Thread.sleep(forTimeInterval: wait) }
            self.buildChineseIndexes()
            self.chineseState.lock(); self.chineseMaking -= 1; self.chineseState.unlock()
            DispatchQueue.main.async { NotificationCenter.default.post(name: Self.chineseIndexesChanged, object: self) }
        }
    }

    public static var defaultRoot: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Dico", isDirectory: true)
    }

    public init(root: URL = Library.defaultRoot) {
        self.root = root
        try? FileManager.default.createDirectory(at: indexDirectory, withIntermediateDirectories: true)
        removeHalfMadeIndexes()
        if let records = Self.listed(in: fileURL) {
            _records = records
            moveToPresentLabels()
            putFirstWhatIsReadFirst()
        } else {
            unread = true; triedAt = Date()
        }
    }

    /// What an import or an index of Chinese cut short left in the index folder — the app quit or was stopped while it
    /// was made —: gone at the next start. (It stayed for good: the half of a big dictionary's index, hundreds of
    /// megabytes. Not one another process — motctl — is making now: one written to in the last two minutes.)
    private func removeHalfMadeIndexes() {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: indexDirectory.path) else { return }
        for name in names where name.hasSuffix(".building") || name.hasSuffix(".building-journal") {
            let url = indexDirectory.appendingPathComponent(name)
            guard let at = (try? fm.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date,
                  Date().timeIntervalSince(at) > 120 else { continue }
            try? fm.removeItem(at: url)
        }
    }

    /// The dictionaries the list on the disk names: none with no list yet, or one set aside that this version cannot read;
    /// nil when the list is there and could not be read (its rights, the disk), or could not be set aside.
    private static func listed(in url: URL) -> [DictionaryRecord]? {
        switch read(url) {
        case .none: return []
        case .unreadable: return nil
        case .data(let data):
            let dec = JSONDecoder()
            dec.dateDecodingStrategy = .iso8601
            if let records = try? dec.decode([DictionaryRecord].self, from: data) { return records }
            // Not a library as this version writes it: kept under another name, or the next change would
            // be written over it as a library without its dictionaries.
            return setAside(url) ? [] : nil
        }
    }

    /// The list of dictionaries is on the disk and could not be read: none is listed, and nothing is written over it —
    /// read again before each change, and when the dictionaries are asked for (once a second at most). (Taken for an
    /// empty list, a dictionary imported was written over the list of all the others.)
    private var unread = false
    private var triedAt = Date.distantPast

    /// Under the lock: whether the list of dictionaries can be changed — read again first, if it could not be read.
    private func readAgain(soon: Bool = false) -> Bool {
        guard unread else { return true }
        if soon, Date().timeIntervalSince(triedAt) < 1 { return false }
        triedAt = Date()
        guard let records = Self.listed(in: fileURL) else { return false }
        _records = records
        unread = false
        cache.removeAll()
        moveToPresentLabels()
        putFirstWhatIsReadFirst()
        DispatchQueue.main.async { [weak self] in NotificationCenter.default.post(name: .motLibraryChanged, object: self) }
        return true
    }

    /// Dictionaries read before others of their language when both are there (Larousse, French–Chinese, before
    /// WordReference, French–English), by the names their titles give.
    static let readBefore: [String: Set<String>] = ["Larousse": ["WordReference"]]

    private static func name(of r: DictionaryRecord) -> String? {
        ShortTitle.guess(title: r.title, systemIdentifier: r.kind == .system ? r.mdxPath : nil)
    }

    /// Where a dictionary imported for the first time goes: before the first one it is read before, else last.
    private func placeForNew(_ r: DictionaryRecord) -> Int {
        guard let name = Self.name(of: r), let later = Self.readBefore[name],
              let i = _records.firstIndex(where: { Self.name(of: $0).map(later.contains) == true }) else { return _records.count }
        return i
    }

    /// Once per library: one imported in the order earlier versions suggested (WordReference, then Larousse) gets
    /// that order. Moved by hand afterwards, it stays.
    private func putFirstWhatIsReadFirst() {
        let done = root.appendingPathComponent(".order-1")
        guard !FileManager.default.fileExists(atPath: done.path) else { return }
        var changed = false
        for (name, later) in Self.readBefore {
            guard let i = _records.firstIndex(where: { Self.name(of: $0) == name }),
                  let j = _records.firstIndex(where: { Self.name(of: $0).map(later.contains) == true }), j < i else { continue }
            _records.insert(_records.remove(at: i), at: j)
            changed = true
        }
        if changed { save() }
        try? Data().write(to: done)
    }

    /// Once per library: the labels earlier versions gave — first "WR Fr-En", "Oxford"…, then "FR–EN", "EN–ZH OALD"… —
    /// become the dictionaries' names ("WordReference", "Oxford Advanced"…). A label typed in Settings stays, then
    /// and after.
    private func moveToPresentLabels() {
        let done = root.appendingPathComponent(".labels-3")
        guard !FileManager.default.fileExists(atPath: done.path) else { return }
        // (A library the version before moved has no first labels left: one that looks like them was typed.)
        let movedBefore = FileManager.default.fileExists(atPath: root.appendingPathComponent(".labels-2").path)
        var changed = false
        for i in _records.indices {
            let r = _records[i], system = r.kind == .system ? r.mdxPath : nil
            guard let old = r.shortTitle, !old.isEmpty,
                  old == ShortTitle.languageLabel(title: r.title, systemIdentifier: system)
                    || (!movedBefore && old == ShortTitle.formerLabel(title: r.title, systemIdentifier: system)) else { continue }
            let new = ShortTitle.guess(title: r.title, systemIdentifier: system)
            if new != old { _records[i].shortTitle = new; changed = true }
        }
        if changed { save() }
        try? Data().write(to: done)
    }

    /// A file of Mot's that cannot be read as what it should be gets another name
    /// ("library.unreadable-20261208-173000.json"): nothing is written over it. Returns whether it got it (not: the
    /// file is to be left alone — nothing written in its place either).
    @discardableResult
    static func setAside(_ url: URL) -> Bool {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd-HHmmss"
        let name = url.deletingPathExtension().lastPathComponent + ".unreadable-" + f.string(from: Date()) + "." + url.pathExtension
        return (try? FileManager.default.moveItem(at: url, to: url.deletingLastPathComponent().appendingPathComponent(name))) != nil
    }

    /// What reading one of Dico's files found: its bytes; none — no file there (yet); or unreadable — a file is there and
    /// could not be read (its rights, the disk), which nothing is to be written over.
    enum FileRead { case data(Data), none, unreadable }

    static func read(_ url: URL) -> FileRead {
        do { return .data(try Data(contentsOf: url)) } catch {
            let e = error as NSError
            if e.domain == NSCocoaErrorDomain, e.code == NSFileReadNoSuchFileError { return .none }
            // (No such file, or no such folder — a file where the folder would be.)
            let posix = e.domain == NSPOSIXErrorDomain ? e : e.userInfo[NSUnderlyingErrorKey] as? NSError
            if posix?.domain == NSPOSIXErrorDomain, [Int(ENOENT), Int(ENOTDIR)].contains(posix?.code) { return .none }
            return .unreadable
        }
    }

    var fileURL: URL { root.appendingPathComponent("library.json") }
    var indexDirectory: URL { root.appendingPathComponent("Index", isDirectory: true) }
    func indexURL(_ id: String) -> URL { indexDirectory.appendingPathComponent("\(id).sqlite") }

    public static func id(for mdx: URL) -> String {
        let digest = SHA256.hash(data: Data(mdx.standardizedFileURL.path.utf8))
        return digest.prefix(6).map { String(format: "%02x", $0) }.joined()
    }

    /// Returns whether the list was written.
    @discardableResult
    private func save() -> Bool {
        // (Never over a list that could not be read.)
        guard !unread else { return false }
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        let written = (try? enc.encode(_records)).map { (try? $0.write(to: fileURL, options: .atomic)) != nil } ?? false
        // Asynchronously, after the caller releases the lock: a main-queue observer that reads the
        // library would otherwise wait for this (background) thread while it waits for the observer.
        DispatchQueue.main.async { [weak self] in
            NotificationCenter.default.post(name: .motLibraryChanged, object: self)
        }
        return written
    }

    // MARK: Access

    public func dictionary(_ id: String) -> MotDictionary? {
        lock.lock(); defer { lock.unlock() }
        if let d = cache[id] { return d }
        guard let r = _records.first(where: { $0.id == id }) else { return nil }
        do {
            let d: MotDictionary
            switch r.kind {
            case .mdict:
                func open() throws -> MDictDictionary {
                    try MDictDictionary(id: r.id, title: r.title, shortTitle: r.label, mdxURL: URL(fileURLWithPath: r.mdxPath),
                                        mddURLs: r.mddPaths.map { URL(fileURLWithPath: $0) }, indexURL: indexURL(r.id))
                }
                var m = try open()
                // (An index of an older format, or of another edition of the file: rebuilt at launch.)
                let checked = m.index.check(mdx: URL(fileURLWithPath: r.mdxPath))
                guard m.index.isCurrentFormat, checked.describes else {
                    _problems[id] = "index needs rebuilding"; return nil
                }
                // (Written since, and found to be what it was: recorded.)
                DictionaryIndex.note(index: indexURL(r.id), checked.notes)
                // (One made before what its files hold was recorded: recorded now, once.)
                if !m.index.knowsItsFiles,
                   DictionaryIndex.adopt(index: indexURL(r.id), mdx: URL(fileURLWithPath: r.mdxPath),
                                         mdds: (m.index.meta["mdds"] ?? "").split(separator: "\n", omittingEmptySubsequences: false).map(String.init).filter { !$0.isEmpty }) {
                    m = try open()
                }
                // (One made before what all of its file holds was recorded: that, once, in the background, while the file is
                // the one indexed — should it be away when another book of its title is imported, it tells the two apart.)
                if (m.index.meta["mdxWhole"] ?? "").isEmpty, FileManager.default.fileExists(atPath: r.mdxPath) {
                    Self.recordWhole(of: URL(fileURLWithPath: r.mdxPath), beside: indexURL(r.id), print: m.index.meta["mdxPrint"] ?? "",
                                     stamp: m.index.meta["mdxFileStamp"] ?? "")
                }
                d = m
            case .native:
                let n = try NativeDictionary(id: r.id, title: r.title, shortTitle: r.label, indexURL: indexURL(r.id))
                guard n.index.isCurrentFormat else { _problems[id] = "index needs rebuilding"; return nil }
                d = n
            case .system:
                guard let s = SystemDictionary(id: r.id, identifier: r.mdxPath, title: r.title, shortTitle: r.label) else {
                    _problems[id] = "not downloaded in Dictionary.app"
                    return nil
                }
                d = s
            }
            cache[id] = d
            _problems[id] = nil
            return d
        } catch {
            _problems[id] = "\(error)"
            return nil
        }
    }

    public var panelDictionaries: [MotDictionary] {
        return records.filter(\.inPanel).compactMap { dictionary($0.id) }
    }

    /// Why no dictionary answers in the popup (or in the window): none was set up yet (one is to be imported), none
    /// of those set up is switched on there (in the settings), or those switched on cannot be opened (a file that is
    /// gone, an index to be made again). Nil when one answers.
    public enum Absence: Sendable { case empty, off, unavailable }
    public func absence(inPopup: Bool) -> Absence? {
        let all = records
        let on = all.filter { inPopup ? $0.inPopup : $0.inPanel }
        if on.isEmpty {
            // (The Mac's own dictionaries are listed by themselves, switched off: with only those on the list and none
            // of them in use anywhere, nothing was set up yet.)
            return all.contains(where: { $0.kind != .system || $0.inPanel || $0.inPopup }) ? .off : .empty
        }
        return on.contains(where: { dictionary($0.id) != nil }) ? nil : .unavailable
    }

    public var popupDictionaries: [MotDictionary] {
        return records.filter(\.inPopup).compactMap { dictionary($0.id) }
    }

    // MARK: Changes

    /// Import (or re-index) an .mdx file. Runs synchronously; call off the main thread.
    @discardableResult
    public func importMDX(_ url: URL, progress: ((Double) -> Void)? = nil) throws -> DictionaryRecord {
        let mdx = url.standardizedFileURL
        let id = Library.id(for: mdx)
        let mdds = MDictDictionary.companionMDDs(for: mdx)
        try mayChange()
        lock.lock(); importing[id, default: 0] += 1; lock.unlock()
        defer { lock.lock(); importing[id, default: 1] -= 1; if importing[id] == 0 { importing[id] = nil; removedWhileImporting.remove(id) }; lock.unlock() }
        let stats = try DictionaryIndexBuilder.build(mdx: mdx, mdds: mdds, into: indexURL(id), progress: progress)
        let header = try MDictFile(url: mdx)
        lock.lock(); defer { lock.unlock() }
        // (Removed while it was read again: not put back, at the end of the list, as a new one.)
        if removedWhileImporting.contains(id) { try? FileManager.default.removeItem(at: indexURL(id)); throw LibraryError.removedMeanwhile }
        guard readAgain() else { throw LibraryError.listUnreadable }
        cache[id] = nil
        let before = _records
        var existing = _records.firstIndex(where: { $0.id == id })
        // The same dictionary from another place, its file gone from the old one ("File not found", and "Import it
        // again"): it takes that row — its label, where it is used, where it stands —, and the old index goes. (It was
        // added as another, the old row left as it was.) The same dictionary: what its old index says the file held is
        // what this one holds (`sameContent`) — not the title alone, which another book can have: it took the place of
        // one whose file was away for a while, its label and its settings, and that one was gone from the list; of
        // two away, the first in the list. One that can't be told, or of two that both could be, takes no row: a row of
        // its own, the others left as they are — each comes back with its file. (The review of 24f0deb, B04.)
        var replaced: String?
        if existing == nil, !header.title.isEmpty {
            let away = _records.indices.filter { i in
                _records[i].kind == .mdict && _records[i].title == header.title && !FileManager.default.fileExists(atPath: _records[i].mdxPath)
                    && Self.sameContent(indexURL(_records[i].id), indexURL(id)) == true
            }
            if away.count == 1 {
                existing = away[0]
                replaced = _records[away[0]].id
            }
        }
        // (A new one: a label no other dictionary has.)
        var shortTitle = existing.flatMap { _records[$0].shortTitle } ?? ShortTitle.guess(title: header.title)
        if existing == nil {
            let label = shortTitle ?? ShortTitle.direction(title: header.title, languages: stats.languages) ?? ShortTitle.shortened(header.title)
            if let other = ShortTitle.distinct(label, title: header.title, from: _records) { shortTitle = other }
        }
        let record = DictionaryRecord(id: id, title: header.title,
                                      shortTitle: shortTitle,
                                      kind: .mdict, mdxPath: mdx.path, mddPaths: mdds.map(\.path),
                                      inPanel: existing.map { _records[$0].inPanel } ?? true,
                                      inPopup: existing.map { _records[$0].inPopup } ?? true,
                                      entries: stats.entries, languages: stats.languages,
                                      addedAt: existing.map { _records[$0].addedAt } ?? Date())
        if let i = existing { _records[i] = record } else { _records.insert(record, at: placeForNew(record)) }
        // (Not on the list on the disk: not added — or it would be gone at the next launch, reported imported.)
        guard save() else { _records = before; throw LibraryError.listNotSaved }
        if let old = replaced {
            cache[old] = nil
            try? FileManager.default.removeItem(at: indexURL(old))
            try? FileManager.default.removeItem(at: MDictDictionary.chineseIndexURL(beside: indexURL(old)))
            try? FileManager.default.removeItem(at: Self.wholeURL(beside: indexURL(old)))
        }
        return record
    }

    /// Whether two indexes were made from files that hold the same: the digest of all of each, where both have it. Else
    /// two where their sizes, their counts of entries or the prints of their parts differ; one where the print read all of
    /// each. Nil: not to be told — an index gone, or one made before what all of its file held was recorded (a large
    /// file's print reads pieces of it, and another book as large, of as many entries, can differ between them only: two
    /// of a title, "苹果" in one and "橙子" in the other, were taken for one — the review of a979dbf, E11).
    static func sameContent(_ a: URL, _ b: URL) -> Bool? {
        guard let x = try? DictionaryIndex(url: a), let y = try? DictionaryIndex(url: b) else { return nil }
        if let p = whole(x, a), let q = whole(y, b) { return p == q }
        for key in ["mdxSize", "entries"] {
            if let p = x.meta[key], let q = y.meta[key], !p.isEmpty, !q.isEmpty, p != "0", q != "0", p != q { return false }
        }
        guard let p = x.meta["mdxPrint"], let q = y.meta["mdxPrint"], !p.isEmpty, !q.isEmpty else { return nil }
        if p != q { return false }
        guard let size = UInt64(p.prefix { $0 != ":" }), FilePrint.readsAll(size: size) else { return nil }
        return true
    }

    /// The digest of all of an index's file: the one it was made with, or the one recorded beside it since.
    static func whole(_ index: DictionaryIndex, _ url: URL) -> String? {
        if let w = index.meta["mdxWhole"], !w.isEmpty { return w }
        let w = (try? String(contentsOf: wholeURL(beside: url), encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return w.isEmpty ? nil : w
    }
    static func wholeURL(beside index: URL) -> URL { index.deletingPathExtension().appendingPathExtension("whole") }
    private static let wholeQueue = DispatchQueue(label: "local.dico.whole", qos: .utility)

    /// Records, beside an index that has it not, the digest of all of its file — read through once, in the background, and
    /// kept only if the file is still the one indexed (its print and the stamp the index has of it). Beside it, not in it:
    /// nothing is written to an index while it is read.
    static func recordWhole(of mdx: URL, beside index: URL, print: String, stamp: String) {
        let to = wholeURL(beside: index)
        wholeQueue.async {
            guard !print.isEmpty, !FileManager.default.fileExists(atPath: to.path) else { return }
            func same() -> Bool { FilePrint.of(mdx) == print && (stamp.isEmpty || FilePrint.stamp(mdx.path) == stamp) }
            guard same(), let w = FilePrint.whole(mdx), same(),
                  // (A large one with no stamp recorded: its print can't tell it is the file indexed.)
                  !stamp.isEmpty || FilePrint.readsAll(size: UInt64(print.prefix { $0 != ":" }) ?? .max) else { return }
            try? (w + "\n").write(to: to, atomically: true, encoding: .utf8)
        }
    }

    /// Another dictionary of the title of one just imported, whose file is away and that can't be told from it — the same
    /// book moved, or another as large of as many entries (`sameContent` nil) —: the one it was not put in the place of,
    /// for the user to say. Nil where none, or more than one, is.
    public func undecided(for id: String) -> DictionaryRecord? {
        lock.lock(); defer { lock.unlock() }
        guard let new = _records.first(where: { $0.id == id }), new.kind == .mdict, !new.title.isEmpty else { return nil }
        let away = _records.filter { r in
            r.id != id && r.kind == .mdict && r.title == new.title && !FileManager.default.fileExists(atPath: r.mdxPath)
                && Self.sameContent(indexURL(r.id), indexURL(id)) == nil
        }
        return away.count == 1 ? away[0] : nil
    }

    /// The dictionary `new` takes the place of `old`, whose file is away: its label, where it is used, where it stands;
    /// `old`'s index goes. (What the user says of one `undecided` found.) False where either is gone or the list can't be
    /// written.
    @discardableResult
    public func takePlace(of old: String, by new: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard readAgain(), let i = _records.firstIndex(where: { $0.id == old }), let j = _records.firstIndex(where: { $0.id == new }),
              !FileManager.default.fileExists(atPath: _records[i].mdxPath) else { return false }
        let before = _records
        var r = _records[j]
        r.shortTitle = _records[i].shortTitle
        r.inPanel = _records[i].inPanel
        r.inPopup = _records[i].inPopup
        r.addedAt = _records[i].addedAt
        _records[i] = r
        _records.remove(at: j)
        guard save() else { _records = before; return false }
        cache[old] = nil
        cache[new] = nil
        for url in [indexURL(old), MDictDictionary.chineseIndexURL(beside: indexURL(old)), Self.wholeURL(beside: indexURL(old))] {
            try? FileManager.default.removeItem(at: url)
        }
        return true
    }

    /// The list of dictionaries can be changed: read, or read again now. (Before an index is made: not made for nothing.)
    private func mayChange() throws {
        lock.lock(); defer { lock.unlock() }
        guard readAgain() else { throw LibraryError.listUnreadable }
    }

    /// Import (or replace) a converted open dictionary (scripts/convert output). Call off the main thread.
    @discardableResult
    public func importNative(_ source: URL, progress: ((Double) -> Void)? = nil) throws -> DictionaryRecord {
        let stem = source.deletingPathExtension().lastPathComponent.lowercased()
            .map { $0.isLetter || $0.isNumber || $0 == "-" ? String($0) : "-" }.joined()
        let id = "nat." + stem
        try mayChange()
        // An open dictionary is replaced in place: close it first.
        lock.lock(); cache[id] = nil; lock.unlock()
        let built = try NativeDictionaryBuilder.build(from: source, into: indexURL(id), progress: progress)
        lock.lock(); defer { lock.unlock() }
        guard readAgain() else { throw LibraryError.listUnreadable }
        cache[id] = nil
        let before = _records
        let existing = _records.firstIndex(where: { $0.id == id })
        let record = DictionaryRecord(id: id, title: built.meta["title"] ?? stem, shortTitle: built.meta["short"], kind: .native,
                                      mdxPath: "", inPanel: existing.map { _records[$0].inPanel } ?? true,
                                      inPopup: existing.map { _records[$0].inPopup } ?? true,
                                      entries: built.entries,
                                      languages: (built.meta["langs"] ?? "").split(separator: ",").map(String.init),
                                      addedAt: existing.map { _records[$0].addedAt } ?? Date(),
                                      source: built.meta["source"], license: built.meta["license"])
        if let i = existing { _records[i] = record } else { _records.insert(record, at: placeForNew(record)) }
        guard save() else { _records = before; throw LibraryError.listNotSaved }
        return record
    }

    private var dismissedURL: URL { root.appendingPathComponent("dismissed.json") }
    /// The macOS dictionaries the user removed; nil when their list is there and could not be read — then none is
    /// added back, and the list is not written over.
    private func readDismissed() -> Set<String>? {
        switch Self.read(dismissedURL) {
        case .none: return []
        case .unreadable: return nil
        case .data(let data): return Set((try? JSONDecoder().decode([String].self, from: data)) ?? [])
        }
    }
    private func writeDismissed(_ ids: Set<String>) { try? JSONEncoder().encode(ids.sorted()).write(to: dismissedURL, options: .atomic) }

    /// Adds the macOS dictionaries that are downloaded on this Mac and not listed yet (once each:
    /// one the user removed stays removed). Returns true when the list changed.
    @discardableResult
    public func syncSystemDictionaries() -> Bool {
        let installed = SystemDictionary.installed()
        lock.lock(); defer { lock.unlock() }
        guard readAgain(), let gone = readDismissed() else { return false }
        var changed = false
        for info in installed {
            let id = SystemDictionary.recordID(for: info.identifier)
            guard !gone.contains(id), !_records.contains(where: { $0.id == id }) else { continue }
            // Only dictionaries of the languages being learned (a Chinese monolingual dictionary
            // has nothing to say about an English or French word). They are listed switched off: the
            // imported dictionaries are the ones used, and these are turned on in the settings.
            guard info.languages.contains("en") || info.languages.contains("fr") else { continue }
            _records.append(DictionaryRecord(id: id, title: info.name,
                                             shortTitle: ShortTitle.guess(title: info.name, systemIdentifier: info.identifier),
                                             kind: .system, mdxPath: info.identifier, inPanel: false, inPopup: false,
                                             entries: 0, languages: info.languages, source: "macOS"))
            changed = true
        }
        if changed { save() }
        return changed
    }

    /// Brings back the macOS dictionaries that were removed from the list.
    public func restoreSystemDictionaries() {
        lock.lock(); writeDismissed([]); lock.unlock()
        syncSystemDictionaries()
    }

    public func remove(_ id: String) {
        lock.lock(); defer { lock.unlock() }
        guard readAgain() else { return }
        if _records.first(where: { $0.id == id })?.kind == .system, var gone = readDismissed() { gone.insert(id); writeDismissed(gone) }
        _records.removeAll { $0.id == id }
        cache[id] = nil
        if importing[id] != nil { removedWhileImporting.insert(id) }
        try? FileManager.default.removeItem(at: indexURL(id))
        try? FileManager.default.removeItem(at: Self.wholeURL(beside: indexURL(id)))
        let chinese = MDictDictionary.chineseIndexURL(beside: indexURL(id))
        try? FileManager.default.removeItem(at: chinese)
        // (The index of its Chinese being made: it is not put in place — see `buildChineseIndexes`.)
        try? FileManager.default.removeItem(at: chinese.appendingPathExtension("building"))
        save()
    }

    /// Makes, for each MDict dictionary in use, the index of the Chinese its entries give — where it is missing or
    /// its dictionary is another than the one it was made from. Reads every entry: call off the main thread.
    /// Returns what was made.
    @discardableResult
    public func buildChineseIndexes(progress: ((String, Double) -> Void)? = nil) -> [(title: String, stats: ChineseIndexBuilder.Stats)] {
        // One at a time: asked for at launch and after each import.
        chineseBuilding.lock(); defer { chineseBuilding.unlock() }
        var made: [(String, ChineseIndexBuilder.Stats)] = []
        for listed in records where listed.kind == .mdict && (listed.inPanel || listed.inPopup) {
            var r = listed
            // (Its dictionary imported again while the index of its Chinese was made — dropped in twice —: made again,
            // from the index made then. `ChineseIndexBuilder.IndexPutAside`)
            for tries in 1...3 {
                let url = MDictDictionary.chineseIndexURL(beside: indexURL(r.id)), label = r.label
                // With the files of pictures and sounds its index was made with (an Oxford dictionary's Chinese is filed
                // under the places its .mdd gives): the dictionaries as they were when this pass began can be older —
                // dropped in again meanwhile, another .mdd beside it, or none.
                let mdds = (try? DictionaryIndex(url: indexURL(r.id)))?.meta["mdds"].map { $0.split(separator: "\n").map(String.init) } ?? r.mddPaths
                // A reader of its own: the one the lookups use is not kept busy.
                guard let d = try? MDictDictionary(id: r.id, title: r.title, shortTitle: r.label, mdxURL: URL(fileURLWithPath: r.mdxPath),
                                                   mddURLs: mdds.map { URL(fileURLWithPath: $0) }, indexURL: indexURL(r.id)),
                      d.index.isCurrentFormat else { break }
                // (Made again between the two, with others: read again.)
                if let now = d.index.meta["mdds"], now != mdds.joined(separator: "\n") { if tries < 3 { continue }; break }
                // (Made before a row's line was kept beside its terms: made again — the one there is read meanwhile.)
                if let have = try? ChineseIndex(url: url), have.signature == ChineseIndexBuilder.signature(of: d.index), have.hasLines { break }
                do {
                    let stats = try ChineseIndexBuilder.build(for: d, into: url, progress: { progress?(label, $0) })
                    // (Removed while it was being made — the builder reads a file of its own —: not left behind in the folder.)
                    lock.lock(); let kept = _records.contains { $0.id == r.id }; lock.unlock()
                    guard kept else { try? FileManager.default.removeItem(at: url); break }
                    made.append((label, stats))
                    DispatchQueue.main.async { NotificationCenter.default.post(name: Self.chineseIndexesChanged, object: self) }
                } catch is ChineseIndexBuilder.IndexPutAside {
                    lock.lock(); let now = _records.first { $0.id == r.id }; lock.unlock()
                    if tries < 3, let now { r = now; continue }
                } catch {}
                break
            }
        }
        return made
    }

    public func move(_ id: String, to newIndex: Int) {
        lock.lock(); defer { lock.unlock() }
        guard readAgain(), let i = _records.firstIndex(where: { $0.id == id }) else { return }
        let r = _records.remove(at: i)
        _records.insert(r, at: max(0, min(newIndex, _records.count)))
        save()
    }

    public func update(_ id: String, _ change: (inout DictionaryRecord) -> Void) {
        lock.lock(); defer { lock.unlock() }
        guard readAgain(), let i = _records.firstIndex(where: { $0.id == id }) else { return }
        let label = _records[i].label
        change(&_records[i])
        // (An open dictionary carries its label: opened afresh with the new one.)
        if _records[i].label != label { cache[id] = nil }
        save()
    }
}
