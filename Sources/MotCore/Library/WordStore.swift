import Foundation

extension Notification.Name {
    public static let motWordsChanged = Notification.Name("MotWordsChanged")
    /// A list of words could not be written to the disk, or a change to one could not be, its file not read (told once,
    /// until one is written again).
    public static let motWordsNotSaved = Notification.Name("MotWordsNotSaved")
}

/// What was looked up (most recent first, one entry per word) and the starred words (生词本).
/// Kept as two small JSON files next to the library.
public final class WordStore: @unchecked Sendable {
    public struct Item: Codable, Equatable, Sendable {
        public var word: String
        public var time: Date
        /// The language the word was read in when it was looked up on the screen ("pain" under the French key, or
        /// in a French sentence): the window shows it in that language first. Nil: not known (typed in the window).
        /// The language alone, "en" — as `LanguageTag` reads what a list said.
        public var language: String?
        /// What the list the word was imported from said of its language, where that was more than `language` or other
        /// ("en-US", "English", "Klingon"): an export writes it back.
        public var tag: String?
        public init(word: String, time: Date, language: String? = nil, tag: String? = nil) {
            let read = LanguageTag.read(language)
            self.word = word; self.time = time; self.language = read.language; self.tag = tag ?? read.tag
        }
        /// Its language as a list is written: as it was said ("fr-CA", "French (Canada)"), where that says the language
        /// it is in; else the language ("fr"). (A language said otherwise before — read as none — and put right since was
        /// written back as it had been said, and read back in no language: F04.)
        public var written: String? {
            guard let tag else { return language }
            return language == nil || LanguageTag.read(tag).language == language ? tag : language
        }
    }

    public static let historyLimit = 3000
    private let lock = NSLock()
    private var _history: [Item] = []
    private var _starred: [Item] = []
    private let historyURL: URL
    private let starredURL: URL

    /// A change to a list of words, as it is made to the list in memory — and, the list's file not read yet, made again
    /// to what the file holds once it is. Returns whether the list changed.
    private typealias Change = (inout [Item]) -> Bool

    /// The lists whose file is there and could not be read (its rights, the disk) — or, damaged, could not be set aside:
    /// nothing is written over them. Each is read again before a change and when it is asked for (once a second at
    /// most); what changed meanwhile is shown, kept here, and made to what the file holds once it is read.
    /// (Taken for empty lists, one word starred was written over a whole list.)
    private var unread: [URL: [Change]] = [:]
    private var triedAt: [URL: Date] = [:]

    public init(root: URL) {
        historyURL = root.appendingPathComponent("history.json")
        starredURL = root.appendingPathComponent("starred.json")
        for url in [historyURL, starredURL] {
            if let items = Self.load(url) { put(items, url) } else { unread[url] = []; triedAt[url] = Date() }
        }
    }

    /// The words of a list's file: none with no file yet, or one set aside that this version cannot read; nil when the file
    /// is there and could not be read, or could not be set aside.
    private static func load(_ url: URL) -> [Item]? {
        switch Library.read(url) {
        case .none: return []
        case .unreadable: return nil
        case .data(let data):
            let dec = JSONDecoder()
            dec.dateDecodingStrategy = .iso8601
            if let items = try? dec.decode([Item].self, from: data) { return read(items) }
            // Not a list of words as this version writes it (damaged, or a newer version's): kept under another
            // name, or the next word looked up would be written over it as a list of one.
            return Library.setAside(url) ? [] : nil
        }
    }

    /// A list as this version keeps it: each word's language as `LanguageTag` reads it, what was said kept beside it —
    /// and a word saved twice in one language, as its languages are now read ("pain" in "en" and in "en-us", the second
    /// saved by ⌘D from a page its "en-us" did not match: E05), once, at the earlier time.
    static func read(_ items: [Item]) -> [Item] {
        var out: [Item] = [], at: [String: Int] = [:], merged = false
        for var item in items {
            if let l = item.language {
                let read = LanguageTag.read(l)
                if read.language != l { item.language = read.language; item.tag = item.tag ?? read.tag }
            } else if let t = item.tag, let l = LanguageTag.read(t).language {
                // (A language as a list said it, read now — "French (Canada)" —: the word is in it. F04)
                item.language = l
            }
            let k = item.word + "\u{1}" + (item.language ?? "")
            if let i = at[k] {
                if item.time < out[i].time { out[i].time = item.time }
                if out[i].tag == nil { out[i].tag = item.tag }
                merged = true
                continue
            }
            at[k] = out.count
            out.append(item)
        }
        // (Newest first, as the list is kept; those of one moment in the order they were in.)
        guard merged else { return out }
        return out.enumerated().sorted { $0.element.time != $1.element.time ? $0.element.time > $1.element.time : $0.offset < $1.offset }.map(\.element)
    }

    /// A language said to the list ("en-US", "English"): the language alone.
    private static func base(_ language: String?) -> String? { language.flatMap { LanguageTag.read($0).language ?? $0 } }

    private func list(_ url: URL) -> [Item] { url == starredURL ? _starred : _history }
    private func put(_ items: [Item], _ url: URL) { if url == starredURL { _starred = items } else { _history = items } }

    /// Under the lock: a list whose file could not be read, read again (`soon`: unless tried within the second) — and once it
    /// is, the changes made meanwhile made to what it holds. Says whether it was read now, and whether it is to be written.
    private func readAgain(_ url: URL, soon: Bool = false) -> (read: Bool, write: Bool) {
        guard let held = unread[url] else { return (false, false) }
        if soon, let t = triedAt[url], Date().timeIntervalSince(t) < 1 { return (false, false) }
        triedAt[url] = Date()
        guard var items = Self.load(url) else { return (false, false) }
        var changed = false
        for change in held { if change(&items) { changed = true } }
        put(items, url)
        unread[url] = nil; triedAt[url] = nil
        // What was held changed nothing (a word saved that the file had): the list is what the disk holds — nothing of
        // it unwritten. (It stayed "not saved", the disk and the list the same: B01.)
        if !changed { unwritten.remove(url) }
        return (true, changed)
    }

    /// `read`: a list whose file could not be read, read now and as the disk has it — what is shown of it is to follow.
    private enum Outcome { case write([Item]), held(first: Bool), read, nothing }

    /// Under the lock: a change made to a list — its file read again first, if it could not be read. `decide` is given the
    /// list as it was shown, before that, and says the change: a word shown not saved and saved is not taken out of a
    /// file that turns out to have it. (Decided on the list read anew, "Save" removed the word: B01.)
    private func make(_ url: URL, _ decide: ([Item]) -> Change) -> Outcome {
        let change = decide(list(url))
        let again = readAgain(url)
        var items = list(url)
        let changed = change(&items)
        if changed { put(items, url) }
        if unread[url] != nil {
            guard changed else { return .nothing }
            unread[url]?.append(change)
            let first = unwritten.isEmpty
            unwritten.insert(url)
            return .held(first: first)
        }
        if changed || again.write { return .write(items) }
        return again.read ? .read : .nothing
    }

    private func finish(_ url: URL, _ outcome: Outcome) {
        switch outcome {
        case .write(let items): save(items, to: url)
        case .held(let first):
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: .motWordsChanged, object: self)
                if first { NotificationCenter.default.post(name: .motWordsNotSaved, object: self) }
            }
        case .read: DispatchQueue.main.async { NotificationCenter.default.post(name: .motWordsChanged, object: self) }
        case .nothing: break
        }
    }

    /// What a list says now (its file read again if it could not be, and was not tried within the second).
    private func reading<T>(_ url: URL, _ body: ([Item]) -> T) -> T {
        lock.lock()
        let again = readAgain(url, soon: true)
        let items = list(url)
        let result = body(items)
        lock.unlock()
        if again.write { save(items, to: url) } else if again.read { finish(url, .read) }
        return result
    }

    /// The lists whose last writing failed (a full disk, a folder that cannot be written), and those with changes not
    /// written because their file could not be read. They are whole in memory, and written with the next change.
    private var unwritten = Set<URL>()
    /// Something looked up or starred is not on the disk.
    public var isUnsaved: Bool { lock.lock(); defer { lock.unlock() }; return !unwritten.isEmpty }

    private func write(_ items: [Item], to url: URL) -> Bool {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let data = try? enc.encode(items) else { return false }
        return (try? data.write(to: url, options: .atomic)) != nil
    }

    private func save(_ items: [Item], to url: URL) {
        let written = write(items, to: url)
        lock.lock()
        let first = !written && unwritten.isEmpty
        if written { unwritten.remove(url) } else { unwritten.insert(url) }
        // (The other list, where it was not written: with this one — not one whose file could not be read.)
        let other = url == starredURL ? historyURL : starredURL
        let again = written && unwritten.contains(other) && unread[other] == nil ? list(other) : nil
        lock.unlock()
        if let again, write(again, to: other) { lock.lock(); unwritten.remove(other); lock.unlock() }
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .motWordsChanged, object: self)
            // Said once: what is starred from here on would be gone with the app, and looks kept.
            if first { NotificationCenter.default.post(name: .motWordsNotSaved, object: self) }
        }
    }

    public var history: [Item] { reading(historyURL) { $0 } }
    public var starred: [Item] { reading(starredURL) { $0 } }

    /// A word of the history is the word as it is written, as a saved word is: "US" read after "us" is another word,
    /// listed apart ("May" and "may", "Polish" and "polish" too).
    private static func same(_ a: String, _ b: String) -> Bool { a == b }

    /// The language a word was last read in: its own, else that of the same word written otherwise ("Pain" at the head
    /// of a sentence, as "pain" was read).
    private static func knownLanguage(of word: String, in history: [Item]) -> String? {
        if let own = history.first(where: { same($0.word, word) }) { return own.language }
        return history.first { $0.word.compare(word, options: [.caseInsensitive]) == .orderedSame }?.language
    }

    /// A lookup: the word moves to the top (it is listed once, at its latest time).
    /// - Parameter language: the language it was read in; nil leaves what is known of it as it is.
    public func record(_ word: String, language said: String? = nil, at time: Date = Date()) {
        let language = Self.base(said)
        let w = word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !w.isEmpty, w.count <= WordList.longest else { return }
        lock.lock()
        let outcome = make(historyURL) { _ in { list in
            if let first = list.first, Self.same(first.word, w), time.timeIntervalSince(first.time) < 60 {
                // (The same word again within the minute: only its language may be news.)
                guard let language, first.language != language else { return false }
                list[0].language = language
                return true
            }
            let known = language ?? Self.knownLanguage(of: w, in: list)
            list.removeAll { Self.same($0.word, w) }
            list.insert(Item(word: w, time: time, language: known), at: 0)
            if list.count > Self.historyLimit { list.removeLast(list.count - Self.historyLimit) }
            return true
        } }
        lock.unlock()
        finish(historyURL, outcome)
    }

    /// The language a word of the history was last read in on the screen, when that is known.
    public func language(of word: String) -> String? {
        reading(historyURL) { Self.knownLanguage(of: word, in: $0) }
    }

    public func removeFromHistory(_ word: String) {
        lock.lock()
        let outcome = make(historyURL) { _ in { list in
            let count = list.count
            list.removeAll { Self.same($0.word, word) }
            return list.count != count
        } }
        lock.unlock()
        finish(historyURL, outcome)
    }

    /// A saved word is the word as it is written — "us" is not "US", nor "May" "may" — in its language, where the
    /// language of both is known: "pain" saved from a French page is not the English "pain".
    private static func saved(_ item: Item, is word: String, _ language: String?) -> Bool {
        item.word == word && (item.language == nil || language == nil || item.language == language)
    }

    /// - Parameter language: of the page that shows the word; nil: in whichever language it was saved.
    public func isStarred(_ word: String, language: String? = nil) -> Bool {
        let language = Self.base(language)
        return reading(starredURL) { $0.contains { Self.saved($0, is: word, language) } }
    }

    /// The saved word a removal takes away: the one saved in this language; else, the language said, the one saved before
    /// languages were kept (none); the language not said, the word's only one. Never two: "chat" saved in English and in
    /// French loses one of them — or, which one not said, neither.
    private static func removable(_ word: String, _ language: String?, in list: [Item]) -> Int? {
        if let i = list.firstIndex(where: { $0.word == word && $0.language == language }) { return i }
        if language != nil { return list.firstIndex { $0.word == word && $0.language == nil } }
        let all = list.indices.filter { list[$0].word == word }
        return all.count == 1 ? all[0] : nil
    }

    /// The languages a word is saved in, as `removable` tells them apart: more than one, and none saved before
    /// languages were kept, is a word a removal with no language said cannot take out by itself — which one is asked.
    public func ambiguousLanguages(of word: String) -> [String] {
        reading(starredURL) { list in
            let all = list.filter { $0.word == word }
            guard all.count > 1, !all.contains(where: { $0.language == nil }) else { return [] }
            return all.compactMap(\.language)
        }
    }

    /// Returns the new state: whether the word is saved (in that language) now.
    /// - Parameter language: the language of the page the word is saved from, kept with it: the saved word opens in it.
    ///   A word saved in two languages, toggled with none said (a page of no language): neither is taken out — which,
    ///   the caller asks (`ambiguousLanguages`); it stays saved.
    @discardableResult
    public func toggleStar(_ word: String, language said: String? = nil, at time: Date = Date()) -> Bool {
        let language = Self.base(said)
        let w = word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !w.isEmpty, w.count <= WordList.longestSaved else { return false }
        lock.lock()
        // What the list shows decides: the word taken out (the one `unstar` would take, never the first of two by chance)
        // or put in. Made again to a file read later, that is what is made there — not the other way round.
        let outcome = make(starredURL) { shown in Self.starring(w, !shown.contains(where: { Self.saved($0, is: w, language) }), language, time) }
        let now = _starred.contains { Self.saved($0, is: w, language) }
        lock.unlock()
        finish(starredURL, outcome)
        return now
    }

    /// The word saved, or not, as the window said it would be ("Save “apple”", "Unsave “apple”"): saved, a word the list
    /// has stays as it is — however the list was shown; not saved, the one `unstar` would take goes. Returns whether
    /// the word is saved (in that language) now. (A toggle, a word shown not saved and read back from its file saved was
    /// taken out by "Save": B01.)
    @discardableResult
    public func setStarred(_ word: String, _ saved: Bool, language said: String? = nil, at time: Date = Date()) -> Bool {
        let language = Self.base(said)
        let w = word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !w.isEmpty, w.count <= WordList.longestSaved else { return false }
        lock.lock()
        let outcome = make(starredURL) { _ in Self.starring(w, saved, language, time) }
        let now = _starred.contains { Self.saved($0, is: w, language) }
        lock.unlock()
        finish(starredURL, outcome)
        return now
    }

    /// The change that saves a word, or takes it out: one a list that has it already, or lacks it, is not changed by.
    private static func starring(_ w: String, _ save: Bool, _ language: String?, _ time: Date) -> Change {
        save
            ? { list in
                guard !list.contains(where: { Self.saved($0, is: w, language) }) else { return false }
                list.insert(Item(word: w, time: time, language: language), at: 0)
                return true }
            : { list in
                guard let i = Self.removable(w, language, in: list) else { return false }
                list.remove(at: i)
                return true }
    }

    /// Words put in the starred list at once (an import), each at its own time: those not in it yet. Returns how many.
    @discardableResult
    public func star(_ items: [(word: String, time: Date, language: String?)]) -> Int { importStarred(items).added }

    /// What an import made of its words: how many were added; and those a word saved already stood for although the list
    /// said their language otherwise, in a way read as no language — kept once, as saved ("pain" in "Klingon", saved in
    /// "Elvish"): the word and what the list said. (They were left out with nothing said: F04.)
    public struct Imported: Equatable, Sendable {
        public var added = 0
        public var keptOnce: [(word: String, said: String)] = []
        /// Those added whose language the list said in a way read as none ("Klingon", "English, French"): each saved as
        /// its own word, in no language, with what the list said — and that is said. (Such a word was taken for one saved
        /// with no language said, which the next line of the same word in French "completed": one "pain", French, at the
        /// other's date. The review of 002d542, G01.)
        public var unknown: [(word: String, said: String)] = []
        public static func == (a: Imported, b: Imported) -> Bool {
            func all(_ l: [(word: String, said: String)]) -> [String] { l.map { $0.word + "\u{1}" + $0.said } }
            return a.added == b.added && all(a.keptOnce) == all(b.keptOnce) && all(a.unknown) == all(b.unknown)
        }
    }

    public func importStarred(_ items: [(word: String, time: Date, language: String?)]) -> Imported {
        var done = Imported()
        lock.lock()
        let outcome = make(starredURL) { _ in { list in
            let (n, completed, kept, unknown) = Self.merge(items, into: &list)
            done = Imported(added: n, keptOnce: kept, unknown: unknown)
            return n > 0 || completed
        } }
        lock.unlock()
        finish(starredURL, outcome)
        return done
    }

    /// `star`'s words put in a list: how many were added, whether one saved before got its language, those kept once
    /// (`Imported.keptOnce`) and those added in a language not read (`Imported.unknown`).
    private static func merge(_ items: [(word: String, time: Date, language: String?)], into list: inout [Item])
        -> (Int, Bool, [(word: String, said: String)], [(word: String, said: String)]) {
        var added = 0, completed = false
        var kept: [(word: String, said: String)] = [], unknown: [(word: String, said: String)] = []
        // (What is there, looked up rather than gone through for each word: a list of 16,000 took seconds.)
        func key(_ w: String, _ l: String?) -> String { w + "\u{1}" + (l ?? "") }
        var there = Set(list.map { key($0.word, $0.language) })
        var words = Set(list.map(\.word))
        // Saved with no language said — before languages were kept, or from a list that said none of it ("", "unknown") —:
        // `legacy`. Saved from a list that said one, in a way read as none ("Klingon", "English, French"): `unread`, and
        // only those that were there before this list.
        var legacy: [String: [Int]] = [:], unread: [String: Int] = [:]
        for (k, item) in list.enumerated() where item.language == nil {
            if LanguageTag.saysNone(item.tag) { legacy[item.word, default: []].append(k) } else { unread[item.word] = k }
        }
        for given in items {
            // (Its language read as the list's are: "en-US" is English, kept as said beside it. E05)
            let read = LanguageTag.read(given.language)
            let i = (word: given.word, time: given.time, language: read.language, tag: read.tag)
            let w = i.word.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !w.isEmpty, w.count <= WordList.longestSaved else { continue }
            guard !there.contains(key(w, i.language)) else {
                // (Two languages not read in one list — "Klingon", then "Elvish" —: the word saved in the first stands for
                // the second, and that is said: the second was left out with nothing said. F04)
                if i.language == nil, let said = i.tag, !LanguageTag.saysNone(said), !list.contains(where: { $0.word == w && $0.tag == said }),
                   !kept.contains(where: { $0.word == w && $0.said == said }) { kept.append((w, said)) }
                continue
            }
            // One saved with no language said is this word: it gets the language the list says, and the word in another
            // language the list has is added beside it ("pain" of no language, a list of English and French "pain": the
            // two). (Taken for the word in any language, it kept the list's languages out.)
            // One whose language a list said, and was not read, is a word of its own — not this one: "pain" in "Klingon"
            // and the French "pain" of the next line are two, each at its date. Put right only by a list read later that
            // has the word at the very moment it was saved: the same list, its language said otherwise ("Québécois",
            // then "fr-CA"). (G01)
            let unsaid = legacy[w]?.first
            let putRight = unsaid == nil ? unread[w].flatMap { list[$0].time == i.time ? $0 : nil } : nil
            if let l = i.language, let k = unsaid ?? putRight {
                list[k].language = l
                // (Its language as this list says it, which is what an export writes back: the language said before and
                // read as none — "French (Canada)" — was, and the backup was read back in no language. F04)
                list[k].tag = i.tag
                if unsaid != nil {
                    legacy[w]?.removeFirst()
                    if legacy[w]?.isEmpty == true { legacy[w] = nil }
                } else {
                    unread[w] = nil
                }
                if !list.contains(where: { $0.word == w && $0.language == nil }) { there.remove(key(w, nil)) }
                there.insert(key(w, l))
                completed = true
                continue
            }
            if i.language == nil {
                if LanguageTag.saysNone(i.tag) {
                    // (A list that says no language: a word saved in any is there.)
                    if words.contains(w) { continue }
                    legacy[w, default: []].append(list.count)
                } else if let said = i.tag {
                    // (One it says in a way not read: saved as the list has it, beside the word in another language —
                    // and said. Left out, as stood for by the word saved already, in one order of two lines; a word of
                    // its own in the other.)
                    unknown.append((w, said))
                }
            }
            list.append(Item(word: w, time: i.time, language: i.language, tag: i.tag))
            there.insert(key(w, i.language)); words.insert(w)
            added += 1
        }
        // (Newest first; those of one moment in the order they were in.)
        list = list.enumerated().sorted { $0.element.time != $1.element.time ? $0.element.time > $1.element.time : $0.offset < $1.offset }.map(\.element)
        return (added, completed, kept, unknown)
    }

    /// Takes one saved word away (see `removable`): the list's row in its own language, nothing more. Returns whether one was.
    @discardableResult
    public func unstar(_ word: String, language said: String? = nil) -> Bool {
        let language = Self.base(said)
        var removed = false
        lock.lock()
        let outcome = make(starredURL) { _ in { list in
            guard let i = Self.removable(word, language, in: list) else { return false }
            list.remove(at: i)
            removed = true
            return true
        } }
        lock.unlock()
        finish(starredURL, outcome)
        return removed
    }

    /// Items grouped by calendar day, newest day first: "今天", "昨天", "12月3日", "2025年12月3日".
    public static func dayGroups(_ items: [Item], now: Date = Date(), calendar: Calendar = .current) -> [(title: String, items: [Item])] {
        var groups: [(title: String, items: [Item])] = []
        var currentDay: Date?
        let today = calendar.startOfDay(for: now)
        for item in items {
            let day = calendar.startOfDay(for: item.time)
            if day != currentDay {
                currentDay = day
                let diff = calendar.dateComponents([.day], from: day, to: today).day ?? 0
                let c = calendar.dateComponents([.year, .month, .day], from: day)
                let title: String
                let month = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"][max(0, min(11, (c.month ?? 1) - 1))]
                if diff == 0 { title = "Today" }
                else if diff == 1 { title = "Yesterday" }
                else if c.year == calendar.component(.year, from: now) { title = "\(month) \(c.day ?? 0)" }
                else { title = "\(month) \(c.day ?? 0), \(c.year ?? 0)" }
                groups.append((title, []))
            }
            groups[groups.count - 1].items.append(item)
        }
        return groups
    }
}
