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
    public internal(set) var query: String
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
    /// The Chinese that this entry was found by, where the AI is asked about that from its page, not about the word: it
    /// was selected in another app — which of the words that give it comes first is a guess: "不客气" opens unkind —, or
    /// typed and asked about.
    public var byChinese: String?

    public var isInflection: Bool { Fold.key(query) != Fold.key(headword) }
    public var isPhrase: Bool { headword.contains(" ") && !query.contains(" ") }

    public init(query: String, headword: String, sections: [LookupSection], language: String?) {
        self.query = query; self.headword = headword; self.sections = sections; self.language = language
    }

    /// The same result with the sections of some of its dictionaries only, under the word as they write it.
    func keeping(as written: String, _ keep: (LookupSection) -> Bool) -> LookupResult {
        var r = LookupResult(query: query, headword: written, sections: sections.filter(keep), language: language)
        r.languageIsKnown = languageIsKnown
        r.formTags = formTags; r.alternatives = alternatives; r.expressions = expressions; r.otherForms = otherForms
        r.standardForms = standardForms; r.standardTags = standardTags
        r.otherFormNotes = otherFormNotes
        r.focus = focus; r.asWritten = asWritten; r.guesses = guesses; r.picked = picked; r.byChinese = byChinese; r.pageName = pageName
        return r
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
        r.byChinese = other.byChinese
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
        forgetting = NotificationCenter.default.addObserver(forName: Library.chineseIndexesChanged, object: library, queue: nil) { [owned, rarities] _ in owned.clear(); rarities.clear() }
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


    /// A word written with two letters where French may have a ligature — "soeur": "sœur", "OEUF": "ŒUF", "caecum":
    /// "cæcum" —, written with it. Nil for a word with no such letters.
    static func ligatured(_ word: String) -> String? {
        var w = word
        for (letters, ligature) in [("oe", "œ"), ("Oe", "Œ"), ("OE", "Œ"), ("ae", "æ"), ("Ae", "Æ"), ("AE", "Æ")] {
            w = w.replacingOccurrences(of: letters, with: ligature)
        }
        return w == word ? nil : w
    }

    /// A French text's word in capitals, among words that are not, that is another language's: "La recherche en AI avance
    /// vite", "l'AI", "les AI génératives" are AI, which the English dictionaries have written so — they opened avoir, whose
    /// "ai" it is for the French ones. Where a noun stands (`standsAsNoun`), and French has the word only as a verb's form:
    /// not "J'AI faim", "Je l'AI vu", "Paul VA partir", nor a word of its own ("le SAS", "MA voiture") — nor capitals of its
    /// own ("Le PLU de la commune", "les USA": `frenchHas`). Those after an article elided before them are looked up without
    /// it, as French still: "l'IRA" is no form of aller.
    private func borrowed(_ w: String, in dicts: [MotDictionary], context: String, range: NSRange) -> (word: String, range: NSRange, language: String)? {
        let word = WordAt.splitElision(w) ?? w, plain = word.lowercased(), ns = context as NSString
        guard word.count >= 2, word == word.uppercased(), word.allSatisfy(\.isLetter), NSMaxRange(range) <= ns.length,
              // (Of a dictionary's languages, the one texts are read in: the Mac's English–Chinese names Chinese first, and
              // "AI" was answered as a Chinese word, by that dictionary alone.)
              let other = dicts.lazy.filter({ d in !d.languages.isEmpty && !d.languages.contains("fr")
                  && d.entries(for: word, accents: .exact).contains { Fold.punctuation($0.key) == word } })
                  .compactMap({ $0.languages.first(where: Morphology.supported.contains) }).first else { return nil }
        let own = NSRange(location: NSMaxRange(range) - word.utf16.count, length: word.utf16.count)
        guard ns.substring(with: own) == word else { return nil }
        let sentence = Sentence.range(in: context, offset: own.location)
        guard ns.substring(with: sentence).filter(\.isLetter).contains(where: \.isLowercase) else { return nil }
        let around = FormTags.Around(text: context, range: own, language: "fr"), before = around.before(3, clause: true)
        guard Self.standsAsNoun(around) else { return nil }
        // A verb's form, and nothing of its own.
        let analysed = Morphology.candidates(for: plain, languages: ["fr"], contextLanguage: "fr").map(\.form)
        let bases = analysed + dicts.filter { $0.languages.contains("fr") }.flatMap { $0.lemmas(for: plain).map(\.lemma) }
        let tags = bases.flatMap { FrenchVerbs.tags(of: plain, infinitive: $0) }
        guard !tags.isEmpty, !dicts.contains(where: { d in d.languages.contains("fr") && d.articles(for: plain, accents: .exact).contains { a in
            Fold.key(a.headword) == Fold.key(plain) && !a.reference.formOnly } }) else { return nil }
        // (A pronoun after a noun: "Paul la MET ici" — of a form a noun can be the subject of.)
        if tags.contains(where: { $0.contains("third-person") }), before.count > 1, FrenchForms.clitics.contains(before[0]), !Self.prepositions.contains(before[1]) { return nil }
        if frenchHas(capitals: word, in: dicts) { return word == w ? nil : (word, own, "fr") }
        return (word, own, other)
    }
    private static let prepositions = Phrases.frenchLinks.subtracting(["où", "qui", "que", "dont"]).union(["d'", "à", "contre"])
    /// Where a noun stands in French: after a determiner or a preposition — not after "qui" and what is its object there
    /// ("C'est moi qui les AI aidés") —, or alone in brackets, after what its letters stand for ("L'intelligence artificielle
    /// (AI) progresse").
    private static func standsAsNoun(_ around: FormTags.Around) -> Bool {
        let text = around.text as NSString, end = NSMaxRange(around.range)
        if around.range.location > 0, text.substring(with: NSRange(location: around.range.location - 1, length: 1)) == "(",
           end < text.length, text.substring(with: NSRange(location: end, length: 1)) == ")" { return true }
        let before = around.before(2, clause: true)
        guard let first = before.first, prepositions.contains(first) || FrenchForms.determiners.contains(first) else { return false }
        return !(before.last == "qui" && FrenchForms.clitics.contains(first)) && !FrenchForms.followsSubject(around)
    }

    /// Whether a French dictionary has a word written in these very capitals, on the page their letters open: "PLU nm"
    /// (plan local d'urbanisme) at the head of plu's, "USA nmpl" of the page of user's form.
    private func frenchHas(capitals word: String, in dicts: [MotDictionary]) -> Bool {
        dicts.contains { d in
            d.languages.contains("fr") && d.articles(for: word.lowercased(), accents: .exact).contains { a in
                MotDictionary.Article.subentryHeads(in: a.html).contains { names in names.contains { $0.contains(word) } }
            }
        }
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
        let written = Fold.punctuation(word).trimmingCharacters(in: .whitespacesAndNewlines)
        var w = written.trimmingCharacters(in: trimSet)
        // A key written with a mark at an end — "account for sth (to sb)", "au-dessus (de)", "Bonne chance!", "401(k)",
        // "(a) catch-22" —, picked from the list or typed so: that entry is the one meant. (Its row opened nothing: the
        // mark went, and no key is written without it — 5,366 keys of the Oxford Advanced Learner's, 341 of the
        // Larousse.) Not a word in its sentence: there the marks are the sentence's.
        if w != written, context == nil, w.contains(where: \.isLetter), dicts.contains(where: { $0.writes(written) }) { w = written }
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

        // French written without its ligature, as much of it is ("Ma soeur", "des oeufs", "ils oeuvrent"): the word as
        // French writes it, in its sentence written so too — its pages, its forms and what it is a form of are œuvrer's
        // then —, where a dictionary has it so ("moelle", "coexister" have none). Typed, where no language that comes before
        // French has the word: "manoeuvre" may be English.
        if let joined = Self.ligatured(w), (key ?? contextLanguage ?? presumable.first { l in
            l == "fr" || dicts.contains { $0.languages.contains(l) && $0.lists(w) } }) == "fr" {
            var there = (context: context, range: contextRange)
            if let c = context, let r = contextRange, NSMaxRange(r) <= (c as NSString).length,
               let piece = Self.ligatured((c as NSString).substring(with: r)) {
                there = ((c as NSString).replacingCharacters(in: r, with: piece), NSRange(location: r.location, length: piece.utf16.count))
            }
            if var found = lookup(joined, in: dicts, context: there.context, contextRange: there.range, contextLanguage: contextLanguage, hint: hint, language: forced),
               Fold.unligatured(found.headword.lowercased()) != found.headword.lowercased() {
                found.query = w
                return found
            }
        }

        // A word of another language's in capitals, which French has only as a verb's form ("La recherche en AI") — with the
        // key of French pressed, too: its dictionaries do not have the word.
        if key ?? contextLanguage ?? presumable.first == "fr", let c = context, let r = contextRange, let b = borrowed(w, in: dicts, context: c, range: r) {
            return lookup(b.word, in: dicts, context: c, contextRange: b.range, contextLanguage: b.language, hint: hint)
        }

        // Written in capitals among words that are not, as a dictionary writes an entry: an abbreviation — "LED lights
        // are cheap", "Les USA sont un grand pays" — and no form of the verb the analysis knows without the capitals
        // (led: lead; usa: user), unless its subject or an auxiliary makes it one ("I DID tell you", "J'ai EU tort").
        var abbreviation = false
        if capitals, lettersBeside.contains(where: \.isLowercase), let c = context, let r = contextRange, case let l = contextLanguage ?? presumable.first,
           case let around = FormTags.Around(text: c, range: r, language: l ?? "en"),
           dicts.contains(where: writtenSo) || (l == "fr" && Self.standsAsNoun(around) && frenchHas(capitals: w, in: dicts)) {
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
        // (Capitals French has on a page of forms go by their own name: PLU, not "plu", said of it as plaire's.)
        if abbreviation, headword != w, headword.lowercased() == w.lowercased(), let c = context, let r = contextRange,
           voters.allSatisfy({ s in s.articles.allSatisfy { note($0, in: s.dictionary).formOnly } }), frenchHas(capitals: w, in: dicts),
           Self.standsAsNoun(FormTags.Around(text: c, range: r, language: "fr")) { headword = w }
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
            // (Where no dictionary's data says: the rules, and the sentence. A word a dictionary gives as a form of this
            // one is a form in use, whatever the rules of spelling make of it: "kidnaped", "focussed", beside kidnapped,
            // focused — not one it gives as another's: "planed" is plane's.)
            if result.formTags.isEmpty {
                let listed = dicts.contains { $0.lemmas(for: w).contains { Fold.key($0.lemma) == fh } }
                let entries = result.sections.flatMap(\.articles).filter { Fold.key($0.headword) == fh }
                result.formTags = FormTags.tags(of: w, base: headword, language: language, context: context, range: contextRange,
                                                listed: listed, said: { Self.nounOrVerb(entries) })
            }
            // A learner's past of an irregular verb ("catched"): what it stands for (caught), not what it is (nothing).
            // A regular form misspelt ("studyed") likewise: studied.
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

    /// What a word's own entries have it as: a noun, a verb — by the parts of speech they say its definitions under, not
    /// those of the words made from it that an entry names at its end ("soliloquize, verb" in soliloquy's). Nil where
    /// they say neither.
    static func nounOrVerb(_ entries: [MotDictionary.Article]) -> (noun: Bool, verb: Bool)? {
        var noun = false, verb = false
        for a in entries {
            for case let label? in Gist.labelledDefinitionTexts(for: a, max: 200).map(\.label) {
                // ("n.pl.", "phr.v.", "v.t." — and not "adv.")
                let said = label.split(whereSeparator: { !$0.isLetter })
                if said.contains("n") { noun = true }
                if said.contains(where: { ["v", "vt", "vi"].contains($0) }) { verb = true }
            }
            if noun, verb { break }
        }
        return noun || verb ? (noun, verb) : nil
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
                func said() -> (noun: Bool, verb: Bool)? {
                    Self.nounOrVerb(own.flatMap { d in d.contains(form) ? d.articles(for: form, accents: .loose) : [] }.filter { Fold.key($0.headword) == k })
                }
                var tags = contraction ? [] : FormTags.tags(of: written, base: form, language: language,
                                                            context: frame?.text ?? sentence.0, range: frame?.range ?? sentence.1, said: said)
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

    /// A row's line of definitions read in their order (`Gist.labelledDefinitionTexts`): the Chinese of the first three
    /// that say a meaning, each with its part of speech; of definitions that are all sentences — a saying's, an
    /// interjection's — the first two as they are (`chineseGloss` with `sentences`).
    static func line(ofDefinitions labelled: [(text: String, label: String?)]) -> [(label: String?, text: String)] {
        var said = labelled.prefix(8).map { (label: $0.label, text: chineseGloss($0.text)) }.filter { !$0.text.isEmpty }
        if said.isEmpty { said = labelled.prefix(2).map { (label: $0.label, text: chineseGloss($0.text, sentences: true)) }.filter { !$0.text.isEmpty } }
        var parts: [(label: String?, text: String)] = []
        for l in said where parts.count < 3 && !parts.contains(where: { $0.text == l.text }) { parts.append(l) }
        return parts
    }

    /// Which of the definitions that line is made of, by their places among `labelled`.
    static func placesInLine(ofDefinitions labelled: [(text: String, label: String?)]) -> Set<Int> {
        var texts: [String] = [], places = Set<Int>()
        for (i, l) in labelled.prefix(8).enumerated() where texts.count < 3 {
            let text = chineseGloss(l.text)
            if !text.isEmpty, !texts.contains(text) { texts.append(text); places.insert(i) }
        }
        if !places.isEmpty { return places }
        for (i, l) in labelled.prefix(2).enumerated() where !chineseGloss(l.text, sentences: true).isEmpty { places.insert(i) }
        return places
    }

    /// The same, with the article it is read from.
    /// What an entry says of its own word, before what any says of another expression it explains ("apple" is 苹果: 掌上
    /// 明珠 is the apple of sb's eye, further down its entry — a row said both). Of entries that say nothing of their own
    /// word, the first expression with it, said so (`expressionLine`); else what Chinese they have.
    static func glossAndSource(of entries: [MotDictionary.Article], all: [MotDictionary.Article] = [], limit: Int = 90,
                               withHead: Bool = false) -> (line: String, from: MotDictionary.Article?) {
        let read = (entries + all).filter { !quotesItself($0) }
        for a in read {
            let chinese = chineseGloss(Gist.text(for: a, limit: limit, own: true))
            if !chinese.isEmpty { return (chinese, a) }
        }
        // (Its own definitions that are sentences, where it has no other: "bonjour" is "早安!日安!你好!" — not what its
        // entry says of "Donner le bonjour à qqn".)
        for a in read where !Gist.definitionTexts(for: a, max: 1).isEmpty {
            let chinese = chineseGloss(Gist.text(for: a, limit: limit, own: true), sentences: true)
            if !chinese.isEmpty { return (chinese, a) }
        }
        for a in read { if let line = expressionLine(of: a) { return (line, a) } }
        for a in read {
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

    /// What a row says of an entry that says nothing of its own word, only what expressions with it mean: the first of
    /// them as the dictionary writes it, then its Chinese — "amok": "run amok （尤指在公共场所）发狂，狂暴，疯狂"; "Adam":
    /// "not know sb from Adam 根本不认识某人；与某人素不相识" (the row said that of Adam alone, as its meaning) —, and
    /// the second so: "consist in sth 存在于；在于；consist of sb/sth 由…组成（或构成）". nil: the entry says something of
    /// its own word, or gives no expression that is read with Chinese (`Gist.firstExpressions`).
    static func expressionLine(of a: MotDictionary.Article) -> String? {
        guard a.anchor == nil, Gist.definitionTexts(for: a, max: 1).isEmpty else { return nil }
        var said: [String] = []
        for e in Gist.firstExpressions(of: a) {
            // (Each with its first meaning; one alone with its first two.)
            var zh = chineseGloss(e.texts.first ?? "")
            if zh.isEmpty { zh = chineseGloss(e.texts.first ?? "", sentences: true) }
            if !zh.isEmpty, !said.contains(where: { $0.hasPrefix(e.expression + " ") }) { said.append(e.expression + " " + zh) }
        }
        if said.count == 1, let e = Gist.firstExpressions(of: a, max: 1).first, case let zh = chineseGloss(e.texts.joined(separator: "；")), !zh.isEmpty {
            said = [e.expression + " " + zh]
        }
        return said.isEmpty ? nil : said.joined(separator: "；")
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
    ///
    /// With `sentences`, for definitions that say nothing else: what is a sentence is the meaning — an interjection's
    /// ("bonjour": "早安!日安!你好!"), a saying's ("Ça colle": "行了。一切顺利。很合适") —, and of a name followed by an
    /// account of it, the name ("Chaplin": "查理·卓别林 （1889–1977）英国电影演员、导演。…" is 查理·卓别林).
    static func chineseGloss(_ gist: String, sentences: Bool = false) -> String {
        var chinese: [String] = []
        for raw in parts(of: gist.trimmingCharacters(in: .whitespacesAndNewlines)) {
            // (A note in another language, or an account in sentences — a place's: "设菲尔德（英格兰南约克郡的工业大城。…；但当地
            // 几家工厂在 20 世纪末关闭，造成很多人失业）" is 设菲尔德. A label of a field or a use in its own brackets goes:
            // "〈旧〉 棋盘盘面" is 棋盘盘面, "〔医〕 脓肿" 脓肿.)
            var p = raw.replacingOccurrences(of: "[(（][^()（）]*[A-Za-zÀ-ÿ][^()（）]*[)）]", with: "", options: .regularExpression)
                .replacingOccurrences(of: "[(（][^()（）]*[。？！][^()（）]*[)）]", with: "", options: .regularExpression)
                .replacingOccurrences(of: "[〈〔][^〈〉〔〕]{1,5}[〉〕]\\s*", with: "", options: .regularExpression)
            // (So is the Larousse's note in sentences, or with words of its other language: "预科[指第一学年。此制从1948年开始实行,
            // 1966年取消。]" is 预科, "[表示选择, 有时与 bien 连用]或, 或者" 或, 或者 — the line ended at "有时与".)
            // (Where a meaning stands outside it: "[部分冠词du, de la 的复数形式]" is all that is said of "des".)
            if p.contains("["), case let bare = p.replacingOccurrences(of: "\\[[^\\[\\]]*[。？！A-Za-zÀ-ÿ][^\\[\\]]*\\]", with: "", options: .regularExpression),
               bare.unicodeScalars.contains(where: { (0x3400...0x9FFF).contains($0.value) }) { p = bare }
            guard let first = p.firstIndex(where: { $0.unicodeScalars.contains { (0x3400...0x9FFF).contains($0.value) } }) else {
                if chinese.isEmpty { continue } else { break }
            }
            // After a meaning, an expression with its own ("(用木板或布画的)画作；tableau vivant 舞台造型": tableau vivant is
            // the expression, 舞台造型 not a meaning of tableau) ends the line: words, not a label's abbreviation.
            let before = p[..<first]
            if !chinese.isEmpty, !before.contains("."),
               before.range(of: "[A-Za-zÀ-ÿ]{2,}['’\\s]+[A-Za-zÀ-ÿ]{2,}", options: .regularExpression) != nil { break }
            // A label before the meaning goes ("adj. 坚固的"); a bracket that opens on it stays ("(静止图像压缩)标准", "《圣经》").
            // (Not the capitals a name begins with: "DA 通知 英国政府向媒体发出的…" is DA 通知.)
            let initials = sentences && before.range(of: "^[A-Z0-9][A-Z0-9 -]*$", options: .regularExpression) != nil
            if !initials, before.range(of: "[A-Za-zÀ-ÿ]{2,}", options: .regularExpression) != nil {
                var from = first
                while from > p.startIndex, "〔【［[（(《“‘「".contains(p[p.index(before: from)]) { from = p.index(before: from) }
                p = String(p[from...])
            }
            // The first meaning in a part that goes on in another language, or to a note, is what comes before: "百合;百合花
            // ◇ Famille des liliacées." is 百合;百合花, "古语, 古词: 《 S'éjouir》, 《aucuns》 sont des archaïsmes" 古语, 古词.
            // After a meaning, such a part ends the line.
            var cut = false, note = false
            if let r = p.range(of: "◇|[A-Za-zÀ-ÿ]{3,}|《\\s*[A-Za-zÀ-ÿ]", options: .regularExpression, range: (initials ? first : p.startIndex)..<p.endIndex) {
                guard chinese.isEmpty else { break }
                note = p[r].hasPrefix("◇")
                p = String(p[..<r.lowerBound]); cut = true
                // (With the elided word that began what follows, and a bracket it opened: "…错处 Il s'[est fait baiser]" is
                // 错处, "鬣狗[可说“l'[hyène”…]" 鬣狗.)
                p = p.replacingOccurrences(of: "(?:\\b[A-Za-zÀ-ÿ]{1,2}\\s+)?[A-Za-zÀ-ÿ]{1,2}['’]\\s*$", with: "", options: .regularExpression)
                if let open = p.lastIndex(where: { "[［(（".contains($0) }), !p[open...].contains(where: { "]］)）".contains($0) }) { p = String(p[..<open]) }
            }
            p = p.trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: cut ? ",;，、:：." : ",;，、")))
            // (A meaning the dictionary ends with a full stop before its note: "菊, 菊花。 ◇ Famille des composées." is 菊, 菊花.)
            if note, p.hasSuffix("。"), !p.dropLast().contains(where: { "。？！?!".contains($0) }) { p = String(p.dropLast()) }
            if sentences, p.contains(where: { "。？！?!".contains($0) }) { p = Self.nameBeforeAccount(p) }
            // (A sentence is an example's or an idiom's: "都考虑过了。不必再谈了".)
            if p.isEmpty || !sentences && p.contains(where: { "。？！?!".contains($0) }) { if chinese.isEmpty { continue } else { break } }
            // (Once: "鉴于, 由于" and "鉴于, 由于;既然" are one.)
            if let i = chinese.firstIndex(where: { p.hasPrefix($0) }) { chinese[i] = p }
            else if !chinese.contains(where: { $0.hasPrefix(p) }) { chinese.append(p) }
            if cut { break }
        }
        return chinese.prefix(2).joined(separator: "；")
    }

    /// Of a name followed by an account of it in sentences, the name: "查理·卓别林 （1889–1977）英国电影演员、导演。其大部分
    /// 作品在美国完成。…" is 查理·卓别林, "三冠王 在某些体育运动中赢得三项重大比赛的胜利。…" 三冠王 — what stands before the
    /// first blank between Chinese, where it is short and no sentence. Of an account without one, its first sentence, where
    /// it is long. What is itself the meaning stays: "行了。一切顺利。很合适", "啊! 嗳! 唉! 哎唷![用来加强思想感情的表达]".
    static func nameBeforeAccount(_ text: String) -> String {
        let chars = Array(text)
        func han(_ c: Character) -> Bool { c.unicodeScalars.contains { (0x3400...0x9FFF).contains($0.value) } }
        for i in chars.indices where chars[i] == " " || chars[i] == "\u{3000}" {
            guard i > 0, i <= 24, i + 1 < chars.count else { break }
            if chars[..<i].contains(where: { "。？！?!".contains($0) }) { break }
            guard han(chars[i - 1]) || "）)》”」』".contains(chars[i - 1]), han(chars[i + 1]) || "（(《“「『".contains(chars[i + 1]) else { continue }
            guard chars[..<i].contains(where: han) else { continue }
            return String(chars[..<i])
        }
        if chars.count > 40, let stop = chars.firstIndex(of: "。"), stop >= 4 { return String(chars[..<stop]) }
        return text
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
                                           "read", "chat", "reply", "know", "explain", "describe", "interpret", "transcribe", "compose"]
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
                                              "than magnesium", "than zinc",
                                              // ("Le symbole chimique de l'aluminium est Al", read "A1": G09.)
                                              "symbole chimique", "élément chimique", "numéro atomique", "tableau périodique",
                                              "noble gas", "noble gases", "gaz noble", "gaz nobles", "gaz rare", "gaz rares"]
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
                                      "surface", "surfaces",
                                      // ("The Al cube weighs 27 g".)
                                      "cube", "cubes", "tube", "tubes", "coil", "coils", "slabs", "foil", "foils"]
    /// What is done to it in a laboratory ("Al was deposited on silicon")…
    static let laboratory: Set<String> = ["deposited", "deposition", "evaporated", "annealed", "annealing", "sputtering", "sputtered",
                                          "doped", "doping", "etched", "etching", "plated", "electroplated", "oxidized", "oxidised",
                                          "alloyed", "smelted", "thickness", "lattice",
                                          // ("An Al plate was polished": E10.)
                                          "polished", "polishing", "machined", "welded", "welding", "extruded", "forged", "quenched",
                                          "soldered", "brazed",
                                          // (Where it is worked: "An Al sample was placed in the furnace" — G09.)
                                          "furnace", "furnaces", "kiln", "mould", "moulds", "mold", "molds", "sintered", "sintering",
                                          "rolled", "milled"]
    /// … what it is put on or what it is ("on silicon", "covers the glass", "the Al sample") — not a program's sample ("the
    /// sample app": the review of 24f0deb, B10)…
    static let materials: Set<String> = ["sample", "samples", "substrate", "substrates", "wafer", "wafers", "specimen", "specimens",
                                         "silicon", "glass", "quartz", "sapphire", "silica", "crucible"]
    static let programs: Set<String> = ["app", "apps", "application", "applications", "code", "project", "projects", "data", "file",
                                        "files", "program", "programs", "page", "pages", "site", "website", "model", "models", "text", "prompt",
                                        // ("A new AI system detects flaws in metal parts", "An AI tool estimates the melting
                                        // point of a metal", "The AI assistant explains the chemical symbol", read "Al": the
                                        // review of 002d542, G09. Not what is made of the metal as much: an Al product, the
                                        // Al industry, Al chips, Al content.)
                                        "system", "systems", "tool", "tools", "assistant", "assistants", "agent", "agents", "chatbot",
                                        "chatbots", "bot", "bots", "software", "algorithm", "algorithms", "startup", "startups",
                                        "copilot", "tutor", "generated", "powered", "driven"]
    /// What is done with a program for it to do a thing — "We trained an AI to recognise metal defects" (G09).
    static let tasked: Set<String> = ["train", "trains", "trained", "training", "teach", "teaches", "taught", "teaching", "ask", "asks",
                                      "asked", "asking", "prompt", "prompts", "prompted", "prompting", "instruct", "instructs",
                                      "instructed", "tell", "tells", "told", "telling", "program", "programmed"]
    /// Joined to the word by a hyphen, what is a program's — "AI-powered", "AI-generated", "anti-AI" — …
    static let programParts: Set<String> = ["powered", "generated", "driven", "assisted", "enabled", "native", "first", "focused",
                                            "written", "created", "backed", "ready", "led", "savvy", "literate", "curious",
                                            "infused", "augmented", "anti", "pro", "pre", "post", "gen"]
    /// … and what is said of anything: a program's where nothing speaks of chemistry ("an AI-based system", "Al-based alloys").
    static let looseParts: Set<String> = ["based", "related", "specific", "only", "like", "heavy", "centric", "free"]
    /// After "an" and the word, what says the word is a thing by itself, one of its kind ("an AI to recognise…", "an AI
    /// that…"): a symbol has an article only before the thing it is of ("an Al plate").
    static let afterAThing: Set<String> = ["", "to", "that", "which", "who", "can", "could", "will", "would", "may", "might", "should",
                                           "must", "is", "was", "has", "had", "does", "did", "for", "in", "on", "with", "from"]
    /// … how much of it there is ("100 nm", "5 g": a weight after a number).
    static let units: Set<String> = ["nm", "µm", "μm", "mm", "wt", "eV", "keV", "GPa", "MPa", "ppm", "mol"]
    static let weights: Set<String> = ["g", "mg", "kg", "°C"]
    /// A piece of the metal named by its own word after the symbol — "an Al wire", "Al powder" (the review of 3785dec, C08):
    /// no such thing is made of AI. (Not "an Al layer", "an Al block", which a program has.)
    static let metalPieces: Set<String> = ["wire", "wires", "rod", "rods", "ingot", "ingots", "powder", "sheeting", "tubing",
                                           "pellet", "pellets", "filings", "shavings", "scrap",
                                           // ("The Al atoms form a cluster": read so from every picture of it, and AI has none.)
                                           "atom", "atoms", "nucleus", "nuclei"]
    /// The shapes a metal is sold and cut in: one beside the word and another in the sentence are two signs — "The Al
    /// sheet was cut into strips" (the review of 002d542, G09). Not a layer, a block, a piece, which a program has too.
    static let shapes: Set<String> = ["sheet", "sheets", "strip", "strips", "wire", "wires", "rod", "rods", "bar", "bars", "plate",
                                      "plates", "foil", "foils", "powder", "grains", "flakes", "pellets", "ingot", "ingots", "slab",
                                      "slabs", "cube", "cubes", "tube", "tubes", "coil", "coils"]
    /// The state it is in, said right before it — "Pure Al was added to the crucible" (G09): one sign, as a piece of it
    /// is ("pure AI plays", "a solid AI strategy" are said too).
    static let states: Set<String> = ["pure", "elemental", "liquid", "solid", "bulk", "powdered", "recycled", "cast", "wrought",
                                      "sintered", "evaporated"]
    /// Words of chemistry at large, which say that "Cl", "Tl" or "Fl" is the element — not that "Al" is: AI is used in
    /// chemistry as in everything ("We use AI to study chemistry": R12), a CI or a TI is not. ("Cl is a halogen", "The
    /// molecule contains one Cl atom", read "Cl" and taken for CI: G09. In French too: "Cl est le symbole du chlore".)
    /// (Not words that are said of programs as much: "atomic" commits, a "chemical" company's CI.)
    static let chemistryAtLarge: Set<String> = ["atom", "atoms", "molecule", "molecules", "halogen", "halogens", "chloride",
                                                "chlorides", "chlorinated", "chlorination", "hydrogen", "nitrogen", "bromine",
                                                "iodine", "covalent", "reagent", "atome", "atomes", "molécule", "molécules",
                                                "halogène", "halogènes", "chlore", "chlorure"]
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

    /// The symbols of the elements: what a formula is written with.
    static let elementSymbols: Set<String> = [
        "H", "He", "Li", "Be", "B", "C", "N", "O", "F", "Ne", "Na", "Mg", "Al", "Si", "P", "S", "Cl", "Ar", "K", "Ca", "Sc", "Ti", "V",
        "Cr", "Mn", "Fe", "Co", "Ni", "Cu", "Zn", "Ga", "Ge", "As", "Se", "Br", "Kr", "Rb", "Sr", "Y", "Zr", "Nb", "Mo", "Tc", "Ru", "Rh",
        "Pd", "Ag", "Cd", "In", "Sn", "Sb", "Te", "I", "Xe", "Cs", "Ba", "La", "Ce", "Pr", "Nd", "Pm", "Sm", "Eu", "Gd", "Tb", "Dy", "Ho",
        "Er", "Tm", "Yb", "Lu", "Hf", "Ta", "W", "Re", "Os", "Ir", "Pt", "Au", "Hg", "Tl", "Pb", "Bi", "Po", "At", "Rn", "Fr", "Ra", "Ac",
        "Th", "Pa", "U", "Np", "Pu", "Am", "Cm", "Bk", "Cf", "Es", "Fm", "Md", "No", "Lr", "Rf", "Db", "Sg", "Bh", "Hs", "Mt", "Ds", "Rg",
        "Cn", "Nh", "Fl", "Mc", "Lv", "Ts", "Og"]

    /// The symbols a formula is written with — "NaCl": Na, Cl; "Al2O3": Al, O —: a word of symbols alone, each a capital
    /// with or without a small letter, with or without a number after it. Nil for any other word.
    static func symbols(ofFormula word: String) -> [String]? {
        let c = Array(word)
        var out: [String] = [], i = 0
        while i < c.count {
            guard c[i].isASCII, c[i].isUppercase else { return nil }
            var symbol = String(c[i]); i += 1
            if i < c.count, c[i].isASCII, c[i].isLowercase { symbol.append(c[i]); i += 1 }
            guard elementSymbols.contains(symbol) else { return nil }
            out.append(symbol)
            while i < c.count, ("0"..."9").contains(c[i]) { i += 1 }
        }
        return out.isEmpty ? nil : out
    }

    /// The elements by their symbols, each with the names the dictionaries may have it under: English as it is written
    /// in Britain, then in America; French. What a symbol in a sentence is looked up as (`element`).
    static let elementNames: [String: (en: [String], fr: [String])] = {
        let table = """
        H hydrogen hydrogène|He helium hélium|Li lithium lithium|Be beryllium béryllium|B boron bore|C carbon carbone
        N nitrogen azote|O oxygen oxygène|F fluorine fluor|Ne neon néon|Na sodium sodium|Mg magnesium magnésium
        Al aluminium/aluminum aluminium|Si silicon silicium|P phosphorus phosphore|S sulphur/sulfur soufre|Cl chlorine chlore
        Ar argon argon|K potassium potassium|Ca calcium calcium|Sc scandium scandium|Ti titanium titane|V vanadium vanadium
        Cr chromium chrome|Mn manganese manganèse|Fe iron fer|Co cobalt cobalt|Ni nickel nickel|Cu copper cuivre|Zn zinc zinc
        Ga gallium gallium|Ge germanium germanium|As arsenic arsenic|Se selenium sélénium|Br bromine brome|Kr krypton krypton
        Rb rubidium rubidium|Sr strontium strontium|Y yttrium yttrium|Zr zirconium zirconium|Nb niobium niobium
        Mo molybdenum molybdène|Tc technetium technétium|Ru ruthenium ruthénium|Rh rhodium rhodium|Pd palladium palladium
        Ag silver argent|Cd cadmium cadmium|In indium indium|Sn tin étain|Sb antimony antimoine|Te tellurium tellure
        I iodine iode|Xe xenon xénon|Cs caesium/cesium césium|Ba barium baryum|La lanthanum lanthane|Ce cerium cérium
        Pr praseodymium praséodyme|Nd neodymium néodyme|Pm promethium prométhium|Sm samarium samarium|Eu europium europium
        Gd gadolinium gadolinium|Tb terbium terbium|Dy dysprosium dysprosium|Ho holmium holmium|Er erbium erbium
        Tm thulium thulium|Yb ytterbium ytterbium|Lu lutetium lutécium|Hf hafnium hafnium|Ta tantalum tantale
        W tungsten tungstène|Re rhenium rhénium|Os osmium osmium|Ir iridium iridium|Pt platinum platine|Au gold or
        Hg mercury mercure|Tl thallium thallium|Pb lead plomb|Bi bismuth bismuth|Po polonium polonium|At astatine astate
        Rn radon radon|Fr francium francium|Ra radium radium|Ac actinium actinium|Th thorium thorium
        Pa protactinium protactinium|U uranium uranium|Np neptunium neptunium|Pu plutonium plutonium|Am americium américium
        Cm curium curium|Bk berkelium berkélium|Cf californium californium|Es einsteinium einsteinium|Fm fermium fermium
        Md mendelevium mendélévium|No nobelium nobélium|Lr lawrencium lawrencium|Rf rutherfordium rutherfordium
        Db dubnium dubnium|Sg seaborgium seaborgium|Bh bohrium bohrium|Hs hassium hassium|Mt meitnerium meitnérium
        Ds darmstadtium darmstadtium|Rg roentgenium roentgenium|Cn copernicium copernicium|Nh nihonium nihonium
        Fl flerovium flérovium|Mc moscovium moscovium|Lv livermorium livermorium|Ts tennessine tennesse|Og oganesson oganesson
        """
        var names: [String: (en: [String], fr: [String])] = [:]
        for entry in table.split(whereSeparator: { $0 == "|" || $0 == "\n" }) {
            let fields = entry.split(separator: " ").map(String.init)
            guard fields.count == 3 else { continue }
            names[fields[0]] = (fields[1].components(separatedBy: "/"), fields[2].components(separatedBy: "/"))
        }
        return names
    }()
    /// Words said of what is dissolved: with one in its sentence, capitals that read as a formula are one ("The HCI
    /// solution was diluted": HCl). Not what tells "Al" from "AI" — "an AI-based solution".
    static let solutions: Set<String> = ["solution", "solutions", "diluted", "dilute", "dilution", "aqueous", "dissolved", "dissolve",
                                         "dissolves", "dissolving", "concentrated", "acid", "acids", "acidic", "titrated", "titration",
                                         "neutralized", "neutralised", "precipitate", "precipitated", "molar"]
    /// Joined to a symbol by a hyphen, what says how much of the element a thing has, or what was done with it: "Mg-rich",
    /// "Na-doped", "Cl-free".
    static let saidOfAnElement: Set<String> = ["rich", "poor", "doped", "based", "containing", "bearing", "free", "deficient", "coated",
                                               "plated", "enriched", "depleted", "terminated", "substituted", "exchanged"]
    /// Symbols that are words which stand before a noun where a sentence begins with them: "In atoms, electrons…", "No
    /// ions were found".
    static let wordsBeforeNouns: Set<String> = ["In", "As", "At", "No"]
    /// A measure written with a capital, or read so: "Add 5 Cl of water", "Ajoutez 5 Cl d'eau" — a number before it, "of" or
    /// "de" after it. "Mo", French for megabytes, whatever comes after it: "64 Mo avec batterie au lithium".
    static func measured(_ tokens: [TextSpan], at k: Int, of text: String, language: String? = nil) -> Bool {
        guard let last = (text as NSString).substring(to: tokens[k].range.location).trimmingCharacters(in: .whitespaces).last, last.isNumber else { return false }
        if tokens[k].text == "Mo", language != "en" { return true }
        guard tokens.indices.contains(k + 1) else { return false }
        let next = Fold.punctuation(tokens[k + 1].text).lowercased()
        return next == "of" || next == "de" || next.hasPrefix("d'")
    }
    /// What a particle of an element is called: "a Cl atom", "Na ions", "an atom of He" — "un atome de Cl", "les ions Na".
    static let particles: Set<String> = ["atom", "atoms", "ion", "ions", "isotope", "isotopes", "nucleus", "nuclei", "cation", "cations",
                                         "anion", "anions", "radical", "radicals", "atome", "atomes", "noyau", "noyaux"]
    /// Before a name, what says it is a person's: "Dr Li", "Professor Mo".
    static let titles: Set<String> = ["dr", "mr", "mrs", "ms", "miss", "prof", "professor", "sir", "dame", "lord", "lady", "mme", "mlle",
                                      "monsieur", "madame", "docteur", "professeur"]
    /// Symbols that are words, with a capital from their place alone: in French "Au contact de l'eau…", "Si le sodium…", "Ca
    /// sent le chlore", "Ce noyau est instable" …
    static let frenchWordsAmongSymbols: Set<String> = ["Ne", "Se", "Si", "Ni", "Au", "Ca", "La", "Ce", "As", "Es", "Ta", "Te", "Eu", "Lu", "Y"]
    /// … and in English "He forgot the symbol for helium", "No radical change".
    static let englishWordsAmongSymbols: Set<String> = ["He", "I", "In", "As", "At", "No", "Be", "Am"]
    /// What stands before a symbol and before none of these words: "the In atoms", "un alliage de Ni", "le Si".
    static let beforeSymbols: Set<String> = ["the", "a", "an", "of", "with", "by", "each", "every", "per", "single", "one", "two", "three",
                                             "le", "du", "de", "un", "deux", "trois", "en", "entre", "avec", "chaque",
                                             "au", "aux", "à", "sur", "sous", "dans", "par", "pour", "sans", "contre"]
    /// Symbols that are people's names too, or what is written short after a name — Mo, Al, Li; Co., Ga., Sr. —: what a thing
    /// of every day is made of says nothing of them ("Mo won a bronze medal").
    static let namesAmongSymbols: Set<String> = ["Mo", "Al", "Li", "Bi", "Ra", "Co", "Ga", "Sr", "Ca"]
    static let metalsOfThings: Set<String> = ["metal", "steel", "bronze", "brass", "copper", "zinc", "nickel", "titanium", "platinum", "magnesium",
                                              "aluminium", "aluminum", "lithium", "foil", "coated"]
    /// … and what is said after the metal's name of the substance, no thing of it: "copper levels", "zinc absorption".
    static let saidOfASubstance: Set<String> = ["level", "levels", "concentration", "concentrations", "content", "contents", "absorption", "uptake",
                                                "intake", "deficiency", "toxicity", "poisoning", "strength", "compound", "compounds", "salt", "salts"]
    /// Before a woman's name, as `beforeAName` before a man's: "Aunt Mo".
    static let beforeHerName: Set<String> = ["aunt", "auntie", "aunty", "sister", "mother", "mum", "mom", "wife", "daughter", "girlfriend", "niece",
                                             "grandma", "grandmother", "tante", "sœur", "copine", "amie"]
    /// Before a symbol, who someone says they or another are: "I'm Bi", "She's Bi".
    static let sayingWho: Set<String> = ["i'm", "am", "you're", "we're", "they're", "he's", "she's"]
    /// A word without the article elided before it ("l'aluminium": aluminium).
    static func unelided(_ word: String) -> String {
        guard let apostrophe = word.firstIndex(where: { $0 == "'" || $0 == "’" }), word.distance(from: word.startIndex, to: apostrophe) <= 2 else { return word }
        return String(word[word.index(after: apostrophe)...])
    }

    /// Whether a word written as an element's symbol is used as one in its sentence (the review of e2174df, H06: "The
    /// symbol for chlorine is Cl", "The Cl atom has seventeen protons" opened centilitre, the "cl" of the dictionaries;
    /// "The sample contains Zn and Na", n/a; "The Mg atom", milligram). By what is said of it: a particle of it ("a Cl
    /// atom", "an atom of He", "un atome de Cl"); its own name ("the symbol for chlorine is Cl", "Helium (He)"); and, for
    /// a symbol that is no word of its own (`symbols`), another symbol, a formula or a word of chemistry in its sentence
    /// ("Na and Cl", "Cl is a halogen"). Not a measure ("5 Cl of water"), nor a name or a part of one ("Dr Li", "Li et
    /// al.", "Li Wei", "Dow Chemical Co", "Atlanta, Ga."). A symbol that is a word too — "He", "As", "In", and in French
    /// "Au", "Si", "Ne" — has its capital from its place as often, at the head of its sentence or of what a colon, a quote
    /// or a dash opens in it: there it is the symbol only where it is spoken of as one ("He is the symbol for helium").
    static func usedAsSymbol(_ tokens: [TextSpan], at k: Int, of text: String, language: String?) -> Bool {
        let symbol = tokens[k].text
        guard let names = elementNames[symbol] else { return false }
        let ns = text as NSString
        let sentence = Sentence.range(in: text, offset: tokens[k].range.location)
        let inSentence = tokens.indices.filter { NSIntersectionRange(tokens[$0].range, sentence).length > 0 }
        guard let head = inSentence.first, let tail = inSentence.last else { return false }
        let raw = { (i: Int) in (head...tail).contains(i) ? tokens[i].text : "" }
        let word = { (i: Int) in unelided(raw(i).lowercased()) }
        /// What is written between a word and the next.
        func gap(after i: Int) -> String {
            guard (head..<tail).contains(i) else { return "" }
            let from = NSMaxRange(tokens[i].range)
            return ns.substring(with: NSRange(location: from, length: max(0, tokens[i + 1].range.location - from)))
        }
        func mark(after i: Int) -> String { gap(after: i).trimmingCharacters(in: .whitespacesAndNewlines) }
        // Its names in the sentence's language: "or", French for gold, stands in every other English sentence.
        let own = Set(language == "fr" ? names.fr : language == "en" ? names.en : names.en + names.fr.filter { $0 != "or" })
        if measured(tokens, at: k, of: text, language: language) { return false }

        /// The word begins its sentence, or what a colon, a quote, a bracket, a dash or a bullet opens in it: "Attention : Ne
        /// mélangez pas…", "« Si vous… »", "Pile au lithium - Ne pas jeter", "2) Ne pas crier". (An unspaced dash joins.)
        func opens(_ i: Int) -> Bool {
            guard i > head else { return true }
            let before = gap(after: i - 1)
            if before.contains(where: { ":;«“„\"([—•\n".contains($0) }) { return true }
            if before.count > 1, before.contains(where: { "-–*".contains($0) }) { return true }
            return before.first == ")" && tokens[i - 1].text.allSatisfy(\.isNumber)
        }
        // Circa, where a sentence begins with it: "Ca. 1900, steel became cheap", "Ca. 50 zinc coins", "Ca 1900" — not "Ca
        // 1200 mg".
        if symbol == "Ca", opens(k), raw(k + 1).first?.isNumber == true,
           mark(after: k) == "." || (mark(after: k).isEmpty && (1000...2100).contains(Int(raw(k + 1)) ?? 0)
               && !["mg", "g", "µg", "μg", "ppm", "mmol", "ml", "l"].contains(word(k + 2))) { return false }
        /// What ends with the word: its sentence, or a part of it that a comma, a quote or a bracket closes.
        func closes(_ i: Int) -> Bool {
            let end = NSMaxRange(tokens[i].range)
            guard end < ns.length else { return true }
            return ".,;:)]»”\"!?\n".contains(ns.substring(with: NSRange(location: end, length: min(2, ns.length - end))).trimmingCharacters(in: .whitespaces).first ?? " ")
        }
        let spaces: Set<String> = [" ", "\u{a0}"]
        /// A word with a capital of its own that is no symbol, formula or name of the element: a name's ("Li Wei", "Dow
        /// Chemical Co") — where the capital may be its place's, one that is no ordinary word ("Boeing Co", not "Pure Fe"),
        /// or any where `anywhere` ("Wang and Li showed…").
        func name(_ i: Int, anywhere: Bool = false) -> Bool {
            let w = raw(i)
            guard let first = w.first, first.isUppercase, w.contains(where: \.isLowercase) else { return false }
            guard elementNames[w] == nil, symbols(ofFormula: w) == nil, !own.contains(w.lowercased()) else { return false }
            return anywhere || !opens(i) || ProperNames.isName(w, at: tokens[i].range, in: text, language: language ?? "en")
        }
        /// A name, or what goes with one: "Dr Li", "Uncle Mo", "Li Wei", "Boeing Co", "Tiffany & Co", "Wang and Li", "Li et
        /// al.", "John Smith, Sr.", "Kansas City, Mo.", "I'm Bi".
        func ofAName(_ i: Int) -> Bool {
            let before = word(i - 1), after = word(i + 1)
            if titles.contains(before) || beforeHerName.contains(before) || (beforeAName.contains(before) && !(before == "son" && language != "en")) { return true }
            if spaces.contains(gap(after: i - 1)), sayingWho.contains(Fold.punctuation(raw(i - 1)).lowercased()) { return true }
            if spaces.contains(gap(after: i - 1)), name(i - 1) { return true }
            if spaces.contains(gap(after: i)), name(i + 1), !particles.contains(after) { return true }
            if after == "et", word(i + 2) == "al" { return true }
            if mark(after: i - 1) == "&" ? name(i - 1, anywhere: true) : ["and", "et"].contains(before) && name(i - 2, anywhere: true) { return true }
            if mark(after: i) == "&" ? name(i + 1, anywhere: true) : ["and", "et"].contains(after) && name(i + 2, anywhere: true) { return true }
            // (Not one of a list: "On Mars, Fe, Mg and Ca are common".)
            return mark(after: i - 1) == "," && name(i - 1, anywhere: true) && closes(i) && elementNames[raw(i + 1)] == nil
        }
        if ofAName(k) { return false }

        /// A symbol that is a word of the sentence's language…
        func isWord(_ symbol: String) -> Bool {
            (language != "en" && frenchWordsAmongSymbols.contains(symbol)) || (language != "fr" && englishWordsAmongSymbols.contains(symbol))
        }
        func isPlain(_ symbol: String) -> Bool { (symbols.contains(symbol) || symbol == "Tl" || symbol == "Fl") && !isWord(symbol) }
        /// … stands where that word would not, with its capital: after an article, a preposition or a number, before how much
        /// of it there is ("Ca : 80 mg/l", "Ni 8 %"), or among other symbols ("Ca et Mg", "(Ni, Cu, Co)").
        func standsAsSymbol(_ i: Int) -> Bool {
            let lists: Set<String> = [",", "/", "+", "-", "–", "&"], links: Set<String> = ["et", "ou", "and", "or"]
            // (K, or another that is a letter or a word too, is one next to a plain one in their list: "Éléments : Na, K, Ca".)
            func isSymbol(_ j: Int) -> Bool {
                func plain(_ i: Int) -> Bool { isPlain(raw(i)) || (symbols(ofFormula: raw(i))?.count ?? 0) > 1 }
                return plain(j) || (elementNames[raw(j)] != nil && [j - 1, j + 1].contains { plain($0) && lists.contains(mark(after: min($0, j))) })
            }
            if lists.contains(mark(after: i)) ? isSymbol(i + 1) : links.contains(word(i + 1)) && isSymbol(i + 2) { return true }
            if raw(i + 1).first?.isNumber == true,
               [":", "="].contains(mark(after: i)) || ns.substring(from: NSMaxRange(tokens[i + 1].range)).drop(while: \.isWhitespace).first == "%" { return true }
            guard !opens(i) else { return false }
            if lists.contains(mark(after: i - 1)) ? isSymbol(i - 1) : links.contains(word(i - 1)) && isSymbol(i - 2) { return true }
            return beforeSymbols.contains(word(i - 1)) || (raw(i - 1).first?.isNumber == true && spaces.contains(gap(after: i - 1)))
        }
        let wordy = isWord(symbol), there = !wordy || standsAsSymbol(k)
        let itsOwn = (isPlain(symbol) || symbols.contains(symbol)) && there
        // A particle of it: "the bond between In atoms", not "In atoms, electrons…". ("Radical" is what a change is, too:
        // "Generation Y radicals", "Am I radical?".)
        if particles.contains(word(k + 1)), spaces.contains(gap(after: k)) || gap(after: k) == "-",
           !word(k + 1).hasPrefix("radical") || itsOwn || (!wordy && ["the", "a", "an"].contains(word(k - 1))),
           there || (spaces.contains(gap(after: k - 1)) && raw(k + 1).first?.isLowercase == true)
               || (language != "fr" && !wordsBeforeNouns.contains(symbol) && !frenchWordsAmongSymbols.contains(symbol)) { return true }
        if particles.contains(word(k - 2)), ["of", "de", "du"].contains(word(k - 1)) { return true }
        if language == "fr", particles.contains(word(k - 1)), spaces.contains(gap(after: k - 1)) { return true }
        // Said to be the symbol: "its symbol is Ne", "(symbol: He; atomic number 2)", "with the symbol I and atomic number
        // 53" — not "the symbol I chose". (A letter alone may be another thing's: "under the ticker symbol F".)
        let calls: Set<String> = ["symbol", "symbols", "symbole", "symboles"]
        let sayer = word(["is", "est"].contains(word(k - 1)) ? k - 2 : k - 1)
        let called = calls.contains(sayer) && (closes(k) || ["and", "et"].contains(word(k + 1)))
        if called, symbol.count > 1, !sayer.hasSuffix("s") { return true }
        // Its own name: anywhere in the sentence of a symbol that is no word — else where the sentence says "symbol", or
        // puts the two side by side: in brackets ("Helium (He)", not "In indium tin oxide"), as one for the other ("Helium:
        // He", "He – helium"), or between commas.
        if inSentence.contains(where: { $0 != k && own.contains(word($0)) }) {
            let before = own.contains(word(k - 1)) ? gap(after: k - 1) : "", after = own.contains(word(k + 1)) ? gap(after: k) : ""
            if itsOwn || before.contains("(") || after.contains("(") { return true }
            let stands = { (gap: String) in gap.contains { ":=-–—→/".contains($0) } }
            if stands(before) ? closes(k) : stands(after) && closes(k + 1) { return true }
            // (Commas on both sides of a word: "Iodine, I, is a halogen" — not "Iodine, I think, is good for the thyroid".)
            if before.contains(",") || after.contains(","), !wordy || (closes(k) && !opens(k)) { return true }
            if inSentence.contains(where: { calls.contains(word($0)) }) {
                if !wordy { return true }
                // Spoken of as the symbol: "I is the symbol for iodine", "The symbol for helium: He or Hl?", "the letters “He”
                // are the symbol…" — not "He forgot the symbol for helium", "He said: “I, for one, forgot the symbol for iodine”".
                let isOne = ["is", "est", "c'est"].contains(Fold.punctuation(raw(k + 1)).lowercased()) && ["the", "a", "le", "un"].contains(word(k + 2))
                    && (calls.contains(word(k + 3)) || (["chemical", "element", "atomic"].contains(word(k + 3)) && calls.contains(word(k + 4))))
                let alone = k > head && closes(k) && !(opens(k) && mark(after: k) == ",")
                if isOne || called || alone || before.contains(":") || (!opens(k) && symbol != "I") { return true }
            }
        }
        guard itsOwn else { return false }
        // What is measured of a thing: "the mass of Mg", "the density of Hg".
        if word(k - 1) == "of", measuredOf.contains(word(k - 2)) { return true }
        // Joined to another symbol: "the Na-K pump", "a Cu–Zn alloy".
        let joins: Set<String> = ["-", "–", "‐", "‑"]
        if (joins.contains(gap(after: k)) && elementNames[raw(k + 1)] != nil) || (joins.contains(gap(after: k - 1)) && elementNames[raw(k - 1)] != nil) { return true }
        // … or to how much of it a thing has: "a Mg-rich alloy", "Na-doped glass".
        if joins.contains(gap(after: k)), saidOfAnElement.contains(word(k + 1)) { return true }
        // Another symbol, a formula, a word of chemistry.
        if zip(inSentence, inSentence.dropFirst()).contains(where: { chemistryPairs.contains(tokens[$0].text.lowercased() + " " + tokens[$1].text.lowercased()) }) {
            return true
        }
        /// A metal that says only what a thing is made of: "a bronze medal", "a steel plant" — not "zinc ions", "steel alloys".
        func isOfAThing(_ i: Int) -> Bool {
            guard metalsOfThings.contains(word(i)), i < tail, spaces.contains(gap(after: i)), let next = Range(tokens[i + 1].range, in: text) else { return false }
            let w = word(i + 1)
            guard !chemistry.contains(w), !chemistryAtLarge.contains(w), !particles.contains(w), !pieces.contains(w), !metalPieces.contains(w),
                  !materials.contains(w), !laboratory.contains(w), !measuredOf.contains(w), !saidOfASubstance.contains(w),
                  !w.contains("oxide"), !w.contains("catalyst") else { return false }
            return Morphology.lexicalClass(in: text, range: next, language: language) == .noun
        }
        return inSentence.contains { i in
            guard i != k else { return false }
            let w = tokens[i].text
            if symbols.contains(w) || w == "Tl" || w == "Fl" { return (!isWord(w) || standsAsSymbol(i)) && !ofAName(i) }
            if w.contains(where: { $0.isLowercase || $0.isNumber }), (symbols(ofFormula: w)?.count ?? 0) > 1 { return true }
            guard chemistry.contains(word(i)) || chemistryAtLarge.contains(word(i)) else { return false }
            return !(namesAmongSymbols.contains(symbol) && isOfAThing(i))
        }
    }

    /// A formula's capitals are its own: "HCl" is not "HCL" (high cost of living, which one dictionary has and showed
    /// first). Where a dictionary writes the word as it is written, those that have it in other capitals only say nothing
    /// of it. (A word all in capitals has no other capitals to be taken for: every dictionary that has its letters
    /// `spells` it.)
    static func inItsCapitals(_ result: LookupResult, written word: String) -> LookupResult {
        guard (symbols(ofFormula: word)?.count ?? 0) > 1,
              result.headword.caseInsensitiveCompare(word) == .orderedSame,
              result.sections.contains(where: { $0.dictionary.spells(word) }), result.sections.contains(where: { !$0.dictionary.spells(word) }) else { return result }
        return result.keeping(as: word) { $0.dictionary.spells(word) }
    }

    /// The other way round from `capitalsReading`: the small l of an element's symbol, read as a capital I or as a 1 —
    /// "NaCI", "NaC1" for "NaCl", "CI", "C1" for "Cl", "A1" for "Al" (the review of 002d542, G09). The word with an l in
    /// each such place, where that makes it a symbol or a formula; nil for any other word, and for "AI": that is read
    /// "Al" whichever was printed, and "AI" only where AI was.
    static func symbolReading(of word: String) -> String? {
        guard (2...12).contains(word.count), word != "AI" else { return nil }
        var c = Array(word), changed = false
        for i in c.indices.dropFirst() where (c[i] == "I" || c[i] == "1") && elementsWithL.contains(String(c[i - 1]) + "l") {
            c[i] = "l"; changed = true
        }
        let reading = String(c)
        return changed && symbols(ofFormula: reading) != nil ? reading : nil
    }

    /// The word at an offset of text read off a picture of the screen (text recognition): looked up as any word is —
    /// but where `capitalsReading` has another word for it, and the dictionaries write that one so, in capitals, it is
    /// the word ("AI is changing…" read as "Al is changing…": not aluminium), and the word as it was read is the
    /// other reading, a click away. Not where what was read is an ordinary word with a capital ("Il", "All").
    ///
    /// What was read does not say which was printed: "AI" comes back as "Al" from nearly every picture of it, as "Al"
    /// itself does (the review of 002d542, G09: 153 of its 157 pictures of "AI"). So the sentence decides, and where it
    /// says nothing, the word in capitals. The other way round, the l of a symbol comes back as a capital I or a 1
    /// ("NaCI", "C1"): `symbolReading` — a formula where a dictionary has it, a symbol where the sentence speaks of the
    /// element. Whichever is chosen, the other reading is a click away.
    public func lookup(recognized text: String, offset: Int, in dicts: [MotDictionary], hint: String? = nil,
                       language forced: String? = nil) -> LookupResult? {
        let asRead = lookup(text: text, offset: offset, in: dicts, hint: hint, language: forced)
        let tokens = WordAt.tokens(in: text)
        guard let k = WordAt.tokenIndex(in: tokens, at: offset) else { return asRead }
        // (Of words joined by hyphens — "Al-powered", "Al-doped" —, the one pointed at is the word that was read.)
        let parts = WordAt.hyphenated(tokens[k]) ?? []
        let span = parts.first(where: { NSLocationInRange(offset, $0.range) }) ?? tokens[k]
        let read = span.text
        let joined = parts.filter { $0.range != span.range }.map { $0.text.lowercased() }
        /// The sentence with another word where this one was read — as long as it, so that the place pointed at is the same.
        func reading(_ word: String, over range: NSRange) -> LookupResult? {
            lookup(text: (text as NSString).replacingCharacters(in: range, with: word), offset: offset, in: dicts, hint: hint, language: forced)
        }
        /// A word without the article elided before it ("l'aluminium": aluminium).
        func bare(_ word: String) -> String {
            guard let apostrophe = word.firstIndex(where: { $0 == "'" || $0 == "’" }), word.distance(from: word.startIndex, to: apostrophe) <= 2 else { return word }
            return String(word[word.index(after: apostrophe)...])
        }
        /// Whether the sentence has a word of chemistry in it, or another element's symbol.
        func chemical() -> Bool {
            let sentence = Sentence.range(in: text, offset: offset)
            return tokens.indices.contains { i in
                i != k && NSIntersectionRange(tokens[i].range, sentence).length > 0
                    && (Self.symbols.contains(tokens[i].text) || Self.chemistry.contains(bare(tokens[i].text).lowercased())
                        || Self.chemistryAtLarge.contains(bare(tokens[i].text).lowercased()))
            }
        }
        /// One reading first, the other a click away.
        func first(_ r: LookupResult, then other: LookupResult?) -> LookupResult {
            var r = r
            if let other, other.headword != r.headword, !r.alternatives.contains(where: { $0.headword == other.headword }) { r.alternatives.append(other) }
            return r
        }

        // A formula whose l was read as a capital I, a 1 or a "!" ("NaCI", "NaC1", "NaC!" for "NaCl"): the formula, where
        // a dictionary has it. Capitals alone may be a word of their own, which no dictionary need have ("HCI", "KCI"):
        // a formula only where the sentence speaks of chemistry. What was read is a click away, where it is a word — and
        // comes first, the formula a click away, where the dictionaries write a word so and nothing speaks of chemistry.
        var formula: (word: String, range: NSRange)?
        let after = span.range.location + span.range.length
        if let w = Self.symbolReading(of: read), (Self.symbols(ofFormula: w)?.count ?? 0) > 1 {
            formula = (w, span.range)
        } else if after < (text as NSString).length, (text as NSString).substring(with: NSRange(location: after, length: 1)) == "!",
                  let symbols = Self.symbols(ofFormula: read + "l"), symbols.count > 1, Self.elementsWithL.contains(symbols[symbols.count - 1]) {
            formula = (read + "l", NSRange(location: span.range.location, length: span.range.length + 1))
        }
        if let formula {
            // (What is dissolved is a formula too: "The HCl solution was diluted", read "HCI", "HC1", opened nothing — the
            // review of e2174df, H06. Capitals alone with nothing said of them stay what they are: "HCI research".)
            let sentence = Sentence.range(in: text, offset: offset)
            let dissolved = tokens.indices.contains { $0 != k && NSIntersectionRange(tokens[$0].range, sentence).length > 0
                && Self.solutions.contains(tokens[$0].text.lowercased()) }
            let shaped = read.contains(where: \.isLowercase), spoken = chemical() || dissolved
            if shaped || spoken, let found = reading(formula.word, over: formula.range), found.headword == formula.word {
                if let asRead, asRead.headword == read, !spoken { return first(asRead, then: found) }
                return first(found, then: asRead)
            }
        }
        // (A formula with an l, read as it is written, which a dictionary has: nothing to do — "KCl" is not "KCI".)
        if let asRead, asRead.headword == read, read.contains("l"), (Self.symbols(ofFormula: read)?.count ?? 0) > 1 { return asRead }

        /// Whether the sentence says that the word here is the element of this symbol (Al, Cl, Tl, Fl) — or, for Al, a man
        /// of that name —, and not a word in capitals: among words of chemistry or beside another symbol ("Al is the
        /// chemical symbol for aluminium", "Al and Fe are two metals"), by signs of a piece of the metal being worked on.
        func speaksOfTheElement(_ symbol: String) -> Bool {
            let sentence = Sentence.range(in: text, offset: offset)
            let inSentence = tokens.indices.filter { NSIntersectionRange(tokens[$0].range, sentence).length > 0 }
            let around = inSentence.filter { $0 != k }.map { bare(tokens[$0].text) }
            let pairs = zip(inSentence, inSentence.dropFirst()).map { tokens[$0].text.lowercased() + " " + tokens[$1].text.lowercased() }
            let word = { (i: Int) in tokens.indices.contains(i) && inSentence.contains(i) ? tokens[i].text.lowercased() : "" }
            let determiners: Set<String> = ["the", "a", "an", "this", "that", "its", "our", "their", "your"]
            var tool = Self.useVerbs.contains(word(k - 1)) && word(k + 1) == "to" && !["", "the", "a", "an", "this", "that", "its"].contains(word(k + 2))
                // (A program's kind of thing after it: "AI models predict the density of metals" — what is said of metals is
                // what the models do. E10)
                || (Self.programs.contains(word(k + 1)) && !Self.metalPieces.contains(word(k + 1)))
            if symbol == "Al" {
                // (Set to a task — "We trained an AI to recognise metal defects" —, and a thing by itself, one of its kind:
                // "an AI to…", "an AI that…". G09)
                tool = tool || (word(k + 1) == "to" && (Self.tasked.contains(word(k - 1))
                                                       || (determiners.contains(word(k - 1)) && Self.tasked.contains(word(k - 2)))))
                    || (word(k - 1) == "an" && Self.afterAThing.contains(word(k + 1)))
            }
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
            // (How much of a thing is of it: "The sample contains 3% Al" — G09.)
            let share = (text as NSString).substring(to: span.range.location).trimmingCharacters(in: .whitespaces).hasSuffix("%")
            let piece = Self.pieces.contains(word(k - 2)) && word(k - 1) == "of" || Self.pieces.contains(word(k + 1))
            // (The shape it is in, and the one it is cut into: "The Al sheet was cut into strips" — G09.)
            let cut = Self.shapes.contains(word(k + 1)) && inSentence.contains { $0 != k + 1 && $0 != k && Self.shapes.contains(word($0)) }
            let signs = (piece ? 1 : 0) + (cut ? 1 : 0)
                + (around.contains { Self.laboratory.contains($0.lowercased()) } ? 1 : 0) + (material ? 1 : 0)
                + (around.contains(where: Self.units.contains) || weighed || share ? 1 : 0)
                // (The state it is in: "Pure Al was added to the crucible" — G09.)
                + (Self.states.contains(word(k - 1)) ? 1 : 0)
            // (What a thing is made of, a weight of it, a piece of the metal by its own name: the metal.)
            let made = (["of", "from"].contains(word(k - 1)) && ["made", "consists", "consisting", "composed"].contains(word(k - 2)))
                || (word(k - 1) == "of" && Self.measuredOf.contains(word(k - 2)))
                // ("We measured the mass of the Al cube": what is measured of a thing of it — G09.)
                || (["the", "an", "this", "that", "each"].contains(word(k - 1)) && word(k - 2) == "of" && Self.measuredOf.contains(word(k - 3))
                    && !["", "to", "that", "which", "is", "was", "can", "will"].contains(word(k + 1)))
                || (word(k - 1) == "of" && k >= 2 && (Self.weights.contains(tokens[k - 2].text) || Self.units.contains(tokens[k - 2].text)))
                || Self.metalPieces.contains(word(k + 1))
            let man = symbol == "Al" && (Self.beforeAName.contains(word(k - 1)) || Self.personVerbs.contains(word(k + 1))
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
            // the word does, and that is a program's. (Made of it, a man named Al: the word itself.) For the other symbols,
            // words of chemistry at large too.
            let about = around.contains(where: { Self.chemistry.contains($0.lowercased()) || Self.symbols.contains($0) })
                || pairs.contains(where: Self.chemistryPairs.contains) || signs >= 2 || group
                || (symbol != "Al" && around.contains { Self.chemistryAtLarge.contains($0.lowercased()) })
            // What is done to a thing in a laboratory, said of the word itself: "Al was oxidized in air", "Al has been
            // deposited by sputtering" (H06: one sign alone, and AI) — not "AI was rolled out".
            let be: Set<String> = ["is", "was", "are", "were", "be", "been", "being"]
            func done(_ i: Int) -> Bool { word(i).hasSuffix("ed") && Self.laboratory.contains(word(i)) && word(i + 1) != "out" }
            let worked = (be.contains(word(k + 1)) && done(k + 2))
                || ((["has", "have", "had"].contains(word(k + 1)) || modals.contains(word(k + 1))) && be.contains(word(k + 2)) && done(k + 3))
            return !tool && ((about && !said) || made || man || worked)
        }

        // A symbol whose l was read as a capital I or a 1 ("CI", "C1" for "Cl", "A1" for "Al"), where the sentence speaks
        // of the element: the symbol, what was read a click away.
        if joined.isEmpty, let symbol = Self.symbolReading(of: read), Self.elementsWithL.contains(symbol), speaksOfTheElement(symbol),
           let found = reading(symbol, over: span.range) {
            return first(found, then: asRead)
        }

        guard let capitals = Self.capitalsReading(of: read) else { return asRead }
        if let r = asRead, r.headword == r.headword.lowercased(), r.headword.caseInsensitiveCompare(read) == .orderedSame { return asRead }
        // (A measure — "Add 5 Cl of water", read so of "5 cl" — is no word in capitals.)
        if joined.isEmpty, Self.measured(tokens, at: k, of: text) { return asRead }
        let inCapitals = reading(capitals, over: span.range).flatMap { $0.headword == capitals ? $0 : nil }
        if Self.elementsWithL.contains(read) {
            // Joined to another word, it is as it was read, as it always was ("Al-doped", "Al-Cu", "Al-rich", "Al-Qaeda") —
            // but for a word that is a program's ("Al-powered", "Al-generated": printed "AI-powered", and read so from
            // every picture), or one said of anything where nothing speaks of chemistry ("Al-based", "Al-related").
            if !joined.isEmpty, !(joined.contains(where: Self.programParts.contains)
                                  || (joined.contains(where: Self.looseParts.contains) && !chemical())) { return asRead }
            // An element's symbol where the sentence speaks of the element, a man named Al: what was read. (The word in
            // capitals the other reading, a click away — as the word read is, the other way round.)
            if joined.isEmpty, speaksOfTheElement(read) {
                guard let asRead else { return nil }
                return first(asRead, then: inCapitals)
            }
        }
        guard var found = inCapitals else { return asRead }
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
        // An element's symbol used as one: the element.
        if let element = element(at: k, of: tokens, in: text, dicts: dicts, skipCJK: skipCJK, hint: hint, forced: forced) { return element }
        if let cedilla = Self.withCedilla(tokens[k], in: text),
           (forced ?? language(around: offset, in: text, allowed: languages(of: dicts)) ?? hint) == "fr",
           var found = lookup(text: cedilla, offset: offset, in: dicts, skipCJK: skipCJK, hint: hint, language: forced) {
            found.query = tokens[k].text
            return found
        }
        return written(text: text, offset: offset, tokens: tokens, at: k, in: dicts, skipCJK: skipCJK, hint: hint, forced: forced)
            .map { Self.inItsCapitals($0, written: tokens[k].text) }
    }

    /// A French text with "ça" where it has "ca", as much of it is written ("Ca sent le chlore", "comme ca", "Ca y est") —
    /// one dictionary has "CA", chiffre d'affaires, under these letters, which they opened. Nil where they are no "ça": a
    /// capital inside its sentence ("Le Ca de la société"), or before a number or a colon ("ca 1900", "Ca : 80 mg/l").
    private static func withCedilla(_ token: TextSpan, in text: String) -> String? {
        guard token.text == "ca" || token.text == "Ca" else { return nil }
        let ns = text as NSString, after = ns.substring(from: NSMaxRange(token.range)).first { !" .\u{a0}".contains($0) }
        guard after?.isNumber != true, after != ":", after != "=",
              token.text == "ca" || FormTags.Around(text: text, range: token.range, language: "fr").before(1, clause: true).isEmpty else { return nil }
        return ns.replacingCharacters(in: token.range, with: token.text == "ca" ? "ça" : "Ça")
    }

    /// The element a symbol in a sentence stands for, where the sentence uses it as one (`usedAsSymbol`) and the
    /// dictionaries have something else under its letters — "Cl": cl, centilitre; "Na": n/a; "Mg": mg, milligram —: the
    /// element's entry, looked up by its name in the sentence's language, with what is found as written a click away.
    /// Nil for any other word; what is found as written, where that is the element already ("Fe": iron).
    private func element(at k: Int, of tokens: [TextSpan], in text: String, dicts: [MotDictionary], skipCJK: Bool,
                         hint: String?, forced: String?) -> LookupResult? {
        guard let names = Self.elementNames[tokens[k].text] else { return nil }
        let langs = languages(of: dicts)
        let key = forced.flatMap { l in langs.contains(l) && langs.filter({ Morphology.supported.contains($0) }).count > 1 ? l : nil }
        let language = key ?? self.language(around: tokens[k].range.location, in: text, allowed: langs)
        guard Self.usedAsSymbol(tokens, at: k, of: text, language: language) else { return nil }
        let asWritten = lookup(tokens: tokens, center: k, of: text, in: dicts, skipCJK: skipCJK, hint: hint, forced: forced)
        let all = language == "fr" ? names.fr + names.en : names.en + names.fr
        if let asWritten, all.contains(where: { $0.caseInsensitiveCompare(asWritten.headword) == .orderedSame }) { return asWritten }
        // An expression it is a word of is what it is there: "Santa Fe", "vitamin C", "Al foil".
        if let asWritten, asWritten.isPhrase { return nil }
        for name in all {
            guard var found = lookup(name, in: dicts, contextLanguage: language, hint: hint, language: forced),
                  found.headword.caseInsensitiveCompare(name) == .orderedSame else { continue }
            if let asWritten, !found.alternatives.contains(where: { $0.headword == asWritten.headword }) { found.alternatives.append(asWritten) }
            return found
        }
        return nil
    }

    /// The word at an offset of a text as it is written (`lookup(text:offset:in:)`).
    private func written(text: String, offset: Int, tokens: [TextSpan], at k: Int, in dicts: [MotDictionary], skipCJK: Bool,
                         hint: String?, forced: String?) -> LookupResult? {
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
            // (A symbol joined to a particle, to other symbols or to what is said of how much of an element a thing has — "a
            // Mg-ion battery", "the Na-K pump", "a Mg-rich alloy" — is one: not what is joined to any other word,
            // "Co-located".)
            if parts.indices.allSatisfy({ $0 == j || Self.particles.contains(parts[$0].text.lowercased()) || Self.elementNames[parts[$0].text] != nil
                                          || Self.saidOfAnElement.contains(parts[$0].text.lowercased()) }),
               let element = element(at: k + j, of: split, in: text, dicts: dicts, skipCJK: skipCJK, hint: hint, forced: forced) { return element }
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
            // "suis" that its sentence makes suivre's stands in no expression of être: "Je les suis de près" is not "être de".
            if contextLanguage == "fr", Phrases.bare(t.text).lowercased() == "suis",
               FrenchForms.suisOfSuivre(FormTags.Around(text: text, range: t.range, language: "fr")) {
                out.removeAll { $0.lowercased() == "être" }
            }
            // Nor the east or the summer: "dans l'est de la France", "l'été de 2003" were "être de" too.
            if contextLanguage == "fr", FrenchForms.isEastOrSummer(t.text, around: FormTags.Around(text: text, range: t.range, language: "fr")) {
                out.removeAll { $0.lowercased() == "être" }
            }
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
        /// English: whom or what the sentence names with the word ("Jack", "Paris").
        func nameClass(_ i: Int) -> NLTag? {
            guard tokens.indices.contains(i), tokens[i].text != "I", tokens[i].text.first?.isUppercase == true, let r = Range(tokens[i].range, in: text) else { return nil }
            return Morphology.nameClass(in: text, range: r, language: "en")
        }
        func personsName(_ i: Int) -> Bool { nameClass(i) == .personalName }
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
        /// A dictionary has an entry of these very words: "hooked on", "rooted in" — not one that leads to the verb's ("held
        /// in" is hold in's), nor to the adjective written with a hyphen ("built-in").
        var ownEntries: [String: Bool] = [:]
        func ownEntry(_ words: String) -> Bool {
            let key = Fold.punctuation(words).lowercased()
            if let known = ownEntries[key] { return known }
            let own = phraseDicts.contains { d in
                d.contains(key) && d.articles(for: key, accents: .exact).contains {
                    $0.anchor == nil && Fold.punctuation($0.headword).lowercased().trimmingCharacters(in: .whitespaces) == key
                }
            }
            ownEntries[key] = own
            return own
        }
        /// An entry of these very words that its dictionary heads as a phrase: Webster's "hooked on", "lost on".
        func isPhrase(_ words: String) -> Bool {
            let key = Fold.punctuation(words).lowercased()
            return phraseDicts.contains { d in
                d.contains(key) && d.articles(for: key, accents: .exact).contains {
                    $0.anchor == nil && Fold.punctuation($0.headword).lowercased() == key
                        && PartOfSpeech.marks(in: $0.html).first?.raw.trimmingCharacters(in: .whitespaces).lowercased() == "phrase"
                }
            }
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
                    // ("The rain set in the moment we left": as soon as — no "in the moment".)
                    if n == 3, joined(j + 2), ["moment", "minute", "second", "instant"].contains(Phrases.bare(tokens[j + 2].text).lowercased()),
                       ["i", "you", "he", "she", "it", "we", "they"].contains(Phrases.bare(tokens[j + 3].text).lowercased()) { continue }
                    if phraseDicts.contains(where: { $0.contains(own) }) { return true }
                }
            }
            // A passive's "in", "on", "at", "for" with a noun phrase says where or what for ("written in pencil", "left on
            // the bus", "sent for repairs", "shot at a studio") — not after the verbs whose expression it is ("was
            // mistaken for her sister", "was based on a true story"). After "through", "with"… the noun is mostly the
            // expression's own ("was pushed through Parliament"). (The words as written are what they are where a dictionary
            // has an entry of them: "hooked on" — not "held in", which leads to hold in.)
            if let kept = Phrases.keptAfterPassive[particle.lowercased()], lexicalClass(i) == .verb, EnglishForms.isPastParticiple(head),
               Fold.key(c.text) != Fold.key(asWritten) || !ownEntry(c.text), !lemmas(i).contains(where: { kept.contains($0.lowercased()) }) {
                let before = FormTags.Around(text: text, range: tokens[i].range, language: "en").before(4).filter { !EnglishForms.between.contains($0) }
                guard let auxiliary = before.first, EnglishForms.beForms.contains(auxiliary) || EnglishForms.getForms.contains(auxiliary) else { return false }
                guard let next = lexicalClass(j + 1), [.noun, .determiner, .adjective, .number, .personalName, .placeName, .organizationName].contains(next) else { return false }
                // ("The shirt was put on backward": which way.)
                if Phrases.bare(tokens[j + 1].text).lowercased() == "backward" { return false }
                var t = j + 1
                let which = Phrases.timeOpeners.contains(Phrases.bare(tokens[t].text).lowercased())
                while t < tokens.count, t <= j + 4 {
                    let w = Phrases.bare(tokens[t].text)
                    // ("The changes will be phased in this season", "next term": when, with no preposition.)
                    if Phrases.timeWords.contains(w) || (which && Phrases.seasons.contains(w)) { return false }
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
        /// sale" are books put somewhere — no "book on", to book a place (the review of a979dbf, E06) —, "the win over
        /// Denmark" a win — no win over, to persuade. Not a word the
        /// sentence uses as a verb ("We booked on the early train", "You can book on the website", "made her turn on the
        /// light"), nor one that is a noun with the particle ("a day off", "a set-up", "a mix-up", "an add-on"): only a
        /// particle that says where, and no such noun.
        func nounBeforeParticle(_ c: Phrases.Candidate) -> Bool {
            let i = c.span.lowerBound, j = c.span.upperBound
            let particle = Phrases.bare(tokens[j].text).lowercased()
            guard c.span.count == 2, c.length == 2, i > 0, joined(i - 1), ["on", "in", "onto", "into", "upon", "under", "at", "over"].contains(particle),
                  lexicalClass(i) == .noun, !doneByWhatAnAdjectiveNames(i) else { return false }
            let words = c.text.lowercased()
            if dicts.contains(where: { $0.contains(words.replacingOccurrences(of: " ", with: "-")) || $0.contains(words.replacingOccurrences(of: " ", with: "")) }) {
                return false
            }
            let before = Phrases.bare(tokens[i - 1].text).lowercased()
            // ("her" a thing's or the one a verb makes do it: "made her turn on the light".)
            if before == "her", i > 1, Phrases.bareInfinitiveVerbs.contains(Phrases.bare(tokens[i - 2].text).lowercased()) { return false }
            if Phrases.determiners.contains(before) || Phrases.quantifiers.contains(before) { return true }
            // ("The chance to noisily slobber over the cakes": how one does it.)
            if before.hasSuffix("ly"), i > 1, joined(i - 2), Phrases.bare(tokens[i - 2].text).lowercased() == "to" { return false }
            guard let b = lexicalClass(i - 1) else { return false }
            if [.determiner, .number, .adjective].contains(b) { return true }
            // (A verb's thing — not after one that goes with another verb: "will", "can", "to", "let".)
            return b == .verb && !EnglishForms.auxiliaries.contains(before) && !EnglishForms.beForms.contains(before)
                && !EnglishForms.haveForms.contains(before) && !Phrases.bareInfinitiveVerbs.contains(before)
                && !["do", "does", "did", "to", "please", "let", "lets", "help", "helps", "helped"].contains(before)
        }
        /// English, a name some dictionary writes as one ("check-in", "login", "knock-on"), its words apart between an article and the
        /// thing whose kind it says: "the check in desk", "the log in page", "a knock on effect", "a drive in movie". One thing
        /// without an article is no preposition's; what goes without one — "the trade in ivory", "a cut in spending", "a drop in
        /// prices", "a stay in hospital" — follows words that are things of their own, whose line says which things they are the
        /// kind of (`Phrases.kinds`): "the trade in value", "a drop in centre", "a stand in teacher".
        /// - Returns: false where the first word is a thing's name and the second its preposition ("a new take on history"); nil where the
        ///   words stand in no such place.
        func saysWhatKind(_ c: Phrases.Candidate, _ thing: ClosedRange<Int>) -> Bool? {
            let i = c.span.lowerBound, j = c.span.upperBound
            guard i > 0, joined(i - 1), thing.lowerBound == j + 1, lexicalClass(j + 1) == .noun, Phrases.joiner(after: i, in: tokens, of: ns) == " " else { return nil }
            func word(_ t: Int) -> String { Phrases.bare(tokens[t].text).lowercased() }
            let first = word(j + 1), last = word(thing.upperBound), particle = word(j), form = word(i)
            guard !Phrases.determiners.contains(first), !Phrases.quantifiers.contains(first) else { return nil }
            let words = c.text.lowercased(), asWritten = form + " " + particle, done = EnglishForms.isPastParticiple(form)
            // (As a name has it: no "goes on".)
            guard words == asWritten || done || Phrases.kinds[asWritten] != nil || dicts.contains(where: { $0.contains(form + "-" + particle) }) else { return nil }
            // (The article, with what else is said of it between: "the online check in desk", "a serious knock on effect" — a thing's name
            // before a participle has done it: "the others held in reserve".)
            var a = i - 1
            while a > 0, a > i - 4, joined(a - 1), case let k = lexicalClass(a), k == .adjective || k == .adverb || (k == .noun && !done),
                  !Phrases.determiners.contains(word(a)) { a -= 1 }
            // ("The hotel's check in desk"; "It's live in help", too — not "Let's stay on point".)
            // ("The hotel's check in counter", "There's check in staff" — "He's right on form".)
            let whose = ["'s", "’s"].contains { word(a).hasSuffix($0) }
                && !EnglishForms.subjects.union(["let", "that"]).contains(String(word(a).dropLast(2)))
            // (Nor "made her turn on lights".)
            guard Phrases.determiners.contains(word(a)) || whose,
                  !(["her", "it", "that", "this"].contains(word(a)) && a > 0 && joined(a - 1) && Phrases.bareInfinitiveVerbs.contains(word(a - 1))) else { return nil }
            // (Or a verb right after the article, as it is written: "the opt in form".)
            let verbAlone = a == i - 1 && lexicalClass(i) == .verb && words == asWritten && !done
            let noun = lexicalClass(i) == .noun
            guard verbAlone || dicts.contains(where: { d in [words, asWritten].contains { d.contains($0.replacingOccurrences(of: " ", with: "-")) || d.contains($0.replacingOccurrences(of: " ", with: "")) } }) else { return nil }
            if let kinds = Phrases.kinds[words] ?? Phrases.kinds[asWritten] {
                if kinds.contains(first) || kinds.contains(last) || (kinds.contains("someone") && (Phrases.namesSomeone(first) || Phrases.namesSomeone(last))) { return true }
                return noun ? false : nil
            }
            // ("The check in place", "the phone in question", "a call in advance"; nor when or where it was.)
            if Phrases.withoutArticle[particle]?.contains(first) == true || Phrases.takesTime(particle, first) || Phrases.whens.contains(first)
                || (particle == "in" && nameClass(j + 1) == .placeName) { return noun ? false : nil }
            return true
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
            // What the verb is done to, between it and the preposition: "took my dog for a walk in the park", "take him
            // for a walk" (the review of 002d542, G07).
            var done = false
            if !between.isEmpty, lexicalClass(v) != .verb {
                var t = v, passed = 0
                while t > 0, passed < 4, joined(t - 1), let k = lexicalClass(t), [.noun, .pronoun, .determiner, .adjective].contains(k) { t -= 1; passed += 1 }
                if passed > 0, lexicalClass(t) == .verb { v = t; done = true }
            }
            let written = Phrases.bare(tokens[v].text).lowercased()
            guard lexicalClass(v) == .verb, !EnglishForms.beForms.contains(written) else { return false }
            let verbs = [written] + lemmas(v).map { $0.lowercased() }
            // A thing taken, gone for, enjoyed, wanted: what it is ("enjoyed a walk in the park", "would like a piece of cake")
            // — not what one is ("was a piece of cake"), what a thing costs ("cost an arm and a leg"), nor what one has or
            // needs ("had a change of heart", "needs a shot in the arm").
            // (The verb with its own object takes it "for" the thing: "took my dog for a walk".)
            if done { return between == "for " && verbs.contains(where: Self.takingVerbs.contains) }
            if verbs.contains(where: { Self.takingVerbs.contains(between + $0) || Self.takingVerbs.contains($0 + (between.isEmpty ? "" : " " + between.trimmingCharacters(in: .whitespaces))) }) { return true }
            return verbs.contains { verb in phraseDicts.contains { $0.contains(verb + " " + between + article + " " + noun) } }
        }
        /// English, an idiom that names an outing in a place — the dictionaries have "a walk in the park", a thing done with
        /// ease —: the idiom where it is said of something — after a verb of being or seeming, "like", "than", "no": "This
        /// exam was a walk in the park", "felt like a walk in the park", "is no walk in the park" —; the outing everywhere
        /// else: "I had a walk in the park with our dog", "A walk in the park takes ten minutes", "during our walk in the
        /// park", "returned from a walk in the park" (the review of e2174df, H09: the verbs and prepositions an outing is
        /// said with have no list; what is said of a thing has few).
        func outingSomewhere(_ c: Phrases.Candidate) -> Bool {
            guard contextLanguage == "en" else { return false }
            var words = c.text.lowercased().split(separator: " ").map(String.init)
            if let f = words.first, ["a", "an", "the"].contains(f) { words.removeFirst() }
            guard words.count >= 3, Phrases.outings.contains(words[0]), Phrases.outingPlaces.contains(words[1]) else { return false }
            // (An outing has its article there: "run in the family", "walk down the aisle", "walk on eggshells" are what a verb does.)
            let plain = words.joined(separator: " ")
            guard ["a", "an", "the"].contains(where: { article in phraseDicts.contains { $0.contains(article + " " + plain) } }) else { return false }
            func word(_ t: Int) -> String {
                guard t >= 0, t < tokens.count else { return "" }
                var w = Fold.punctuation(tokens[t].text).lowercased()
                // ("isn't", "wasn't": the verb; "it's", "that's", "they're": what is.)
                if w.hasSuffix("n't") { w.removeLast(3) } else if w.hasSuffix("'s") || w.hasSuffix("'re") || w.hasSuffix("'m") { return "be" }
                return w
            }
            guard let n = c.span.first(where: { word($0) == words[0] || lemmas($0).contains { $0.lowercased() == words[0] } }) else { return false }
            var d = n
            if n > 0, joined(n - 1), Phrases.determiners.contains(word(n - 1)) || ["no", "any", "another"].contains(word(n - 1)) { d = n - 1 }
            // (Whose, which: an outing one had — "our walk in the park", "that walk in the park".)
            if d < n, !["a", "an", "no", "any", "another"].contains(word(d)) { return true }
            var s = d - 1, like = false, denied = d < n && word(d) == "no"
            let hedges: Set<String> = ["not", "never", "hardly", "exactly", "really", "just", "quite", "certainly", "definitely", "probably",
                                       "still", "always", "also", "only", "almost", "simply", "such", "more", "much", "like", "than", "as",
                                       "anything", "but", "going", "to"]
            while s >= 0, joined(s), hedges.contains(word(s)) {
                if ["like", "than", "as"].contains(word(s)) { like = true }
                if ["not", "never", "hardly"].contains(word(s)) { denied = true }
                s -= 1
            }
            // (Said by itself: "Not exactly a walk in the park.", "Like a walk in the park.")
            guard s >= 0, joined(s) else { return !(like || denied) }
            // ("I like a walk in the park", "We would like a walk" never come here: what one likes is a thing taken, above.)
            let before = word(s), subject = word(s - 1)
            if Phrases.linkingVerbs.contains(before) {
                // ("There was a walk in the park that day": one took place; "We felt like a walk in the park": one was wanted.)
                if subject == "there" { return true }
                if like, ["feel", "feels", "felt"].contains(before), ["i", "we", "you", "he", "she", "they"].contains(subject) { return true }
                return false
            }
            // (A likeness after any verb: "treated it like a walk in the park", "easier than a walk in the park".)
            if like { return false }
            // (Asked: "Was it a walk in the park?", "Is the exam a walk in the park?")
            var q = s, passed = 0
            while q > 0, passed < 4, joined(q - 1), case let k = lexicalClass(q), k == .noun || k == .pronoun || k == .determiner || k == .adjective { q -= 1; passed += 1 }
            if passed > 0, Phrases.linkingVerbs.contains(word(q)), q == 0 || !joined(q - 1) { return false }
            // (What something is made, found or called: "makes life a walk in the park", "found the exam a walk in the park" — not
            // "gave the dog a walk in the park".)
            return !(passed > 0 && Phrases.makingSuch.contains(word(q)))
        }
        /// An idiom that names a thing — the dictionaries have it with its article: "a walk in the park" —, its first word
        /// said as a verb: "I like to walk in the park", "I walk in the park every morning", "People walk in the park". No
        /// thing is named there: the verb is itself, and the words after it theirs. Named, it has its determiner — "It was
        /// no walk in the park", "another walk in the park" — or stands alone (the review of 002d542, G07).
        func verbOfItsOwn(_ c: Phrases.Candidate) -> Bool {
            let i = c.span.lowerBound
            guard contextLanguage == "en", c.span.upperBound - i >= 2, i > 0, joined(i - 1) else { return false }
            let articles = ["a", "an", "the"]
            guard !articles.contains(Phrases.bare(tokens[i].text).lowercased()),
                  articles.contains(where: { article in phraseDicts.contains { $0.contains(article + " " + c.text) } }) else { return false }
            let before = Phrases.bare(tokens[i - 1].text).lowercased()
            if Self.namers.contains(before) || before.hasSuffix("'s") || before.hasSuffix("’s") || lexicalClass(i - 1) == .adjective { return false }
            return Self.verbLeads.contains(before) || lexicalClass(i) == .verb
        }
        /// English, a verb, its particle and a preposition after them — "went off on" —, the verb and its particle an
        /// expression by themselves and the preposition beginning a phrase of when or where: "The alarm went off on Monday",
        /// "on my birthday", "on the third floor", "on its own", "on holiday" are go off — no "go off on", to turn on someone
        /// in anger, which "He went off on me", "She went off on her colleague" are (the review of 002d542, G04).
        func adjunctFollows(_ c: Phrases.Candidate) -> Bool {
            let i = c.span.lowerBound, j = c.span.upperBound
            guard contextLanguage == "en", c.length == 3, j == i + 2, joined(j) else { return false }
            let preposition = Phrases.bare(tokens[j].text).lowercased(), particle = Phrases.bare(tokens[j - 1].text).lowercased()
            guard Phrases.timePrepositions.contains(preposition), Phrases.separable.contains(particle) else { return false }
            let words = c.text.split(separator: " ")
            guard words.count == 3, phraseDicts.contains(where: { $0.contains(words[0] + " " + words[1]) }) else { return false }
            func goesOn(_ t: Int) -> Bool { joined(t) && Phrases.joiner(after: t, in: tokens, of: ns) == " " }
            /// A noun after the word at `t` that is no word of when: the word is not what the phrase names ("summer travel").
            func named(after t: Int) -> Bool {
                goesOn(t) && lexicalClass(t + 1) == .noun && !Phrases.whens.contains(Phrases.bare(tokens[t + 1].text).lowercased())
            }
            // An expression of turning on someone, whose verb and particle are what a thing does by itself (`Phrases.turnedOn`):
            // done to someone where the sentence names someone after it — "on me", "on his boss", "on her new colleague",
            // "on his own brother" —; what a thing does — "The alarm", "My phone alarm", "it" — is done somewhere or at
            // some time, whatever follows: "on my phone", "on the fridge", "on arrival", "on New Year’s Eve" (the review of
            // e2174df, H07: no list of places has them all). Else, as below.
            if Phrases.turnedOn.contains(c.text.lowercased()) {
                /// Someone, said after the preposition by a word that stands for one: "on me", "on her", "on everyone".
                func someoneMeant() -> Bool {
                    let t = j + 1
                    guard t < tokens.count else { return false }
                    let first = Phrases.bare(tokens[t].text).lowercased()
                    if Phrases.persons.contains(first), !["it", "itself", "something", "everything"].contains(first) { return true }
                    return first == "her" && !(goesOn(t) && [.noun, .adjective].contains(lexicalClass(t + 1)))
                }
                /// Someone, named by what they are, with whose or which: "on his boss", "on her new colleague", "on the referee".
                func someoneNamed() -> Bool {
                    var t = j + 1
                    guard t < tokens.count else { return false }
                    var passed = 0, whose = false
                    while passed < 4, goesOn(t), case let w = Phrases.bare(tokens[t].text).lowercased(),
                          Phrases.determiners.contains(w) || Phrases.quantifiers.contains(w) || w == "own" || w == "whole"
                            || lexicalClass(t) == .adjective {
                        if Phrases.possessives.contains(w) { whose = true }
                        t += 1; passed += 1
                    }
                    let name = Phrases.bare(tokens[t].text).lowercased()
                    // (Not what a thing of someone's is — "on the coach station" —, nor where one is: "on the coach" is a bus,
                    // "on his coach" who trains him.)
                    return (Phrases.namesSomeone(name) || personsName(t)) && !named(after: t) && (whose || !Phrases.placesOn.contains(name))
                }
                /// What does it, where the sentence says a thing: the word before the verb — past "has", "will", "suddenly" —
                /// a thing's name in small letters that names no one, or "it", "this", "that", "which".
                /// (`named`: by a noun, not only by a word that stands for one.)
                func aThingDoesIt(named: Bool) -> Bool {
                    var s = i - 1, passed = 0
                    while s >= 0, passed < 3, joined(s), case let w = Phrases.bare(tokens[s].text).lowercased(),
                          EnglishForms.auxiliaries.contains(w) || EnglishForms.haveForms.contains(w) || EnglishForms.beForms.contains(w)
                            || w == "not" || w == "n't" || lexicalClass(s) == .adverb { s -= 1; passed += 1 }
                    guard s >= 0, joined(s) else { return false }
                    let raw = Fold.punctuation(tokens[s].text), w = raw.lowercased()
                    if ["it", "this", "that", "which"].contains(w) { return true }
                    // (A capital is a name's, but where every sentence has one: "Rain came down on the town", "Trump went off on the reporter".)
                    let first = s == 0 || !joined(s - 1)
                    guard named, lexicalClass(s) == .noun, !Phrases.namesSomeone(w), !Phrases.persons.contains(w), !Phrases.bodies.contains(w), !personsName(s) else { return false }
                    // ("Beijing will come down on the banks": no dictionary writes it small.)
                    guard raw == w || (first && phraseDicts.contains { $0.spells(w) }) else { return false }
                    return Phrases.goesByItself.contains(w) || !someoneNamed()
                }
                // (What stands for a thing, then for someone: "It went off on me" is no anger, "The boss went off on me" is.
                // Then the names: a thing's before the verb, which does it wherever — "on board the ship", "on the
                // server" —, and someone's after the preposition.)
                if aThingDoesIt(named: false) { return true }
                if someoneMeant() { return false }
                if aThingDoesIt(named: true) { return true }
                if someoneNamed() { return false }
            }
            // What the dictionaries have as said with the preposition — "on holiday", "on purpose", "on the spot" — where
            // no thing's name goes on after it ("on the whole" is not "on the whole thing").
            for n in [2, 3, 4] where j + n - 1 < tokens.count {
                guard (j..<(j + n - 1)).allSatisfy(goesOn) else { break }
                let own = (j..<(j + n)).map { Fold.punctuation(tokens[$0].text) }.joined(separator: " ")
                if phraseDicts.contains(where: { $0.contains(own) }), !named(after: j + n - 1),
                   !(goesOn(j + n - 1) && lexicalClass(j + n) == .adjective) { return true }
            }
            var t = j + 1, possessive = false, counted = false
            while t < tokens.count, t <= j + 4 {
                let raw = tokens[t].text, w = Phrases.bare(raw).lowercased()
                if raw.first?.isNumber == true {
                    // ("at 6", "on the 5th", "on 5 May" — "on 5 items" is five things.)
                    guard goesOn(t) else { return true }
                    counted = true
                    t += 1
                    continue
                }
                if Phrases.whens.contains(w) || (counted && raw == "May") {
                    // ("on Sunday morning", "on Christmas Day" — and "on the second floor", "on summer travel", whose word of
                    // when says which floor, what travel.)
                    guard named(after: t) else { return true }
                    t += 1
                    continue
                }
                // ("on his own", "on his own terms" — not "on his own brother", "on her own little sister", which say whom.)
                if w == "own" {
                    var n = t + 1
                    if goesOn(t), n < tokens.count, lexicalClass(n) == .adjective, goesOn(n) { n += 1 }
                    guard goesOn(t), n < tokens.count, Phrases.namesSomeone(Phrases.bare(tokens[n].text).lowercased()) else { return possessive }
                    return false
                }
                if Phrases.persons.contains(w) { return false }
                if w == "her", !(goesOn(t) && [.noun, .adjective].contains(lexicalClass(t + 1))) { return false }
                if Phrases.determiners.contains(w) || Phrases.quantifiers.contains(w) || [.determiner, .adjective, .number].contains(lexicalClass(t)) {
                    if Phrases.possessives.contains(w) { possessive = true }
                    guard goesOn(t) else { return false }
                    t += 1
                    continue
                }
                // ("on the bus" — not "on the bus driver".)
                return preposition == "on" && Phrases.placesOn.contains(w) && (w == "way" || !named(after: t))
            }
            return false
        }
        /// English, a verb and a preposition after it that the dictionaries have as an expression, where the preposition
        /// begins an amount: "The price dropped by half", "by 10 %", "by five degrees" say by how much — no "drop by", a
        /// visit —; "The heart beats about seventy times a minute", "walked about five miles", "took about four hours"
        /// about how many — no "beat about" —; "The sun set at eight", "at 8 pm" when — no "set at" (the review of e2174df, H07). Things that are
        /// counted, and how often, leave the expression its own: "dropped by two shops", "dropped by three times", "turned
        /// around three times", "looked at five houses".
        func amountFollows(_ c: Phrases.Candidate) -> Bool {
            let i = c.span.lowerBound, j = c.span.upperBound
            guard contextLanguage == "en", c.length == 2, j == i + 1, j + 1 < tokens.count else { return false }
            let preposition = Phrases.bare(tokens[j].text).lowercased()
            let verbs = [Phrases.bare(tokens[i].text).lowercased()] + lemmas(i).map { $0.lowercased() }
            // ("They have over ten shops", "It took over an hour": more than. "They took over ten shops" is taking over.)
            let more = preposition == "over" && verbs.contains(where: Phrases.overAnAmount.contains)
            guard ["by", "about", "around", "at"].contains(preposition) || more
                    || (preposition == "over" && verbs.contains(where: Phrases.lastingVerbs.contains)) else { return false }
            // (A sum of money is written with its sign, before the number or as the word's first letter.)
            let signs = "$€£¥"
            let gap: String = {
                let a = tokens[j].range, b = tokens[j + 1].range
                return b.location >= a.location + a.length ? ns.substring(with: NSRange(location: a.location + a.length, length: b.location - a.location - a.length)) : ""
            }()
            guard Phrases.joiner(after: j, in: tokens, of: ns) == " " || (gap.count == 2 && gap.hasPrefix(" ") && signs.contains(gap.last!)) else { return false }
            func goesOn(_ t: Int) -> Bool { joined(t) && Phrases.joiner(after: t, in: tokens, of: ns) == " " }
            func word(_ t: Int) -> String { t < tokens.count ? Phrases.bare(tokens[t].text).lowercased() : "" }
            var t = j + 1
            // (What says the number is not exact, or how it compares: "by about a third", "by almost half", "by more than 10 %".)
            let roughly: Set<String> = ["about", "around", "almost", "nearly", "roughly", "approximately", "exactly", "just", "only",
                                        "over", "under", "more", "less", "than", "up", "to", "as", "much", "least", "most"]
            while t <= j + 3, roughly.contains(word(t)), goesOn(t) { t += 1 }
            guard t < tokens.count else { return false }
            // (Asked to, or not: "Drop by around five".)
            if preposition == "by", verbs[0] == "drop", i == 0 || !joined(i - 1) || ["to", "please", "just", "always", "can", "could", "will", "i'll"].contains(word(i - 1)),
               ["around", "about", "at"].contains(word(j + 1)) { return false }
            // (How much, with no number: "by a lot", "by a factor of two".)
            if preposition == "by", word(t) == "a", goesOn(t), ["lot", "little", "bit", "factor", "fraction", "margin"].contains(word(t + 1)) { return true }
            if ["a", "an", "the"].contains(word(t)), goesOn(t),
               Phrases.fractions.contains(word(t + 1)) || Phrases.numberWords.contains(word(t + 1)) { t += 1 }
            // (How long, after a verb that says it: "It takes about an hour", "slept around half a day", "lasted about four
            // hours" — "hung around for hours", "hung around three hours" are hanging around.)
            let lasts = ["about", "around", "over"].contains(preposition) && verbs.contains(where: Phrases.lastingVerbs.contains)
            if lasts {
                let one = word(t) == "half" && goesOn(t) ? t + 1 : t
                if ["a", "an"].contains(word(one)), goesOn(one), Phrases.timeUnits.contains(word(one + 1)) { return true }
            }
            func figures(_ t: Int) -> String { String(tokens[t].text.drop { signs.contains($0) }) }
            func isNumber(_ t: Int) -> Bool {
                guard t < tokens.count else { return false }
                return figures(t).first?.isNumber == true || Phrases.numberWords.contains(word(t))
            }
            let start = tokens[t].range.location
            let money = tokens[t].text.first.map(signs.contains) == true
                || (start > 0 && signs.unicodeScalars.contains { $0.value == UInt32(ns.character(at: start - 1)) })
            let first = t
            var fraction = Phrases.fractions.contains(word(t))
            guard fraction || isNumber(t) else { return false }
            /// The last of a number's figures, its own point or comma among them: "12.5", "1,500".
            func figuresEnd(_ t: Int) -> Int {
                var t = t
                while t + 1 < tokens.count, tokens[t + 1].text.first?.isNumber == true, case let from = NSMaxRange(tokens[t].range),
                      tokens[t + 1].range.location == from + 1, ".,".contains(ns.substring(with: NSRange(location: from, length: 1))) { t += 1 }
                return t
            }
            t = figuresEnd(t)
            let one = t
            // (A number of several words: "one hundred", "one half", "3 million", "two and a half".)
            while goesOn(t) {
                if isNumber(t + 1) || Phrases.fractions.contains(word(t + 1)) { t += 1 }
                else if word(t + 1) == "and", goesOn(t + 1), word(t + 2) == "a", goesOn(t + 2), Phrases.fractions.contains(word(t + 3)) { t += 3 }
                else if word(t + 1) == "and", goesOn(t + 1), isNumber(t + 2) { t += 2 }
                else { break }
                if Phrases.fractions.contains(word(t)) { fraction = true }
            }
            let raw = figures(first), w = word(first)
            let end = tokens[t].range.location + tokens[t].range.length
            let next = goesOn(t) ? word(t + 1) : ""
            let percent = tokens[t].text.hasSuffix("%") || ["percent", "per"].contains(next)
                || (end < ns.length && ns.substring(with: NSRange(location: end, length: Swift.min(2, ns.length - end))).trimmingCharacters(in: .whitespaces).hasPrefix("%"))
            // (Nothing of the sentence after it: "dropped by 20.", "set at eight.")
            let last = !joined(t)
            switch preposition {
            case "by":
                // (Not how often, nor things counted: "dropped by three times", "dropped by two shops". A number that ends its
                // clause, or with its sign after it — "by 20.", "by 10% in May" — is how much.)
                return fraction || money || Phrases.measures.contains(next) || last
            case "about", "around":
                // (A size, or how often in a time: "about five miles", "about seventy times a minute".)
                return percent || money || Phrases.measures.contains(next) || (lasts && Phrases.timeUnits.contains(next))
                    || (Phrases.timeUnits.contains(next) && goesOn(t + 1) && ["per", "a", "an", "each", "every"].contains(word(t + 2)))
            case "over":
                return more || (lasts && Phrases.timeUnits.contains(next))
            default:
                // (An hour: "at eight", "at 8 pm", "at 8:30" — not a year, nor things counted, nor a rate: "running at 3%".)
                guard one == t, !percent else { return false }
                let hour = Phrases.numberWords.contains(w) ? ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve"].contains(w)
                    : raw.contains(":") || (Int(raw).map { (1...24).contains($0) } ?? false)
                return hour && (last || ["am", "pm", "a.m", "p.m", "o'clock", "o’clock", "sharp"].contains(next))
            }
        }
        /// English, a verb and the particle after it, a thing's name right after them, where the particle is the thing's
        /// preposition: "The kids stayed in the car", "She fell off the ladder", "The sun sets in the west" are staying, in
        /// the car — no "stay in", not to go out. The dictionaries tell: an expression they write with no object ("stay in",
        /// "cut in (on sb/sth)", an "intransitive verb") has none there, and one they write with an object ("check sth↔in",
        /// "go off sb/sth") may have it: "She called off the game", "He got off the train". Some take an object of few kinds
        /// only (`Phrases.takes`), few take one after "in" (`Phrases.takesAfterIn`), some verbs go up, down, over and across
        /// a place, and a passive's "by" says by whom.
        func prepositionOfTheThing(_ c: Phrases.Candidate) -> Bool {
            let i = c.span.lowerBound, j = c.span.upperBound
            let written = c.text.lowercased().split(separator: " ").map(String.init)
            guard contextLanguage == "en", written.count == 2, j == i + 1 else { return false }
            // (Someone's name: "The blow knocked Jack off balance", "They picked Mark up at six".)
            if i > 0, joined(i - 1), Phrases.particles.contains(tokens[j].text), personsName(i) { return true }
            // (Born is an entry's own word, or the verb: "born of", "born on a Monday" — no bear on, to have to do with.)
            if written[0] == "born", !ownEntry(c.text) { return true }
            let particle = Phrases.bare(tokens[j].text).lowercased(), head = Phrases.bare(tokens[i].text).lowercased()
            let bases = lemmas(i).map { $0.lowercased() }
            let forms = bases.contains(written[0]) || bases.isEmpty ? [written[0]] : Array(bases.prefix(2)) + [written[0]]
            if forms.contains(where: { Phrases.apart.contains($0 + " " + particle) }), joined(j) { return true }
            if forms.contains(where: { Phrases.wherever.contains($0 + " " + particle) }) { return false }
            guard let thing = c.thing else { return false }
            if let kind = saysWhatKind(c, thing) { return !kind }
            func word(_ t: Int) -> String { Phrases.bare(tokens[t].text).lowercased() }
            /// The word that says what the thing is, its name's last: "the court documents" are no court. After a word of how much, the
            /// thing's own: "a cup of sugar", "a pair of shoes".
            let named: Int = {
                let t = thing.upperBound
                // ("Lay on the floor groaning", "on the mat sleeping": what one does there, a noun to the tagger.)
                if t > thing.lowerBound, EnglishForms.isDoing(word(t)), !Phrases.somewhere.contains(word(t)), Phrases.somewhere.contains(word(t - 1)) { return t - 1 }
                guard Phrases.howMuch.contains(word(t)), t + 2 < tokens.count, joined(t), word(t + 1) == "of", joined(t + 1) else { return t }
                // ("Fell over a chunk of ice", "a pile of sand": over the thing it makes — "slipped on a piece of ice", there.)
                if particle == "over", Phrases.lumps.contains(word(t)) { return t }
                var u = t + 2, found: Int?
                while u < tokens.count, u <= t + 6, joined(u - 1) {
                    if lexicalClass(u) == .noun { found = u }
                    else if found != nil || !(Phrases.determiners.contains(word(u)) || [.determiner, .adjective, .number].contains(lexicalClass(u) ?? .otherWord)) { break }
                    u += 1
                }
                return found ?? t
            }()
            let what = word(named)
            /// The thing has one of these in its name: "the remaining egg whites".
            func isOne(of things: Set<String>) -> Bool { thing.contains { things.contains(word($0)) } || things.contains(what) }
            /// The thing is somewhere, one of these places: "the back door" is no back.
            func isPlace(_ places: Set<String>) -> Bool { places.contains(what) }
            /// The thing is a time, which the preposition takes with nothing between ("moved on Monday", "called in June", "moved in
            /// 1990") or whole: "Prices changed over the last few years", "called in the evening", "in the early 1970s" — not
            /// "took on Saturday staff", "resulted in the coldest winter", "put in the hours", "went through a period of
            /// doubt", nor the parts of a date, "fill in the day and month".
            func isTime() -> Bool {
                // ("Put in time and effort", "filled in time until the train came", "put in hours of work": what is put, or filled —
                // "It was put in time for the show".)
                if particle == "in", thing.count == 1, what == "time" || Phrases.spans.contains(what) { return !["put", "fill"].contains(where: forms.contains) || passive() }
                if ["in", "on", "at"].contains(particle), Phrases.takesTime(particle, word(thing.lowerBound)),
                   thing.count == 1 || Phrases.whens.contains(what) || Phrases.periods.contains(what) || Phrases.timeWords.contains(what) || Phrases.timeUnits.contains(what) { return true }
                if particle == "in", let year = Int(tokens[thing.lowerBound].text), (1000...2100).contains(year) { return true }
                let last = word(thing.upperBound)
                guard Phrases.periods.contains(last) || (last.first?.isNumber == true && last.hasSuffix("0s")) else { return false }
                if particle == "over" { return !forms.contains("preside") }
                if thing.count == 2, ["day", "week", "month", "year"].contains(last), joined(thing.upperBound), ["and", "or"].contains(word(thing.upperBound + 1)) { return false }
                return particle == "in" && ["the", "this", "that", "these", "those"].contains(word(thing.lowerBound))
                    && thing.dropFirst().dropLast().allSatisfy { Phrases.whichPeriod.contains(word($0)) || Phrases.numberWords.contains(word($0)) || lexicalClass($0) == .number }
            }
            /// Said of what something was done to: "was stopped by the police", "got caught by the rain".
            func passive() -> Bool {
                guard EnglishForms.isPastParticiple(head) else { return false }
                let before = FormTags.Around(text: text, range: tokens[i].range, language: "en").before(5)
                    .filter { !EnglishForms.between.contains($0) && !($0.count > 3 && $0.hasSuffix("ly")) }
                guard let auxiliary = before.first else { return false }
                return EnglishForms.beForms.contains(auxiliary) || EnglishForms.getForms.contains(auxiliary)
            }
            if particle == "by" {
                if passive() { return true }
                if thing.count == 1, Phrases.transport.contains(word(thing.lowerBound)) { return true }
                // ("He called by the house": went there — "the meeting called by the school" is whose.)
                if forms.contains("call"), isPlace(Phrases.somewhere), i > 0, joined(i - 1),
                   head != "called" || EnglishForms.subjects.contains(word(i - 1)) || personsName(i - 1) { return false }
            }
            /// The word before the verb, and what comes after the thing, up to four words.
            let before = i > 0 && joined(i - 1) ? word(i - 1) : ""
            let tail = ((thing.upperBound + 1)..<Swift.max(thing.upperBound + 1, Swift.min(tokens.count, thing.upperBound + 5))).prefix { joined($0 - 1) }.map(word)
            /// The word is a thing there, by what comes before it: "a drop in prices", "the oil trade in the region" — "Most phones pack
            /// in…", "Then pile in the meat", "to cash in", whatever the tagger has.
            func isThing() -> Bool {
                guard lexicalClass(i) == .noun, !before.isEmpty, before != "to", !EnglishForms.subjects.contains(before), !EnglishForms.auxiliaries.contains(before),
                      lexicalClass(i - 1) != .adverb else { return false }
                // ("The trip packs in a variety of sights": what the one before it does.)
                if !bases.contains(head), EnglishForms.thirdPerson(FormTags.Around(text: text, range: tokens[i].range, language: "en")).isVerb { return false }
                let several = (EnglishForms.isSeveral(before) && !["sales", "arms", "goods", "sports", "savings", "shares", "bonds", "securities"].contains(before))
                    || (i > 1 && joined(i - 2) && word(i - 2) == "and")
                return !(several && (bases.isEmpty || bases.contains(head)))
            }
            // ("Light on facts", "very light on detail": an adjective.)
            let light = head == "light" && (lexicalClass(i) == .adjective || Phrases.linkingVerbs.contains(before) || ["very", "too", "so", "quite", "a"].contains(before))
            if !light, let key = forms.lazy.map({ $0 + " " + particle }).first(where: { Phrases.takes[$0] != nil }), let takes = Phrases.takes[key] {
                let last = word(thing.upperBound)
                // (By who or what does it: "We happened on a little village" — "It happened on the road" —, "A lot rides on the next few
                // days", "Her eye lit on a hole"; and "They wait on her hand and foot".)
                if key == "happen on", ["i", "we", "you", "he", "she", "they", "who"].contains(before) || Phrases.namesSomeone(before) || (i > 0 && personsName(i - 1)) { return false }
                // ("It all hangs on the vote" — "They all waited on the pier".)
                if ["ride on", "hang on", "wait on"].contains(key), ["lot", "much", "everything", "nothing", "plenty"].contains(before)
                    || (before == "all" && i > 1 && word(i - 2) == "it") { return false }
                if key == "light on", ["eye", "eyes", "gaze", "glance"].contains(before) { return false }
                /// Who or what does it, before "suddenly", "had", "will"; -1 where nothing is said before the verb.
                let doer: Int = {
                    var w = i - 1
                    while w > 0, joined(w), lexicalClass(w) == .adverb || EnglishForms.auxiliaries.contains(word(w)) || EnglishForms.haveForms.contains(word(w)) { w -= 1 }
                    return w
                }()
                let bySomeone = doer >= 0 && (["i", "we", "you", "he", "she", "they", "who"].contains(word(doer)) || Phrases.namesSomeone(word(doer)) || personsName(doer))
                // ("We suddenly came on an old church in the woods": found it — "They came on the bus", "Come on the tour".)
                if key == "come on", bySomeone, thing.count > 1, Phrases.determiners.contains(word(thing.lowerBound)), head == "came" || word(thing.lowerBound) != "the",
                   !Phrases.comingOn.contains(what), !Phrases.isOrdinal(what) { return false }
                // ("The key broke in the lock", "Something broke in the engine": what broke there — "They broke in the door".)
                if key == "break in", !bySomeone, doer >= 0, lexicalClass(doer) == .noun || ["it", "something", "nothing", "which", "that"].contains(word(doer)), isPlace(Phrases.brokenIn) { return true }
                if key == "wait on", tail.contains("hand") || what == "hand", tail.contains("foot") { return false }
                // ("Slipped on her headphones": what is one's own is worn.)
                if key == "slip on", Phrases.possessives.contains(word(thing.lowerBound)), !isPlace(Phrases.somewhere), !Phrases.notWorn.contains(what) { return false }
                func someone() -> Bool {
                    (Phrases.persons.contains(last) && last != "it") || (last == "her" && thing.count == 1) || Phrases.namesSomeone(last) || personsName(thing.upperBound) || personsName(thing.lowerBound)
                }
                // (What one sits on for months is no chair: "He sat on it for months".)
                if key == "sit on", !isPlace(Phrases.somewhere), joined(thing.upperBound), word(thing.upperBound + 1) == "for",
                   (2...4).contains(where: { thing.upperBound + $0 < tokens.count && ["days", "weeks", "months", "years", "ages", "decades"].contains(word(thing.upperBound + $0)) }) { return false }
                // ("Paid in four hundred pounds", "a hundred euros": so much of it — "paid in dollars", how.)
                if particle == "in", !passive(),
                   let money = thing.first(where: { t in !["a", "some"].contains(word(t)) && !Phrases.quantifiers.contains(word(t)) && !Phrases.numberWords.contains(word(t)) && lexicalClass(t) != .number }),
                   money > thing.lowerBound, Phrases.currencies.contains(word(money)), money == thing.upperBound || Phrases.whens.contains(word(money + 1)) { return false }
                guard let but = Phrases.taking.but[key] else {
                    if isOne(of: takes) || (key == "work in" && thing.contains { ["extra", "more", "another", "quick"].contains(word($0)) }) { return false }
                    if takes.contains("midnight"), lexicalClass(thing.lowerBound) == .number { return false }
                    return !(takes.contains("someone") && someone())
                }
                // (The noun: "a drop in prices", "the trade in ivory".)
                if particle == "in", isThing() { return true }
                if isTime() { return true }
                let begins = word(thing.lowerBound)
                // ("Pack in a week of fun", "built in an extra week", "work in one more interview": how much of it, or more.)
                let more = !isPlace(Phrases.somewhere) && !isPlace(but) && thing.contains { ["extra", "additional", "more", "another", "spare", "free"].contains(word($0)) }
                let counted = ["a", "an"].contains(begins) || lexicalClass(thing.lowerBound) == .number
                if particle == "in", more || (counted && (Phrases.periods.contains(last) || Phrases.timeUnits.contains(last)) && tail.first == "of") { return false }
                // ("Packed in 50,000 fans": the number's own comma ends the thing's name.)
                let next = tokens[thing.upperBound].range.location + tokens[thing.upperBound].range.length
                let counts = next + 1 < ns.length && [",", "."].contains(ns.substring(with: NSRange(location: next, length: 1)))
                    && (ns.substring(with: NSRange(location: next + 1, length: 1)).first?.isNumber ?? false)
                let bare = !Phrases.determiners.contains(begins) && !Phrases.quantifiers.contains(begins) && !["all", "every", "everything", "extra", "more"].contains(begins)
                if bare, Phrases.takesTheNamed.contains(key) { return true }
                if isOne(of: takes) || (takes.contains("someone") && someone()) { return false }
                if bare, Phrases.takesTheNamedOrListed.contains(key) { return true }
                // (A house "built in the valley", said right after it: what was done to it.)
                if key == "build in", i > 0, joined(i - 1), lexicalClass(i - 1) == .noun, !Phrases.namesSomeone(word(i - 1)) { return true }
                if isPlace(Phrases.somewhere) || isPlace(but) || Phrases.placeAdverbs.contains(what) { return true }
                // ("Bought in Paris" — "We stand by Israel" is standing by it.)
                return particle == "in" ? nameClass(thing.upperBound) == .placeName || isPlace(Phrases.someway) || Phrases.whens.contains(what) || Phrases.periods.contains(what) || (tokens[thing.lowerBound].text.first?.isNumber == true && thing.count == 1 && !counts)
                    : Phrases.whens.contains(what)
            }
            // ("The enemy fell on the village at dawn".)
            if particle == "on", forms.contains("fall"), Phrases.attackers.contains(before), isPlace(Phrases.attacked) { return false }
            // ("Put in some water", "We put in a new bath": what is put there.)
            if let places = forms.lazy.compactMap({ Phrases.saidOfPlaces[$0 + " " + particle] }).first, isPlace(places) {
                // (… and "a box of chocolates", "a bag of ice".)
                return !(["put", "throw", "mix"].contains(where: forms.contains) && (["some", "more", "enough", "extra"].contains(word(thing.lowerBound))
                    || (["a", "an"].contains(word(thing.lowerBound)) && tail.first == "of") || thing.contains { word($0) == "new" }))
            }
            if isTime() { return !(particle == "in" && forms.contains(where: Phrases.ushering.contains)) }
            if forms.contains(where: { Phrases.takesAnyway.contains($0 + " " + particle) }), forms.contains("shear") || !isPlace(Phrases.somewhere.subtracting(["computer", "computers", "laptop", "phone", "website", "internet", "web"])) { return false }
            // ("Later on that day", "later on the same day", "later on tonight": of the word before it — "early on account of illness", "later on the landline" are not.)
            if Phrases.saidOfWhen.contains(head) {
                guard particle == "on" else { return false }
                // (Nor is a verb a thing, a noun to the tagger: "Stopping it early on means a great deal", "Starting early on helps", "The injury
                // early on cost them the match" — "early on grounds of ill health", "years later on terms agreed by both", "Early on Monday the
                // police came" are. Nor "on access", "on progress", though a French dictionary has "accès" and "progrès".)
                let first = word(thing.lowerBound), next = tail.first ?? ""
                if thing.count == 1, next != "of", !EnglishForms.isPastParticiple(next),
                   (first.hasSuffix("s") && !first.hasSuffix("ss") && lemmas(thing.lowerBound).contains { EnglishForms.isVerbToo($0) })
                    || ((Phrases.determiners.contains(next) || ["him", "them", "us", "me"].contains(next)) && EnglishForms.isVerbToo(first)) { return false }
                return !["this", "that", "today", "tonight"].contains(first) && !(first == "the" && thing.count > 1 && word(thing.lowerBound + 1) == "same")
            }
            let moving = forms.contains(where: Phrases.movingVerbs.contains), one = ["a", "an", "some", "several"].contains(word(thing.lowerBound))
            // ("Came across a small town", "stumbled across a hidden courtyard" are finding one; "came across the bridge" is crossing it.)
            // (Searched, or cleaned: "went through the house room by room", "going through my room looking for keys", "went over the floor
            // with a mop".)
            if ["through", "over"].contains(particle), forms.contains("go"),
               (tail.count > 2 && tail[1] == "by" && tail[2] == tail[0]) || tail.contains("looking") || tail.contains("searching") || tail.contains(where: Phrases.cleaners.contains) { return false }
            // (Nor "went over the room again", which is searched, "turned over the garden", which is dug, "came across the old road by chance".)
            if moving, ["over", "across"].contains(particle), isPlace(Phrases.crossed),
               !(particle == "over" && ((forms.contains("go") && what == "room") || (forms.contains("turn") && ["room", "garden", "field", "fields", "lawn"].contains(what)))),
               !(particle == "across" && forms.contains(where: { ["come", "stumble"].contains($0) })
                 && (one || (tail.contains("by") && tail.contains { ["chance", "accident", "luck", "coincidence"].contains($0) }))) { return true }
            if moving, ["up", "down"].contains(particle), isPlace(forms.contains("turn") ? Phrases.turnings : Phrases.waysUpAndDown) { return true }
            if moving, ["around", "round"].contains(particle), isPlace(Phrases.turnedAround) { return true }
            // (But "a murmur ran through the crowd", "The bill went through the House".)
            if moving, particle == "through", !forms.contains("pass"), isPlace(Phrases.passedThrough),
               !(forms.contains("run") && ["crowd", "crowds"].contains(what)), !(what == "house" && tokens[named].text.hasPrefix("House")) { return true }
            // ("High in fat", "low in calories", "high on drugs" — "high in the sky", "low in the water", "high on her list" say where.)
            // ("High in the kind of fat you need" is not.)
            if light || ["high", "low", "rich", "poor"].contains(head), ["in", "on"].contains(particle), Phrases.determiners.contains(word(thing.lowerBound)),
               !Phrases.namesSomeone(what), particle == "on" || isPlace(Phrases.somewhere) || ["hierarchy", "rankings", "ranking", "standings", "polls", "charts"].contains(what) { return true }
            // (An adjective made of the verb, an entry of its own: "engrossed in her book".)
            if particle == "in", !forms.contains(where: Phrases.takesAfterIn.contains) {
                return !(written[0] == head && !bases.contains(head) && EnglishForms.isPastParticiple(head) && ownEntry(c.text))
            }
            // (The system's dictionary last, whose answer takes a page read: none is needed where another writes it with its object.)
            var places = ObjectPlaces()
            for d in phraseDicts.filter({ !($0 is SystemDictionary) }) + phraseDicts.filter({ $0 is SystemDictionary }) where !places.contains(.after) {
                for f in forms where !places.contains(.after) { places.formUnion(d.objectPlaces(of: f, with: particle)) }
            }
            // Written as an adjective made of the verb is: that one, where the thing after it is what it takes ("deeply rooted in
            // our society", "people hooked on drugs"), or the verb's own expression, where the verb has the thing for its
            // object — "I switched on the light", "She mixed up the names", "He worked up an appetite" are switch on, mix up,
            // work up.
            if !bases.contains(written[0]), written[0] == head, EnglishForms.isPastParticiple(head) {
                // (Webster's "hooked on", "stuck on" are phrases that take the thing, said of whoever is: "people hooked on drugs" —
                // not "he hooked on the trailer". "Switched on" is an adjective, which takes none.)
                let own = ownEntry(c.text)
                // ("Worn out shoes are bad", "on worn out tires", "wearing worn out shoes", "old and worn out shoes": said of a thing with
                // no article, at the head of its name — "has worn out shoes" is what one did to them.)
                let first = word(thing.lowerBound), kind = before.isEmpty ? nil : lexicalClass(i - 1)
                let object = kind == .verb && !EnglishForms.haveForms.contains(before)
                let ahead = i > 1 && ["and", "or"].contains(before) && joined(i - 2) ? lexicalClass(i - 2) : nil
                if own, !Phrases.determiners.contains(first), !Phrases.quantifiers.contains(first), [.noun, .adjective].contains(lexicalClass(thing.lowerBound) ?? .otherWord),
                   before.isEmpty || object || [.preposition, .adjective].contains(kind ?? .otherWord) || ahead == .adjective || (before == "or" && ahead == .noun) { return false }
                if own, passive() || (particle == "on" && isPhrase(c.text) && !(i > 0 && joined(i - 1) && EnglishForms.subjects.contains(word(i - 1)))) { return false }
                if places.contains(.after), phraseDicts.contains(where: { d in forms.dropLast().contains { d.contains($0 + " " + particle) } }) { return true }
                if own { return false }
            }
            guard places == ObjectPlaces.none else { return false }
            // ("Fell down a flight of stairs", "went down the pub" — "came up trumps" names no place.)
            // (Nor "came down a notch", "went down a treat".)
            if ["up", "down"].contains(particle) {
                return moving && !forms.contains("turn") && Phrases.determiners.contains(word(thing.lowerBound)) && !Phrases.measures.contains(what) && !["peg", "gear", "treat", "storm", "bomb"].contains(what)
            }
            // ("Hung about the station", "messing about the garden": there, as with no place said — "came about the flat", "lied about his
            // house", "hung about her neck" are not.)
            if particle == "about", !forms.contains("come"), head != "lied", isPlace(Phrases.hungAbout) { return false }
            // ("On" and "in" whatever the word before them is there: "a long wait in the rain", "well in her exams", "right on
            // the doorstep". The others after what is done, or a thing — "changes over the years" —, not "all over the
            // country", "just about everyone", "time off work".)
            if ["in", "on"].contains(particle) { return true }
            guard let k = lexicalClass(i) else { return false }
            // ("Went badly off the rails".)
            if particle == "off", k == .adverb { return true }
            guard k == .verb || (k == .noun && particle != "off") else { return false }
            if ["around", "round"].contains(particle) { return isPlace(Phrases.turnedAround) }
            return ["off", "over", "by", "through", "about", "along", "across"].contains(particle)
        }
        /// English, a thing and the word after it, which says what the thing does: "The bus stopped outside my house", "The
        /// bee stung my hand", "The bus stops here" are a bus that stops and a bee that stings — no "bus stop", no "bee
        /// sting", the names of things (the review of e2174df, H03: see `EnglishForms.saysWhatTheThingBeforeDoes`).
        /// - Parameter filed: the word of the name the sentence's stands for, where a dictionary lists the expression as
        ///   written for another ("bus stops", which leads to bus stop: "stop"); else the expression's own last word.
        func subjectAndVerb(_ c: Phrases.Candidate, filed: String? = nil) -> Bool {
            guard c.span.count == 2, Phrases.joiner(after: c.span.lowerBound, in: tokens, of: ns) == " ",
                  let base = filed ?? c.text.split(separator: " ").last.map({ $0.lowercased() }) else { return false }
            let i = c.span.lowerBound, j = c.span.upperBound, around = FormTags.Around(text: text, range: tokens[j].range, language: "en")
            let thing = Phrases.bare(tokens[i].text).lowercased(), written = Phrases.bare(tokens[j].text).lowercased()
            let words = c.text.lowercased().split(separator: " ").map(String.init), sameThings = written != base && words.first == thing && EnglishForms.isSeveral(thing)
            // (Several, and which way they go: "Sparks flew up the chimney" are no sparks between two people.)
            if sameThings, !Phrases.isPlural(written, of: base), j + 1 < tokens.count, joined(j), Phrases.directions.contains(Phrases.bare(tokens[j + 1].text).lowercased()) { return true }
            if EnglishForms.saysWhatTheThingBeforeDoes(written, base: base, around: around) {
                // (What the dictionaries have as a thing alone does nothing: "The smoke detectors in the kitchen run on batteries" — "lives" is no life's
                // there, but another word's: "The family lives in Paris".)
                if EnglishForms.verbLikeAPlural[written] == nil, !isVerb(base), isLabelled(base, as: ["noun", "n"]) { return false }
                // ("The greenhouse gases trap heat", nouns all four to a tagger: what they do may be the word after them, where a dictionary has
                // their name — not "The bus stops traffic".)
                if EnglishForms.mayDoTheNext(around, isVerb: isVerb) { return false }
                // (Unless the two are what is said to happen, "Sparks flew between them" — sparks fly, no name of a thing as police force,
                // sales force are: "The police forced her to talk" —, or a verb of two words, by a dictionary, of whoever is named before:
                // "My brother test drove the car", "The police strip searched him".)
                if sameThings { return isLabelled(c.text.lowercased(), as: ["noun", "n", "nm", "nf", "npl"]) }
                guard written != base, i > 0, joined(i - 1), [.noun, .pronoun, .personalName, .placeName, .organizationName].contains(lexicalClass(i - 1) ?? .otherWord) else { return true }
                if isVerb(thing + " " + base) { return false }
                // (Or of several people, whose name is no first part of another: "Officers pepper sprayed the man" — "The police van stopped".)
                let who = Phrases.bare(tokens[i - 1].text).lowercased(), several = who == "police" ? i == 1 || !joined(i - 2) : who.hasSuffix("s") && Phrases.namesSomeone(who)
                return !(several && !EnglishForms.made(base, .s).contains(written) && joined(j) && Phrases.determiners.contains(Phrases.bare(tokens[j + 1].text).lowercased()))
            }
            return doneByWhatAnAdjectiveNames(j)
        }
        /// A dictionary has the words, apart or with a hyphen, as a verb: "test drive", "double-check".
        func isVerb(_ words: String) -> Bool { isLabelled(words, as: ["verb", "v", "vt", "vi"]) }
        func isLabelled(_ words: String, as kinds: Set<String>) -> Bool {
            [words, words.replacingOccurrences(of: " ", with: "-")].contains { key in
                phraseDicts.contains { d in
                    d.contains(key) && d.articles(for: key, accents: .exact).contains { a in
                        a.anchor == nil && Fold.punctuation(a.headword).lowercased().replacingOccurrences(of: "-", with: " ") == words
                            && PartOfSpeech.marks(in: a.html).contains { m in
                                let said = m.raw.lowercased().split(whereSeparator: { !$0.isLetter })
                                return said.contains { kinds.contains(String($0)) } && !said.contains("phrasal") } } }
            }
        }
        /// English, what an adjective names and the verb after it: "The cold sets in at night" is the cold, and what it does —
        /// no cold set in the plural, and no set that is in —, where the word and the particle after it are an expression that
        /// has all it takes there (but "The cold sets in the studio are uncomfortable").
        /// - Parameter j: the verb.
        func doneByWhatAnAdjectiveNames(_ j: Int) -> Bool {
            guard contextLanguage == "en", j >= 2, joined(j), Phrases.joiner(after: j - 1, in: tokens, of: ns) == " ",
                  Phrases.particles.contains(Phrases.bare(tokens[j + 1].text).lowercased()),
                  EnglishForms.adjectiveMayNameTheThing(FormTags.Around(text: text, range: tokens[j].range, language: "en")) else { return false }
            let written = Phrases.bare(tokens[j].text).lowercased(), people = EnglishForms.peopleByAnAdjective.contains(Phrases.bare(tokens[j - 1].text).lowercased())
            return Phrases.candidates(text: text, tokens: tokens, center: j, lemmas: lemmas, lexicalClass: lexicalClass, personsName: personsName)
                .contains { x in
                    guard x.span == j...(j + 1), x.thing == nil, let verb = x.text.split(separator: " ").first.map(String.init) else { return false }
                    // (One thing does it, or did: "sets", "set" — not "the high turn out", "the best man up there". People do:
                    // "The dead end up in heaven".)
                    return (EnglishForms.isThirdPersonOrPast(written, of: verb) || (people && written == verb)) && phraseDicts.contains { $0.contains(x.text) }
                }
        }
        /// French, a verb of coming into the world and the "à" after it, where "à" says where or when: "Il est né à Paris",
        /// "à la maternité", "à cinq heures du matin", "à côté de Paris", "à la fin du siècle", "à quelques kilomètres de la
        /// frontière" are naître — no "naître à", to awaken to a thing, which "né à la musique", "à l’amour", "à une nouvelle
        /// vie" are (the review of 002d542, G05). Where and when have no list (the review of e2174df, H08): the expression
        /// is read where the sentence names what one awakens to (`Phrases.awakenings`) before anything says of what, where
        /// or how — and the verb everywhere else.
        func bornSomewhere(_ c: Phrases.Candidate) -> Bool {
            let i = c.span.lowerBound, j = c.span.upperBound
            guard contextLanguage == "fr", c.length == 2, j == i + 1, joined(j), Phrases.bare(tokens[j].text).lowercased() == "à",
                  ([c.text.split(separator: " ").first.map { $0.lowercased() } ?? ""] + lemmas(i).map { $0.lowercased() })
                    .contains(where: Phrases.birthVerbs.contains) else { return false }
            var t = j + 1
            while t < tokens.count, t <= j + 4 {
                let raw = Fold.punctuation(tokens[t].text), w = Phrases.bare(raw).lowercased()
                // ("de", "d’", "en", "avec": of what, where, how — what came before was no thing one awakens to.)
                if raw.lowercased().hasPrefix("d'") || Phrases.frenchLinks.contains(w) { return true }
                if Phrases.awakenings.contains(w) { return false }
                guard joined(t) else { return true }
                t += 1
            }
            return true
        }
        /// The dictionaries have the expression only as another one, of other words than the sentence's (or their bases):
        /// Webster's "take a walk" is its "take a hike". Not "carried out" as "carry out", nor "make up one's mind".
        func filedElsewhere(_ s: [LookupSection], _ c: Phrases.Candidate) -> Bool {
            var own = Set(c.text.split(separator: " ").map { Fold.key(String($0)) })
            for t in c.span {
                let w = Fold.key(Phrases.bare(tokens[t].text))
                own.formUnion([w] + lemmas(t).map(Fold.key))
            }
            let stand: Set<String> = ["one's", "ones", "one", "someone", "somebody", "something", "oneself", "sb", "sth", "someone's"]
            let articles = s.flatMap(\.articles)
            return !articles.isEmpty && articles.allSatisfy { a in
                let theirs = Fold.punctuation(a.headword).lowercased().split(whereSeparator: { $0 == " " || $0 == "-" }).map { Fold.key(String($0)) }
                return theirs.count >= 2 && theirs.contains { !own.contains($0) && !stand.contains($0) }
            }
        }
        let candidates = Phrases.candidates(text: text, tokens: tokens, center: k, auxiliary: auxiliary, lemmas: lemmas,
                                            lexicalClass: contextLanguage == "en" ? lexicalClass : nil, personsName: personsName)
        var hit: (phrase: String, sections: [LookupSection])?
        var written: String?
        for c in candidates {
            // An article and a word are that word ("the worst", "la plupart"), unless a name is meant.
            if c.length == 2, !c.strong, Phrases.isArticleAndWord(c.text) { continue }
            // "have to go", "love to come": an infinitive, not "to-go" or Togo.
            if contextLanguage == "en", c.length == 2, !c.strong, !c.text.contains("-"),
               Phrases.bare(tokens[c.span.lowerBound].text).lowercased() == "to", lexicalClass(c.span.upperBound) == .verb { continue }
            guard phraseDicts.contains(where: { $0.contains(c.text) }) else { continue }
            if contextLanguage == "en", nounBeforeParticle(c) || cutInsideName(c) || objectOfExpression(c) || verbOfItsOwn(c) || adjunctFollows(c)
                || amountFollows(c) || outingSomewhere(c) || subjectAndVerb(c) || prepositionOfTheThing(c) { continue }
            if contextLanguage == "fr", bornSomewhere(c) { continue }
            let object = joined(c.span.upperBound) ? lexicalClass(c.span.upperBound + 1) : nil
            // English, a word and a particle after an article or a possessive: the word is a thing there, not what is
            // done. Where the particle begins a phrase of its own, the two are no expression at all: "a run in the
            // park", "a break in the clouds", "your turn on the swing" are a run, a break, a turn (but "a day off this
            // week", where the phrase says when).
            let i = c.span.lowerBound, j = c.span.upperBound
            let done = c.span.count == 2 && doneByWhatAnAdjectiveNames(i)
            let after = contextLanguage == "en" && c.span.count == 2 && Phrases.particles.contains(Phrases.bare(tokens[j].text))
                && Phrases.joiner(after: i, in: tokens, of: ns) == " " && followsArticle(i) && !done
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
            let verb = contextLanguage != "en" || done || (!thing && (lexicalClass(i) == .verb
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
            // (Written as a dictionary lists it for another expression — "bus stops", bus stop's —, the word is the form
            // it is of that one's: "The bus stops here" is no bus stop either.)
            if contextLanguage == "en",
               let entry = s.lazy.flatMap(\.articles).map({ Fold.punctuation($0.headword).lowercased() }).first(where: { $0.contains(" ") }),
               let word = entry.split(separator: " ").last.map(String.init), word != c.text.split(separator: " ").last.map({ $0.lowercased() }),
               subjectAndVerb(c, filed: word) { continue }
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
        // (Where one block ends and the next begins, so does a word: "<p>to move</p><div>go off…" is not "movego off" — nor
        // are the last word of one and the first of the other an expression: the page does not find it across them either.)
        let blocks = "</?(?:p|div|br|li|ul|ol|dl|dd|dt|h[1-6]|table|tr|td|th|section|article|blockquote|hr|summary|details)\\b[^>]*>"
        let text = fold(withoutLongerNames(a.html, than: q, fold: fold)
            .replacingOccurrences(of: blocks, with: "\u{1}", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: "<[^>]*>", with: "", options: .regularExpression)
            .replacingOccurrences(of: "&nbsp;", with: " ").replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&apos;", with: "'").replacingOccurrences(of: "&amp;", with: "&"))
        let pattern = "(?<![\\p{L}\\p{N}])" + NSRegularExpression.escapedPattern(for: q) + "(?![\\p{L}\\p{N}])"
        return text.range(of: pattern, options: .regularExpression) != nil
    }

    /// Words that stand for whom or what an expression is said of, in a dictionary's name for it — "go off on someone",
    /// "take sth off" —, and what a dictionary says of its kind beside it.
    public static let standIns: Set<String> = ["one's", "ones", "one", "someone", "somebody", "something", "oneself", "sb", "sth", "someone's",
                                        "somebody's", "sb's", "your", "yourself", "or", "etc", "phrasal", "verb", "idiom", "phrase",
                                        "noun", "adjective", "adverb", "informal", "formal"]
    /// What an expression may be named with before it and still be itself: "to give up", "a walk in the park".
    public static let leadIns: Set<String> = ["to", "a", "an", "the"]

    /// The text of a link names another expression than `q`: it has `q`'s words and others that stand for nothing — "go
    /// off on a tangent" for "go off on", "look up to" for "look up" (not "go off on someone", which is `q` and whom it
    /// is said of). Both folded as `mentions` folds them.
    static func namesLonger(_ link: String, than q: String) -> Bool {
        guard link != q, let r = link.range(of: q) else { return false }
        func words(_ s: Substring) -> [String] { s.split(whereSeparator: { !$0.isLetter && $0 != "'" }).map(String.init) }
        return words(link[..<r.lowerBound]).contains { !standIns.contains($0) && !leadIns.contains($0) }
            || words(link[r.upperBound...]).contains { !standIns.contains($0) }
    }

    /// An article's HTML without the links that lead to another expression, named with the words of `q` and more: a
    /// dictionary's list of the expressions a word is in — Webster's "go" links to "go off on a tangent", which says
    /// nothing of "go off on" (the page opened there, three of its words marked: the review of 002d542, G04).
    static func withoutLongerNames(_ html: String, than q: String, fold: (String) -> String) -> String {
        guard let first = q.split(separator: " ").first, html.range(of: String(first), options: [.caseInsensitive, .diacriticInsensitive]) != nil,
              let links = try? NSRegularExpression(pattern: "<a\\b[^>]*>([\\s\\S]*?)</a>", options: [.caseInsensitive]) else { return html }
        let ns = html as NSString
        var out = "", at = 0
        for m in links.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
            let inner = fold(ns.substring(with: m.range(at: 1)).replacingOccurrences(of: "<[^>]*>", with: "", options: .regularExpression))
                .trimmingCharacters(in: .whitespaces)
            guard namesLonger(inner, than: q) else { continue }
            out += ns.substring(with: NSRange(location: at, length: m.range.location - at)) + " "
            at = NSMaxRange(m.range)
        }
        return at == 0 ? html : out + ns.substring(from: at)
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
        // (Longer than any expression — unless a dictionary has a key written so: "Au moment de (+ n. ou inf. ), au
        // moment où (+ ind. )" is one row of the list.)
        guard !tokens.isEmpty, tokens.count <= 8 || (tokens.count <= 24 && dicts.contains(where: { $0.writes(text) })) else { return nil }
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

    /// Chinese that may be one word — to be found by the entries that give it, selected in a text or typed — rather than
    /// a sentence to translate: of one piece (nothing between its characters but a name's "·"), a dozen characters at
    /// most. The marks beside it are not of it ("苹果，", "《苹果》", "苹果！": as "apple," is apple); what ends in a
    /// question's or an exclamation's and is longer than most words are is a sentence ("你喜欢苹果吗？"). Nil where it is no
    /// such word.
    public static func chineseWord(in text: String) -> String? {
        func isMark(_ c: Character) -> Bool { c.isWhitespace || c.isPunctuation || c.isSymbol }
        let t = String(text.drop(while: isMark).reversed().drop(while: isMark).reversed())
        guard isChinese(t), t.count <= 12, !t.contains(where: { $0 != "·" && isMark($0) }),
              t.count <= 4 || !text.contains(where: { "？！?!".contains($0) }) else { return nil }
        return t
    }

    /// Whether a short Chinese text is something said rather than a word: it speaks of someone ("我不知道", "祝你好运"), ends
    /// as a sentence does ("真的吗", "下雨了") or begins as one ("别担心", "没问题"). An entry may well give it — IDK, break a
    /// leg, DW —, but what it says is what is wanted of it, where the AI is there to translate it.
    public static func isRemark(_ chinese: String) -> Bool {
        let tokenizer = NLTokenizer(unit: .word)
        tokenizer.setLanguage(.simplifiedChinese)
        let text = simplified(chinese)
        tokenizer.string = text
        let words = tokenizer.tokens(for: text.startIndex..<text.endIndex).map { String(text[$0]) }
        // (One word is a word: "我们", "自我", "酒吧", "为了".)
        guard words.count > 1, let first = words.first, let last = words.last else { return false }
        return words.contains(where: remarkPersons.contains) || remarkEndings.contains(last) || remarkOpenings.contains(first)
    }
    private static let remarkPersons: Set<String> = ["我", "你", "您", "他", "她", "它", "我们", "你们", "他们", "她们", "它们", "咱", "咱们"]
    private static let remarkEndings: Set<String> = ["吗", "呢", "吧", "啊", "呀", "啦", "嘛", "哦", "了"]
    private static let remarkOpenings: Set<String> = ["别", "请", "祝", "没", "太", "真", "就"]

    /// Which of the words found by a Chinese one is opened, where one is — selected in another app, or typed and looked
    /// up as it is: the first of the language asked for. (`language`: the key's that was pressed, or the one of the words
    /// read lately, `hint`.)
    /// - Parameter translated: the AI is there to translate it: a word of another language than the one asked for is
    ///   opened only where it is not. (Selected, it has no list beside it, as it has when it is typed: "没关系" with the
    ///   French key opened an English page, never mind.)
    public static func opened(_ found: [ChineseMatch], language: String?, hint: String? = nil, translated: Bool) -> ChineseMatch? {
        if let own = found.first(where: { $0.language == language ?? hint }) { return own }
        return language != nil && translated ? nil : found.first
    }

    /// Chinese as the dictionaries write it: the simplified characters for traditional ones ("蘋果": 苹果).
    public static func simplified(_ text: String) -> String {
        text.applyingTransform(StringTransform(rawValue: "Hant-Hans"), reverse: false) ?? text
    }

    /// The headwords whose entries give this Chinese word (`exact`), language by language in the order of the
    /// dictionaries, `limit` of each at most; after them, for each language, some that are only near it: an entry that
    /// speaks of the word, or gives a longer one that holds it.
    ///
    /// Three kinds of finds, told apart (the review of 002d542, G10): the word's own name — an entry gives the word
    /// itself, or the word's own entry in a dictionary of Chinese words names it ("牛奶 milk") —; a word of the thing,
    /// given with 的 after its name ("dairy": 牛奶的), which follows the name and is not taken for it; and a word only
    /// near it. Which dictionaries are asked: those with an index of their entries' Chinese, for the entries that give
    /// the word; a dictionary of Chinese words (the system's Oxford), for its own entry of the word.
    ///
    /// Which name comes first, and the order of the others: `usualFirst`. The same whatever `limit` is: a list of six
    /// begins as a list of forty.
    ///
    /// The marks typed beside a word are not of it ("苹果，", "《苹果》": as "apple," is apple); a sentence is no word for
    /// losing them (`chineseWord(in:)`).
    public func headwords(forChinese query: String, in dicts: [MotDictionary], limit: Int = 40) -> [ChineseMatch] {
        let typed = Self.chineseWord(in: query) ?? query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty else { return [] }
        let plain = Self.simplified(typed)
        typealias Found = (hit: ChineseIndex.Hit, dictionary: String)
        var order: [String] = []
        var byLanguage: [String: [Found]] = [:]
        // What a dictionary of Chinese words gives for the word in its own entry of it (the system's Oxford: "牛奶 milk").
        var ownEntries: [String: [Found]] = [:]
        // (As many of each dictionary's as tell which names two of them agree on, whatever number is asked for: a list of
        // six and one of forty begin with the same word. Those only near it: as many as are asked for.)
        let reach = max(limit * 2, 80), nearby = limit * 2
        for d in dicts {
            var hits = d.headwords(forChinese: typed, limit: reach, near: nearby)
            if plain != typed { hits += d.headwords(forChinese: plain, limit: reach, near: nearby) }
            guard !hits.isEmpty else { continue }
            let language = d.languages.first { !$0.hasPrefix("zh") } ?? ""
            if !order.contains(language) { order.append(language) }
            if d.kind == .system { ownEntries[language, default: []] += hits.map { ($0, d.id) } }
            else { byLanguage[language, default: []] += hits.map { ($0, d.id) } }
        }
        // English first, the other languages after it in the order of their dictionaries.
        var languages = order.filter({ $0 == "en" }) + order.filter({ $0 != "en" })
        var out: [ChineseMatch] = []
        var seen: [String: Set<String>] = [:]
        func match(_ h: Found, _ language: String, exact: Bool, word: String? = nil) -> ChineseMatch {
            ChineseMatch(word: word ?? Fold.punctuation(h.hit.key), language: language.isEmpty ? nil : language, exact: exact,
                         dictionary: h.dictionary, term: h.hit.term, sense: h.hit.sense)
        }
        func near(_ m: ChineseMatch) -> ChineseMatch {
            ChineseMatch(word: m.word, language: m.language, exact: false, dictionary: m.dictionary, term: m.term, sense: m.sense)
        }
        // The words of the names its own entry gives the word: "military", "affairs" of 军事's "military affairs".
        let namedBy = Set(ownEntries.values.joined().flatMap { Fold.key($0.hit.key).split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "-" }).map(String.init) })
        // A dictionary's own entry for the word says it is the name of a thing, and by what name.
        var thing: Bool?
        func isAThing() -> Bool {
            if thing == nil { thing = !namedBy.isEmpty && dicts.lazy.compactMap { $0.namesAThing(chinese: plain) }.first ?? false }
            return thing!
        }
        // The languages where no entry gives the word itself, nor its own entry a name some dictionary lists: the words
        // their entries give it by with 的 after it (`ChineseIndex.Hit.attribute`), to be told apart below.
        var ofTheThing: [(language: String, found: [ChineseMatch], own: Bool)] = []
        var direct: [String: [ChineseMatch]] = [:]
        for language in languages {
            // Each word whose entry gives this one, where its dictionary comes to it first.
            var entries: [Name] = []
            var place: [String: Int] = [:]
            for h in byLanguage[language] ?? [] where h.hit.direct {
                let key = Fold.key(Fold.punctuation(h.hit.key))
                guard place[key] == nil else { continue }
                place[key] = entries.count
                entries.append(Name(match: match(h, language, exact: true), entry: h.hit, inOtherForm: h.hit.term != typed && h.hit.term != plain))
            }
            // What the word's own entry gives for it, where a dictionary of Chinese words has one, is its name ("milk",
            // "electric field"). Only a word some dictionary of that language lists — as its entry writes it, or in one
            // ("fresh water": freshwater, found by 淡水的) —, or, of a phrase none lists, the word it is made with
            // (`words(within:)`). All of them, however few are asked for: which is the first is told among them all.
            let theirs = dicts.filter { $0.languages.isEmpty || $0.languages.contains(language) }
            var names: [Name] = []
            var known = Set<String>()
            func listed(_ word: String) -> String? {
                if let i = place[Fold.key(word)] { return entries[i].match.word }
                if theirs.contains(where: { $0.contains(word) }) { return word }
                let letters = Fold.key(word).filter { $0.isLetter || $0.isNumber }
                return entries.first { Fold.key($0.match.word).filter { $0.isLetter || $0.isNumber } == letters }?.match.word
            }
            for h in ownEntries[language] ?? [] {
                let given = Fold.punctuation(h.hit.key), whole = listed(given)
                for word in whole.map({ [$0] }) ?? Self.words(within: given).compactMap(listed) where known.insert(Fold.key(word)).inserted {
                    let own = Name.Own(rank: h.hit.rank, reading: h.hit.reading, within: whole == nil)
                    if let i = place[Fold.key(word)] {
                        // (As the entry that gives this word found it: its row says that definition.)
                        entries[i].own = own
                        names.append(entries[i])
                    } else {
                        names.append(Name(match: match(h, language, exact: true, word: word), own: own))
                    }
                }
            }
            seen[language, default: []].formUnion(known.union(place.keys))
            // Some entry gives the word itself: by the names of both, the usual one first.
            if entries.contains(where: { $0.entry?.attribute == false }) {
                direct[language] = Array(usualFirst(names + entries.filter { $0.own == nil }, of: plain, in: theirs).prefix(limit))
                continue
            }
            // None does — "牛奶" is given by "dairy" alone, 牛奶的; "电场" by none —: its names, before the words of the thing.
            let ofIt = entries.filter { $0.own == nil }.prefix(limit).map(\.match)
            if !names.isEmpty {
                direct[language] = usualFirst(names, of: plain, in: theirs).prefix(limit) + ofIt
            } else if !ofIt.isEmpty {
                ofTheThing.append((language, ofIt, ownEntries[language] != nil))
            }
        }
        // Words of a thing — "sonic": 声速的 — are not what the word means where its own entry says it is a thing, by
        // another name ("声速 noun speed of sound", which no dictionary lists): they are listed with the words only near
        // it, before them. One that the name is made with stays — "military": 军事的, of 军事 "military affairs" —, and
        // where one does, those of a language the entry does not speak in stay too. Where no entry says what the word
        // is, all stay: it may be a word for what a thing is like — "冷血": cold-blooded, 冷血的 —, which the way it is
        // written does not tell.
        var demoted: [ChineseMatch] = []
        if !ofTheThing.isEmpty, isAThing() {
            let made = ofTheThing.contains { $0.own && $0.found.contains { namedBy.contains(Fold.key($0.word)) } }
            for l in ofTheThing {
                let stay = l.own ? l.found.filter { namedBy.contains(Fold.key($0.word)) } : made ? l.found : []
                if !stay.isEmpty { direct[l.language] = plainerFirst(stay, in: dicts) }
                demoted += l.found.filter { f in !stay.contains { $0.word == f.word } }.map(near)
            }
        } else {
            for l in ofTheThing { direct[l.language] = plainerFirst(l.found, in: dicts) }
        }
        // Nothing yet, though its own entry says what it is: by the same word's entry ("冰淇淋 = 冰激凌"), or in a phrase none
        // lists ("树叶 tree leaf", "全球 whole world"). "模特", "熊猫", "舅舅", "饭馆" opened nothing.
        for d in dicts where d.kind == .system {
            let language = d.languages.first { !$0.hasPrefix("zh") } ?? ""
            guard direct[language, default: []].isEmpty else { continue }
            let theirs = dicts.filter { $0.languages.isEmpty || $0.languages.contains(language) }
            func names(_ hits: [ChineseIndex.Hit], one: Bool) -> [Name] {
                var known = Set<String>()
                return hits.flatMap { h -> [Name] in
                    let given = Fold.punctuation(h.key), whole = theirs.contains { $0.contains(given) }
                    return (whole ? [given] : Self.words(within: given).filter { w in theirs.contains { $0.contains(w) } }).compactMap { word in
                        // (A noun as its entry has it: "islands", island.)
                        let word = one ? theirs.lazy.flatMap { $0.articles(for: word, accents: .exact) }.first.map { Fold.punctuation($0.headword) } ?? word : word
                        guard known.insert(Fold.key(word)).inserted else { return nil }
                        return Name(match: match((h, d.id), language, exact: true, word: word), own: Name.Own(rank: h.rank, reading: h.reading, within: !whole))
                    }
                }
            }
            var found = names(d.headwords(forTheSameAs: plain, limit: reach), one: false)
            if found.isEmpty { found = names(d.nouns(forChinese: plain), one: true) }
            guard !found.isEmpty else { continue }
            direct[language] = Array(usualFirst(found, of: plain, in: theirs).prefix(limit))
            let words = Set(found.map { Fold.key($0.match.word) })
            seen[language, default: []].formUnion(words)
            demoted.removeAll { $0.language == direct[language]?.first?.language && words.contains(Fold.key($0.word)) }
            if !languages.contains(language) { languages.insert(language, at: language == "en" ? 0 : languages.endIndex) }
        }
        for language in languages { out += direct[language] ?? [] }
        out += demoted
        for language in languages {
            var found: [ChineseMatch] = []
            for h in byLanguage[language] ?? [] where !h.hit.direct && found.count < max(4, limit / 2) {
                guard seen[language, default: []].insert(Fold.key(h.hit.key)).inserted else { continue }
                found.append(match(h, language, exact: false))
            }
            out += found
        }
        return out
    }

    /// A name a Chinese word is given, with the two that may say so.
    private struct Name {
        /// The word's own entry, in a dictionary of Chinese words ("回答": respond).
        struct Own {
            /// Which of its senses, and of the entries written so ("打": dǎ, dá), says it.
            let rank: Int, reading: Int
            /// The name is only a word of the phrase it says ("be pregnant").
            let within: Bool
        }
        let match: ChineseMatch
        var own: Own?
        /// The name's entry, which gives the word ("answer": 回答).
        var entry: ChineseIndex.Hit?
        /// It gives it with 的 or 地 after it.
        var inOtherForm = false

        /// How far down the name stands in the two: a sense counts two, the third as those after it — twice that in its own
        /// entry, where the name's entry does not give the word ("秧" is a seedling, and "young" of a fish) —; what one does
        /// not say at all is as far down as it gets. (And a part of a word, "Romano-", is no name.)
        var depth: Int {
            var depth = 0
            if let own {
                depth += (entry == nil ? 4 : 2) * min(own.rank, 2) + (own.reading > 0 ? 4 : 0) + (own.within ? 2 : 0)
            } else { depth += 10 }
            if let entry { depth += 2 * min(entry.rank, 2) + min(entry.after, 1) + (entry.attribute ? 5 : inOtherForm ? 1 : 0) } else { depth += 10 }
            return depth + (match.word.hasPrefix("-") || match.word.hasSuffix("-") ? 6 : 0)
        }

        /// Its entry begins with the very word, after no more than so many others.
        func begins(after others: Int) -> Bool { entry.map { $0.rank == 0 && $0.after <= others } ?? false && !inOtherForm }
    }

    /// How many of a word's names are weighed one by one, at least.
    private static let weighed = 8

    /// The names of a Chinese word, the usual one first (the reviews of e2174df, H04, and of 5114d87, C1–C4).
    ///
    /// Two kinds of dictionary name it, and neither knows which name is the usual one. The entries that give a word are
    /// those of its kinds too, and of the less usual words for it: "茶" was Assam tea, "父母" parental, "卖" handle. Its own
    /// entry begins with an old sense, or with a word one does not say: "丈夫" man, "市场" marketplace, "学" science. So all
    /// are weighed by the same three things: where in its own entry a name stands, where in the name's entry the word
    /// stands (`Name.depth`), and how common the name is, as a dictionary marks it (`rarity`) — together, no one of them
    /// before the others. Then the first of them is looked at again (`better`).
    ///
    /// Measured on 1,745 everyday words (`scripts/e2e/zh/first-names.tsv`), the first name is one a good dictionary would
    /// give for 95 of a hundred; by what both say, in the own entry's order, it was for 85; by the entries alone, 72.
    ///
    /// Where it has no entry of its own, of two names the plainer one (`plainerFirst`) — and where nothing marks them either,
    /// in French, that alone changes the entries' order.
    private func usualFirst(_ names: [Name], of word: String, in dicts: [MotDictionary]) -> [ChineseMatch] {
        // (Of two that weigh the same, its own entry's first, each in its order.)
        let ranked = names.enumerated().map { (name: $0.element, depth: $0.element.depth, place: $0.offset) }.sorted { ($0.depth, $0.place) < ($1.depth, $1.place) }
        var first: [Weighed] = []
        for n in ranked {
            // (As many as could still be the first: "上" has forty names.)
            if first.count >= Self.weighed, first.count >= 3 * Self.weighed || n.depth > first.map(\.weight).min()! { break }
            first.append(Weighed(name: n.name, depth: n.depth, rarity: rarity(of: n.name, in: dicts), place: n.place))
        }
        let hasItsOwn = names.contains { $0.own != nil }
        guard hasItsOwn || first.contains(where: { $0.rarity < Self.unmarked }) else { return plainerFirst(names.map(\.match), in: dicts) }
        first.sort { ($0.weight, $0.place) < ($1.weight, $1.place) }
        if let i = better(than: first, of: word, in: dicts) { first.insert(first.remove(at: i), at: 0) }
        let all = (first.map(\.name) + ranked.dropFirst(first.count).map(\.name)).map(\.match)
        return hasItsOwn ? all : plainerFirst(all, in: dicts)
    }

    /// A name with what it weighs, the less the likelier: how far down it stands, and how rare it is.
    private struct Weighed {
        let name: Name, depth: Int, rarity: Int, place: Int
        var weight: Int { depth + rarity }
    }

    /// Which of a word's names, in the order of their weight, is a better first one than the first; nil, none.
    ///
    /// The first is asked of the other half of the dictionary of Chinese words, where it has one: "respond" is not 回答
    /// there, but 答复 — and "answer" is, first of all. A name it does not give the word by, or that nobody marks as common
    /// ("石油" petroleum), gives way to the next it does give it by, in its first sense, that is commoner: "oil". One no
    /// commoner does too, where the word's own entry has it, or where it is a common one whose entry begins with the word —
    /// "去" was leave, "什么" something, "大气" air: go, what, atmosphere —, unless both put the first one first.
    ///
    /// Nor is a name whose own entry comes to the word in a later sense the usual one — "进程" course, "核心" nucleus — where
    /// a much commoner one's begins with it: process, core.
    private func better(than names: [Weighed], of word: String, in dicts: [MotDictionary]) -> Int? {
        // (An expression both have, "of course", is what one says, though no dictionary marks it.)
        guard let lead = names.first, !(lead.name.own != nil && lead.name.entry != nil && lead.name.match.word.contains(" ")) else { return nil }
        // Its own entry's before the others.
        let others = names.indices.dropFirst().filter { names[$0].name.own != nil } + names.indices.dropFirst().filter { names[$0].name.own == nil }
        func said(_ n: Weighed) -> Int? {
            for d in dicts { if let sense = d.sense(of: n.name.match.word, giving: word) { return sense } }
            return nil
        }
        let commoner = others.filter { names[$0].rarity < lead.rarity || lead.depth > 0 && names[$0].rarity <= Self.common && names[$0].name.begins(after: 0) }
        let asCommon = others.filter { commoner.contains($0) || names[$0].rarity == lead.rarity && names[$0].name.own != nil }
        // (Asked only where another could take its place.)
        if !asCommon.isEmpty {
            let doubted = said(lead) == nil ? asCommon : lead.rarity >= Self.unmarked ? commoner : []
            for i in doubted where said(names[i]) == 0 { return i }
        }
        guard let entry = lead.name.entry, entry.rank > 0 else { return nil }
        return others.first { names[$0].rarity <= lead.rarity - 2 && names[$0].name.begins(after: 1) }
    }

    /// How rare a name is, as a dictionary that marks its commonest words says — 0 the commonest (the Oxford Advanced's
    /// A1) —: by the definition that gives the Chinese word; a name no entry gives it by, as a word of its own ("glasses"
    /// as glass is). A name such a dictionary has not marked, `unmarked`; one it has not got at all, one more ("petroleum
    /// ether").
    private func rarity(of name: Name, in dicts: [MotDictionary]) -> Int {
        if name.entry != nil { return given(by: name.match, in: dicts).level.map { $0 - 1 } ?? Self.unmarked }
        return dicts.lazy.filter { $0.kind != .system && $0.explainsInChinese == true }.map { self.rarity(of: name.match.word, in: $0) }.min() ?? Self.unmarked + 1
    }
    private func rarity(of word: String, in d: MotDictionary) -> Int {
        let key = d.id + "\u{1}" + word
        if let known = rarities.value(key) { return known }
        var least = Self.unmarked + 1
        if d.contains(word) {
            // (An expression explained in the entry of one of its words is not as common as that word.)
            let its = d.articles(for: word, accents: .exact).filter { !word.contains(" ") || Fold.key($0.headword) == Fold.key(word) }
            least = its.compactMap { Gist.level(of: $0) }.min().map { $0 - 1 } ?? Self.unmarked
        }
        rarities.set(key, least)
        return least
    }
    private static let unmarked = 5
    /// The rarest that is still a common word: B1.
    private static let common = 2

    /// The words a phrase no dictionary lists is made with, that one may: how a thing is ("be pregnant", "be familiar
    /// with", "feel grateful": pregnant, familiar, grateful), either of two ("mobile/cellular phone"), a thing without its
    /// article ("the midst").
    static func words(within phrase: String) -> [String] {
        var out = [phrase]
        if let two = phrase.range(of: #"[\p{L}-]+/[\p{L}-]+"#, options: .regularExpression) {
            out = phrase[two].split(separator: "/").map { phrase.replacingCharacters(in: two, with: $0) }
        }
        for p in out {
            guard let lead = ["be ", "get ", "feel ", "become ", "grow ", "the ", "a ", "an "].first(where: p.hasPrefix) else { continue }
            let rest = p.dropFirst(lead.count)
            let tail = [" of", " in", " to", " with", " for", " on", " at", " from", " by", " about"].first(where: rest.hasSuffix)
            out.append(String(rest.dropLast(tail?.count ?? 0)))
        }
        return out.filter { $0 != phrase && !$0.isEmpty }
    }

    /// Of the words a Chinese word finds in a language, one that is all another's definition there says — zip's "energy
    /// or speed 能量；速度", mum's "a mother", howdy's "used to say hello" — comes just before the first that says it: it
    /// is the plainer word. (The entry that gives the Chinese in an earlier definition came first: "能量" was zip, power,
    /// then energy; "你好" howdy, howzit, hi, aloha, then hello. The review of 24f0deb, B07.) Each word else where it was;
    /// two that say each other, as they were. The first few only: each is read.
    ///
    /// An expression explained in the entry of one of its words stands for that word (`entryWord`): "soz" is "sorry", and
    /// what gives 对不起 in sorry's entry is "I'm sorry" — first, as "sorry" was when its idiom's senses were listed as
    /// its own. Not for itself: the Larousse's "pleurer" is "Verser des larmes", which verser's entry explains, and the
    /// plainer of the two is pleurer.
    func plainerFirst(_ found: [ChineseMatch], in dicts: [MotDictionary]) -> [ChineseMatch] {
        let look = Array(found.prefix(8))
        guard look.count >= 2 else { return found }
        let texts = look.map { ownDefinition(of: $0, in: dicts) ?? "" }
        let words = look.map { entryWord(of: $0, in: dicts) }
        func says(_ i: Int, _ j: Int) -> Bool {
            Fold.key(look[i].word) != Fold.key(look[j].word) && Fold.key(look[i].word) != Fold.key(words[j]) && Self.defined(texts[i], by: words[j])
        }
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
    func ownDefinition(of match: ChineseMatch, in dicts: [MotDictionary]) -> String? { given(by: match, in: dicts).text }

    /// The word whose entry says what a found one means: itself — or, of an expression explained in the entry of one
    /// of its words ("I'm sorry", in sorry's), that word: what was found in its place when an entry's expressions were
    /// listed under the entry's own word.
    func entryWord(of match: ChineseMatch, in dicts: [MotDictionary]) -> String { given(by: match, in: dicts).inside ?? match.word }

    /// What is read of a found word's entry at once, and kept: the definition that gives the Chinese word, the word whose
    /// entry that is (an expression's), and how common its dictionary marks it, 1 the commonest (`Gist.indexedDefinition`).
    private struct Given { var text: String?, inside: String?, level: Int? }

    private func given(by match: ChineseMatch, in dicts: [MotDictionary]) -> Given {
        let name = [match.dictionary, match.word, match.term, String(match.sense)].joined(separator: "\u{1}")
        if let known = owned.value(name) { return known }
        var found = Given()
        if let d = dicts.first(where: { $0.id == match.dictionary }) {
            for a in d.articles(for: match.word, accents: .exact) {
                if let t = Gist.indexedDefinition(match.sense, of: a, as: match.word, whole: true), ChineseGloss.terms(of: t.text).contains(match.term) {
                    found = Given(text: t.text, inside: Gist.explainsInside(a, match.word) ? a.headword : nil, level: t.level)
                    break
                }
            }
        }
        owned.set(name, found)
        return found
    }
    private let owned = Kept<Given>(), rarities = Kept<Int>()

    /// What was read of the dictionaries' entries, by what it was read for.
    private final class Kept<Value>: @unchecked Sendable {
        private let lock = NSLock()
        private var known: [String: Value] = [:]
        func value(_ name: String) -> Value? { lock.lock(); defer { lock.unlock() }; return known[name] }
        func set(_ name: String, _ value: Value) {
            lock.lock(); defer { lock.unlock() }
            if known.count > 4000 { known = [:] }
            known[name] = value
        }
        func clear() { lock.lock(); known = [:]; lock.unlock() }
    }

    /// What the entry found by a Chinese word says where it gives that word: the definition, as plain text, after its
    /// part of speech ("bank" found by 银行: "n. 银行"). Where it is what the entry says of an expression it explains
    /// that has no key of its own, after that expression — "carbone" found by 复写纸: "Papier carbone 复写纸", not
    /// "n.m. 复写纸": carbone is no paper.
    ///
    /// A name only the word's own entry gives, in a dictionary of Chinese words: what the name's entry in its other half
    /// says where it gives the word back, if it does — "change" found by 零钱: "n. 零钱", "close" by 近: "adj. 近的".
    /// (`match.sense` is of the Chinese word's.)
    public func gloss(of match: ChineseMatch, in dicts: [MotDictionary]) -> String? {
        guard let d = dicts.first(where: { $0.id == match.dictionary }) else { return nil }
        for a in d.articles(for: match.word, accents: .exact) {
            if d.kind == .system {
                let forms = ["", "的", "地"].map { match.term + $0 }
                let said = Gist.labelledDefinitionTexts(for: a, as: match.word, max: 400).first { !ChineseGloss.terms(of: $0.text).filter(forms.contains).isEmpty }
                if let said { return said.label.map { $0 + " " + said.text } ?? said.text }
                continue
            }
            if let t = Gist.indexedDefinition(match.sense, of: a, as: match.word), ChineseGloss.terms(of: t.text).contains(match.term) {
                // (What comes after "◇" is the dictionary's note, in its other language: "苹果树 ◇ Famille des rosacées."
                // says 苹果树.)
                var text = t.text
                if let r = text.range(of: "◇"), case let before = text[..<r.lowerBound].trimmingCharacters(in: .whitespaces),
                   ChineseGloss.terms(of: before).contains(match.term) { text = before }
                if let e = t.expression { return e + " " + text }
                return t.label.map { $0 + " " + text } ?? text
            }
        }
        // (Its entry there is under another form of it: "glasses", glass's.)
        return d.kind == .system && d.sense(of: match.word, giving: match.term) != nil ? match.term : nil
    }

    /// The same, as a list's row says it, in either window: the row for a word found by a Chinese word says that
    /// definition, not what the word's entry says first ("dairy" found by 牛奶: "adj. 牛奶的；…", not "n. 乳制品；…" —
    /// the quick lookup's rows said that: the review of 24f0deb, B07). Nil: it cannot be read — or, of a name only the
    /// word's own entry gives, the line any row of it has says the word, and more of it: "hungry" found by 饿 is
    /// "感到饿的；饥饿的；挨饿的", but "change" found by 零钱 not "改变；变化".
    public func rowGloss(of match: ChineseMatch, in dicts: [MotDictionary]) -> String? {
        if dicts.first(where: { $0.id == match.dictionary })?.kind == .system,
           case let scope = glossScope(of: match.word, in: dicts, language: match.language),
           indexedGloss(of: match.word, in: scope.dicts)?.contains(match.term) == true { return nil }
        return gloss(of: match, in: dicts).map { String($0.prefix(60)) }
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

    /// Words before a noun that say which or whose, as an article does: "no walk in the park", "another piece of cake".
    static let namers: Set<String> = ["a", "an", "the", "no", "any", "another", "some", "this", "that", "these", "those", "such", "every", "each",
                                      "what", "which", "whose", "my", "your", "his", "her", "its", "our", "their", "one", "quite", "hardly", "not"]
    /// Words a verb follows: "to walk", "I walk", "can walk", "often walk".
    static let verbLeads: Set<String> = ["to", "i", "you", "we", "they", "he", "she", "it", "who", "people", "can", "could", "will", "would",
                                         "shall", "should", "may", "might", "must", "do", "does", "did", "don't", "doesn't", "didn't", "can't",
                                         "cannot", "won't", "wouldn't", "couldn't", "shouldn't", "let's", "often", "always", "usually", "never",
                                         "sometimes", "just", "still", "also", "rarely", "seldom", "then"]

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
    ///
    /// What an entry with nothing of its own word says of an expression with it (`expressionLine`) is no answer where
    /// another dictionary says the word itself: the row of "Rome" said "Rome wasn’t built in a day 罗马不是一天建成的" — the
    /// Oxford Advanced's entry, two sayings —, beside a page whose first entry, the system's, says 罗马 (the review of
    /// e2174df, H05). The next dictionary's line of the word, then; nil where a dictionary that is not indexed (the
    /// system's) lists the word — its page is read, the word's own meaning before any expression's (`readGloss`) —; the
    /// expression's line where nothing else says anything ("amok": "run amok 发狂").
    public func indexedGloss(of word: String, in dicts: [MotDictionary]) -> String? {
        var expression: String?
        for d in dicts {
            guard let g = d.chineseLine(of: word), !g.isEmpty else { continue }
            if Self.isExpressionLine(g, of: word) { expression = expression ?? g; continue }
            return g
        }
        guard let expression else { return nil }
        if dicts.contains(where: { $0.kind == .system && $0.languages.contains { $0.hasPrefix("zh") } && $0.lists(word) }) { return nil }
        return expression
    }

    /// A row's line that is an expression's (`expressionLine`), not the word's: it begins with the expression as its
    /// dictionary writes it — some words, this one among them —, before its Chinese. ("n. 罗马", "adj. & adv. 快的" begin
    /// with what kind of word theirs is.)
    static func isExpressionLine(_ line: String, of word: String) -> Bool {
        guard let han = line.firstIndex(where: { $0.unicodeScalars.contains { (0x3400...0x9FFF).contains($0.value) } }) else { return false }
        let words = line[..<han].split(whereSeparator: { !$0.isLetter && !"'’-".contains($0) })
        let key = Fold.key(Fold.punctuation(word))
        return words.count >= 2 && words.contains { Fold.key(Fold.punctuation(String($0))) == key }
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
        // An expression explained in the entry of one of its words — at a place of its own, or, in the Larousse, in a
        // definition that begins with it — says what is said of it there: "Ça dépend" is 看情况。可能吧, not dépendre's
        // "从属于, 隶属于" (the row said the verb's line, as if the expression meant that).
        let theirIDs = Set(mine.map(\.id))
        for a in r.sections.filter({ theirIDs.contains($0.dictionary.id) }).flatMap(\.articles) where Gist.explainsInside(a, word) {
            let line = Self.line(ofDefinitions: Gist.labelledDefinitionTexts(for: a, as: word, max: 8))
            if !line.isEmpty { return said(PartOfSpeech.line(line, separator: "；")) }
        }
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
                // (Written with the ligature where a dictionary has it so — in its own spelling: "oeuvrent" is œuvrent,
                // "coexister" no "cœxister".)
                let ligature = l.replacingOccurrences(of: "oe", with: "œ")
                if ligature != l, dicts.contains(where: { d in d.entries(for: ligature, accents: .exact).contains { Fold.punctuation($0.key).lowercased() == ligature } }) {
                    order.append(ligature)
                } else if let w = [l, s].first(where: { c in dicts.contains { $0.spells(c) } }) { order.append(w) }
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
        // An expression that a dictionary explains at a place of its own in the entry of one of its words is no form of
        // that word, as "mangeons" is of manger: "I'm sorry" typed is "I'm sorry" (its row said "I'm sorry → sorry", and
        // what sorry means).
        func explained(_ w: String) -> Bool {
            w.contains(where: { $0 == " " || $0 == "'" })
                && dicts.contains { d in d.articles(for: w, accents: .exact).contains { Gist.explainsInside($0, w) } }
        }
        for s in head {
            // What is typed, if only a form: the entry it leads to ("mangeons → manger"), and not the form again.
            if s.from == nil, s.word.lowercased() == lq, case let e = entries(of: s.word, fitting: false), e != [s.word], !explained(s.word) {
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
