import Foundation
import NaturalLanguage

public struct LookupSection: @unchecked Sendable {
    public let dictionary: MotDictionary
    public let articles: [MotDictionary.Article]
    /// Language of the matched form in this dictionary (pronunciation), when known.
    public var language: String?

    public init(dictionary: MotDictionary, articles: [MotDictionary.Article], language: String?) {
        self.dictionary = dictionary; self.articles = articles; self.language = language
    }
}

/// One of the other entries offered beside a headword (`LookupResult.otherForms`).
public enum OtherFormNote: Sendable, Equatable {
    /// The word as written, an entry of its own: a line of that entry.
    case itself(gloss: String)
    /// A word the word as written is a form of: what it is to it, as `LookupResult.formTags`.
    case base(tags: [String])
}

extension LookupResult {
    /// Whether any of its entries explains the word in Chinese: Han characters in an entry's text (not in its
    /// markup). In a dictionary known to explain its words in Chinese one is enough ("serrure": 锁); in one known not
    /// to (an English–English or a French–English one) none counts; in one not known yet (its index of Chinese is
    /// not made), two.
    public var hasChinese: Bool { sections.contains(where: Self.explainsInChinese) }

    /// The same for one dictionary's entries.
    static func explainsInChinese(_ s: LookupSection) -> Bool {
        switch s.dictionary.explainsInChinese {
        case false?: return false
        case true?: return s.articles.contains { hanCount(html: $0.html, upTo: 1) >= 1 }
        case nil: return s.articles.contains { hasHan(html: $0.html) }
        }
    }

    /// Two Han characters or more in the text of an entry (not in its markup).
    static func hasHan(html: String) -> Bool { hanCount(html: html, upTo: 2) >= 2 }

    /// The Han characters in the text of an entry (not in its markup), counted up to `limit`.
    static func hanCount(html: String, upTo limit: Int) -> Int {
        var inTag = false, n = 0
        for u in html.unicodeScalars {
            if u == "<" { inTag = true } else if u == ">" { inTag = false }
            else if !inTag, (0x4E00...0x9FFF).contains(u.value) || (0x3400...0x4DBF).contains(u.value) {
                n += 1
                if n >= limit { return n }
            }
        }
        return n
    }
}

public struct LookupResult: @unchecked Sendable {
    /// What the user pointed at or typed.
    public let query: String
    /// The form that matched (lemma or phrase), e.g. "manger" for "mangeons".
    public let headword: String
    public let sections: [LookupSection]
    /// Language guess for pronunciation.
    public let language: String?
    /// Something said what language the word is in: the sentence around it, or its spelling and
    /// the dictionaries together. False when the language was only presumed.
    public var languageIsKnown = false

    /// Grammar of the queried form relative to the headword, one string per analysis
    /// ("first-person plural present indicative").
    public var formTags: [String] = []
    /// Where the word as written is no form of the headword but a learner's making of one — an irregular verb's past
    /// made as a regular one's, "catched" —: the forms it stands for ("caught"), and what they are to the headword
    /// ("past"). `formTags` is then empty: "catched" is not catch's past tense.
    public var standardForms: [String] = []
    public var standardTags: [String] = []
    /// Other readings of the same spot: the single word when this result is a phrase.
    public var alternatives: [LookupResult] = []
    /// Expressions around the word in the text it was read from, longest first: highlighted
    /// where an entry explains them ("se rendre compte" inside "compte").
    public var expressions: [String] = []
    /// Other entries the word as written may be looking for (see `LookupEngine.otherForms`): offered beside the
    /// headword, as Eudic's "您是否要查找".
    public var otherForms: [String] = []
    /// What each of `otherForms` is: the word as written, with a line of its own entry ("精选的；选中的" for chosen
    /// under choose), or a word it is a form of, with what it is to it ("comparative" for better and good).
    public var otherFormNotes: [String: OtherFormNote] = [:]
    /// The dictionary whose page is shown first, where that is not the first one: the first that explains the
    /// expression a word was read in.
    public var focus: String?
    /// The word as written where no dictionary has it so and `headword` is what the Mac's spelling takes it to have
    /// been meant as ("recieve" over receive's entries): the title. Also a word no dictionary has, over its guesses.
    public var asWritten: String?
    /// What a misspelt word may have been meant as ("Did you mean"), best first.
    public var guesses: [String] = []
    /// The guess whose entries are shown under the word as written.
    public var picked: String?

    public var isInflection: Bool { Fold.key(query) != Fold.key(headword) }
    public var isPhrase: Bool { headword.contains(" ") && !query.contains(" ") }

    public init(query: String, headword: String, sections: [LookupSection], language: String?) {
        self.query = query; self.headword = headword; self.sections = sections; self.language = language
    }

    /// Links to a dictionary's own pages ("conj_5952", a conjugation table) rather than to words.
    public static func isInternalKey(_ s: String) -> Bool {
        s.contains("_") || s.contains(where: \.isNumber)
    }

    /// What these articles are when they are one of a dictionary's own pages shown under a word's header
    /// (`titled(as:)`): the page's name, "动词变位表:17 manger" for the conjugation model of "manger".
    public var pageName: String?
    /// A conjugation table (Larousse's "动词变位表:…"; "conj_5952" in other dictionaries).
    public var isConjugation: Bool {
        guard let p = pageName else { return false }
        return p.contains("变位") || p.lowercased().hasPrefix("conj")
    }

    /// These articles under another result's header (a conjugation table stays under "manger").
    public func titled(as other: LookupResult) -> LookupResult {
        var r = LookupResult(query: other.query, headword: other.headword, sections: sections, language: other.language ?? language)
        r.pageName = pageName ?? headword
        return r
    }

    /// A name a dictionary gives one of its own pages ("conj_5952", a conjugation table;
    /// "HKOUPREF-oalecd10-9b2f…", a guide to its labels), not a word.
    public static func isPageName(_ s: String) -> Bool {
        s.contains("_") || DictionaryIndexBuilder.isInternal(s)
    }

    /// The same result opened at a place inside its articles: the element with that id, in the
    /// articles that have one (those of one dictionary, when the place is in a page of its).
    public func anchored(at id: String, in dictionary: String? = nil) -> LookupResult {
        // (One dictionary names the place "h4" and marks it "h4-anchor".)
        let ids = [id, OxfordPages.fragment(id, traditional: OxfordPages.traditional), id + "-anchor"]
        let placed = sections.map { s in
            guard dictionary == nil || s.dictionary.id == dictionary else { return s }
            return LookupSection(dictionary: s.dictionary, articles: s.articles.map { a in
                guard a.anchor == nil, let found = ids.first(where: { a.html.contains("id=\"\($0)\"") }) else { return a }
                var b = a
                b.anchor = found
                b.marksAnchor = false
                return b
            }, language: s.language)
        }
        var r = LookupResult(query: query, headword: headword, sections: placed, language: language)
        r.formTags = formTags; r.alternatives = alternatives; r.expressions = expressions; r.otherForms = otherForms
        r.standardForms = standardForms; r.standardTags = standardTags
        r.otherFormNotes = otherFormNotes
        r.focus = focus; r.asWritten = asWritten; r.guesses = guesses; r.picked = picked
        return r
    }
}

public struct Suggestion: Equatable, Sendable {
    public let word: String
    /// Set when the suggestion is a base form of the query ("mangeons").
    public let from: String?
    /// The language of the word, where the list knows it: a word found by Chinese is the word of the dictionary that
    /// gives that Chinese ("面包": the French pain; "疼痛": the English one). Nil: whichever has it.
    public let language: String?
    /// Found by Chinese, its entry only near the word typed — it speaks of it, or gives a longer word that holds it
    /// ("电场": wind farm, of 风电场) —: no translation of it.
    public let related: Bool
    /// Found by Chinese: where — the definition its row says (`LookupEngine.rowGloss`), as the window's row does.
    public let match: LookupEngine.ChineseMatch?

    public init(word: String, from: String?, language: String? = nil, related: Bool = false, match: LookupEngine.ChineseMatch? = nil) {
        self.word = word; self.from = from; self.language = language; self.related = related; self.match = match
    }
}

public final class LookupEngine: @unchecked Sendable {
    public let library: Library
    public var maxArticlesPerDictionary = 4

    public init(library: Library) {
        self.library = library
        forgetting = NotificationCenter.default.addObserver(forName: Library.chineseIndexesChanged, object: library, queue: nil) { [owned] _ in owned.clear() }
    }
    deinit { forgetting.map(NotificationCenter.default.removeObserver) }
    /// (`ownDefinition`'s, forgotten when the dictionaries' Chinese is indexed anew.)
    private var forgetting: NSObjectProtocol?

    // MARK: Single word

    /// What dictionaries list for an expression read in a text. A headword that is a name where
    /// the text has a common word is another thing ("the House" is not "the house").
    /// - Parameter verb: the text uses the phrase's first word as a verb.
    private func sections(forPhrase phrase: String, in dicts: [MotDictionary], language: String?, verb: Bool = true) -> [LookupSection] {
        dicts.compactMap { d in
            let keys = d.entries(for: phrase, accents: .exact).map(\.key)
            if !keys.isEmpty, !keys.contains(where: { Phrases.caseAgrees(phrase, with: $0) }) { return nil }
            // A word joined with hyphens that ends in a particle is a word of its own, written so: "go-to" is not "goes
            // to", nor "write-in" "written in" (but "long distance" is long-distance, and "a show off", "my go to person"
            // are the words written apart).
            let a = d.articles(for: phrase, accents: .exact).filter { !verb || phrase.contains("-") || !$0.headword.contains("-") || !Phrases.endsInParticle($0.headword) }
            return a.isEmpty ? nil : LookupSection(dictionary: d, articles: Array(a.prefix(maxArticlesPerDictionary)),
                                                   language: language)
        }
    }

    /// A form as the dictionaries spell it ("Schedule" → "schedule"), among the entries shown for it.
    /// - Parameter others: sections that had no say in the headword, but whose spelling of it counts.
    static func spelling(of form: String, in sections: [LookupSection], others: [LookupSection] = []) -> String? {
        let key = Fold.key(form)
        var first: String?, plain: String?
        for (i, a) in (sections.flatMap(\.articles).map { (0, $0) } + others.flatMap(\.articles).map { (1, $0) }) {
            for s in [a.entry.key, a.headword] {
                let t = Fold.punctuation(s)
                guard Fold.key(t) == key else { continue }
                // As it was written, where a dictionary writes it so ("a" is not "A", "the" is not
                // "thé", "pu" is not "PU"). (Written with a capital it may begin a sentence: "In" is "in".)
                if t == form, form == form.lowercased() { return t }
                guard i == 0 else { continue }
                if first == nil { first = t }
                // (And that capital does not make "It" the abbreviation "IT".)
                if plain == nil, MotDictionary.same(t, as: form) { plain = t }
            }
        }
        return plain ?? first
    }

    /// A dictionary may write an expression as a sentence would ("À travers", "Avoir peur"): it is
    /// shown as a word list has it when its first word is an ordinary word of that dictionary.
    private func withPlainInitial(_ spelled: String, in sections: [LookupSection]) -> String {
        guard let first = spelled.first, first.isUppercase, spelled.contains(" ") else { return spelled }
        let rest = spelled.dropFirst()
        guard !rest.contains(where: \.isUppercase) else { return spelled }
        let word = String(spelled.prefix { $0 != " " }).lowercased()
        guard sections.contains(where: { s in
            s.dictionary.entries(for: word, accents: .exact).contains { $0.key.first?.isLowercase == true }
        }) else { return spelled }
        return first.lowercased() + rest
    }

    /// The dictionaries of a word's language before the others, each group in the library's order.
    /// (A French-English dictionary has "house" too, for readers of French: an English word is
    /// first shown by the dictionaries of English.)
    /// A cross-reference may name a sense of the entry it leads to ("eat A1", "house 2"): the
    /// entry's own name, for when the whole does not name one ("vitamin C" does).
    static func withoutSenseLabel(_ key: String) -> String? {
        guard let label = key.range(of: "\\s+(?:[A-Z]\\d*|\\d+)$", options: .regularExpression), label.lowerBound > key.startIndex else { return nil }
        return String(key[..<label.lowerBound])
    }

    static func ordered(_ sections: [LookupSection], for language: String?) -> [LookupSection] {
        guard let language else { return sections }
        func covers(_ s: LookupSection) -> Bool { s.dictionary.languages.isEmpty || s.dictionary.languages.contains(language) }
        let own = sections.filter(covers)
        guard !own.isEmpty, own.count < sections.count else { return sections }
        return own + sections.filter { !covers($0) }
    }

    /// Dictionaries whose headword languages include `language` (all of them when none do).
    private func dictionaries(_ dicts: [MotDictionary], covering language: String?) -> [MotDictionary] {
        guard let language else { return dicts }
        let kept = dicts.filter { $0.languages.isEmpty || $0.languages.contains(language) }
        return kept.isEmpty ? dicts : kept
    }

    /// Language a word is known to be in, regardless of context ("qu'ils" is French).
    private func impliedLanguage(of word: String, available langs: [String]) -> String? {
        if WordAt.splitElision(word) != nil, langs.contains("fr") { return "fr" }
        return nil
    }

    private func languages(of dicts: [MotDictionary]) -> [String] {
        var langs: [String] = []
        for d in dicts { for l in d.languages where !langs.contains(l) { langs.append(l) } }
        return langs
    }


    /// Per-dictionary resolution: each dictionary shows the first form it has among
    /// [the word itself, base forms…]. Base forms derived in a language are only tried in
    /// dictionaries whose headwords are in that language. With a confident context language
    /// (hover), dictionaries that don't cover it are skipped. Words read from a page (with
    /// context) must match accents exactly; typed words may omit them. Ignoring accents
    /// altogether is the last resort.
    ///
    /// A word with nothing around it to tell its language — typed, or in a heading of two words —
    /// is in the language whose word-form analysis knows it, when only one does ("portes" is
    /// French, "house" English). A word both know ("pain", "chose", "dans": English has "dan"),
    /// or neither, is presumed to be in the language of the two or three words it stands among
    /// when they plainly look like one, else in the caller's `hint`, else in what its own
    /// spelling plainly looks like, else in the library's first language. Whichever it is, the
    /// word must have a real reading in it — a dictionary lists it as written, or the language's
    /// analysis or a dictionary's own data gives its base form (stripping an ending is a guess,
    /// and so is another accent) — or the next is tried. That language's real readings decide
    /// the headword ("dans" is not "dan", "les" is "le" and not "lès") and its dictionaries come
    /// first; the others still show what they have, but not their guesses.
    /// - Parameter contextLanguage: the language around the word when the caller has worked it out (see `language(around:)`).
    /// - Parameter hint: the language to presume when nothing tells (that of the text looked at last).
    /// - Parameter forced: the language the user says the word is in (the key pressed is that language's): nothing
    ///   else is looked at to tell. Where its dictionaries really have the word (not by a guess), they alone
    ///   answer; else the other languages' do, as they would for a word of theirs; a guess comes last.
    public func lookup(_ word: String, in dicts: [MotDictionary], context: String? = nil, contextRange: NSRange? = nil,
                       contextLanguage known: String? = nil, hint: String? = nil, language forced: String? = nil) -> LookupResult? {
        let trimSet = CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters).union(.symbols)
            .subtracting(CharacterSet(charactersIn: "'-"))
        var w = Fold.punctuation(word).trimmingCharacters(in: trimSet)
        // A suffix or a prefix ("-able", "anti-"), or a word written with its apostrophe ("'em"), where a dictionary
        // lists it so: picked from the list or typed, that entry is the one meant ("-able" opened "able"). Else the
        // marks go (a word in quotes, a line's hyphen at its end).
        let edged = w.hasPrefix("'") || w.hasPrefix("-") || w.hasSuffix("'") || w.hasSuffix("-")
        if edged, context == nil, w.contains(where: \.isLetter), dicts.contains(where: { $0.contains(w) }) {} else {
            while w.hasPrefix("'") || w.hasPrefix("-") { w.removeFirst() }
            while w.hasSuffix("'") || w.hasSuffix("-") { w.removeLast() }
        }
        guard !w.isEmpty, !dicts.isEmpty else { return nil }
        // Letters with a full stop after each ("e.g.", "a.m.", "U.S.A."): the last stop is the abbreviation's, where a
        // dictionary writes it so; where none writes the stops, the letters alone ("U.K." is UK).
        // ("Ph.D." too.)
        if w.contains("."), !w.contains(" "), !dicts.contains(where: { $0.contains(w) }) {
            let letters = w.split(separator: ".", omittingEmptySubsequences: false)
            if dicts.contains(where: { $0.contains(w + ".") }) { w += "." }
            else if letters.count >= 2, letters.allSatisfy({ $0.count == 1 && $0.first?.isLetter == true }),
                    dicts.contains(where: { $0.contains(letters.joined()) }) { w = letters.joined() }
        }
        // Several words typed: an expression a dictionary lists (as typed, or in its base form) or
        // nothing. The base-form guesses below are for single words ("il pleut…" is not "il").
        if context == nil, w.contains(" ") { return lookup(selection: w, in: dicts, hint: hint, language: forced) }
        var langs = languages(of: dicts)
        let spoken = langs.filter { Morphology.supported.contains($0) }
        // (A language said counts only among dictionaries of more than one.)
        let key = forced.flatMap { spoken.count > 1 && spoken.contains($0) ? $0 : nil }
        let contextLanguage = key != nil ? nil : impliedLanguage(of: w, available: langs) ?? known
            ?? context.flatMap { Morphology.confidentLanguage(of: $0, allowed: langs) }
        // The languages the word may be in, likeliest first (see above); empty when the text says.
        var presumable: [String] = []
        /// How many of them something speaks for; the rest only follow the library's order.
        var evidenced = 0
        /// Nothing tells the word's language but a guess at its letters, or the library's order: typed alone, no
        /// language said, none that alone knows it, no lookup of it before.
        var guessed = false
        var own: String?
        /// Written all in capitals ("USA", "LED"), and a dictionary's entry written so.
        let capitals = w.count >= 2 && w == w.uppercased() && w != w.lowercased()
        func writtenSo(_ d: MotDictionary) -> Bool { d.entries(for: w, accents: .exact).contains { Fold.punctuation($0.key) == w } }
        /// The letters of its sentence around the word.
        var lettersBeside = ""
        if capitals, let c = context, let r = contextRange {
            let ns = c as NSString, s = Sentence.range(in: c, offset: r.location)
            if r.location >= s.location, NSMaxRange(r) <= NSMaxRange(s) {
                lettersBeside = (ns.substring(with: NSRange(location: s.location, length: r.location - s.location))
                    + ns.substring(with: NSRange(location: NSMaxRange(r), length: NSMaxRange(s) - NSMaxRange(r)))).filter(\.isLetter)
            }
        }
        let lettersAround = !lettersBeside.isEmpty
        if contextLanguage == nil, spoken.count > 1 {
            let knowing = Morphology.languages(knowing: w, among: spoken)
            if knowing.count == 1 { own = knowing[0] }
            // (Two words say more than one: "pain" looks English, "du pain" does not.)
            var around: String?
            if let c = context, let r = contextRange {
                let sentence = (c as NSString).substring(with: Sentence.range(in: c, offset: r.location))
                if Sentence.wordCount(sentence) >= 2, let g = Morphology.guess(of: sentence, allowed: spoken),
                   g.probability >= Morphology.plain { around = g.language }
            }
            // Written all in capitals, where the dictionaries of one language have an entry written so ("USA", "EU",
            // "AI"): it is that word — not the form of a verb the analysis knows without the capitals (usa: user; eu,
            // ai: avoir) —, unless the words around say another language (a number is no word: "EU 2026"), or the
            // word without its capitals is a word of its own in another ("TU", "LA": only written large).
            if capitals, forced == nil {
                let written = spoken.filter { l in dicts.contains { $0.languages.contains(l) && writtenSo($0) } }
                if written.count == 1, own != written[0], around == nil || around == written[0] || !lettersAround {
                    let plain = lookup(w.lowercased(), in: dicts, hint: hint)
                    if plain?.language == written[0] || plain.map({ Fold.key($0.headword) != Fold.key(w) }) != false { own = written[0] }
                }
            }
            let looks = Morphology.guess(of: w, allowed: spoken).flatMap { $0.probability >= Morphology.plain ? $0.language : nil }
            // (The language said comes before everything, and the text is not asked.)
            for case let l? in (key != nil ? [key, own] : [own, around, hint, looks]) where spoken.contains(l) && !presumable.contains(l) { presumable.append(l) }
            evidenced = presumable.count
            guessed = context == nil && key == nil && own == nil && !(hint.map(spoken.contains) ?? false)
            for l in spoken where !presumable.contains(l) { presumable.append(l) }
            // Its base forms are tried first.
            if let first = presumable.first { langs = [first] + langs.filter { $0 != first } }
        }

        // Written in capitals among words that are not, as a dictionary writes an entry: an abbreviation — "LED lights
        // are cheap", "Les USA sont un grand pays" — and no form of the verb the analysis knows without the capitals
        // (led: lead; usa: user), unless its subject or an auxiliary makes it one ("I DID tell you", "J'ai EU tort").
        var abbreviation = false
        if capitals, lettersBeside.contains(where: \.isLowercase), let c = context, let r = contextRange, dicts.contains(where: writtenSo) {
            let l = contextLanguage ?? presumable.first
            let around = FormTags.Around(text: c, range: r, language: l ?? "en")
            abbreviation = !(l == "fr" ? FrenchForms.followsSubject(around) : EnglishForms.followsSubject(around) || EnglishForms.baseFormBefore(around))
        }
        var candidates = [Morphology.Candidate(form: w, language: nil)]
        let derived = abbreviation ? [] : Morphology.candidates(for: w, context: context, contextRange: contextRange, languages: langs,
                                                               contextLanguage: contextLanguage ?? presumable.first)
        // The lemma in context comes first; then base forms recorded by the dictionaries' own data
        // ("vécu" → vivre), which are exact; then the rule-based guesses.
        candidates += derived.filter(\.primary)
        // Folded base forms that a dictionary itself gives for the word.
        var recorded = Set<String>()
        for d in dicts where !abbreviation {
            for l in d.lemmas(for: w) {
                recorded.insert(Fold.key(l.lemma))
                if !candidates.contains(where: { $0.form.caseInsensitiveCompare(l.lemma) == .orderedSame }) {
                    candidates.append(Morphology.Candidate(form: l.lemma, language: d.languages.first { Morphology.supported.contains($0) }))
                }
            }
        }
        // …and the words its own entry names as what it is a form of ("found: past tense of
        // find"; a page of verb forms that lists the verb).
        // (Read once for each entry; a long entry is a word in its own right and is not loaded for this.)
        var noted: [String: MotDictionary.Article.Reference] = [:]
        func note(_ a: MotDictionary.Article, in d: MotDictionary) -> MotDictionary.Article.Reference {
            let k = "\(d.id)|\(a.entry.offset)|\(a.anchor ?? "")|\(a.html.utf8.count)"
            if let r = noted[k] { return r }
            let r = a.reference
            noted[k] = r
            return r
        }
        for d in dicts where !(d is SystemDictionary) && !abbreviation {
            let entries = d.entries(for: w, accents: .exact)
            guard !entries.isEmpty, entries.allSatisfy({ $0.length <= 60_000 }) else { continue }
            for a in d.articles(for: w, accents: .exact) {
                for b in note(a, in: d).offered where d.contains(b) {
                    recorded.insert(Fold.key(b))
                    if !candidates.contains(where: { $0.form.caseInsensitiveCompare(b) == .orderedSame }) {
                        candidates.append(Morphology.Candidate(form: b, language: d.languages.first { Morphology.supported.contains($0) }))
                    }
                }
            }
        }
        candidates += derived.filter { c in !candidates.contains { $0.form == c.form } }
        let wordKey = Fold.key(w)
        let elidedWord = WordAt.splitElision(w) != nil

        /// Each dictionary's articles, the candidate they were found under, and the one they are
        /// about: that one — or, for the word itself, the base form its entry really is ("houses"
        /// filed under "house", "mangeons" a copy of "manger", "went" a pointer to "go").
        typealias Answer = (section: LookupSection, about: Int, under: Int)
        func resolve(filterByContext: Bool, accents: MotDictionary.AccentMatch) -> [Answer] {
            var out: [Answer] = []
            for d in dicts {
                if filterByContext, let cl = contextLanguage, !d.languages.isEmpty, !d.languages.contains(cl) { continue }
                for (i, c) in candidates.enumerated() {
                    if let l = c.language, !d.languages.isEmpty, !d.languages.contains(l) { continue }
                    if i > 0, !d.contains(c.form) { continue }
                    var arts = d.articles(for: c.form, accents: accents)
                    if !arts.isEmpty {
                        var about = i, under = i
                        var language = c.language
                        if i == 0 {
                            // An entry under the word's own name: the word is not merely a form of another.
                            let own = arts.contains { Fold.key($0.headword) == wordKey }
                            if !own, let j = candidates.firstIndex(where: { Fold.key($0.form) == Fold.key(arts[0].headword) }) { about = j }
                            // What was found is another word — another accent, or capitals that spell an
                            // abbreviation ("lès", "CES"): the base form this dictionary has comes first.
                            var other = about == 0 && !d.spells(c.form)
                            // What the word's own entries say of it: a word, a form of another, or both.
                            let notes = arts.map { note($0, in: d) }
                            // Which of them each article is — none for a base form's entry put in beside them.
                            var origin: [Int?] = Array(notes.indices)
                            // Base forms that stand before the word's own entries, in the order found.
                            var front = 0
                            for (j, p) in candidates.enumerated() where j > 0 && (p.primary || recorded.contains(Fold.key(p.form))) {
                                if let l = p.language, !d.languages.isEmpty, !d.languages.contains(l) { continue }
                                guard d.contains(p.form) else { continue }
                                var base: [MotDictionary.Article] = []
                                for a in d.articles(for: p.form, accents: accents) {
                                    if arts.contains(where: { $0.entry.offset == a.entry.offset && $0.anchor == a.anchor }) {
                                        // The word's entry is this very one ("l'orage" filed with "orage") —
                                        // not the other way round ("fenêtrer" filed with "fenêtre").
                                        if about == 0, !own { about = j }
                                        continue
                                    }
                                    if let k = arts.firstIndex(where: { $0.holds(a) }) {
                                        // A page repeats this entry: once.
                                        if let n = origin[k] {
                                            if notes[n].isWord {
                                                // A page with the word's own entry on it stays, all of it, and is
                                                // about the word ("fenêtre" lists "fenêtrer" too, and is not it) —
                                                // unless the text uses the word as the verb it names ("en riant").
                                                if about == 0, p.verb, context != nil, notes[n].names(p.form) { about = j }
                                            } else {
                                                // With nothing of its own, the base form's entry stands for it
                                                // (it has the recordings).
                                                if about == 0 { about = j }
                                                if a.holds(arts[k]) { arts[k] = a }
                                            }
                                        }
                                    } else {
                                        base.append(a)
                                    }
                                }
                                guard !base.isEmpty else { continue }
                                // The entries are nothing of their own: the base form they name stands for
                                // the word, and so does the one the text around it gives ("leaves", filed as
                                // the plural of "leaf", in "he leaves"). They are a word too ("gare", "made"):
                                // only where the text uses it as the verb they name. (Not for other
                                // kinds of word: "fois" is not "foi", nor "moi" "je".)
                                let named = notes.allSatisfy { $0.names(p.form) }
                                let hollow = notes.allSatisfy { $0.formOnly || ($0.brief && $0.names(p.form)) }
                                // Where the text uses the word as a verb, that verb comes first also when the
                                // word is another word too that does not name it ("il est" is être before est,
                                // east; "tu as", "il fait"). Not for an elided form's own entry ("C'est").
                                let usedAsVerb = p.verb && context != nil && (named || (p.primary && !elidedWord))
                                if hollow ? (named || p.primary) : usedAsVerb {
                                    if about == 0 { about = j }
                                    arts.insert(contentsOf: base, at: front)
                                    origin.insert(contentsOf: base.map { _ in nil }, at: front)
                                    front += base.count
                                } else if other, d.spells(p.form) {
                                    other = false
                                    about = j
                                    under = j
                                    language = p.language ?? language
                                    arts.insert(contentsOf: base, at: front)
                                    origin.insert(contentsOf: base.map { _ in nil }, at: front)
                                    front += base.count
                                } else if p.primary || notes.contains(where: { n in n.offered.contains { $0.caseInsensitiveCompare(p.form) == .orderedSame } }) {
                                    // The word is a headword itself; the base form the text gives, or its
                                    // entry sends the reader to, follows ("a" + "avoir", "found" + "find").
                                    arts += base
                                    origin += base.map { _ in nil }
                                }
                            }
                        }
                        out.append((LookupSection(dictionary: d, articles: Array(arts.prefix(maxArticlesPerDictionary)),
                                                  language: language), about, under))
                        break
                    }
                    if i == 0, accents == .loose { break }
                }
            }
            return out
        }

        let accents: MotDictionary.AccentMatch = context == nil ? .typed : .exact
        var found = resolve(filterByContext: true, accents: accents)
        if found.isEmpty, contextLanguage != nil { found = resolve(filterByContext: false, accents: accents) }
        if found.isEmpty { found = resolve(filterByContext: false, accents: .loose) }
        if found.isEmpty, w.contains("-"), let first = w.split(separator: "-").first.map(String.init), first.count > 1, first != w,
           Self.onlyClitics(after: first, in: w) {
            // "dis-moi" → "dis" → "dire"; "va-t-il" → "va" → "aller". (Only a verb's pronouns after it: "États-Unis" is
            // no form of état, nor "Saint-Denis" of saint.)
            if let r = lookup(first, in: dicts, context: context, hint: hint, language: forced) {
                var whole = LookupResult(query: w, headword: r.headword, sections: r.sections, language: r.language)
                whole.languageIsKnown = r.languageIsKnown
                return whole
            }
        }
        guard !found.isEmpty else { return nil }

        // Headword: the form most dictionaries have an entry about (ties → higher-priority candidate;
        // an expression found inside another word's entry counts half), spelled as the dictionary
        // spells it ("Schedule" → "schedule").
        // The language presumed: the first that has a real reading. Its real readings are the
        // ones counted, and a guess in another language is not shown.
        var presumed: String?
        var counted = found
        if !presumable.isEmpty {
            /// The answer reads the word as a word of this language.
            func speaks(_ a: Answer, _ l: String) -> Bool {
                if let own = candidates[a.about].language ?? candidates[a.under].language { return own == l }
                return a.section.dictionary.languages.isEmpty || a.section.dictionary.languages.contains(l)
            }
            /// Not a guess: the dictionary lists the word as written, or the form it was found
            /// under is what the language's analysis or a dictionary's data gives for the word.
            /// (Typed without accents, a word no dictionary has an entry spelt so for stands for the word with them:
            /// "pere", which Webster files only as a way of typing père, is père in Larousse as much as in Webster. Where
            /// one has it as typed — "the", "mere" — another accent is another word; read in a text, it is what is written.)
            let lower = w.lowercased()
            let unaccented = context == nil && w.folding(options: .diacriticInsensitive, locale: nil) == w
                && !found.contains { $0.under == 0 && $0.section.articles.contains { Fold.punctuation($0.headword).lowercased() == lower } }
            let real = found.map { a in
                a.under == 0 ? a.section.dictionary.lists(w) || (unaccented && a.section.articles.contains { Fold.key($0.headword) == wordKey })
                    : candidates[a.under].primary || recorded.contains(Fold.key(candidates[a.under].form))
            }
            // With nothing to tell the language by, one in which the word is a headword comes before
            // one in which it is only a form of another: "put" is English before it is "pouvoir".
            var order = presumable
            if evidenced < presumable.count {
                let rest = Array(presumable[evidenced...])
                let heads = rest.filter { l in found.indices.contains { real[$0] && speaks(found[$0], l) && found[$0].about == 0 } }
                order = Array(presumable[..<evidenced]) + heads + rest.filter { !heads.contains($0) }
            }
            // Only guessed: where one language's dictionaries explain the word itself in Chinese and another's explain it
            // in none, the one that does comes first ("po", typed: the Oxford Advanced Learner's PO, 邮政部门, before
            // WordReference's Po, which its letters looked French for — the quick lookup's row for it said nothing).
            // Both explaining it in Chinese, if only as a form of another word, or neither: the guess,
            // as before — "mange" stays manger's, not the English mange (疥癣); "chose", only choose's in English, French.
            if guessed {
                func explains(_ l: String, itself: Bool) -> Bool {
                    found.indices.contains { real[$0] && (!itself || found[$0].about == 0) && speaks(found[$0], l)
                        && LookupResult.explainsInChinese(found[$0].section) }
                }
                let first = order.filter { explains($0, itself: true) }
                if !first.isEmpty, order.contains(where: { !explains($0, itself: false) }) {
                    order = first + order.filter { !first.contains($0) }
                }
            }
            for l in order {
                let own = found.indices.filter { real[$0] && speaks(found[$0], l) }
                guard !own.isEmpty else { continue }
                presumed = l
                counted = own.map { found[$0] }
                found = found.indices.filter { real[$0] || speaks(found[$0], l) }.map { found[$0] }
                break
            }
            if let key, presumed == nil || presumed == key {
                // The language said has the word (or nothing has it, and its guess comes first): its dictionaries only.
                func covers(_ a: Answer) -> Bool { a.section.dictionary.languages.isEmpty || a.section.dictionary.languages.contains(key) }
                let own = counted.filter(covers)
                if !own.isEmpty { counted = own; found = found.filter(covers) }
            }
        }
        var votes: [Int: Int] = [:]
        var earliest: [Int: Int] = [:]
        for (n, a) in counted.enumerated() {
            votes[a.about, default: 0] += a.section.articles.first?.anchor == nil ? 2 : 1
            if earliest[a.about] == nil { earliest[a.about] = n }
        }
        // (As many dictionaries one way as the other: the one that comes first in the library says.) A compound written
        // with its hyphen ("put-on", "re-cover") that a dictionary has as an entry of its own is that word, however many
        // others send it to another or have only the word written whole: a compound is no form of its first word, as the
        // Mac's Oxford, which files "put-on" under put, made it in a library of two (C01); and Webster's "re-cover", which
        // leads to recover, with the Oxford Advanced Learner's recover, outvoted the Oxford's re-cover — "to cover a chair
        // again" — and the word looked up was saved as recover (E09, the review of a979dbf). Their pages follow.
        let compound = w.contains("-") && votes[0] != nil
        let best = compound ? 0 : votes.max { a, b in
            if a.value != b.value { return a.value < b.value }
            return earliest[a.key]! > earliest[b.key]!
        }!.key
        let form = candidates[best].form
        let voters = counted.filter { $0.about == best }.map(\.section)
        var headword = Self.spelling(of: form, in: voters, others: found.map(\.section)) ?? form
        // A key of a dictionary's own ("HKOUPLINK-…-21418"): the entry it leads to names the result.
        if LookupResult.isInternalKey(form),
           let named = voters.lazy.flatMap(\.articles).map({ Fold.punctuation($0.headword) })
            .first(where: { !LookupResult.isInternalKey($0) }) { headword = named }
        let language = contextLanguage ?? presumed
            ?? candidates[best].language
            ?? Morphology.language(of: headword, allowed: languages(of: found.map { $0.section.dictionary }))
        let sections = found.map { a -> LookupSection in
            var s = a.section
            if s.language == nil {
                let dl = s.dictionary.languages.filter { Morphology.supported.contains($0) }
                s.language = language.flatMap { dl.isEmpty || dl.contains($0) ? $0 : nil } ?? dl.first ?? language
            }
            return s
        }
        var result = LookupResult(query: w, headword: headword, sections: Self.ordered(sections, for: language), language: language)
        result.languageIsKnown = contextLanguage != nil || (presumed != nil && (presumed == own || presumed == key))
        // (Its own entry's page opens: not another word's, of a dictionary before it in the library. E09)
        if compound, let own = found.first(where: { $0.about == 0 })?.section.dictionary.id, result.sections.first?.dictionary.id != own {
            result.focus = own
        }
        if result.isInflection {
            let fh = Fold.key(headword)
            for d in dicts {
                let tags = d.lemmas(for: w).filter { Fold.key($0.lemma) == fh && !$0.tags.isEmpty }.map(\.tags)
                if !tags.isEmpty { result.formTags = tags; break }
            }
            // (Where no dictionary's data says: the rules, and the sentence.)
            if result.formTags.isEmpty {
                result.formTags = FormTags.tags(of: w, base: headword, language: language, context: context, range: contextRange)
            }
            // A learner's past of an irregular verb ("catched"): what it stands for (caught), not what it is (nothing).
            if result.formTags.isEmpty,
               let s = FormTags.standard(of: w, base: headword, language: language, context: context, range: contextRange) {
                result.standardForms = s.forms
                result.standardTags = s.tags
            }
        }
        let others = notedOtherForms(of: w, headword: headword, language: language, in: dicts, read: context != nil,
                                     context: context, range: contextRange)
        result.otherForms = others.map(\.form)
        result.otherFormNotes = Dictionary(others.map { ($0.form, $0.note) }, uniquingKeysWith: { a, _ in a })
        return result
    }

    static func words(of a: MotDictionary.Article) -> [Substring] {
        let text = a.html.replacingOccurrences(of: "<style[\\s\\S]*?</style>", with: " ", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        return text.split(whereSeparator: { !$0.isLetter })
    }

    /// An entry that only says whose form it is ("leaves: plural of leaf"): short, the headword among its first words.
    static func pointsOnly(_ a: MotDictionary.Article, to bases: Set<String>) -> Bool {
        let w = words(of: a)
        return w.count <= 60 && w.dropFirst().prefix(14).contains { bases.contains(Fold.key(String($0))) }
    }

    /// An entry that is mostly another's text: four in five of its runs of three words are in those articles.
    static func repeats(_ a: MotDictionary.Article, _ others: [MotDictionary.Article]) -> Bool {
        func shingles(_ w: [Substring]) -> Set<String> {
            guard w.count >= 3 else { return [] }
            return Set((0...(w.count - 3)).map { w[$0..<$0 + 3].joined(separator: " ").lowercased() })
        }
        let own = shingles(Array(words(of: a).dropFirst()))
        guard own.count >= 10, !others.isEmpty else { return false }
        let theirs = others.reduce(into: Set<String>()) { $0.formUnion(shingles(words(of: $1))) }
        return Double(own.intersection(theirs).count) >= 0.8 * Double(own.count)
    }

    /// The other entries a word as written may be looking for, as Eudic offers them ("您是否要查找"): the word itself
    /// when its base form is shown ("left" under leave), and the base forms of a word shown under an entry of its own
    /// ("found" → find, "saw" → see, "glasses" → glass, "fait" → faire). Only forms a dictionary has an entry for
    /// (not one that leads back to the headword); three at most.
    /// - Parameter read: the word was read in a sentence, which chose the headword. The word as written is offered only
    ///   then, and only where it leads elsewhere when looked up by itself, as a click on it does: "left" in "she left"
    ///   is leave's, "left" alone left's; "yeux" is œil's however it is looked up. Typed, it would lead back here.
    public func otherForms(of word: String, headword: String, language: String?, in dicts: [MotDictionary], read: Bool = false) -> [String] {
        notedOtherForms(of: word, headword: headword, language: language, in: dicts, read: read).map(\.form)
    }

    /// `otherForms`, each with what it is (see `OtherFormNote`).
    /// - Parameters:
    ///   - context, range: the sentence the word was read in, and where: what it is to each base form is read there
    ///     ("Couche-toi": the imperative of coucher).
    func notedOtherForms(of word: String, headword: String, language: String?, in dicts: [MotDictionary],
                         read: Bool = false, context: String? = nil, range: NSRange? = nil) -> [(form: String, note: OtherFormNote)] {
        let w = word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !w.isEmpty, !w.contains(" "), w.count <= 40, !WordAt.isCJK(w), !headword.isEmpty else { return [] }
        let own = dictionaries(dicts, covering: language)
        let fh = Fold.key(headword)
        var out: [(form: String, note: OtherFormNote)] = []
        let lower = w.lowercased()
        // ("Found" at the start of a sentence is found.)
        let written = w.count > 1 && w.dropFirst() == lower.dropFirst() ? lower : w
        let inflected = Fold.key(w) != fh
        let english = language == nil || language == "en" ? Morphology.englishBases(of: lower) : []
        let candidates = Morphology.candidates(for: written, languages: language.map { [$0] } ?? [])
        // What an entry of the word as written may point to: the headword, or another base form ("leaves: plural of leaf").
        let bases = Set([fh] + english.map(Fold.key) + candidates.map { Fold.key($0.form) })
        // The word itself, an elided one's tail ("d'autres": autres) — never a form of itself.
        let itself = Fold.key(WordAt.splitElision(written) ?? written)
        // "it's", "we've", "can't": what such a word is, is no inflection. Only the word it begins with is offered.
        let contraction = (language == nil || language == "en") && WordAt.isContraction(written)
        /// - Parameters:
        ///   - ownEntry: the entry must be more than a pointer to a base form ("chevaux: pl de cheval"); its entries
        ///     give the line shown with it.
        ///   - known: a base form must not be one the rules know the word is no form of ("broken" is break's, not
        ///     brake's, whatever the analysis of the word alone says); where they don't know, it is "a form of" it.
        /// - frame: a sentence of its own the base was found through ("it lives"), read in place of the word's.
        func add(_ form: String, ownEntry: Bool = false, known: Bool = false, frame: (text: String, range: NSRange)? = nil) {
            let k = Fold.key(form)
            guard out.count < 3, !k.isEmpty, k != fh, !out.contains(where: { Fold.key($0.form) == k }) else { return }
            if !ownEntry {
                guard k != itself, !contraction || Fold.key(written).hasPrefix(k) else { return }
                // (To another word than the sentence's, an English form is not what the sentence makes of it: "the leaves
                // fall" is leaf's plural, and leave's third person. A French verb's person and mood it still tells:
                // "Couche-toi" is coucher's imperative.)
                let sentence = language == "fr" ? (context, range) : (nil, nil)
                var tags = contraction ? [] : FormTags.tags(of: written, base: form, language: language,
                                                            context: frame?.text ?? sentence.0, range: frame?.range ?? sentence.1)
                // (A frame tells a plural from a third person, not a past tense from a participle: "tired" is tire's both.)
                if frame != nil, case let alone = FormTags.tags(of: written, base: form, language: language),
                   alone == ["past historic participle"] { tags = alone }
                if known, tags.isEmpty, FormTags.refutes(written, base: form, language: language) { return }
                let entered = own.contains { d in d.contains(form) && d.articles(for: form, accents: .loose).contains { Fold.key($0.headword) == k } }
                if entered { out.append((form, .base(tags: tags))) }
                return
            }
            var entries: [MotDictionary.Article] = [], all: [MotDictionary.Article] = []
            for d in own where d.contains(form) {
                let found = d.articles(for: form, accents: .loose).filter { Fold.key($0.headword) == k }
                // (Some dictionaries file a plural under the singular's whole entry, copied: "chevaux" is cheval's.)
                let base = found.isEmpty ? [] : d.articles(for: headword, accents: .loose)
                entries += found.filter { a in !Self.pointsOnly(a, to: bases) && !Self.repeats(a, base) }
                all += found
            }
            // (Its line from its own entries, else any: Larousse's "reçu" begins "p. passé de recevoir", then says 收据.
            // Without a line it is no more than the form: "su" is "learned v past p".)
            if !entries.isEmpty, case let gloss = Self.gloss(of: entries, all: all), !gloss.isEmpty { out.append((form, .itself(gloss: gloss))) }
        }
        if inflected, read {
            add(written, ownEntry: true)
            if out.last?.form == written, let alone = lookup(written, in: dicts, hint: language), Fold.key(alone.headword) == fh { out.removeLast() }
        }
        english.forEach { add($0) }
        // Only the analysis's own guesses, not every ending stripped: "better" is not bet's, "bigger" not bigg's,
        // "lying" not lye's, "belles" not bel's.
        // (Not the tail of a word whose entry has the apostrophe: "presqu'îles" is no form of île.)
        let whole = WordAt.splitElision(written) != nil && Fold.punctuation(headword).contains("'")
        for c in candidates where c.primary && !whole {
            add(c.form, known: true)
        }
        if language == nil || language == "en", !Phrases.isFunctionWord(written) {
            // An English form may be two words' ("lives": life's plural, live's third person; "shelves" shelf's, shelve's):
            // what the analysis makes of it as a verb and as a noun. (Not "her": she's, says the analysis.)
            for frame in ["it ", "the "] {
                let text = frame + written
                let r = text.index(text.startIndex, offsetBy: frame.count)..<text.endIndex
                // (What it is to that base, as the frame reads it: "it lives" is live's third person, not its plural.)
                if let l = Morphology.lemma(of: written, in: text, range: r, language: "en"), Fold.key(l) != Fold.key(written) {
                    add(l, known: true, frame: (text, NSRange(r, in: text)))
                }
            }
        }
        return out
    }

    /// A line of a word's own entries: the first that says it in Chinese, from its own `entries` first, then from any of
    /// its entries (`all`, a form's pointer with its idioms: "vu" is 鉴于, not "bien vu") — its pinyin left out: "左边；在左
    ///边" — else the first of `entries` that is a meaning, not a pronunciation, a pointer ("BrE kɑːnt … → can") or the
    /// form translated ("learned v past p").
    static func gloss(of entries: [MotDictionary.Article], all: [MotDictionary.Article] = [], limit: Int = 90,
                      withHead: Bool = false) -> String {
        glossAndSource(of: entries, all: all, limit: limit, withHead: withHead).line
    }

    /// The same, with the article it is read from.
    static func glossAndSource(of entries: [MotDictionary.Article], all: [MotDictionary.Article] = [], limit: Int = 90,
                               withHead: Bool = false) -> (line: String, from: MotDictionary.Article?) {
        for a in entries + all where !quotesItself(a) {
            let chinese = chineseGloss(Gist.text(for: a, limit: limit))
            if !chinese.isEmpty { return (chinese, a) }
        }
        for a in entries where !quotesItself(a) {
            let g = Gist.text(for: a, limit: limit, withHead: withHead).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !g.isEmpty, !g.contains("→"), !g.hasPrefix("["), !g.hasPrefix("BrE"), !g.contains(" | "), !WordAt.containsCJK(g) else { continue }
            // (Not where its meanings are the verb's and its expressions: "learned v past p；learnt v past p(UK)；know vtr",
            // "when [sth] comes expr；come vi".)
            let parts = g.components(separatedBy: "；").map { $0.trimmingCharacters(in: .whitespaces) }
            func verbal(_ p: String) -> Bool {
                p.range(of: " (v past p|v pres p|vtr|vi|v expr|v pron|vtr \\+ prep|vi \\+ prep)(\\([A-Za-z]+\\))?$", options: .regularExpression) != nil
            }
            func expression(_ p: String) -> Bool { p.range(of: " expr(\\([A-Za-z]+\\))?$", options: .regularExpression) != nil }
            if parts.contains(where: verbal), parts.allSatisfy({ verbal($0) || expression($0) }) { continue }
            return (g, a)
        }
        return ("", nil)
    }

    /// A participle's entry whose Chinese is an expression's with it, not its own meaning: Larousse's "conquis" is "(p. passé
    /// de conquérir). Se conduire comme en pays conquis, … (在别人家里)无所顾忌", its "vu" "(p. passé de voir). Bien, mal vu, …
    /// 被尊重的" — not "reçu", "(p. passé de recevoir). Se dit de ce qui est admis… 被接受的".
    static func quotesItself(_ a: MotDictionary.Article) -> Bool {
        let text = a.html.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        guard let p = text.range(of: "p. passé de") ?? text.range(of: "p. présent de") else { return false }
        let rest = text[p.upperBound...]
        let end = rest.firstIndex { $0.unicodeScalars.contains { (0x3400...0x9FFF).contains($0.value) } } ?? rest.endIndex
        let word = NSRegularExpression.escapedPattern(for: Fold.punctuation(a.headword))
        return rest[..<end].range(of: "\\b\(word)\\b", options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// The meanings a gist gives in Chinese, before its first pinyin or English: after it come an example's words
    /// ("曾经；céngjīng；他曾经住在这里" is 曾经) — and no sentence, nor a part in another language ("用复数). Se dit de
    /// choses très différentes…"). A note in brackets in another language goes ("规定动作(on dit aussi…)").
    static func chineseGloss(_ gist: String) -> String {
        var chinese: [String] = []
        for raw in parts(of: gist.trimmingCharacters(in: .whitespacesAndNewlines)) {
            // (A note in another language, or an account in sentences — a place's: "设菲尔德（英格兰南约克郡的工业大城。…；但当地
            // 几家工厂在 20 世纪末关闭，造成很多人失业）" is 设菲尔德. A label of a field or a use in its own brackets goes:
            // "〈旧〉 棋盘盘面" is 棋盘盘面, "〔医〕 脓肿" 脓肿.)
            var p = raw.replacingOccurrences(of: "[(（][^()（）]*[A-Za-zÀ-ÿ][^()（）]*[)）]", with: "", options: .regularExpression)
                .replacingOccurrences(of: "[(（][^()（）]*[。？！][^()（）]*[)）]", with: "", options: .regularExpression)
                .replacingOccurrences(of: "[〈〔][^〈〉〔〕]{1,5}[〉〕]\\s*", with: "", options: .regularExpression)
            guard let first = p.firstIndex(where: { $0.unicodeScalars.contains { (0x3400...0x9FFF).contains($0.value) } }) else {
                if chinese.isEmpty { continue } else { break }
            }
            // After a meaning, an expression with its own ("(用木板或布画的)画作；tableau vivant 舞台造型": tableau vivant is
            // the expression, 舞台造型 not a meaning of tableau) ends the line: words, not a label's abbreviation.
            let before = p[..<first]
            if !chinese.isEmpty, !before.contains("."),
               before.range(of: "[A-Za-zÀ-ÿ]{2,}['’\\s]+[A-Za-zÀ-ÿ]{2,}", options: .regularExpression) != nil { break }
            // A label before the meaning goes ("adj. 坚固的"); a bracket that opens on it stays ("(静止图像压缩)标准", "《圣经》").
            if before.range(of: "[A-Za-zÀ-ÿ]{2,}", options: .regularExpression) != nil {
                var from = first
                while from > p.startIndex, "〔【［[（(《“‘「".contains(p[p.index(before: from)]) { from = p.index(before: from) }
                p = String(p[from...])
            }
            // The first meaning in a part that goes on in another language, or to a note, is what comes before: "百合;百合花
            // ◇ Famille des liliacées." is 百合;百合花, "古语, 古词: 《 S'éjouir》, 《aucuns》 sont des archaïsmes" 古语, 古词.
            // After a meaning, such a part ends the line.
            var cut = false
            if let r = p.range(of: "◇|[A-Za-zÀ-ÿ]{3,}|《\\s*[A-Za-zÀ-ÿ]", options: .regularExpression) {
                guard chinese.isEmpty else { break }
                p = String(p[..<r.lowerBound]); cut = true
            }
            p = p.trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: cut ? ",;，、:：" : ",;，、")))
            // (A sentence is an example's or an idiom's: "都考虑过了。不必再谈了".)
            if p.isEmpty || p.contains(where: { "。？！?!".contains($0) }) { if chinese.isEmpty { continue } else { break } }
            // (Once: "鉴于, 由于" and "鉴于, 由于;既然" are one.)
            if let i = chinese.firstIndex(where: { p.hasPrefix($0) }) { chinese[i] = p }
            else if !chinese.contains(where: { $0.hasPrefix(p) }) { chinese.append(p) }
            if cut { break }
        }
        return chinese.prefix(2).joined(separator: "；")
    }

    /// A text's parts between "；", but not inside brackets: "露兜树属植物（热带乔木或灌木…；有些品种的叶子亦用于东南亚烹饪…）" is one.
    /// (Where its brackets do not close, between every "；".)
    static func parts(of text: String) -> [String] {
        var out: [String] = [], part = "", depth = 0
        for ch in text {
            if "(（[［".contains(ch) { depth += 1 } else if ")）]］".contains(ch) { depth -= 1 }
            if ch == "；", depth == 0 { out.append(part); part = "" } else { part.append(ch) }
            if depth < 0 { return text.components(separatedBy: "；") }
        }
        return depth == 0 ? out + [part] : text.components(separatedBy: "；")
    }

    // MARK: Word at a position (hover)

    /// The language around a place in a text: that of its sentence when the sentence is long enough
    /// to tell (a page may mix languages; what was read may hold several paragraphs), else that of
    /// the whole text; nil when neither is clear.
    func language(around offset: Int, in text: String, allowed langs: [String]) -> String? {
        let range = Sentence.range(in: text, offset: offset)
        if range.length < (text as NSString).length,
           let l = Morphology.confidentLanguage(of: (text as NSString).substring(with: range), allowed: langs) { return l }
        return Morphology.confidentLanguage(of: text, allowed: langs)
    }

    /// Lookup for the word at `offset` (UTF-16) in `text`, preferring a dictionary entry for an
    /// expression it is part of ("pommes de terre" → "pomme de terre", "gave it up" → "give up").
    ///
    /// Among capitals, a small l that is as likely a capital I — one stroke in most typefaces, and text read off a
    /// picture has "Al" for "AI", "APl" for "API": the word with capital I's in their place, for a word of two to
    /// five letters that is all capitals but for its l's. Nil for any other word.
    public static func capitalsReading(of word: String) -> String? {
        guard (2...5).contains(word.count), word.contains("l"), word.contains(where: \.isUppercase),
              word.allSatisfy({ $0 == "l" || ($0.isASCII && $0.isUppercase) }) else { return nil }
        return word.replacingOccurrences(of: "l", with: "I")
    }

    /// The symbols of elements with a small l in them, which `capitalsReading` would read otherwise.
    static let elementsWithL: Set<String> = ["Al", "Cl", "Tl", "Fl"]
    /// Words that say a sentence speaks of the element itself — of metals, and what is made of them —: not of
    /// chemistry at large, where AI is used as much ("We use AI to study chemistry", "AI designs new compounds": the
    /// review of d647276, R12)…
    static let chemistry: Set<String> = ["metal", "metals", "metallic", "aluminium", "aluminum", "chlorine", "thallium", "fluorine",
                                         "alloy", "alloys", "oxide", "oxides", "ore", "ores", "isotope", "isotopes", "ion", "ions",
                                         "cation", "cations", "anion", "anions", "foil", "foils", "coating", "coatings", "coated",
                                         "sputtered", "anodized", "anodised", "electrode", "electrodes", "electrolyte", "smelting",
                                         "smelter", "bauxite", "corrosion", "oxidation",
                                         // (Other metals by name, and what is measured of them: "The density of Al is lower than
                                         // that of copper" — the review of 7fa7382, A10. Not those that are other words as much:
                                         // gold, silver, iron, tin, lead; nor silicon, of Silicon Valley.)
                                         "copper", "zinc", "nickel", "steel", "brass", "bronze", "magnesium", "titanium", "sodium",
                                         "potassium", "calcium", "lithium", "cobalt", "chromium", "tungsten", "platinum",
                                         "density", "melting", "conductivity", "ductile", "malleable",
                                         // (What a metal is and does, said of no program: "Al is a good conductor", "Al melts at
                                         // 660 °C", "Al reacts with oxygen", "Al has three valence electrons", "Al is used to make
                                         // cans" — the review of a979dbf, E10. Not "electricity", "mass", "temperature", "acids",
                                         // said of AI as much: "AI uses a lot of electricity", "mass adoption of AI", amino acids.)
                                         "conductor", "conductors", "conductive", "resistivity", "melts", "melted", "molten",
                                         "valence", "electron", "electrons", "proton", "protons", "neutron", "neutrons", "oxygen",
                                         "cans", "cookware",
                                         // ("Al oxidizes in air", "Al has a face-centered cubic structure": the review of 9dcfabb,
                                         // F12.)
                                         "oxidizes", "oxidises", "oxidize", "oxidise", "corrodes", "corrode", "corroded", "tarnishes",
                                         "cubic", "fcc", "face-centered", "face-centred", "crystalline"]
    /// What only a program does, said of the word as the one doing it — "AI predicts the melting point of alloys", "AI can
    /// predict the properties of metals", "AI finds defects in thin films", "AI is used to detect defects in metals" —: a
    /// clue that outweighs words of metals, which say only what the sentence is about (the review of 9dcfabb, F12). The
    /// verb's present ("predicts"), or its base after a modal or after "used to"; not a past, which may be a participle
    /// ("Al found in the crust").
    static let programActs: Set<String> = ["predict", "find", "detect", "learn", "generate", "design", "analyse", "analyze", "classify",
                                           "identify", "recognise", "recognize", "recommend", "suggest", "estimate", "simulate", "write",
                                           "answer", "understand", "decide", "think", "translate", "summarise", "summarize", "optimise",
                                           "optimize", "automate", "discover", "solve", "monitor", "screen", "help", "assist", "reason",
                                           "plan", "calculate", "model", "check", "review", "spot", "flag", "forecast", "diagnose", "inspect",
                                           "read", "chat", "reply", "know"]
    static func programAct(_ word: String, base: Bool) -> Bool {
        if base { return programActs.contains(word) }
        if word.hasSuffix("ies") { return programActs.contains(String(word.dropLast(3)) + "y") }
        if word.hasSuffix("es"), programActs.contains(String(word.dropLast(2))) { return true }
        return word.hasSuffix("s") && programActs.contains(String(word.dropLast()))
    }
    /// Verbs that put a thing to a use — "We use AI to analyse metals and alloys", read "Al" —: what is used to do
    /// something is a tool, whatever the sentence speaks of (A10).
    static let useVerbs: Set<String> = ["use", "uses", "used", "using", "employ", "employs", "employed", "employing",
                                        "leverage", "leverages", "leveraged", "leveraging"]
    /// … or two words together that do ("We deposited a thin film of Al on glass")…
    static let chemistryPairs: Set<String> = ["chemical symbol", "chemical element", "chemical elements", "thin film", "thin films",
                                              "thin layer", "atomic number", "periodic table",
                                              // ("Al conducts electricity", "Al is lighter than iron": E10.)
                                              "conducts electricity", "conduct electricity", "conducting electricity", "conducts heat",
                                              "conduct heat", "reacts with", "react with", "reacted with", "than iron", "than steel",
                                              "than copper", "than gold", "than silver", "than lead", "than tin", "than titanium",
                                              "than magnesium", "than zinc"]
    /// What is measured of a thing, which a metal has: "the mass of Al", "the hardness of Al" (E10) — not what AI has
    /// ("the power of AI", "the rise of AI"), nor what both have ("the weight of", "the temperature of").
    static let measuredOf: Set<String> = ["mass", "hardness", "purity", "resistivity", "density", "conductivity", "oxide", "oxides",
                                          "oxidation", "corrosion", "isotopes", "isotope", "ions", "alloys", "alloy"]
    /// … and other symbols of two letters beside it: not those that are words, with a capital at the head of a sentence
    /// or in a title ("He uses AI…", "Be careful…", "As an editor…": R12).
    static let symbols: Set<String> = ["Li", "Ne", "Na", "Mg", "Si", "Ar", "Ca", "Ti", "Cr", "Mn", "Fe", "Co", "Ni", "Cu",
                                       "Zn", "Ga", "Ge", "Se", "Br", "Kr", "Sr", "Zr", "Mo", "Ag", "Cd", "Sn", "Sb", "Xe", "Ba",
                                       "Pt", "Au", "Hg", "Pb", "Bi", "Ra", "Pu", "Al", "Cl"]
    /// A piece of a metal as it is worked on — what it is ("a layer of Al"), where ("on the sample"), how much ("100 nm"):
    /// one of these says little ("a layer of AI", "sample code"), two do ("A layer of Al was placed on the sample" — the
    /// review of 24f0deb, B10).
    static let pieces: Set<String> = ["layer", "layers", "film", "films", "sheet", "sheets", "piece", "pieces", "block", "blocks",
                                      "bar", "bars", "wire", "wires", "rod", "rods", "plate", "plates", "powder", "grains",
                                      "particles", "nanoparticles", "atoms", "strip", "strips", "flakes", "pellets", "ingot", "ingots", "slab",
                                      // ("The surface of Al was polished", one sign with what was done to it; "scratched the
                                      // surface of AI" none: E10.)
                                      "surface", "surfaces"]
    /// What is done to it in a laboratory ("Al was deposited on silicon")…
    static let laboratory: Set<String> = ["deposited", "deposition", "evaporated", "annealed", "annealing", "sputtering", "sputtered",
                                          "doped", "doping", "etched", "etching", "plated", "electroplated", "oxidized", "oxidised",
                                          "alloyed", "smelted", "thickness", "lattice",
                                          // ("An Al plate was polished": E10.)
                                          "polished", "polishing", "machined", "welded", "welding", "extruded", "forged", "quenched",
                                          "soldered", "brazed"]
    /// … what it is put on or what it is ("on silicon", "covers the glass", "the Al sample") — not a program's sample ("the
    /// sample app": the review of 24f0deb, B10)…
    static let materials: Set<String> = ["sample", "samples", "substrate", "substrates", "wafer", "wafers", "specimen", "specimens",
                                         "silicon", "glass", "quartz", "sapphire", "silica", "crucible"]
    static let programs: Set<String> = ["app", "apps", "application", "applications", "code", "project", "projects", "data", "file",
                                        "files", "program", "programs", "page", "pages", "site", "website", "model", "models", "text", "prompt"]
    /// … how much of it there is ("100 nm", "5 g": a weight after a number).
    static let units: Set<String> = ["nm", "µm", "μm", "mm", "wt", "eV", "keV", "GPa", "MPa", "ppm", "mol"]
    static let weights: Set<String> = ["g", "mg", "kg", "°C"]
    /// A piece of the metal named by its own word after the symbol — "an Al wire", "Al powder" (the review of 3785dec, C08):
    /// no such thing is made of AI. (Not "an Al layer", "an Al block", which a program has.)
    static let metalPieces: Set<String> = ["wire", "wires", "rod", "rods", "ingot", "ingots", "powder", "sheeting", "tubing"]
    /// Al, a man's name: after a word for him ("My friend Al lives in Paris", "Uncle Al" — not "the boss AI" of a game)…
    static let beforeAName: Set<String> = ["friend", "brother", "uncle", "cousin", "father", "dad", "daddy", "grandpa", "grandfather",
                                           "granddad", "son", "husband", "boyfriend", "fiancé", "fiance", "nephew", "neighbour", "neighbor",
                                           "colleague", "coworker", "buddy", "pal", "roommate", "flatmate", "classmate",
                                           "dear", "named", "ami", "copain", "frère", "oncle", "père", "papa", "fils", "mari", "voisin",
                                           "collègue", "cher"]
    /// … doing what only a person does ("Al smiled"; not "lives", "drove": "AI lives on your phone", "AI drove sales")…
    static let personVerbs: Set<String> = ["smiled", "smiles", "laughed", "laughs", "nodded", "shrugged", "grinned", "sighed",
                                           "whispered", "shouted", "yelled", "married", "waved", "winked", "cried", "hugged", "kissed",
                                           "habite", "vit"]
    /// … talked to ("I talked to Al about the weather": not "talk to AI", what is done with it)…
    static let talked: Set<String> = ["talked", "spoke"]
    /// … or said to be one ("Al is a good friend of mine").
    static let persons: Set<String> = ["friend", "guy", "man", "fellow", "gentleman", "brother", "father", "dad", "husband", "neighbour",
                                       "neighbor", "colleague", "cousin", "uncle", "son", "buddy", "pal"]

    /// The word at an offset of text read off a picture of the screen (text recognition): looked up as any word is —
    /// but where `capitalsReading` has another word for it, and the dictionaries write that one so, in capitals, it is
    /// the word ("AI is changing…" read as "Al is changing…": not aluminium), and the word as it was read is the
    /// other reading, a click away. Not where what was read is an ordinary word with a capital ("Il", "All").
    public func lookup(recognized text: String, offset: Int, in dicts: [MotDictionary], hint: String? = nil,
                       language forced: String? = nil) -> LookupResult? {
        let asRead = lookup(text: text, offset: offset, in: dicts, hint: hint, language: forced)
        let tokens = WordAt.tokens(in: text)
        guard let k = WordAt.tokenIndex(in: tokens, at: offset), let capitals = Self.capitalsReading(of: tokens[k].text) else { return asRead }
        let read = tokens[k].text
        if let r = asRead, r.headword == r.headword.lowercased(), r.headword.caseInsensitiveCompare(read) == .orderedSame { return asRead }
        // An element's symbol among words of chemistry, or beside another symbol: what was read ("Al is the chemical
        // symbol for aluminium", "Al and Fe are two metals"). So too a man named Al.
        if Self.elementsWithL.contains(read) {
            let sentence = Sentence.range(in: text, offset: offset)
            let inSentence = tokens.indices.filter { NSIntersectionRange(tokens[$0].range, sentence).length > 0 }
            let around = inSentence.filter { $0 != k }.map { tokens[$0].text }
            let pairs = zip(inSentence, inSentence.dropFirst()).map { tokens[$0].text.lowercased() + " " + tokens[$1].text.lowercased() }
            let word = { (i: Int) in tokens.indices.contains(i) && inSentence.contains(i) ? tokens[i].text.lowercased() : "" }
            let tool = Self.useVerbs.contains(word(k - 1)) && word(k + 1) == "to" && !["", "the", "a", "an", "this", "that", "its"].contains(word(k + 2))
                // (A program's kind of thing after it: "AI models predict the density of metals" — what is said of metals is
                // what the models do. E10)
                || (Self.programs.contains(word(k + 1)) && !Self.metalPieces.contains(word(k + 1)))
            // (A piece of the metal where it is worked on, by two signs; a man named Al — the review of 24f0deb, B10.) Signs of
            // a kind each: a piece of it ("a layer of Al", "an Al layer"), what is done to it, what it is on or is, how much.
            // ("Al was deposited on silicon", "An Al layer covers the glass", "The Al sample weighs 5 g" were AI: C08.)
            let material = inSentence.contains { i in
                i != k && (Self.materials.contains(tokens[i].text) || (i == inSentence.first && Self.materials.contains(tokens[i].text.lowercased())))
                    && !Self.programs.contains(word(i + 1))
            }
            let weighed = inSentence.contains { i in
                Self.weights.contains(tokens[i].text) && i > 0 && tokens[i - 1].text.allSatisfy({ $0.isNumber || $0 == "." || $0 == "," })
            }
            let signs = (Self.pieces.contains(word(k - 2)) && word(k - 1) == "of" || Self.pieces.contains(word(k + 1)) ? 1 : 0)
                + (around.contains { Self.laboratory.contains($0.lowercased()) } ? 1 : 0) + (material ? 1 : 0)
                + (around.contains(where: Self.units.contains) || weighed ? 1 : 0)
            // (What a thing is made of, a weight of it, a piece of the metal by its own name: the metal.)
            let made = (["of", "from"].contains(word(k - 1)) && ["made", "consists", "consisting", "composed"].contains(word(k - 2)))
                || (word(k - 1) == "of" && Self.measuredOf.contains(word(k - 2)))
                || (word(k - 1) == "of" && k >= 2 && (Self.weights.contains(tokens[k - 2].text) || Self.units.contains(tokens[k - 2].text)))
                || Self.metalPieces.contains(word(k + 1))
            let man = read == "Al" && (Self.beforeAName.contains(word(k - 1)) || Self.personVerbs.contains(word(k + 1))
                || (["to", "with"].contains(word(k - 1)) && Self.talked.contains(word(k - 2)))
                || (["is", "was"].contains(word(k + 1)) && (k + 2...k + 5).contains { Self.persons.contains(word($0)) }))
            // What it does, if a program's: "predicts", "can predict", "is used to detect" (F12).
            let modals: Set<String> = ["can", "could", "will", "would", "may", "might", "should", "must", "cannot"]
            // (Not a use found for it: "Al finds use in aircraft", "finds wide application", "finds its way into cans".)
            let putTo: Set<String> = ["use", "uses", "application", "applications", "wide", "widespread", "extensive", "its", "favour", "favor"]
            func acts(_ i: Int, base: Bool) -> Bool {
                Self.programAct(word(i), base: base) && !(["find", "finds"].contains(word(i)) && putTo.contains(word(i + 1)))
            }
            let said = acts(k + 1, base: false)
                || (modals.contains(word(k + 1)) && acts(k + 2, base: true))
                || (["is", "was", "are", "were", "be", "being"].contains(word(k + 1)) && word(k + 2) == "used" && word(k + 3) == "to"
                    && acts(k + 4, base: true))
            // (Its group in the periodic table: "Al is in group 13".)
            let group = inSentence.contains { i in word(i) == "group" && tokens.indices.contains(i + 1) && inSentence.contains(i + 1)
                && (tokens[i + 1].text.allSatisfy(\.isNumber) || ["iii", "iiia", "iiib"].contains(tokens[i + 1].text.lowercased())) }
            // Words of metals, other symbols, two signs of a piece of it: what the sentence is about — unless it says what
            // the word does, and that is a program's. (Made of it, a man named Al: the word itself.)
            let about = around.contains(where: { Self.chemistry.contains($0.lowercased()) || Self.symbols.contains($0) })
                || pairs.contains(where: Self.chemistryPairs.contains) || signs >= 2 || group
            if !tool, (about && !said) || made || man {
                // (The word in capitals the other reading, a click away — as the word read is, the other way round.)
                let other = (text as NSString).replacingCharacters(in: tokens[k].range, with: capitals)
                guard var r = asRead, let found = lookup(text: other, offset: offset, in: dicts, hint: hint, language: forced),
                      found.headword == capitals, r.headword != found.headword else { return asRead }
                if !r.alternatives.contains(where: { $0.headword == found.headword }) { r.alternatives.append(found) }
                return r
            }
        }
        let other = (text as NSString).replacingCharacters(in: tokens[k].range, with: capitals)
        guard var found = lookup(text: other, offset: offset, in: dicts, hint: hint, language: forced), found.headword == capitals else { return asRead }
        if let asRead, asRead.headword != found.headword { found.alternatives = [asRead] }
        return found
    }

    /// An expression counts when a dictionary that curates its entries lists it and either two
    /// dictionaries agree, or it has two content words, or the first dictionary of that language
    /// is the one that lists it. Otherwise the word itself is shown, and `expressions` tells the
    /// view what to look for inside its entry.
    /// - Parameter hint: the language to presume when neither the sentence nor the word tells (see the lookup of one word).
    /// - Parameter forced: the language the user says the text is in (see the lookup of one word): the sentence is not asked.
    public func lookup(text: String, offset: Int, in dicts: [MotDictionary], skipCJK: Bool = true, hint: String? = nil,
                       language forced: String? = nil) -> LookupResult? {
        let tokens = WordAt.tokens(in: text)
        guard let k = WordAt.tokenIndex(in: tokens, at: offset) else { return nil }
        // An elided word that is a word of its own, pointed at: "lorsqu'il" on "lorsqu" is
        // "lorsque" — unless the whole is one word ("presqu'île").
        if let head = WordAt.elidedHead(of: tokens[k], at: offset),
           Phrases.functionWords.contains(head.tail.lowercased()) || !knows(compound: tokens[k].text, in: dicts),
           let found = lookup(head.word, in: dicts, context: text,
                              contextLanguage: languages(of: dicts).contains("fr") ? "fr" : nil, hint: hint) {
            return found
        }
        // Words that hyphens join and no dictionary has as one word — "nineteenth-century", or
        // "lexemes—typically" with its dash read off the screen as a hyphen — are words of their
        // own: the one pointed at is looked up. Where no dictionary has that one either, the
        // whole is looked up as before (its first word: "dis-moi" is "dire").
        if let parts = WordAt.hyphenated(tokens[k]), !knows(compound: tokens[k].text, in: dicts) {
            var j = parts.firstIndex { offset < $0.range.location + $0.range.length } ?? parts.count - 1
            // (The "t" of "va-t-il" is no word: the verb before it is what is asked about.)
            if parts[j].text == "t", j > 0, j < parts.count - 1 { j = 0 }
            var split = tokens
            split.replaceSubrange(k...k, with: parts)
            if let found = lookup(tokens: split, center: k + j, of: text, in: dicts, skipCJK: skipCJK, hint: hint, forced: forced) { return found }
        }
        return lookup(tokens: tokens, center: k, of: text, in: dicts, skipCJK: skipCJK, hint: hint, forced: forced)
    }

    /// What a French verb takes after it, joined by hyphens: its pronouns ("dis-moi", "va-t-il", "donne-le-moi",
    /// "va-t'en"), and "-ci", "-là".
    static let clitics: Set<String> = ["moi", "toi", "lui", "nous", "vous", "leur", "le", "la", "les", "l", "en", "y", "je", "j", "tu",
                                       "il", "elle", "on", "ils", "elles", "ce", "c", "ci", "là", "t", "m"]
    static func onlyClitics(after first: String, in word: String) -> Bool {
        let rest = word.split(separator: "-").dropFirst().flatMap { $0.split(whereSeparator: { "'’".contains($0) }) }
        return !rest.isEmpty && rest.allSatisfy { clitics.contains($0.lowercased()) }
    }

    /// The lookup for one of a text's words (`lookup(text:offset:in:)`).
    /// - Parameter forced: the language the user says the text is in.
    /// - Parameter given: the language to read the text as, whatever it looks like.
    private func lookup(tokens: [TextSpan], center k: Int, of text: String, in dicts: [MotDictionary], skipCJK: Bool,
                        hint: String? = nil, forced: String? = nil, as given: String? = nil) -> LookupResult? {
        let center = tokens[k]
        if skipCJK, WordAt.isCJK(center.text) { return nil }

        let langs = languages(of: dicts)
        let key = given != nil ? nil : forced.flatMap { l in
            langs.contains(l) && langs.filter({ Morphology.supported.contains($0) }).count > 1 ? l : nil
        }
        let contextLanguage = given ?? key ?? language(around: center.range.location, in: text, allowed: langs)
        var lemmaCache: [Int: [String]] = [:]
        func lemmas(_ i: Int) -> [String] {
            if let c = lemmaCache[i] { return c }
            let t = tokens[i]
            var out: [String] = []
            for d in dicts {
                // (A word a dictionary has an entry for may lead to others it is no form of: what another country calls
                // the thing — "run" to "ladder", to "stand". Those do not stand for it in an expression: "the run up to
                // the election" is not stand up to.)
                let own = contextLanguage == "en" && d.spells(t.text)
                for l in d.lemmas(for: t.text) where !out.contains(where: { $0.caseInsensitiveCompare(l.lemma) == .orderedSame }) {
                    if own, FormTags.tags(of: t.text, base: l.lemma, language: "en").isEmpty { continue }
                    out.append(l.lemma)
                }
            }
            // Guessed base forms count only when some dictionary knows them ("terr" is not a word).
            for c in Morphology.candidates(for: t.text, context: text, contextRange: t.range, languages: langs, contextLanguage: contextLanguage).prefix(4)
            where (c.language == nil || contextLanguage == nil || c.language == contextLanguage)
                && !out.contains(where: { $0.caseInsensitiveCompare(c.form) == .orderedSame })
                && dicts.contains(where: { $0.contains(c.form) }) { out.append(c.form) }
            lemmaCache[i] = Array(out.prefix(3))
            return lemmaCache[i]!
        }
        // In French, avoir and être before a participle are a tense's auxiliary: "il a mangé une pomme"
        // holds no expression "a mangé" to look for in the entry of "manger".
        var auxiliaryCache: [Int: Bool] = [:]
        func auxiliary(_ i: Int) -> Bool {
            guard contextLanguage == "fr" else { return false }
            if let c = auxiliaryCache[i] { return c }
            let a = Phrases.isAuxiliary(i, text: text, tokens: tokens, lemmas: lemmas)
            auxiliaryCache[i] = a
            return a
        }
        // English: what the sentence uses each word as.
        var classCache: [Int: NLTag?] = [:]
        func lexicalClass(_ i: Int) -> NLTag? {
            guard tokens.indices.contains(i) else { return nil }
            if let c = classCache[i] { return c }
            let c = Range(tokens[i].range, in: text).flatMap { Morphology.lexicalClass(in: text, range: $0, language: "en") }
            classCache[i] = c
            return c
        }
        let ns = text as NSString
        let phraseDicts = dictionaries(dicts, covering: contextLanguage).filter(\.trustsPhrases)
        func joined(_ t: Int) -> Bool { t + 1 < tokens.count && Phrases.joiner(after: t, in: tokens, of: ns) != nil }
        /// The text uses the words otherwise. A verb and an adjective, the adjective of the noun after it: "makes good
        /// bread" is not make good (but "make sure students arrive", "went missing yesterday"). A passive participle's
        /// base form and a preposition that begins a phrase of its own: "written in pencil" is not write in (but "was
        /// broken into last night", "was turned into a museum", "was hooked on drugs").
        /// A verb of going's "to" says where, or what for: "came to the party", "goes to work", "went to buy milk", "is
        /// going to rain" are not come to, go to (but "came to after an hour", "came to a hundred pounds", "Will it come
        /// to a fight?", "it would come to this").
        func destination(_ i: Int) -> Bool {
            let j = i + 1
            guard contextLanguage == "en", joined(i), joined(j), Phrases.bare(tokens[j].text).lowercased() == "to", lexicalClass(i) == .verb,
                  ([Phrases.bare(tokens[i].text).lowercased()] + lemmas(i).map { $0.lowercased() }).contains(where: Phrases.goingVerbs.contains),
                  let next = lexicalClass(j + 1)
            else { return false }
            if next == .verb { return true }
            // Only "come to" and "run to" come to an amount ("came to a hundred pounds", "won't run to a new car"); the
            // others' "to" says where ("went to high school", "moved to new offices", "went to two concerts").
            let forms = [Phrases.bare(tokens[i].text).lowercased()] + lemmas(i).map { $0.lowercased() }
            let come = forms.contains("come"), run = forms.contains("run")
            guard come || run else { return true }
            guard [.determiner, .noun, .personalName, .placeName, .organizationName, .number].contains(next) else { return false }
            let object = Phrases.bare(tokens[j + 1].text).lowercased()
            let then = joined(j + 1) ? Phrases.bare(tokens[j + 2].text).lowercased() : ""
            if next == .number || Phrases.amounts.contains(object) || (["a", "an"].contains(object) && Phrases.amounts.contains(then)) { return false }
            if ["this", "that"].contains(object), !(joined(j + 1) && [.noun, .adjective].contains(lexicalClass(j + 2))) { return false }
            guard come else { return true }
            // "It came to a fight", "what it comes to" — not "the people that came to the meeting", "the cat… it ran".
            let around = FormTags.Around(text: text, range: tokens[i].range, language: "en")
            let subject = around.before(6, clause: true).first {
                !EnglishForms.between.contains($0) && !EnglishForms.auxiliaries.contains($0) && !EnglishForms.haveForms.contains($0)
                    && !EnglishForms.beForms.contains($0) && !["wo", "ca", "sha", "going", "used"].contains($0)
            } ?? ""
            if ["that", "which"].contains(subject) {
                let tagged = around.taggedBefore(8)
                if let s = tagged.firstIndex(where: { $0.word == subject }), s + 1 < tagged.count, let t = tagged[s + 1].tag,
                   [.noun, .pronoun, .determiner, .personalName, .placeName, .organizationName].contains(t) { return true }
            }
            return !["it", "this", "that", "what", "which", "there"].contains(subject)
        }
        func misread(_ c: Phrases.Candidate) -> Bool {
            guard contextLanguage == "en", c.length == 2 else { return false }
            let i = c.span.lowerBound, j = c.span.upperBound
            guard j == i + 1, joined(j) else { return false }
            if lexicalClass(i) == .verb, lexicalClass(j) == .adjective, lexicalClass(j + 1) == .noun,
               !Phrases.timeWords.contains(Phrases.bare(tokens[j + 1].text)), !(joined(j + 1) && lexicalClass(j + 2) == .verb) {
                // ("make sure windows are locked", "put forward proposals"; "made public details of the plan" — not
                // "make certain changes", "runs short films".)
                let adjective = Phrases.bare(tokens[j].text).lowercased()
                let verbs = [Phrases.bare(tokens[i].text).lowercased()] + lemmas(i).map { $0.lowercased() }
                let result = verbs.contains { Phrases.resultatives[$0]?.contains(adjective) ?? false }
                let after = joined(j + 1) ? Phrases.bare(tokens[j + 2].text).lowercased() : ""
                if !result || (Phrases.attributive.contains(adjective) && after != "of") { return true }
            }
            let particle = Phrases.bare(tokens[j].text)
            let head = Phrases.bare(tokens[i].text)
            let asWritten = Fold.punctuation(tokens[i].text) + " " + Fold.punctuation(tokens[j].text)
            if destination(i) { return true }
            // The particle begins an expression of its own with the words after it — "left in a hurry", "lives in the
            // moment", "I'll check in the morning": in a hurry, in the moment, in the morning — and the verb stands
            // alone there.
            if Phrases.particles.contains(particle.lowercased()), lexicalClass(i) == .verb {
                for n in [3, 4] where j + n - 1 < tokens.count {
                    guard (j..<(j + n - 1)).allSatisfy({ Phrases.joiner(after: $0, in: tokens, of: ns) == " " }) else { break }
                    let own = (j..<(j + n)).map { Fold.punctuation(tokens[$0].text) }.joined(separator: " ")
                    if phraseDicts.contains(where: { $0.contains(own) }) { return true }
                }
            }
            // A passive's "in", "on", "at", "for" with a noun phrase says where or what for ("written in pencil", "left on
            // the bus", "sent for repairs", "shot at a studio") — not after the verbs whose expression it is ("was
            // mistaken for her sister", "was based on a true story"). After "through", "with"… the noun is mostly the
            // expression's own ("was pushed through Parliament"). (The words as written are an entry of their own where a
            // dictionary has them: "hooked on".)
            if let kept = Phrases.keptAfterPassive[particle.lowercased()], lexicalClass(i) == .verb, EnglishForms.isPastParticiple(head),
               Fold.key(c.text) != Fold.key(asWritten), !lemmas(i).contains(where: { kept.contains($0.lowercased()) }) {
                let before = FormTags.Around(text: text, range: tokens[i].range, language: "en").before(4).filter { !EnglishForms.between.contains($0) }
                guard let auxiliary = before.first, EnglishForms.beForms.contains(auxiliary) || EnglishForms.getForms.contains(auxiliary) else { return false }
                guard let next = lexicalClass(j + 1), [.noun, .determiner, .adjective, .number, .personalName, .placeName, .organizationName].contains(next) else { return false }
                var t = j + 1
                while t < tokens.count, t <= j + 4 {
                    if Phrases.timeWords.contains(Phrases.bare(tokens[t].text)) { return false }
                    guard t + 1 < tokens.count, Phrases.joiner(after: t, in: tokens, of: ns) != nil else { break }
                    t += 1
                }
                return true
            }
            return false
        }
        /// English: the word follows an article or a possessive, an adjective between at most ("a run", "your turn", "a
        /// quick run"), or a number it is counted by ("three runs"): the sentence names a thing with it.
        func followsArticle(_ i: Int) -> Bool {
            guard i > 0, joined(i - 1) else { return false }
            func article(_ t: Int) -> Bool {
                let p = Phrases.bare(tokens[t].text)
                // ("Plan A set up the meeting": a letter.)
                if p == "a", tokens[t].text == "A", t > 0, joined(t - 1) { return false }
                if ["a", "an", "the", "my", "your", "our", "their", "its", "his"].contains(p) { return true }
                // ("I made her turn on the light", "we watched her run in the park": whom, not whose.)
                return p == "her" && !(t > 0 && joined(t - 1) && Phrases.bareInfinitiveVerbs.contains(Phrases.bare(tokens[t - 1].text)))
            }
            if article(i - 1) { return true }
            guard lexicalClass(i) == .noun else { return false }
            if lexicalClass(i - 1) == .number { return true }
            return i > 1 && joined(i - 2) && lexicalClass(i - 1) == .adjective && article(i - 2)
        }
        /// English, a word and the particle after it, the word a thing the verb before it is done to, or a determiner, a
        /// word of how many or an adjective names: "They put books on the desk", "some books on display", "put book on
        /// sale" are books put somewhere — no "book on", to book a place (the review of a979dbf, E06). Not a word the
        /// sentence uses as a verb ("We booked on the early train", "You can book on the website", "made her turn on the
        /// light"), nor one that is a noun with the particle ("a day off", "a set-up", "a mix-up", "an add-on"): only a
        /// particle that says where, and no such noun.
        func nounBeforeParticle(_ c: Phrases.Candidate) -> Bool {
            let i = c.span.lowerBound, j = c.span.upperBound
            let particle = Phrases.bare(tokens[j].text).lowercased()
            guard c.span.count == 2, c.length == 2, i > 0, joined(i - 1), ["on", "in", "onto", "into", "upon", "under", "at"].contains(particle),
                  lexicalClass(i) == .noun else { return false }
            let words = c.text.lowercased()
            if dicts.contains(where: { $0.contains(words.replacingOccurrences(of: " ", with: "-")) || $0.contains(words.replacingOccurrences(of: " ", with: "")) }) {
                return false
            }
            let before = Phrases.bare(tokens[i - 1].text).lowercased()
            // ("her" a thing's or the one a verb makes do it: "made her turn on the light".)
            if before == "her", i > 1, Phrases.bareInfinitiveVerbs.contains(Phrases.bare(tokens[i - 2].text).lowercased()) { return false }
            if Phrases.determiners.contains(before) || Phrases.quantifiers.contains(before) { return true }
            guard let b = lexicalClass(i - 1) else { return false }
            if [.determiner, .number, .adjective].contains(b) { return true }
            // (A verb's thing — not after one that goes with another verb: "will", "can", "to", "let".)
            return b == .verb && !EnglishForms.auxiliaries.contains(before) && !EnglishForms.beForms.contains(before)
                && !EnglishForms.haveForms.contains(before) && !Phrases.bareInfinitiveVerbs.contains(before)
                && !["do", "does", "did", "to", "please", "let", "lets", "help", "helps", "helped"].contains(before)
        }
        /// English, an expression that ends in an article and its word, the word an adjective of the noun after it — a
        /// thing's name the expression would cut in two: "on a high shelf" is no "on a high" (a state of excitement), "in
        /// the dark room" no "in the dark"; but "on a high after the victory", "ended the season on a high" are (E08). Not
        /// an expression that is itself said of a thing ("a brand new house", "make sure students…", "put forward
        /// proposals").
        /// (Its word a comparative too — "on a higher shelf" —, the noun after more words of what the thing is like — "on
        /// a high wooden shelf", "a high narrow shelf" — or a word no tagger knows: "on a high bookcase". Each was "on a
        /// high": the review of 9dcfabb, F11.)
        func cutInsideName(_ c: Phrases.Candidate) -> Bool {
            let j = c.span.upperBound
            guard c.span.count >= 3, joined(j), Phrases.joiner(after: j, in: tokens, of: ns) == " ",
                  ["a", "an", "the"].contains(Phrases.bare(tokens[j - 1].text).lowercased()) else { return false }
            let written = Phrases.bare(tokens[j].text).lowercased()
            let word = c.text.split(separator: " ").last.map { $0.lowercased() } ?? ""
            let compared = written != word && Phrases.isDegree(written, of: word)
            guard compared || lexicalClass(j).map({ [.adjective, .noun].contains($0) }) == true else { return false }
            var t = j + 1
            while t < tokens.count, t <= j + 3 {
                let w = Phrases.bare(tokens[t].text).lowercased()
                if Phrases.timeWords.contains(w) { return false }
                let kind = lexicalClass(t)
                if kind == .noun { return true }
                if kind == .otherWord, w.count > 2, w.allSatisfy({ $0.isLetter && $0.isLowercase }), !Phrases.isFunctionWord(w) { return true }
                guard kind == .adjective, joined(t), Phrases.joiner(after: t, in: tokens, of: ns) == " " else { return false }
                t += 1
            }
            return false
        }
        /// The verb at the expression's start said to someone, in the form one says it: a command — first in its sentence
        /// or clause, a word of asking at most before it ("Take a walk!", "Please take a walk", "Go take a walk") — or
        /// what someone is told, paid, asked to do ("He told me to take a walk", "They paid Miss Beane to take a walk").
        /// Not what one does, did or wants to do: "We take a walk", "They are taking a walk", "Let us take a walk", "I
        /// want to take a walk" (F11).
        func saidToSomeone(_ c: Phrases.Candidate) -> Bool {
            let v = c.span.lowerBound
            guard let verb = c.text.split(separator: " ").first?.lowercased(), Phrases.bare(tokens[v].text).lowercased() == verb else { return false }
            var t = v
            let asking: Set<String> = ["please", "just", "go", "now", "so", "then", "and", "oh", "kindly", "simply"]
            while t > 0, joined(t - 1), asking.contains(Phrases.bare(tokens[t - 1].text).lowercased()) { t -= 1 }
            if t == 0 || !joined(t - 1) { return true }
            guard t >= 2, joined(t - 2), Phrases.bare(tokens[t - 1].text).lowercased() == "to" else { return false }
            // (A person: one a pronoun says, or a name — a capital not first in the sentence.)
            let who = tokens[t - 2].text
            return ["me", "him", "her", "them", "us", "you"].contains(Phrases.bare(who).lowercased())
                || (t - 2 > 0 && who.first(where: \.isLetter)?.isUppercase == true)
        }
        /// A thing taken, its words what they say: "take a walk", "took a walk", "taking a walk" — a verb of taking, an
        /// article, a noun.
        func thingTaken(_ c: Phrases.Candidate) -> Bool {
            let i = c.span.lowerBound
            return c.span.count == 3 && Self.takingVerbs.contains(Phrases.bare(tokens[i].text).lowercased())
                && ["a", "an", "the"].contains(Phrases.bare(tokens[i + 1].text).lowercased()) && lexicalClass(i + 2) == .noun
        }
        /// An idiom that begins with an article, the thing a verb before it is done to in an expression of its own: "We
        /// took a walk in the park", "went for a walk in the park" — a walk taken (take a walk, go for a walk) —, not "a
        /// walk in the park", a thing done with ease; "It was a walk in the park" is (E08).
        func objectOfExpression(_ c: Phrases.Candidate) -> Bool {
            // (The idiom with its article, or without it after one: "walk in the park" of "a walk in the park".)
            var a = c.span.lowerBound
            let articles: Set<String> = ["a", "an", "the"]
            if !articles.contains(Phrases.bare(tokens[a].text).lowercased()), a > 0, joined(a - 1),
               articles.contains(Phrases.bare(tokens[a - 1].text).lowercased()) { a -= 1 }
            // (An idiom of a thing and more — "a walk in the park", "a piece of cake" —, not a thing's name of two words, which
            // is what is taken: "a day off".)
            guard c.span.upperBound - a >= 3, a > 0, joined(a - 1), joined(a) else { return false }
            let article = Phrases.bare(tokens[a].text).lowercased(), noun = Phrases.bare(tokens[a + 1].text).lowercased()
            guard articles.contains(article) else { return false }
            var v = a - 1, between = ""
            if lexicalClass(v) == .preposition, v > 0, joined(v - 1) { between = Phrases.bare(tokens[v].text).lowercased() + " "; v -= 1 }
            let written = Phrases.bare(tokens[v].text).lowercased()
            guard lexicalClass(v) == .verb, !EnglishForms.beForms.contains(written) else { return false }
            let verbs = [written] + lemmas(v).map { $0.lowercased() }
            // A thing taken, gone for, enjoyed, wanted: what it is ("enjoyed a walk in the park", "would like a piece of cake")
            // — not what one is ("was a piece of cake"), what a thing costs ("cost an arm and a leg"), nor what one has or
            // needs ("had a change of heart", "needs a shot in the arm").
            if verbs.contains(where: { Self.takingVerbs.contains(between + $0) || Self.takingVerbs.contains($0 + (between.isEmpty ? "" : " " + between.trimmingCharacters(in: .whitespaces))) }) { return true }
            return verbs.contains { verb in phraseDicts.contains { $0.contains(verb + " " + between + article + " " + noun) } }
        }
        /// The dictionaries have the expression only as another one, of other words than the sentence's (or their bases):
        /// Webster's "take a walk" is its "take a hike". Not "carried out" as "carry out", nor "make up one's mind".
        func filedElsewhere(_ s: [LookupSection], _ c: Phrases.Candidate) -> Bool {
            var own = Set(c.text.split(separator: " ").map { Fold.key(String($0)) })
            for t in c.span { own.insert(Fold.key(Phrases.bare(tokens[t].text))); for l in lemmas(t) { own.insert(Fold.key(l)) } }
            let stand: Set<String> = ["one's", "ones", "one", "someone", "somebody", "something", "oneself", "sb", "sth", "someone's"]
            let articles = s.flatMap(\.articles)
            return !articles.isEmpty && articles.allSatisfy { a in
                let theirs = Fold.punctuation(a.headword).lowercased().split(whereSeparator: { $0 == " " || $0 == "-" }).map { Fold.key(String($0)) }
                return theirs.count >= 2 && theirs.contains { !own.contains($0) && !stand.contains($0) }
            }
        }
        let candidates = Phrases.candidates(text: text, tokens: tokens, center: k, auxiliary: auxiliary, lemmas: lemmas,
                                            lexicalClass: contextLanguage == "en" ? lexicalClass : nil)
        var hit: (phrase: String, sections: [LookupSection])?
        var written: String?
        for c in candidates {
            // An article and a word are that word ("the worst", "la plupart"), unless a name is meant.
            if c.length == 2, !c.strong, Phrases.isArticleAndWord(c.text) { continue }
            // "have to go", "love to come": an infinitive, not "to-go" or Togo.
            if contextLanguage == "en", c.length == 2, !c.strong, !c.text.contains("-"),
               Phrases.bare(tokens[c.span.lowerBound].text).lowercased() == "to", lexicalClass(c.span.upperBound) == .verb { continue }
            guard phraseDicts.contains(where: { $0.contains(c.text) }) else { continue }
            if contextLanguage == "en", nounBeforeParticle(c) || cutInsideName(c) || objectOfExpression(c) { continue }
            let object = joined(c.span.upperBound) ? lexicalClass(c.span.upperBound + 1) : nil
            // English, a word and a particle after an article or a possessive: the word is a thing there, not what is
            // done. Where the particle begins a phrase of its own, the two are no expression at all: "a run in the
            // park", "a break in the clouds", "your turn on the swing" are a run, a break, a turn (but "a day off this
            // week", where the phrase says when).
            let i = c.span.lowerBound, j = c.span.upperBound
            let after = contextLanguage == "en" && c.span.count == 2 && Phrases.particles.contains(Phrases.bare(tokens[j].text))
                && Phrases.joiner(after: i, in: tokens, of: ns) == " " && followsArticle(i)
            if after, object.map({ [.determiner, .pronoun].contains($0) }) == true,
               !(joined(j + 1) && Phrases.timeWords.contains(Phrases.bare(tokens[j + 2].text))) { continue }
            // (Nor a particle a time is said with, the time right after it: "a walk on Sunday" is no walk-on. F11)
            if after, joined(j), Phrases.takesTime(Phrases.bare(tokens[j].text).lowercased(), Phrases.bare(tokens[j + 1].text).lowercased()) { continue }
            // Elsewhere they are a word written apart ("a show off", "my go to person", "the set up for the show"): the
            // dictionaries' word joined by a hyphen or closed up where they have one, the two words where they have
            // none ("a day off", "a way out"). Not a participle, which says what was done to the thing after it ("the
            // broken down car", "a made up story"), nor a form in -ing ("the breaking up of the ice").
            let word = Phrases.bare(tokens[i].text)
            let thing = after && !word.hasSuffix("ing") && !EnglishForms.isPastParticiple(word)
            // … and where the particle says which way and ends its clause there, or goes on with a place — "look the
            // word up in a dictionary", "threw the ball up in the air", "had a drink up on the roof", "picked the ball
            // up" — it is the verb's before the thing, or says where: no word up, ball up, drink up. (The dictionaries'
            // word joined up is still what the two are: "a mix up in the order".)
            let next = joined(j) ? Phrases.bare(tokens[j + 1].text).lowercased() : nil
            let stranded = thing && Phrases.wayParticles.contains(Phrases.bare(tokens[j].text).lowercased())
                && (next == nil || object == .preposition || next == "here" || next == "there")
            // (A verb too where its particle has an object: "Show off your skills" — not "a show off", "my go to person".)
            let verb = contextLanguage != "en" || (!thing && (lexicalClass(i) == .verb
                || (c.length == 2 && object.map { [.determiner, .pronoun, .preposition].contains($0) } == true)))
            func found(_ phrase: String) -> [LookupSection] {
                let all = sections(forPhrase: phrase, in: phraseDicts, language: contextLanguage, verb: verb)
                guard thing else { return all }
                func only(_ keep: (MotDictionary.Article) -> Bool) -> [LookupSection] {
                    all.compactMap { x in
                        let a = x.articles.filter(keep)
                        return a.isEmpty ? nil : LookupSection(dictionary: x.dictionary, articles: a, language: x.language)
                    }
                }
                var joinedUp = only { Phrases.isJoined($0.headword, of: phrase) }
                // (Where no dictionary leads there from the words written apart: "the run up to the election".)
                let words = phrase.split(separator: " ")
                for spelling in [words.joined(separator: "-"), words.joined()] where joinedUp.isEmpty {
                    joinedUp = phraseDicts.compactMap { d in
                        let a = d.articles(for: spelling, accents: .exact).filter { Phrases.isJoined($0.headword, of: phrase) }
                        return a.isEmpty ? nil : LookupSection(dictionary: d, articles: Array(a.prefix(maxArticlesPerDictionary)), language: contextLanguage)
                    }
                }
                if !joinedUp.isEmpty { return joinedUp }
                if stranded { return [] }
                // (Nor is the word a past there, whichever way a dictionary leads from it: "a saw to cut wood" is not
                // see to.) A thing's name of two words is an entry of its own — "a day off", "the way out", "time off" —,
                // not what an entry of the word has inside: a verb's expression ("the books on two chairs", "on display",
                // "on hold" were book on, to book a place: the review of 3785dec, C04), or an idiom ("the word up two
                // hours ago" was word up, C05).
                return only { Phrases.begins($0.headword, with: word) && $0.anchor == nil }
            }
            let s = found(c.text)
            guard !s.isEmpty, !misread(c) else { continue }
            // An expression the dictionaries have only as another one, of other words — Webster's "take a walk", which is
            // its "take a hike", to go away —: that one where it ends its clause ("Take a walk!", "He told me to take a
            // walk."); going on — "took a walk in the park", "on Sunday" — the words say what they say (E08). A thing
            // taken, only where it is said to someone: "We took a walk.", "I want to take a walk." are walks (F11).
            if contextLanguage == "en", joined(c.span.upperBound) || (thingTaken(c) && !saidToSomeone(c)), filedElsewhere(s, c) { continue }
            // A comparative's base among nouns: an idiom filed inside an entry ("the bigger picture": the big picture),
            // not a thing a dictionary names with the base ("a bigger city" is no big city, "the biggest city" no big one).
            if c.degree, s.contains(where: { $0.articles.contains { Fold.key($0.headword) == Fold.key(c.text) } }) { continue }
            if s.count >= 2 || c.strong || s[0].dictionary.id == phraseDicts.first?.id {
                // The same words in another form are the same expression: a dictionary that files "carried out" (as
                // its word "carryout") and those that file "carry out" all say what it is.
                let others = candidates.filter { $0.span == c.span && $0.text != c.text }.map { found($0.text) }
                hit = (c.text, expressionFirst([s] + others, in: phraseDicts))
                // (The word written apart is named as the dictionaries write it: "a show off" is a show-off.)
                if thing { written = s.lazy.flatMap(\.articles).map { Fold.punctuation($0.headword) }.first { Phrases.isJoined($0, of: c.text) } }
                break
            }
        }
        // (Not where a verb of going's "to" says where, nor a comparative's base: the entry is not looked through for them.)
        let going = candidates.first { $0.span.count == 2 && destination($0.span.lowerBound) }?.span
        let expressions = Array(candidates.filter { $0.strong && $0.length <= 4 && !$0.degree && $0.span != going }.map(\.text).prefix(40))

        var wordResult = lookup(center.text, in: dicts, context: text, contextRange: center.range,
                                contextLanguage: key == nil ? contextLanguage : nil, hint: hint, language: key)
        if let key, hit == nil, let other = wordResult?.language, other != key, langs.contains(other) {
            // The language said has neither the word nor an expression here: the text is read as the
            // language that has the word, its expressions and all.
            return lookup(tokens: tokens, center: k, of: text, in: dicts, skipCJK: skipCJK, as: other)
        }
        wordResult?.expressions = expressions
        if hit == nil, wordResult == nil {
            // No dictionary has the word by itself: with its article it may be an entry ("la plupart").
            for c in candidates where c.length == 2 && !c.strong && Phrases.isArticleAndWord(c.text) {
                guard phraseDicts.contains(where: { $0.contains(c.text) }) else { continue }
                let s = sections(forPhrase: c.text, in: phraseDicts, language: contextLanguage)
                if !s.isEmpty { hit = (c.text, s); break }
            }
        }
        guard let (phrase, phraseSections) = hit else { return wordResult }
        // Spelled as the dictionary spells it; filed under its base form, that one names it
        // ("went away" leads to the entry "go away").
        let spelled = withPlainInitial(written ?? Self.spelling(of: phrase, in: phraseSections)
            ?? phraseSections.lazy.flatMap(\.articles).map { Fold.punctuation($0.headword) }
                .first { $0.contains(" ") && !LookupResult.isInternalKey($0) }
            ?? phrase, in: phraseSections)
        // Phrase articles first, then the single word's own articles in the same dictionary order.
        var merged: [LookupSection] = []
        let wordByDict = Swift.Dictionary(uniqueKeysWithValues: (wordResult?.sections ?? []).map { ($0.dictionary.id, $0) })
        for d in dicts {
            var arts: [MotDictionary.Article] = []
            if let s = phraseSections.first(where: { $0.dictionary.id == d.id }) { arts += s.articles }
            if let s = wordByDict[d.id] {
                // (An entry opened at the expression is not shown again from its top.)
                arts += s.articles.filter { a in !arts.contains(where: { $0.entry.offset == a.entry.offset }) }
            }
            if !arts.isEmpty {
                let lang = wordByDict[d.id]?.language ?? phraseSections.first(where: { $0.dictionary.id == d.id })?.language
                merged.append(LookupSection(dictionary: d, articles: Array(arts.prefix(maxArticlesPerDictionary + 1)), language: lang))
            }
        }
        if let key {
            // (The word by itself may have been found in another language: the expression's dictionaries only.)
            merged = merged.filter { $0.dictionary.languages.isEmpty || $0.dictionary.languages.contains(key) }
        }
        let language = contextLanguage ?? wordResult?.language ?? Morphology.language(of: text, allowed: langs)
        var result = LookupResult(query: center.text, headword: spelled, sections: Self.ordered(merged, for: language), language: language)
        result.languageIsKnown = contextLanguage != nil || wordResult?.languageIsKnown == true
        result.expressions = [spelled] + expressions.filter { $0.caseInsensitiveCompare(spelled) != .orderedSame }
        if let wordResult { result.alternatives = [wordResult] }
        // The page opens at the first dictionary that explains the expression: one with an entry for it (under "look
        // forward to", Oxford Advanced's rather than Oxford's "forward"), or whose entry for the word has it inside
        // (an idiom in "dime": the page goes to it there).
        let explaining = Set(phraseSections.filter { $0.articles.first.map { Self.isExpression($0) || written != nil } == true }.map(\.dictionary.id))
        if let i = result.sections.firstIndex(where: { s in
            explaining.contains(s.dictionary.id) || s.articles.contains { Self.mentions($0, spelled) }
        }), i > 0 {
            result.focus = result.sections[i].dictionary.id
        }
        return result
    }

    /// The text of an article has the expression, as words of their own (what the page highlights: `find`).
    static func mentions(_ a: MotDictionary.Article, _ expression: String) -> Bool {
        func fold(_ s: String) -> String {
            s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
                .replacingOccurrences(of: "\u{2019}", with: "'").replacingOccurrences(of: "\u{2018}", with: "'")
                .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        }
        let q = fold(expression).trimmingCharacters(in: .whitespaces)
        guard q.count >= 2 else { return false }
        let text = fold(a.html.replacingOccurrences(of: "<[^>]*>", with: "", options: .regularExpression)
            .replacingOccurrences(of: "&nbsp;", with: " ").replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&apos;", with: "'").replacingOccurrences(of: "&amp;", with: "&"))
        let pattern = "(?<![\\p{L}\\p{N}])" + NSRegularExpression.escapedPattern(for: q) + "(?![\\p{L}\\p{N}])"
        return text.range(of: pattern, options: .regularExpression) != nil
    }

    /// An article that is an expression: a headword of several words, or the place inside an entry where it is
    /// explained — not a word written in one ("carryout" for "carry out").
    static func isExpression(_ a: MotDictionary.Article) -> Bool {
        a.anchor != nil || Fold.punctuation(a.headword).contains(" ")
    }

    /// The sections found for one expression under its several forms, one for each dictionary, in the dictionaries'
    /// order: their articles once each, those that are the expression before a word written in one.
    func expressionFirst(_ found: [[LookupSection]], in dicts: [MotDictionary]) -> [LookupSection] {
        let all = Array(found.joined())
        return dicts.compactMap { d in
            let own = all.filter { $0.dictionary.id == d.id }
            var arts: [MotDictionary.Article] = []
            for a in own.flatMap(\.articles) where !arts.contains(where: { $0.entry.offset == a.entry.offset && $0.anchor == a.anchor }) {
                arts.append(a)
            }
            guard let first = own.first, !arts.isEmpty else { return nil }
            arts = arts.filter(Self.isExpression) + arts.filter { !Self.isExpression($0) }
            return LookupSection(dictionary: d, articles: Array(arts.prefix(maxArticlesPerDictionary)), language: first.language)
        }
    }

    /// Some dictionary has a word joined with hyphens as one word: as it stands ("arc-en-ciel";
    /// "co-operate" where it is filed as "cooperate"), or in a base form that is still joined
    /// ("week-ends": "week-end").
    private func knows(compound word: String, in dicts: [MotDictionary]) -> Bool {
        if dicts.contains(where: { $0.contains(word) || !$0.lemmas(for: word).isEmpty }) { return true }
        return Morphology.candidates(for: word, languages: languages(of: dicts)).contains { c in
            c.form.contains("-") && dicts.contains(where: { $0.contains(c.form) })
        }
    }

    // MARK: Selected text

    /// A selection the user asked about: a word, or an expression a dictionary lists (as
    /// selected, or with its first word in base form). nil when no dictionary has it.
    /// - Parameter forced: the language the user says it is in: its dictionaries first, the others' when they have nothing.
    public func lookup(selection: String, in dicts: [MotDictionary], hint: String? = nil, language forced: String? = nil) -> LookupResult? {
        let text = Fold.punctuation(selection).split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        let tokens = WordAt.tokens(in: text)
        guard !tokens.isEmpty, tokens.count <= 8 else { return nil }
        // (One word: as written where a dictionary lists it so — "-able" is a suffix's entry, not "able".)
        if tokens.count == 1 {
            let written = text.trimmingCharacters(in: .whitespaces)
            let edged = written != tokens[0].text && (written.hasPrefix("-") || written.hasPrefix("'") || written.hasSuffix("-") || written.hasSuffix("'"))
            return lookup(edged ? written : tokens[0].text, in: dicts, context: nil, hint: hint, language: forced)
        }
        if let forced {
            let own = dicts.filter { $0.languages.isEmpty || $0.languages.contains(forced) }
            if !own.isEmpty, own.count < dicts.count {
                return lookup(selection: selection, in: own, hint: hint)
                    ?? lookup(selection: selection, in: dicts.filter { d in !own.contains { $0.id == d.id } }, hint: hint)
            }
        }
        let langs = languages(of: dicts)
        var variants = [text]
        let ns = text as NSString
        let rest = ns.substring(from: tokens[0].range.location + tokens[0].range.length)
        var firstLemmas: [String] = []
        for d in dicts { for l in d.lemmas(for: tokens[0].text) where !firstLemmas.contains(l.lemma) { firstLemmas.append(l.lemma) } }
        for c in Morphology.candidates(for: tokens[0].text, context: text, contextRange: tokens[0].range, languages: langs).prefix(3)
        where !firstLemmas.contains(c.form) { firstLemmas.append(c.form) }
        for l in firstLemmas.prefix(3) { variants.append(l + rest) }
        if Phrases.reflexives.contains(tokens[0].text.lowercased()), tokens.count >= 2 {
            let tail = ns.substring(from: tokens[1].range.location + tokens[1].range.length)
            for c in Morphology.candidates(for: tokens[1].text, context: text, contextRange: tokens[1].range, languages: langs).prefix(2) {
                variants.append("se " + c.form + tail)
            }
        }
        for v in variants where dicts.contains(where: { $0.contains(v) }) {
            func sections(_ accents: MotDictionary.AccentMatch) -> [LookupSection] {
                dicts.compactMap { d in
                    let a = d.articles(for: v, accents: accents)
                    return a.isEmpty ? nil : LookupSection(dictionary: d, articles: Array(a.prefix(maxArticlesPerDictionary)), language: nil)
                }
            }
            var s = sections(.exact)
            if s.isEmpty { s = sections(.typed) }
            guard !s.isEmpty else { continue }
            let spelled = withPlainInitial(Self.spelling(of: v, in: s)
                ?? s.lazy.flatMap(\.articles).map { Fold.punctuation($0.headword) }.first { $0.contains(" ") && !LookupResult.isInternalKey($0) }
                ?? v, in: s)
            let language = Morphology.language(of: text, allowed: langs)
            return LookupResult(query: text, headword: spelled,
                                sections: Self.ordered(s.map { var x = $0; x.language = language; return x }, for: language), language: language)
        }
        return nil
    }

    // MARK: Links between entries

    /// What a link in an entry leads to. A link names a key of the dictionary it stands in, with
    /// or without a place inside what the key leads to ("test#h4"):
    ///  - a word ("go"), or an entry filed under a key of the dictionary's own
    ///    ("HKOUPLINK-oalecd10-sc-44919", which is "toast"): shown as that word is, with what the
    ///    other dictionaries have for it;
    ///  - one of the dictionary's own pages ("Verbs-2", its guide to verb labels; a conjugation
    ///    table): that page alone (`ownPage`).
    public func lookup(link key: String, fragment: String? = nil, from source: String? = nil,
                       in dicts: [MotDictionary]) -> (result: LookupResult, ownPage: Bool)? {
        let home = dicts.first { $0.id == source }
        var result: LookupResult?
        var ownPage = false
        let linked = home?.articles(for: key, accents: .exact) ?? []
        if let home, let first = linked.first {
            let own = LookupSection(dictionary: home, articles: linked, language: nil)
            let named = Fold.punctuation(first.headword)
            if LookupResult.isPageName(named) || Self.isOwnPageName(named, of: home) {
                result = LookupResult(query: key, headword: named, sections: [own], language: home.languages.first)
                ownPage = true
            } else if let full = lookup(named, in: dicts), full.sections.contains(where: { s in
                s.dictionary.id == home.id && s.articles.contains { $0.entry.offset == first.entry.offset }
            }) {
                // A word named in a dictionary of one language is a word of that language ("test" in an English one).
                let language = home.languages.count == 1 ? home.languages[0] : full.language
                let inLibraryOrder = dicts.compactMap { d in full.sections.first { $0.dictionary.id == d.id } }
                var r = LookupResult(query: full.query, headword: full.headword, sections: Self.ordered(inLibraryOrder, for: language),
                                     language: language)
                r.formTags = full.formTags; r.alternatives = full.alternatives; r.expressions = full.expressions
                r.standardForms = full.standardForms; r.standardTags = full.standardTags
                r.otherForms = full.otherForms; r.otherFormNotes = full.otherFormNotes
                result = r
            } else {
                result = LookupResult(query: named, headword: named, sections: [own], language: home.languages.first)
            }
        } else if let r = lookup(key, in: dicts) ?? Self.withoutSenseLabel(key).flatMap({ lookup($0, in: dicts) }) {
            result = r
            ownPage = LookupResult.isPageName(r.headword)
        }
        guard var r = result else { return nil }
        if let fragment, !fragment.isEmpty { r = r.anchored(at: fragment, in: home?.id) }
        return (r, ownPage)
    }

    public struct ChineseMatch: Equatable, Sendable {
        public let word: String
        /// The language of the dictionary that has it.
        public let language: String?
        /// Its entry gives the Chinese word as a name for its own — not only a longer word that holds it, nor an account
        /// of something else that speaks of it ("法国" in the entry of "G7").
        public let exact: Bool
        /// Where it was found: the dictionary, the term of its entry, and which of the entry's definitions gives it.
        public let dictionary: String
        public let term: String
        public let sense: Int

        public init(word: String, language: String?, exact: Bool, dictionary: String = "", term: String = "", sense: Int = 0) {
            self.word = word; self.language = language; self.exact = exact
            self.dictionary = dictionary; self.term = term; self.sense = sense
        }
    }

    /// Chinese typed where a word is looked up: anything with a Chinese character in it ("氢", "X光").
    public static func isChinese(_ query: String) -> Bool { ChineseGloss.hasHan(query) }

    /// Chinese as the dictionaries write it: the simplified characters for traditional ones ("蘋果": 苹果).
    public static func simplified(_ text: String) -> String {
        text.applyingTransform(StringTransform(rawValue: "Hant-Hans"), reverse: false) ?? text
    }

    /// The headwords whose entries give this Chinese word (`exact`), language by language in the order of the
    /// dictionaries, `limit` of each at most; after them, for each language, some that are only near it: an entry that
    /// speaks of the word, or gives a longer one that holds it.
    public func headwords(forChinese query: String, in dicts: [MotDictionary], limit: Int = 40) -> [ChineseMatch] {
        let typed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty else { return [] }
        let plain = Self.simplified(typed)
        var order: [String] = []
        var byLanguage: [String: [(hit: ChineseIndex.Hit, dictionary: String)]] = [:]
        for d in dicts {
            var hits = d.headwords(forChinese: typed, limit: limit * 2)
            if plain != typed { hits += d.headwords(forChinese: plain, limit: limit * 2) }
            guard !hits.isEmpty else { continue }
            let language = d.languages.first { !$0.hasPrefix("zh") } ?? ""
            if byLanguage[language] == nil { order.append(language) }
            byLanguage[language, default: []] += hits.map { ($0, d.id) }
        }
        // English first, the other languages after it in the order of their dictionaries.
        let languages = order.filter({ $0 == "en" }) + order.filter({ $0 != "en" })
        var out: [ChineseMatch] = []
        var seen: [String: Set<String>] = [:]
        func add(_ direct: Bool, atMost: Int) {
            for language in languages {
                var found: [ChineseMatch] = []
                for h in byLanguage[language] ?? [] where h.hit.direct == direct && found.count < atMost {
                    guard seen[language, default: []].insert(Fold.key(h.hit.key)).inserted else { continue }
                    found.append(ChineseMatch(word: Fold.punctuation(h.hit.key), language: language.isEmpty ? nil : language, exact: direct,
                                              dictionary: h.dictionary, term: h.hit.term, sense: h.hit.sense))
                }
                out += direct ? plainerFirst(found, in: dicts) : found
            }
        }
        add(true, atMost: limit)
        add(false, atMost: max(4, limit / 2))
        return out
    }

    /// Of the words a Chinese word finds in a language, one that is all another's definition there says — zip's "energy
    /// or speed 能量；速度", mum's "a mother", howdy's "used to say hello" — comes just before the first that says it: it
    /// is the plainer word. (The entry that gives the Chinese in an earlier definition came first: "能量" was zip, power,
    /// then energy; "你好" howdy, howzit, hi, aloha, then hello. The review of 24f0deb, B07.) Each word else where it was;
    /// two that say each other, as they were. The first few only: each is read.
    func plainerFirst(_ found: [ChineseMatch], in dicts: [MotDictionary]) -> [ChineseMatch] {
        let look = Array(found.prefix(6))
        guard look.count >= 2 else { return found }
        // (The last says nothing that would move one: those it could name are before it.)
        let texts = look.indices.map { $0 < look.count - 1 ? ownDefinition(of: look[$0], in: dicts) ?? "" : "" }
        func says(_ i: Int, _ j: Int) -> Bool { Fold.key(look[i].word) != Fold.key(look[j].word) && Self.defined(texts[i], by: look[j].word) }
        let place: [Double] = look.indices.map { j in
            look.indices.filter { i in i < j && says(i, j) && !says(j, i) }.map { Double($0) - 0.5 }.reduce(Double(j), min)
        }
        let order = look.indices.sorted { place[$0] != place[$1] ? place[$0] < place[$1] : $0 < $1 }
        return order.map { look[$0] } + found.dropFirst(look.count)
    }

    /// Whether a definition is only the word, in its own language before its translation: the word itself after an
    /// article, "to" or "used to say", and a label in brackets — "a mother", "(in East Africa) a teacher", "used to say
    /// hello", "sorry" —, or one of two joined by "or": "energy or speed", "a bicycle or motorcycle". Not one that goes
    /// on to say what it is ("a building for people to live in"), nor one of several ("the world; the planet that we
    /// live on": earth is no other word for world).
    static func defined(_ text: String, by word: String) -> Bool {
        let w = word.lowercased()
        guard w.count >= 2 else { return false }
        var p = String(text.prefix { !WordAt.isCJK(String($0)) && $0 != "（" }).lowercased().trimmingCharacters(in: .whitespaces)
        while p.hasPrefix("("), let close = p.firstIndex(of: ")") { p = p[p.index(after: close)...].trimmingCharacters(in: .whitespaces) }
        if let lead = ["used to say ", "to ", "a ", "an ", "the "].first(where: p.hasPrefix) { p = String(p.dropFirst(lead.count)) }
        p = p.trimmingCharacters(in: CharacterSet(charactersIn: " ‘’'\"“”,.:"))
        guard !p.contains(";") else { return false }
        if p == w { return true }
        // (Two words, not a sentence that ends in one: "to show sth clearly by giving proof or evidence" is no other
        // word for evidence.)
        let two = p.components(separatedBy: " or ")
        return two.count == 2 && two.contains(w) && two.allSatisfy { $0.split(separator: " ").count <= 3 }
    }

    /// The definition of the entry found by a Chinese word that gives that word, whole — in a bilingual entry, its own
    /// language too (`Gist.wholeDefinitionTexts`). Kept, the window and the popup asking for the same, until a
    /// dictionary's Chinese is indexed anew (another edition imported in its place: it is found by it only then).
    func ownDefinition(of match: ChineseMatch, in dicts: [MotDictionary]) -> String? {
        let name = [match.dictionary, match.word, match.term, String(match.sense)].joined(separator: "\u{1}")
        if let known = owned.value(name) { return known.isEmpty ? nil : known }
        var found: String?
        if let d = dicts.first(where: { $0.id == match.dictionary }) {
            for a in d.articles(for: match.word, accents: .exact) {
                let texts = Gist.wholeDefinitionTexts(for: a, max: match.sense + 1)
                if match.sense < texts.count, ChineseGloss.terms(of: texts[match.sense]).contains(match.term) { found = texts[match.sense]; break }
            }
        }
        owned.set(name, found ?? "")
        return found
    }
    private let owned = Kept()

    /// What `ownDefinition` read, by the match.
    private final class Kept: @unchecked Sendable {
        private let lock = NSLock()
        private var known: [String: String] = [:]
        func value(_ name: String) -> String? { lock.lock(); defer { lock.unlock() }; return known[name] }
        func set(_ name: String, _ text: String) {
            lock.lock(); defer { lock.unlock() }
            if known.count > 4000 { known = [:] }
            known[name] = text
        }
        func clear() { lock.lock(); known = [:]; lock.unlock() }
    }

    /// What the entry found by a Chinese word says where it gives that word: the definition, as plain text, after its
    /// part of speech ("bank" found by 银行: "n. 银行").
    public func gloss(of match: ChineseMatch, in dicts: [MotDictionary]) -> String? {
        guard let d = dicts.first(where: { $0.id == match.dictionary }) else { return nil }
        for a in d.articles(for: match.word, accents: .exact) {
            let texts = Gist.labelledDefinitionTexts(for: a, max: match.sense + 1)
            if match.sense < texts.count, case let t = texts[match.sense], ChineseGloss.terms(of: t.text).contains(match.term) {
                // (What comes after "◇" is the dictionary's note, in its other language: "苹果树 ◇ Famille des rosacées."
                // says 苹果树.)
                var text = t.text
                if let r = text.range(of: "◇"), case let before = text[..<r.lowerBound].trimmingCharacters(in: .whitespaces),
                   ChineseGloss.terms(of: before).contains(match.term) { text = before }
                return t.label.map { $0 + " " + text } ?? text
            }
        }
        return nil
    }

    /// The same, as a list's row says it, in either window: the row for a word found by a Chinese word says that
    /// definition, not what the word's entry says first ("dairy" found by 牛奶: "adj. 牛奶的；…", not "n. 乳制品；…" —
    /// the quick lookup's rows said that: the review of 24f0deb, B07). Nil: it cannot be read.
    public func rowGloss(of match: ChineseMatch, in dicts: [MotDictionary]) -> String? {
        gloss(of: match, in: dicts).map { String($0.prefix(60)) }
    }

    /// The rows under a search field Chinese is typed in: the words found by it — those that give it before those only
    /// near it (`Suggestion.related`), each with its language and what found it (`Suggestion.match`, whose definition
    /// its row says) — each word of a language once.
    public func chineseSuggestions(for text: String, in dicts: [MotDictionary], limit: Int = 6, most: Int = 8) -> [Suggestion] {
        var seen = Set<String>()
        let found = headwords(forChinese: text, in: dicts, limit: limit).filter { seen.insert($0.word + "\u{1}" + ($0.language ?? "")).inserted }
        return (found.filter(\.exact) + found.filter { !$0.exact }).prefix(most)
            .map { Suggestion(word: $0.word, from: nil, language: $0.language, related: !$0.exact, match: $0) }
    }

    /// A key written in another script than the dictionary's words is one of its own pages: Larousse's
    /// "动词变位表:17 manger" (the conjugation model of "manger") or "返回目录" (its contents), in a French one.
    /// (In a Chinese one such a key is a word.)
    static func isOwnPageName(_ key: String, of d: MotDictionary) -> Bool {
        !d.languages.contains { $0.hasPrefix("zh") } && key.unicodeScalars.contains { (0x3400...0x9FFF).contains($0.value) }
    }

    /// Verbs whose thing is a thing taken or done — "take a walk", "enjoy a walk", "go for a walk", "like a piece of cake" —,
    /// after which an idiom that begins with its article is the thing itself (E08).
    static let takingVerbs: Set<String> = {
        var all: Set<String> = ["go for", "went for", "gone for", "going for", "goes for", "took", "taken", "began", "begun", "beginning"]
        for v in ["take", "enjoy", "want", "like", "love", "fancy", "start", "begin", "finish", "grab"] {
            all.insert(v); all.insert(v + "s")
            let stem = v.hasSuffix("e") ? String(v.dropLast()) : (v == "grab" ? "grabb" : v)
            all.insert(stem + "ing")
            all.insert(v.hasSuffix("e") ? v + "d" : (v == "grab" ? "grabbed" : v + "ed"))
        }
        return all
    }()

    // MARK: A list row's gloss

    /// What a list's row says beside a word, from the dictionaries' indexes of Chinese alone — no entry is read: the
    /// Chinese of its first senses ("pomme": 苹果；球形心叶；苹果形物体), in the first of `dicts` that gives some. nil:
    /// none there (a word of no dictionary with Chinese; a form the index files under its entry's word).
    public func indexedGloss(of word: String, in dicts: [MotDictionary]) -> String? {
        for d in dicts { if let g = d.chineseLine(of: word), !g.isEmpty { return g } }
        return nil
    }

    /// The word the page a word opens begins with, where that is another word and its entry is the page's answer to
    /// this one: "po" opens on polonium (Po, its symbol), "kg" on kilogram. nil where the page begins with the word's
    /// own entry, with a place inside an entry (an expression's), or with the entry a phrase is only found in.
    public func leadingWord(of r: LookupResult, for word: String, in dicts: [MotDictionary]) -> String? {
        let ids = Set(dicts.map(\.id))
        guard let a = r.sections.first(where: { ids.contains($0.dictionary.id) })?.articles.first, a.anchor == nil else { return nil }
        guard Fold.key(a.headword) != Fold.key(word), !Self.notOwnEntry(word, a.headword) else { return nil }
        return a.headword
    }

    /// Where a list's row's word is looked for, and in what language: its row's language's dictionaries ("pain  FR");
    /// for a row that says none, those of the one language whose dictionaries spell the word so — of those that answer
    /// at once (not the system's) —, else all of them, the language left to the lookup ("manger", "pain": both
    /// languages have it; `readGloss` reads it in the language it opens in).
    public func glossScope(of word: String, in dicts: [MotDictionary], language: String?) -> (dicts: [MotDictionary], language: String?) {
        var l = language
        if l == nil {
            for d in dicts where d is MDictDictionary {
                guard let own = d.languages.first, d.spells(word) else { continue }
                if l != nil, l != own { l = nil; break }
                l = own
            }
        }
        guard let code = l?.split(separator: "-").first.map(String.init), !code.isEmpty else { return (dicts, nil) }
        let own = dicts.filter { $0.languages.contains { $0.hasPrefix(code) } }
        return own.isEmpty ? (dicts, nil) : (own, l)
    }

    /// The same where the index has none for the word, read further (slower: in the background), in the language the
    /// word is read in — the page it opens: "manger" is French's 吃, not English's 马槽. The Chinese of its entry
    /// there, or of the word it is a form of ("threw": throw's, "travaux": travail's); else its entries' first line that
    /// says it in Chinese, else one in another language that is a meaning — not a pronunciation, a pointer or a scrap
    /// ("thrombus": a clot of blood formed within a blood vessel…). An expression's own entries only: "Pomme d'Adam"
    /// is no apple, whatever entry it is explained in. A line that only points elsewhere says what it points to says
    /// (`pointsTo`). "" for none.
    public func readGloss(of word: String, in dicts: [MotDictionary], hint: String? = nil) -> String {
        readGlossAndLanguage(of: word, in: dicts, hint: hint).gloss
    }

    /// The same, and the language it is read in: the page its row opens, and the language the word is read in when its
    /// row has been read — "mange" said 吃 (French) opens French manger, whatever was looked up before (the review of
    /// 9dcfabb, F06: it opened the English mange, a skin disease of animals).
    public func readGlossAndLanguage(of word: String, in dicts: [MotDictionary], hint: String? = nil) -> (gloss: String, language: String?) {
        readGloss(of: word, in: dicts, hint: hint, follow: true)
    }

    private func readGloss(of word: String, in dicts: [MotDictionary], hint: String?, follow: Bool) -> (gloss: String, language: String?) {
        guard let r = lookup(word, in: dicts, hint: hint) else { return ("", nil) }
        let said = { (g: String) in (gloss: g, language: r.language) }
        let code = r.language?.split(separator: "-").first.map(String.init)
        let theirs = code.map { c in dicts.filter { $0.languages.contains { $0.hasPrefix(c) } } } ?? []
        let mine = theirs.isEmpty ? dicts : theirs
        if let g = indexedGloss(of: word, in: mine) { return said(g) }
        let form = Fold.key(r.headword) != Fold.key(word) && !Self.notOwnEntry(word, r.headword)
        if form, let g = indexedGloss(of: r.headword, in: mine) { return said(g) }
        // The page begins with another word's entry, its answer to this one — "po": polonium, whose symbol it is —:
        // the row says that word, as the page does, not an entry further down it (PO, the post office).
        if follow, let lead = leadingWord(of: r, for: word, in: mine), Fold.key(lead) != Fold.key(r.headword) {
            if let g = indexedGloss(of: lead, in: mine) { return said(g) }
            let g = readGloss(of: lead, in: mine, hint: r.language, follow: false).gloss
            if !g.isEmpty { return said(g) }
        }
        let ids = Set(mine.map(\.id))
        let articles = r.sections.filter { ids.contains($0.dictionary.id) }.flatMap(\.articles).filter { a in
            a.anchor != nil || Fold.key(a.headword) == Fold.key(word) || (form && Fold.key(a.headword) == Fold.key(r.headword))
        }
        var (line, from) = Self.glossAndSource(of: articles, limit: 200)
        var g = Self.rowLine(line)
        // (A translation spelt as the word is, its headword read as the page saying it again: WordReference's thréonine is
        // "threonine n".)
        if g.isEmpty { (line, from) = Self.glossAndSource(of: articles, limit: 200, withHead: true); g = Self.rowLine(line) }
        if follow, let to = Self.pointsTo(articles, line: g, word: word) { return said(readGloss(of: to, in: mine, hint: r.language, follow: false).gloss) }
        // (Not a scrap of an entry: Webster's "trav" is "el".)
        if !WordAt.containsCJK(g), g.filter(\.isLetter).count < 6 { return said("") }
        if let from { g = Self.labelled(g, from: from) }
        return said(g)
    }

    /// A line read from an article, each part said with the part of speech of the definition it is from, as the index's
    /// lines are: Webster's thrombus "n. a clot of blood…", WordReference's thrace "n.m. Thracian; n.pr. Thrace" (the
    /// language, the region). A part from no definition found keeps the one before it.
    static func labelled(_ line: String, from article: MotDictionary.Article) -> String {
        let pieces = Gist.labelledPieces(for: article)
        guard pieces.contains(where: { $0.label != nil }) else { return line }
        let chinese = WordAt.containsCJK(line)
        var said = pieces[0].label
        var out: [(label: String?, text: String)] = []
        for p in chinese ? parts(of: line) : line.components(separatedBy: "; ") {
            let bare = p.hasSuffix("…") ? String(p.dropLast()) : p
            if let piece = pieces.first(where: { piece in
                piece.text.contains(bare) || rowLine(piece.text) == bare || chinese && chineseGloss(piece.text).contains(bare)
            }) { said = piece.label ?? said }
            out.append((said, p))
        }
        return PartOfSpeech.line(out, separator: chinese ? "；" : "; ")
    }

    /// Where a row's line that only points elsewhere leads: the entry it names (Webster's "bank annuities": consols →
    /// consols), or, for a page that is nothing but links to others, the one spelt most like the word (thraldom's
    /// "thrall, thralldom" → thralldom). nil for a line that says something.
    static func pointsTo(_ articles: [MotDictionary.Article], line: String, word: String) -> String? {
        guard let a = try? NSRegularExpression(pattern: "<a\\b[^>]*\\bhref=\"entry://([^\"#]+)[^\"]*\"[^>]*>(.*?)</a>",
                                               options: [.dotMatchesLineSeparators, .caseInsensitive]) else { return nil }
        func words(_ html: String) -> [String] {
            html.replacingOccurrences(of: "<(head|script|style)\\b.*?</\\1>", with: " ", options: [.regularExpression, .caseInsensitive])
                .replacingOccurrences(of: "<[^>]*>", with: " ", options: .regularExpression)
                .split(whereSeparator: { !$0.isLetter }).map { Fold.key(String($0)) }
        }
        var links: [(to: String, words: [String])] = []
        for article in articles {
            let h = article.html as NSString
            for m in a.matches(in: article.html, range: NSRange(location: 0, length: h.length)) {
                let to = h.substring(with: m.range(at: 1))
                links.append((to.removingPercentEncoding ?? to, words(h.substring(with: m.range(at: 2)))))
            }
        }
        let said = words(line), w = Fold.key(word)
        guard !said.isEmpty else { return nil }
        let elsewhere = links.filter { Fold.key($0.to) != w }
        if let named = elsewhere.first(where: { $0.words == said }) { return named.to }
        let linked = Set(links.flatMap(\.words)).union(articles.flatMap { words($0.headword) })
        guard !elsewhere.isEmpty, articles.allSatisfy({ words($0.html).allSatisfy(linked.contains) }) else { return nil }
        return elsewhere.map(\.to).min { edits(Fold.key($0), w) < edits(Fold.key($1), w) }
    }

    /// Letters to add, take away or change from one spelling to the other.
    static func edits(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        guard !a.isEmpty, !b.isEmpty else { return max(a.count, b.count) }
        var prev = Array(0...b.count)
        for i in 1...a.count {
            var cur = [i] + Array(repeating: 0, count: b.count)
            for j in 1...b.count { cur[j] = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1)) }
            prev = cur
        }
        return prev[b.count]
    }

    /// An expression explained inside the entry of one of its words ("pomme d'Adam" in pomme's, "do the rounds" in
    /// round's): that entry says what the word means, not the expression. (Not a form of a compound: "garden cities" is
    /// garden city.)
    static func explainedInside(_ phrase: String, _ headword: String) -> Bool {
        guard phrase.contains(" "), !headword.contains(" "), case let h = Fold.key(headword), !h.isEmpty else { return false }
        return phrase.split(whereSeparator: { !$0.isLetter && $0 != "-" }).contains { Fold.key(String($0)).hasPrefix(h) }
    }

    /// Words apart that lead to the entry of the one word their letters make — joined, or with a hyphen ("go on" → goon,
    /// "put on" → put-on, "make up" → makeup): another word, as a verb's phrase is not the noun made of it, whatever the
    /// dictionary links. That entry does not say what the words apart mean. (Beside "go on" the list said 暴徒, and the
    /// page, to continue: B02.)
    static func joinedFrom(_ phrase: String, _ headword: String) -> Bool {
        guard phrase.contains(" "), !headword.contains(" ") else { return false }
        let h = Fold.key(headword).filter { $0 != "-" }
        return !h.isEmpty && Fold.key(phrase).filter { $0 != " " && $0 != "-" } == h
    }

    /// The entry of this headword, reached by a phrase, does not say what the phrase means (`explainedInside`, `joinedFrom`).
    static func notOwnEntry(_ phrase: String, _ headword: String) -> Bool {
        explainedInside(phrase, headword) || joinedFrom(phrase, headword)
    }

    /// A row's line in another language than Chinese, made plain: each of its parts without the part of speech
    /// WordReference ends it with ("thrombin n": thrombin), without a pointer ("➦ trust [bank account trust]"), a
    /// pronunciation ("thra·neen thrəˈnēn") or a page's own words after it (Webster's "Nearby Entries"); a part that is
    /// only a part of speech goes ("n"). Its parts between "; " as the language writes them, not Chinese "；"; some 90
    /// letters at most, cut between its parts where it can be.
    static func rowLine(_ line: String) -> String {
        var text = line.trimmingCharacters(in: .whitespacesAndNewlines)
        for stop in ["Nearby Entries", "Browse Nearby"] { if let r = text.range(of: stop) { text = String(text[..<r.lowerBound]) } }
        if WordAt.containsCJK(text) { return text }
        var parts: [String] = []
        for raw in text.components(separatedBy: "；") {
            var p = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if p.hasPrefix("➦") || p.hasPrefix("→") || p.lowercased().hasPrefix("see ") || p.contains("·") || p.contains("ˈ") || p.contains("ˌ") { continue }
            p = p.replacingOccurrences(of: "\\s+sense \\d+$", with: "", options: .regularExpression)
            p = p.replacingOccurrences(of: "\\s+" + partOfSpeech + "$", with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces)
            if p.isEmpty || p.range(of: "^" + partOfSpeech + "$", options: .regularExpression) != nil { continue }
            if !parts.contains(p) { parts.append(p) }
        }
        var out = ""
        for p in parts {
            let next = out.isEmpty ? p : out + "; " + p
            if next.count <= 90 { out = next; continue }
            if out.isEmpty {
                let head = String(p.prefix(88))
                out = (head.range(of: " ", options: .backwards).map { String(head[..<$0.lowerBound]) } ?? head) + "…"
            }
            break
        }
        return out
    }

    /// The parts of speech WordReference writes after a translation ("n", "vtr", "adj inv", "vtr phrasal sep").
    private static let partOfSpeech = "(n|npl|nm|nf|nmpl|nfpl|n as adj|adj|adj inv|adj mf|adv|v|vi|vtr|v expr|v pron|v past|v past p|v pres p"
        + "|vtr phrasal sep|vtr phrasal insep|vi phrasal|vi phrasal sep|vi phrasal insep|vtr \\+ prep|vi \\+ prep"
        + "|prep|conj|pron|interj|abbr|expr|art|prefix|suffix|initialism|acronym)(\\([A-Za-z]+\\))?"

    // MARK: Suggestions (search panel)

    /// The few words under the popup's search field, the likeliest first. `likely`: words that begin with what is
    /// typed, the commonest first (the system's completions, each language in turn). After what is typed (when it is
    /// an entry) or the base forms of an inflected word typed, the dictionaries' words in that order, then the others
    /// as `suggestions` lists them. A form that only leads to an entry ("manquait") gives way to the entry (manquer).
    public func likelySuggestions(for query: String, in dicts: [MotDictionary], likely: [String], limit: Int = 8) -> [Suggestion] {
        let q = Fold.punctuation(query).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !dicts.isEmpty, limit > 0 else { return [] }
        let fq = Fold.key(q), lq = q.lowercased()
        let pool = suggestions(for: q, in: dicts, limit: 40)
        let head = pool.prefix { $0.from != nil || Fold.key($0.word) == fq }
        let rest = pool.dropFirst(head.count).map(\.word)
        var order: [String] = []
        // (Lower case, the ligatures as two letters: "Œuvre", "œuvre" and "oeuvre" are one word.)
        func plain(_ w: String) -> String { w.lowercased().replacingOccurrences(of: "œ", with: "oe").replacingOccurrences(of: "æ", with: "ae") }
        if !q.contains(" ") {
            for s in likely where Fold.key(s).hasPrefix(fq) {
                // The dictionaries' spelling of it: the same letters and accents ("élève" is not "élevé"), the plain
                // case where a capital spells something else, the ligature the list shows ("oeuvre" is œuvre).
                let l = s.lowercased(), p = plain(s)
                if let w = rest.first(where: { $0 == s }) ?? rest.first(where: { $0.lowercased() == l }) ?? rest.first(where: { plain($0) == p }) {
                    order.append(w); continue
                }
                // (Written with the ligature where a dictionary has it so: "oeuvrent" is œuvrent.)
                let ligature = l.contains("oe") ? [l.replacingOccurrences(of: "oe", with: "œ")] : []
                if let w = (ligature + [l, s]).first(where: { c in dicts.contains { $0.spells(c) } }) { order.append(w) }
            }
        }
        order += rest
        // Typed accents count: "élev" lists élève before elevate.
        if lq.folding(options: .diacriticInsensitive, locale: nil) != lq {
            order = order.filter { Fold.typedPrefix($0, matches: q) } + order.filter { !Fold.typedPrefix($0, matches: q) }
        }
        var rank: [String: Int] = [:]
        for (i, s) in likely.enumerated() where rank[s.lowercased()] == nil { rank[s.lowercased()] = i }
        // What a word stands for in the list: itself (an entry of its own in some dictionary), or — a form only — the
        // entries it leads to (that begin with what is typed, for a word that only begins with it).
        func entries(of w: String, fitting: Bool = true) -> [String] {
            var bases: [String] = []
            for d in dicts {
                let e = d.entryWords(for: w)
                if e.contains(where: { $0.lowercased() == w.lowercased() }) { return [w] }
                for b in e where !bases.contains(b) { bases.append(b) }
            }
            let kept = fitting ? bases.filter { Fold.key($0).hasPrefix(fq) } : bases
            return kept.isEmpty ? [w] : kept
        }
        func slug(_ w: String) -> String { String(plain(Fold.punctuation(w)).filter { $0 != " " && $0 != "-" && $0 != "'" }) }
        var out: [Suggestion] = []
        var seen = Set<String>()
        func add(_ s: Suggestion) {
            if out.count < limit, seen.insert(slug(s.word)).inserted { out.append(s) }
        }
        for s in head {
            // What is typed, if only a form: the entry it leads to ("mangeons → manger"), and not the form again.
            if s.from == nil, s.word.lowercased() == lq, case let e = entries(of: s.word, fitting: false), e != [s.word] {
                for b in e { add(Suggestion(word: b, from: s.word)) }
                seen.insert(slug(s.word))
            } else {
                add(s)
            }
        }
        for w in order where out.count < limit {
            // (Not a possessive filed as a word: "eternity's"; not a word listed already, filed with its feminine
            // ending or its number: "manqué,e", "élève1".)
            if w.hasSuffix("'s") || w.hasSuffix("’s") { continue }
            let stem = String(w.prefix { $0 != "," }).trimmingCharacters(in: .decimalDigits.union(.whitespaces))
            if stem != w, !stem.isEmpty, seen.contains(slug(stem)) { continue }
            let e = entries(of: w)
            if e == [w] { add(Suggestion(word: w, from: nil)); continue }
            // A form: nothing if one of its entries is listed already, else the likeliest of them.
            if e.contains(where: { seen.contains(slug($0)) }) { continue }
            if let best = e.min(by: { (rank[$0.lowercased()] ?? .max) < (rank[$1.lowercased()] ?? .max) }) {
                add(Suggestion(word: best, from: nil))
            }
        }
        return out
    }

    public func suggestions(for query: String, in dicts: [MotDictionary], limit: Int = 80) -> [Suggestion] {
        let q = Fold.punctuation(query).trimmingCharacters(in: .whitespacesAndNewlines)
        // (Chinese typed is not looked up — GPT answers it: a Chinese headword listed would lead nowhere.)
        guard !q.isEmpty, !dicts.isEmpty, !WordAt.isCJK(q) else { return [] }
        let fq = Fold.key(q)
        let lq = q.lowercased()
        let typedAccents = lq.folding(options: .diacriticInsensitive, locale: nil) != lq
        // Accents can't be filtered in the index (it is folded), so read further when they were typed; and twice as far
        // at least: a dictionary may file a word under two spellings ("oeuvrent" and "œuvrent"), and the second must
        // not be the one cut off.
        let fetch = typedAccents ? limit * 5 : limit * 2
        var all: [(norm: String, word: String)] = []
        for d in dicts {
            for k in d.keys(withPrefix: q, limit: fetch) { all.append((Fold.key(k), k)) }
        }
        // Of spellings that differ only in case the plain one names the row ("manger", not the surname "Manger").
        func capitals(_ w: String) -> Int { w.unicodeScalars.reduce(0) { $0 + ($1.properties.isUppercase ? 1 : 0) } }
        // Of spellings with and without the ligature, French's own: "œuvre", not "oeuvre".
        func ligature(_ w: String) -> Bool { w.contains("œ") || w.contains("Œ") }
        all.sort { a, b in
            if a.norm != b.norm { return a.norm < b.norm }
            let ca = capitals(a.word), cb = capitals(b.word)
            if ca != cb { return ca < cb }
            let la = ligature(a.word), lb = ligature(b.word)
            return la != lb ? la : a.word < b.word
        }
        // One row per word: "yeux bridés" / "yeux-bridés" / "Yeux bridés" are the same suggestion, and so are
        // "œuvre" / "oeuvre" (one dictionary writes the ligature, another two letters).
        var seen: [String: Int] = [:]
        var words: [String] = []
        for item in all {
            let word = Fold.punctuation(item.word)
            let slug = String(word.lowercased().replacingOccurrences(of: "œ", with: "oe")
                .replacingOccurrences(of: "æ", with: "ae").filter { $0 != " " && $0 != "-" && $0 != "'" })
            if let i = seen[slug] {
                // The row is the word as it was typed, where a dictionary has it so: "make-up" typed is the noun, not the
                // "make up" the Mac's Oxford lists for it too, which came first and named the row — ↩ opened the verb, and
                // ⌘D and the history kept "make up" (the review of 3785dec, C01). A space, a hyphen or an apostrophe makes
                // another word; only case, accents and ligatures are the same word written another way.
                if Fold.key(word) == fq, Fold.key(words[i]) != fq { words[i] = word }
                // (Unless the word was typed with its capitals: "GPS" is not "GPs", nor "Paris" the plant "paris", nor
                // "US" us.)
                else if word == q, words[i] != q, words[i].lowercased() == lq { words[i] = word }
            } else {
                seen[slug] = words.count
                words.append(word)
            }
        }
        // A key filed in both Chinese scripts ("house (COLLOCATIONS 词语搭配)", "… 詞語搭配"): the
        // one in the script that is shown.
        func hasHan(_ s: String) -> Bool { s.unicodeScalars.contains { (0x3400...0x9FFF).contains($0.value) } }
        let han = Set(words.filter(hasHan))
        if han.count > 1 {
            let toShown = StringTransform(rawValue: OxfordPages.traditional ? "Hans-Hant" : "Hant-Hans")
            words.removeAll { w in
                guard han.contains(w), let shown = w.applyingTransform(toShown, reverse: false), shown != w else { return false }
                return han.contains(shown)
            }
        }
        // Typed accents count: "élev" lists élevage, élève, élever before elevate.
        if typedAccents {
            let matching = words.filter { Fold.typedPrefix($0, matches: q) }
            if !matching.isEmpty { words = matching + words.filter { !Fold.typedPrefix($0, matches: q) } }
        }
        // The exact match first, preferring the typed spelling.
        if let i = words.firstIndex(where: { $0 == q }) ?? words.firstIndex(where: { $0.lowercased() == lq })
            ?? (typedAccents ? nil : words.firstIndex(where: { Fold.key($0) == fq })), i > 0 {
            words.insert(words.remove(at: i), at: 0)
        }
        var result = words.prefix(limit).map { Suggestion(word: $0, from: nil) }
        // Base forms for a single inflected word ("mangeons" → manger), not for phrases being typed.
        let hasExact = words.first.map { Fold.key($0) == fq } ?? false
        if !hasExact, !q.contains(" ") {
            let langs = languages(of: dicts)
            var bases: [Suggestion] = []
            for cand in Morphology.candidates(for: q, languages: langs) where dicts.contains(where: { $0.contains(cand.form) }) {
                let c = cand.form
                if !bases.contains(where: { $0.word.lowercased() == c.lowercased() }) { bases.append(Suggestion(word: c, from: q)) }
                if bases.count >= 3 { break }
            }
            result.removeAll { s in bases.contains { $0.word.lowercased() == s.word.lowercased() } }
            result.insert(contentsOf: bases, at: 0)
        }
        return Array(result.prefix(limit))
    }
}
