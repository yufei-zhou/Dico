import AppKit
import NaturalLanguage
import MotCore

/// What a word read was meant as where no dictionary has it as written ("Did you mean"), as the Mac's own spelling
/// has it — on the Mac: nothing leaves it.
@MainActor public enum Spelling {
    public struct Guesses: Equatable, Sendable {
        /// The word the guesses are for, as written: without an elided article ("l'eleve") or a possessive's "'s".
        public var written: String
        /// What it may have been meant as, best first, each an entry of the dictionaries: the ways of putting accents
        /// on its letters where a dictionary has one ("tres": très), else two at most.
        public var words: [String]
        /// The one sure enough to be shown at once in its place (nil: none is; they are only offered).
        public var sure: String?
    }

    /// The guesses for a word the spelling takes for a misspelling in each of `languages`. Nil for a word it knows
    /// (a name, "gonna"), one known in a language it may be in instead (`unless`: "chien" read as English), a name
    /// (capitalised inside its sentence, or read as one at its start; typed alone, capitalised: "Venmo" is no slip for
    /// venom), and one too short or odd to guess at.
    /// - Parameters:
    ///   - word: as read. An elided article and a possessive's "'s" are left out here.
    ///   - range: where it stands in `text` (UTF-16), so that the spelling reads its sentence. Nil: the word alone (typed).
    ///   - resolve: the headword of the entry a guess opens in that language's dictionaries; nil where none has it.
    public static func guesses(for word: String, at range: NSRange? = nil, in text: String? = nil, languages: [String],
                               unless others: [String] = [],
                               resolve: (_ guess: String, _ language: String) -> String?) -> Guesses? {
        guard !languages.isEmpty, let (w, r) = core(of: word, at: range) else { return nil }
        if isName(w, at: r, in: text) { return nil }
        let sc = NSSpellChecker.shared
        let have = Set(sc.availableLanguages)
        // (Known in a language it may be in instead: the key's language may not be the text's.)
        for l in others where checkers(of: l).contains(where: { have.contains($0) && !misspelt(w, in: $0) }) { return nil }
        var candidates: [Candidate] = [], checked = false
        for l in languages {
            // (A language the Mac cannot spell — the Chinese of a dictionary imported — is passed over.)
            let own = checkers(of: l).filter(have.contains)
            guard let main = own.first else { continue }
            // (A word one of its spellings knows: no misspelling.)
            guard own.allSatisfy({ misspelt(w, in: $0) }) else { return nil }
            checked = true
            let (t, wr) = text.flatMap { t in r.map { (t, $0) } } ?? (w, NSRange(location: 0, length: (w as NSString).length))
            if let c = sc.correction(forWordRange: wr, in: t, language: main, inSpellDocumentWithTag: 0) {
                candidates.append(Candidate(word: c, language: l, correction: true))
            }
            for g in sc.guesses(forWordRange: wr, in: t, language: main, inSpellDocumentWithTag: 0) ?? [] {
                candidates.append(Candidate(word: g, language: l, correction: false))
            }
        }
        return checked ? choose(for: w, from: candidates, resolve: resolve) : nil
    }

    /// A word found as another by a rule of its endings, though the spelling of that word's language knows no such word
    /// ("thier", found as thy the way "happier" is found as happy): the spelling's own corrections that are a slip of
    /// typing away — a letter left out ("studing"), one too many ("writting"), two side by side swapped ("thier") — one
    /// in each of `languages` at most. Empty where the entry found stands: no such correction, one that changes a
    /// letter, its own letters with accents ("etudiants", found as étudiant), a word a language it may be in instead
    /// knows (`unless`), a name, an irregular verb's past made as a regular one's ("catched" is catch's, not watched nor
    /// cached; "runned", run's).
    public static func slips(for word: String, at range: NSRange? = nil, in text: String? = nil, languages: [String],
                             unless others: [String] = []) -> [String] {
        guard !languages.isEmpty, let (w, r) = core(of: word, at: range), !isName(w, at: r, in: text), !knows(w, in: others)
        else { return [] }
        // A learner's past of an irregular verb is that verb's, whatever the spelling makes of it ("catched": catch, which
        // the page says is caught — not cached, a letter less, as the Mac's spelling sometimes has it).
        if languages.contains("en"), FormTags.learnersPast(of: w) != nil { return [] }
        let sc = NSSpellChecker.shared, have = Set(sc.availableLanguages), key = Fold.key(w)
        var out: [String] = []
        for l in languages {
            let own = checkers(of: l).filter(have.contains)
            guard let main = own.first else { continue }
            guard own.allSatisfy({ misspelt(w, in: $0) }) else { return [] }
            let (t, wr) = text.flatMap { t in r.map { (t, $0) } } ?? (w, NSRange(location: 0, length: (w as NSString).length))
            guard let c = sc.correction(forWordRange: wr, in: t, language: main, inSpellDocumentWithTag: 0) else { continue }
            // (Its own letters with accents: a word of that language, found as it is meant.)
            if Fold.key(c) == key { return [] }
            if c.allSatisfy(\.isLetter), slip(Fold.key(c), key) { out.append(c) }
        }
        return out
    }

    /// One letter left out or one too many, or two side by side swapped.
    nonisolated static func slip(_ a: String, _ b: String) -> Bool {
        swapped(a, b) || (abs(a.count - b.count) == 1 && distance(a, b) == 1)
    }

    /// True when the Mac's spelling of one of `languages` knows the word as written ("chien" in French).
    public static func knows(_ word: String, in languages: [String]) -> Bool {
        let have = Set(NSSpellChecker.shared.availableLanguages)
        return languages.contains { l in checkers(of: l).contains { have.contains($0) && !misspelt(word, in: $0) } }
    }

    /// The spellings a language is checked in: English in American and in British spelling, so that neither "color"
    /// nor "colour" is a misspelling.
    nonisolated static func checkers(of language: String) -> [String] {
        let l = String(language.prefix(2))
        return l == "en" ? ["en", "en_GB"] : [l]
    }

    private static func misspelt(_ w: String, in language: String) -> Bool {
        NSSpellChecker.shared.checkSpelling(of: w, startingAt: 0, language: language, wrap: false, inSpellDocumentWithTag: 0,
                                            wordCount: nil).location != NSNotFound
    }

    /// The word to spell and where it stands: without an elided article ("l'eleve") or a possessive's "'s"
    /// ("goverment's"). Nil where there is nothing to guess at: too short or long, other than letters (a hyphenated
    /// word too), or two capitals ("ESG", "WeChat").
    public nonisolated static func core(of raw: String, at range: NSRange?) -> (String, NSRange?)? {
        var w = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        var start = 0
        if let tail = WordAt.splitElision(w), tail.utf16.count < w.utf16.count {
            start = w.utf16.count - tail.utf16.count
            w = String(w.utf16.suffix(tail.utf16.count)) ?? tail
        }
        for end in ["'s", "\u{2019}s", "'", "\u{2019}"] where w.hasSuffix(end) && w.count > end.count {
            w = String(w.dropLast(end.count))
            break
        }
        guard w.count >= 3, w.count <= 30, w.allSatisfy({ $0.isLetter || $0 == "'" || $0 == "\u{2019}" }),
              w.filter(\.isUppercase).count < 2 else { return nil }
        return (w, range.map { NSRange(location: $0.location + start, length: w.utf16.count) })
    }

    /// A capitalised word inside its sentence, or one read as a name at its start: no misspelling. Typed alone (no
    /// sentence), a capitalised word is taken for a name.
    static func isName(_ w: String, at range: NSRange?, in text: String?) -> Bool {
        guard w.first?.isUppercase == true else { return false }
        guard let r = range, let text else { return true }
        let ns = text as NSString
        guard r.location >= 0, r.location + r.length <= ns.length else { return true }
        let s = Sentence.range(in: text, offset: r.location)
        let before = ns.substring(with: NSRange(location: s.location, length: max(0, r.location - s.location)))
        if before.contains(where: \.isLetter) { return true }
        let sentence = ns.substring(with: s)
        let tagger = NLTagger(tagSchemes: [.nameType])
        tagger.string = sentence
        guard let at = Range(NSRange(location: r.location - s.location, length: r.length), in: sentence) else { return false }
        let (tag, _) = tagger.tag(at: at.lowerBound, unit: .word, scheme: .nameType)
        return tag == .personalName || tag == .placeName || tag == .organizationName
    }

    struct Candidate: Equatable, Sendable {
        var word: String
        var language: String
        /// The spelling's own correction (what it would put in its place as it is typed).
        var correction: Bool
    }

    /// The guesses offered out of the spelling's, and the one sure enough to be shown in place of the word.
    nonisolated static func choose(for w: String, from candidates: [Candidate],
                                   resolve: (String, String) -> String?) -> Guesses? {
        let key = Fold.key(w), small = w.first?.isLowercase == true
        // A name written small ("paris", "tiktok"): the spelling knows it capitalised. No misspelling.
        if candidates.contains(where: { $0.word.lowercased() == w.lowercased() }) { return nil }
        // The same letters with accents first ("eleve": élève, élevé), then the spelling's corrections (where two
        // languages have one, the nearer first), then its other guesses as it ranks them.
        let ranked = candidates.enumerated().map { (c: $0.element, d: distance(Fold.key($0.element.word), key), at: $0.offset) }
            .sorted { a, b in
                (a.d == 0 ? 0 : 1, a.c.correction ? 0 : 1, a.c.correction ? a.d : 0, a.at)
                    < (b.d == 0 ? 0 : 1, b.c.correction ? 0 : 1, b.c.correction ? b.d : 0, b.at)
            }
        var seen: Set<String> = [], entries: Set<String> = []
        var kept: [(word: String, language: String, correction: Bool, distance: Int)] = []
        for (c, d, _) in ranked {
            // (Enough: three ways of putting accents on it, else two words. Each guess is looked up: no more than that.)
            if let first = kept.first, first.distance == 0 ? d != 0 || kept.count == 3 : kept.count == 2 { break }
            guard seen.insert(c.word.lowercased()).inserted else { continue }
            // (A word written small is no name: "harrass" is not Harris.)
            if small, c.word.first?.isUppercase == true { continue }
            // (Near it: one letter off, two in a long word — "guanxi" is no misspelling of guano, "restaraunt" is one of
            // restaurant.)
            guard d <= (w.count >= 7 ? 2 : 1) else { continue }
            // (An entry of the dictionaries, and not one already offered: "mangé" opens manger's.)
            guard let head = resolve(c.word, c.language), entries.insert(head.lowercased()).inserted else { continue }
            kept.append((c.word, c.language, c.correction, d))
        }
        guard !kept.isEmpty else { return nil }
        // Sure: other accents only; one letter off in a word of five letters or more; in a shorter one, two letters
        // side by side swapped as the spelling corrects it ("teh", "wrok": a short word's other corrections are as often
        // wrong — "aple" is not able, "bok" not boo); two off in a long word as it corrects it ("restaraunt").
        // Where two languages' spellings correct it as near, the one that swaps two letters side by side, the commonest
        // slip ("thier": their, not French hier); else neither ("apartement": apartment, or French appartement).
        var pool = kept, torn = false
        if kept.count > 1, kept[0].correction, kept[1].correction, kept[0].language != kept[1].language,
           kept[0].distance == kept[1].distance, kept[0].distance > 0 {
            let a = swapped(Fold.key(kept[0].word), key), b = swapped(Fold.key(kept[1].word), key)
            if a == b { torn = true } else if b { pool.swapAt(0, 1) }
        }
        let sure = torn ? nil : pool.first { k in
            k.distance == 0
                || (k.distance == 1 && (w.count >= 5 || (k.correction && swapped(Fold.key(k.word), key))))
                || (k.distance == 2 && k.correction)
        }
        // (The one shown first among them.)
        let words = sure.map { s in [s.word] + pool.map(\.word).filter { $0 != s.word } } ?? pool.map(\.word)
        return Guesses(written: w, words: words, sure: sure?.word)
    }

    /// The same letters, two side by side swapped ("teh": the).
    nonisolated static func swapped(_ a: String, _ b: String) -> Bool {
        let x = Array(a), y = Array(b)
        guard x.count == y.count else { return false }
        let differ = x.indices.filter { x[$0] != y[$0] }
        return differ.count == 2 && differ[1] == differ[0] + 1 && x[differ[0]] == y[differ[1]] && x[differ[1]] == y[differ[0]]
    }

    /// Letters to change, add, drop, or swap side by side, to make one word the other.
    public nonisolated static func distance(_ a: String, _ b: String) -> Int {
        let x = Array(a), y = Array(b)
        if x.isEmpty || y.isEmpty { return max(x.count, y.count) }
        var d = Array(repeating: Array(repeating: 0, count: y.count + 1), count: x.count + 1)
        for i in 0...x.count { d[i][0] = i }
        for j in 0...y.count { d[0][j] = j }
        for i in 1...x.count {
            for j in 1...y.count {
                d[i][j] = min(d[i - 1][j] + 1, d[i][j - 1] + 1, d[i - 1][j - 1] + (x[i - 1] == y[j - 1] ? 0 : 1))
                if i > 1, j > 1, x[i - 1] == y[j - 2], x[i - 2] == y[j - 1] { d[i][j] = min(d[i][j], d[i - 2][j - 2] + 1) }
            }
        }
        return d[x.count][y.count]
    }

    /// The language of the words a dictionary explains: Oxford Chinese's is English.
    public nonisolated static func wordLanguage(of d: MotDictionary) -> String {
        let l = d.languages.first { !$0.hasPrefix("zh") } ?? d.languages.first ?? ""
        return String(l.prefix(2))
    }
}
