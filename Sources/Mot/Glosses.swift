import AppKit
import MotCore

/// What a list's row says beside a word, in the window's lists and the popup's: the Chinese of its first senses, from
/// the dictionaries' index of their Chinese at once; else — read in the background, the row drawn again when it is
/// known — the Chinese of the word it is a form of, or the first line of its entries (Chinese, else English: a
/// meaning). Kept while the library stays as it is.
@MainActor
final class Glosses {
    private let engine: LookupEngine
    private let dictionaries: () -> [MotDictionary]
    private var known: [String: String] = [:]
    /// The language each word's gloss was read in, where its row says none: the page its row opens, and the language it
    /// counts as read in (the review of 9dcfabb, F06: "mange" said 吃, French, and a click on it opened the English
    /// mange; "pain" said 疼痛, and the history kept it French). Kept when the glosses are read again, until they are.
    private var readIn: [String: String] = [:]
    /// What was known before it was forgotten: said meanwhile, until it is read again — the rows on show keep what
    /// they say. (They went blank for a second or two when a dictionary just imported had its Chinese indexed, and at
    /// each change of the library.)
    private var before: [String: String] = [:]
    private var reading: Set<String> = []
    private let wanted = Wanted()
    private let queue = DispatchQueue(label: "mot.glosses", qos: .userInitiated)
    /// A gloss read in the background is known: the rows that show the word are drawn again.
    var onRead: ((_ word: String, _ language: String?) -> Void)?

    init(engine: LookupEngine, dictionaries: @escaping () -> [MotDictionary]) {
        self.engine = engine
        self.dictionaries = dictionaries
        for name in [Notification.Name.motLibraryChanged, Library.chineseIndexesChanged] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.forget() }
            }
        }
    }

    /// Another library, or its Chinese indexed anew: read again. (What the rows on show are waiting for is read again,
    /// from the dictionaries there are now: a dictionary's Chinese indexed a few seconds after its import had left the
    /// window's rows without what they say, until the next word typed.)
    func forget() {
        before.merge(known) { now, _ in now }
        if before.count > 20000 { before = known }
        known = [:]
        reading = []
        generation += 1
    }
    /// How many times what was known was forgotten: a gloss read from the dictionaries there were before is not kept.
    private var generation = 0

    /// Another list is shown: what was asked for the last one and is not read yet is not read (a word typed past).
    func newList() { wanted.clear() }

    /// The word's gloss as far as it is known: "" for none, nil while it is read (`onRead` says when it is known) —
    /// while it is read again, what it was.
    /// `language`: a row's that says it ("pain  FR"), its dictionaries only.
    func gloss(of word: String, language: String? = nil) -> String? {
        let name = Self.name(word, language)
        if let g = known[name] { return g }
        // (A word of two languages, its row saying neither, is read as the lookup reads it: in the background.)
        let scope = engine.glossScope(of: word, in: dictionaries(), language: language)
        let dicts = scope.dicts, hint = scope.language
        if let hint, let g = engine.indexedGloss(of: word, in: dicts) { remember(name, g, language: hint); return g }
        wanted.insert(name)
        guard reading.insert(name).inserted else { return before[name] }
        let engine = engine, wanted = wanted, asked = generation
        queue.async { [weak self] in
            // (Shown no longer, typed past: not read; asked for again, it is.)
            let read = wanted.contains(name) ? engine.readGlossAndLanguage(of: word, in: dicts, hint: hint) : nil
            let g = read?.gloss
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    // (Read from the dictionaries before a change — one removed meanwhile —: not kept; read again from
                    // those there are now, if its row is still shown.)
                    guard let self else { return }
                    guard asked == self.generation else {
                        // (Known at once now — from a Chinese index just made —: the row drawn again with it.)
                        if wanted.contains(name), !self.reading.contains(name), self.gloss(of: word, language: language) != nil {
                            self.onRead?(word, language)
                        }
                        return
                    }
                    self.reading.remove(name)
                    // (Passed over, then shown again before this: read now.)
                    guard let g else { if wanted.contains(name) { _ = self.gloss(of: word, language: language) }; return }
                    self.remember(name, g, language: read?.language)
                    self.onRead?(word, language)
                }
            }
        }
        return before[name]
    }

    /// A row found by a Chinese word: the definition that gives it (`LookupEngine.rowGloss`), as the window's row says it
    /// — not what the word's entry says first: "dairy" under 牛奶 is "adj. 牛奶的；奶制的；乳品的", not its noun's, and
    /// "pressure" under 压强 its physics, not "催促；紧张；压力" (the quick lookup's rows said those: the review of 24f0deb,
    /// B07). "" while it is read (`onRead` says when it is known); nil where it cannot be read — the word's own gloss then.
    func gloss(of match: LookupEngine.ChineseMatch) -> String? {
        let name = Self.name(match)
        func said(_ g: String) -> String? { g == "\u{0}" ? nil : g }
        if let g = known[name] { return said(g) }
        wanted.insert(name)
        guard reading.insert(name).inserted else { return before[name].map(said) ?? "" }
        let engine = engine, wanted = wanted, asked = generation, dicts = dictionaries()
        queue.async { [weak self] in
            // (Shown no longer, typed past: not read.)
            let g = wanted.contains(name) ? engine.rowGloss(of: match, in: dicts) ?? "\u{0}" : nil
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    // (Read from the dictionaries before a change: not kept; read again, if its row is still shown.)
                    guard asked == self.generation else {
                        if wanted.contains(name), !self.reading.contains(name), self.gloss(of: match) != "" { self.onRead?(match.word, match.language) }
                        return
                    }
                    self.reading.remove(name)
                    guard let g else { if wanted.contains(name) { _ = self.gloss(of: match) }; return }
                    self.remember(name, g)
                    self.onRead?(match.word, match.language)
                }
            }
        }
        return before[name].map(said) ?? ""
    }

    private static func name(_ m: LookupEngine.ChineseMatch) -> String {
        ["\u{2}", m.word, m.language ?? "", m.dictionary, m.term, String(m.sense)].joined(separator: "\u{1}")
    }

    /// Tests: what is known of a word, nothing read for it.
    func known(_ word: String, language: String? = nil) -> String? { known[Self.name(word, language)] }

    /// The language a row's word is in, as its gloss says it: the row's own ("pain  FR"); else the one its gloss was
    /// read in ("mange" said 吃: French). nil while it is not known — the lookup's own then.
    func language(of word: String, language: String? = nil) -> String? {
        language ?? readIn[Self.name(word, nil)]
    }

    private func remember(_ name: String, _ g: String, language: String? = nil) {
        if known.count > 20000 { known = [:] }
        if readIn.count > 20000 { readIn = [:] }
        known[name] = g
        readIn[name] = language
        before[name] = nil
    }

    private static func name(_ word: String, _ language: String?) -> String {
        language.map { word + "\u{1}" + $0 } ?? word
    }

    /// The words still asked for, read from the queue that reads them.
    private final class Wanted: @unchecked Sendable {
        private let lock = NSLock()
        private var names = Set<String>()
        func insert(_ n: String) { lock.lock(); names.insert(n); lock.unlock() }
        func contains(_ n: String) -> Bool { lock.lock(); defer { lock.unlock() }; return names.contains(n) }
        func clear() { lock.lock(); names.removeAll(); lock.unlock() }
    }
}
