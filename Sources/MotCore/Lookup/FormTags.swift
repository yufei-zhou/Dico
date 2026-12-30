import Foundation
import NaturalLanguage

/// What the word read is to the headword shown for it, where no dictionary's data says (only the Wiktionary-made
/// ones do): "past participle", "plural", "first-person plural present indicative" — Wiktionary's words, as
/// `GrammarNote` reads them. English by its irregular forms and its endings, French by its verbs' conjugations
/// (`FrenchVerbs`) and its endings. The sentence around picks among several analyses where it can ("I found" is the
/// past tense, "have found" the participle, "nous mangeons" the first person plural). None where the rules don't know:
/// the page then says "a form of".
public enum FormTags {
    /// The rules know the word's forms, and this base form is not among them: "broken" is break's, not brake's;
    /// "mangeons" is no form of finir. (Where they know nothing of the base — French verbs in -oir, -re they don't
    /// conjugate — nothing is refuted: the page says "a form of".)
    public static func refutes(_ form: String, base: String, language: String?) -> Bool {
        let f = Fold.punctuation(form).lowercased(), b = Fold.punctuation(base).lowercased()
        switch language {
        case "en": return EnglishForms.notForms.contains(f) || (EnglishForms.irregular[f].map { !$0.contains { $0.base == b } } ?? false)
                       || EnglishForms.regularized(f, base: b)
        case "fr": return !FrenchVerbs.forms(of: b).isEmpty && FrenchVerbs.tags(of: f, infinitive: b).isEmpty
                       && FrenchForms.nominal(f, base: b).isEmpty
        default: return false
        }
    }

    /// - Parameters:
    ///   - listed: a dictionary has the word as it is written, as a form that leads to another's entry: a form in use,
    ///     whatever the rules of spelling make of it ("ageing", "monies", "kidnaped").
    ///   - said: whether the base's own entries have it as a noun, as a verb (nil: they say neither) — asked where that
    ///     is all that tells the word's readings apart.
    public static func tags(of form: String, base: String, language: String?, context: String? = nil, range: NSRange? = nil,
                            listed: Bool = false, said: (() -> (noun: Bool, verb: Bool)?)? = nil) -> [String] {
        var f = Fold.punctuation(form).trimmingCharacters(in: .whitespaces).lowercased()
        let b = Fold.punctuation(base).trimmingCharacters(in: .whitespaces).lowercased()
        var range = range
        // "j'aime" is aime, "j'" its subject: the sentence is read from there. ("presqu'îles" is a word of its own,
        // presqu'île's plural.)
        if !b.contains("'"), let tail = WordAt.splitElision(f) {
            f = tail
            if let c = context, let r = range, NSMaxRange(r) <= (c as NSString).length {
                let n = (tail as NSString).length
                let narrowed = NSRange(location: NSMaxRange(r) - n, length: n)
                if n < r.length, Fold.punctuation((c as NSString).substring(with: narrowed)).lowercased() == tail { range = narrowed }
            }
        }
        guard !f.isEmpty, !b.isEmpty, f != b, !f.contains(" "), !b.contains(" ") else { return [] }
        let around = context.flatMap { c in range.map { Around(text: c, range: $0, language: language) } }
        switch language {
        case "en": return english(f, base: b, around: around, name: isCapital(form), listed: listed, said: said)
        case "fr": return french(f, base: b, around: around)
        default: return []
        }
    }

    /// The spelling alone says an English word is no form of its base: it puts an ending on it, and is none of the
    /// spellings English allows there ("stoped" of stop, "studyed", "loveing"). Not so where only the stress, or the
    /// sound of a letter, refutes it ("occured", "watchs"): there the analysis is asked, which has its slips — the page
    /// asks the Mac's spelling too before it says such a word stands for another.
    public static func spellingRefutes(_ form: String, base: String) -> Bool {
        let f = Fold.punctuation(form).trimmingCharacters(in: .whitespaces).lowercased()
        let b = Fold.punctuation(base).trimmingCharacters(in: .whitespaces).lowercased()
        guard !f.isEmpty, f != b, !f.contains(" "), !b.contains(" ") else { return false }
        return EnglishForms.misspelt(f, base: b, name: isCapital(form))?.sure == true
    }

    /// What an irregular verb's past made as a regular one's stands for — "catched": caught, catch's past tense — with
    /// what that is to the verb, as the sentence uses it ("They goed home": went, the past tense; "have goed": gone, the
    /// participle; alone, both). Nil for a form in use ("caught"; "lighted", "dreamed", which are also the verb's), and for
    /// a word of its own ("singed", singe's).
    public static func standard(of form: String, base: String, language: String?, context: String? = nil,
                                range: NSRange? = nil) -> (forms: [String], tags: [String])? {
        guard language == "en" || language == nil else { return nil }
        let f = Fold.punctuation(form).trimmingCharacters(in: .whitespaces).lowercased()
        let b = Fold.punctuation(base).trimmingCharacters(in: .whitespaces).lowercased()
        let around = context.flatMap { c in range.map { Around(text: c, range: $0, language: "en") } }
        guard EnglishForms.regularized(f, base: b), let parts = EnglishForms.principalParts(of: b) else {
            // A regular form with its ending put on as English does not — "studyed", "loveing", "stoped", "occured":
            // the form it stands for ("studied"), with what that is to the word (the review of e2174df, H02).
            guard !f.isEmpty, f != b, !f.contains(" "), !b.contains(" "),
                  let m = EnglishForms.misspelt(f, base: b, name: isCapital(form)) else { return nil }
            // (Only an adjective or an adverb has degrees: "runer" is no comparative of run.)
            if m.ending == .er || m.ending == .est {
                guard m.forms.contains(where: { EnglishForms.hasDegrees(b, form: $0, around: nil) }) else { return nil }
            }
            return (m.forms, EnglishForms.narrowed(m.ending.tags, form: m.forms[0], around: around))
        }
        let tags = EnglishForms.narrowed(["past historic participle"], form: f, around: around)
        var forms: [String] = []
        for t in tags {
            let these = t == "past" ? parts.past : t == "past participle" ? parts.participle : parts.past + parts.participle
            for x in these where !forms.contains(x) { forms.append(x) }
        }
        // (Past tense and participle the same, "caught": one word, both.)
        return forms.isEmpty ? nil : (forms, tags)
    }

    /// A word written with a capital first: a name, or the first of its sentence.
    static func isCapital(_ word: String) -> Bool {
        Fold.punctuation(word).trimmingCharacters(in: .whitespaces).first?.isUppercase == true
    }

    /// The irregular verb an English word is a learner's past of — "catched": catch; "writed": write — if it is one.
    public static func learnersPast(of word: String) -> String? {
        let f = Fold.punctuation(word).trimmingCharacters(in: .whitespaces).lowercased()
        guard f.count > 3, f.hasSuffix("ed"), !f.contains(" ") else { return nil }
        // ("goed": go, a stem of two letters, which the rules of endings leave alone.)
        let stem = String(f.dropLast(2))
        var bases = [stem, String(f.dropLast())]
        if stem.hasSuffix("i") { bases.append(String(stem.dropLast()) + "y") }
        if stem.count >= 3, let last = stem.last, stem.dropLast().last == last { bases.append(String(stem.dropLast())) }
        return bases.first { EnglishForms.regularized(f, base: $0) }
    }

    // MARK: Around

    /// The sentence the word was read in, and where.
    struct Around {
        let text: String
        let range: NSRange
        let language: String?

        /// The words before the word in its sentence, nearest first, lower case: "j'" for "j'ai", "have" for "'ve".
        /// - Parameter clause: only those after the last comma ("Pierre, mange ta soupe !" has none).
        func before(_ n: Int, clause: Bool = false) -> [String] {
            let ns = text as NSString
            guard range.location <= ns.length else { return [] }
            let start = max(0, range.location - 160)
            var head = ns.substring(with: NSRange(location: start, length: range.location - start)).lowercased()
                .replacingOccurrences(of: "’", with: "'")
            if let cut = head.lastIndex(where: { ".!?;:\n".contains($0) || (clause && $0 == ",") }) { head = String(head[head.index(after: cut)...]) }
            if language == "en" {
                for (c, full) in [("n't", " not"), ("'ve", " have"), ("'re", " are"), ("'m", " am"), ("'d", " had"), ("'s", " is"), ("'ll", " will")] {
                    head = head.replacingOccurrences(of: c, with: full)
                }
            }
            return Array(Around.words(in: head).suffix(n).reversed())
        }

        /// The words of a piece of text in their order: "j'" and "ai" for "j'ai".
        static func words(in head: String) -> [String] {
            var words: [String] = []
            for w in head.components(separatedBy: CharacterSet.letters.union(CharacterSet(charactersIn: "'")).inverted) where !w.isEmpty {
                // "j'ai" → "j'", "ai".
                if let i = w.firstIndex(of: "'"), i != w.startIndex {
                    words.append(String(w[...i]))
                    let rest = w[w.index(after: i)...].trimmingCharacters(in: CharacterSet(charactersIn: "'"))
                    if !rest.isEmpty { words.append(rest) }
                } else {
                    let t = w.trimmingCharacters(in: CharacterSet(charactersIn: "'"))
                    if !t.isEmpty { words.append(t) }
                }
            }
            return words
        }

        /// The parts of its sentence before the word that commas set apart, nearest first, each in its words, nearest
        /// first: "Allez, Pierre, mange !" has [], ["pierre"], ["allez"].
        var partsBefore: [[String]] {
            let ns = text as NSString
            guard range.location <= ns.length else { return [] }
            let start = max(0, range.location - 160)
            var head = ns.substring(with: NSRange(location: start, length: range.location - start)).lowercased()
                .replacingOccurrences(of: "’", with: "'")
            if let cut = head.lastIndex(where: { ".!?;:\n".contains($0) }) { head = String(head[head.index(after: cut)...]) }
            return head.components(separatedBy: CharacterSet(charactersIn: ",，")).reversed().map { Array(Around.words(in: $0).reversed()) }
        }

        /// The rest of its sentence after the word, lower case, its end mark with it: "-moi, s'il te plaît !".
        var sentenceAfter: String { sentenceAfterAsWritten.lowercased() }
        /// … with its capitals.
        var sentenceAfterAsWritten: String {
            let ns = text as NSString
            let end = NSMaxRange(range)
            guard end <= ns.length else { return "" }
            let s = ns.substring(with: NSRange(location: end, length: min(240, ns.length - end))).replacingOccurrences(of: "’", with: "'")
            if let cut = s.firstIndex(where: { ".!?\n".contains($0) }) { return String(s[...cut]) }
            return s
        }

        /// The words before, nearest first, with what the sentence uses each as ("keep" a verb in "keep you posted").
        /// - Parameter clause: only those after the last comma.
        func taggedBefore(_ n: Int, clause: Bool = false) -> [(word: String, tag: NLTag?)] {
            placedBefore(n, clause: clause).map { ($0.word, $0.tag) }
        }
        /// … and where each begins in the text (UTF-16).
        func placedBefore(_ n: Int, clause: Bool = false) -> [(word: String, tag: NLTag?, at: Int)] {
            guard let r = Range(range, in: text) else { return [] }
            return Morphology.wordsBefore(r, in: text, language: language, count: n, clause: clause)
        }
        /// The rest of its sentence after the word, read with a pronoun in the place of everything from `start` to the
        /// word's end (`Morphology.restOfSentence`).
        func rest(from start: Int, read pronoun: String) -> [(word: String, tag: NLTag?)] {
            Morphology.restOfSentence(after: NSRange(location: start, length: Swift.max(0, NSMaxRange(range) - start)), in: text, read: pronoun,
                                      language: language ?? "en")
                // ("If the phone rings I cannot hear it": two words, written as one.)
                .flatMap { $0.word == "cannot" ? [("can", .verb), ("not", .adverb)] : [$0] }
        }

        /// The word's base form as the analysis reads the sentence, lower case.
        var lemma: String? {
            guard let r = Range(range, in: text) else { return nil }
            return Morphology.lemma(of: String(text[r]), in: text, range: r, language: language)?.lowercased()
        }

        /// A word of parts right before it says what a thing is like: "first-degree burns", "rough-legged hawks", "land-to-sea
        /// breezes" — not "My mother-in-law lives here", "The T-shirt costs a lot".
        var followsACompoundAdjective: Bool {
            let ns = text as NSString, start = Swift.max(0, range.location - 40)
            guard range.location > 0, range.location <= ns.length, ns.character(at: range.location - 1) == 32 else { return false }
            let parts = (ns.substring(with: NSRange(location: start, length: range.location - 1 - start)).lowercased()
                .split(separator: " ").last.map(String.init) ?? "").split(separator: "-").map(String.init)
            guard parts.count > 1, let first = parts.first, let last = parts.last, parts.allSatisfy({ $0.allSatisfy { $0.isLetter || $0.isNumber } }) else { return false }
            if last.count > 3, last.hasSuffix("ed") { return true }
            if parts.count == 3, parts[1] == "to" { return true }
            return EnglishForms.compoundMeasures.contains(last) && (first.first?.isNumber == true || Phrases.numberWords.contains(first) || EnglishForms.compoundHeads.contains(first))
        }

        /// A comma stands right after the word.
        var isBeforeAComma: Bool { let ns = text as NSString; return NSMaxRange(range) < ns.length && ns.character(at: NSMaxRange(range)) == 44 }

        /// A name, or another word with a capital, stands right after it: "stars Tom Hanks".
        var isBeforeACapital: Bool {
            (text as NSString).substring(from: Swift.min(NSMaxRange(range), (text as NSString).length)).drop { $0 == " " || $0 == "\u{00A0}" }.first?.isUppercase == true
        }

        /// The word after it, with what the sentence uses it as ("is" in "The Tudor rose is…").
        var next: (word: String, tag: NLTag?)? {
            let ns = text as NSString
            func scalar(_ i: Int) -> Unicode.Scalar? { i < ns.length ? Unicode.Scalar(ns.character(at: i)) : nil }
            var i = NSMaxRange(range)
            guard let c = scalar(i), c == " " || c == "\u{00A0}" else { return nil }
            while let c = scalar(i), c == " " || c == "\u{00A0}" { i += 1 }
            var j = i
            while let c = scalar(j), CharacterSet.letters.contains(c) || c == "'" || c == "’" { j += 1 }
            guard j > i, let r = Range(NSRange(location: i, length: j - i), in: text) else { return nil }
            return (String(text[r]).lowercased(), Morphology.lexicalClass(in: text, range: r, language: language))
        }

        /// The words after it in its sentence, with what the sentence uses each as, up to `n` ("also appears").
        func after(_ n: Int) -> [(word: String, tag: NLTag?)] {
            let ns = text as NSString
            func scalar(_ i: Int) -> Unicode.Scalar? { i < ns.length ? Unicode.Scalar(ns.character(at: i)) : nil }
            var out: [(word: String, tag: NLTag?)] = []
            var i = NSMaxRange(range)
            while out.count < n {
                guard let c = scalar(i), c == " " || c == "\u{00A0}" else { break }
                while let c = scalar(i), c == " " || c == "\u{00A0}" { i += 1 }
                var j = i
                while let c = scalar(j), CharacterSet.letters.contains(c) || c == "'" || c == "’" { j += 1 }
                guard j > i, let r = Range(NSRange(location: i, length: j - i), in: text) else { break }
                out.append((String(text[r]).lowercased(), Morphology.lexicalClass(in: text, range: r, language: language)))
                i = j
            }
            return out
        }

        /// What the sentence uses the word as: noun, verb, adjective…
        var lexicalClass: NLTag? {
            guard let r = Range(range, in: text) else { return nil }
            return Morphology.lexicalClass(in: text, range: r, language: language)
        }
    }

    // MARK: English

    static func english(_ f: String, base b: String, around: Around?, name: Bool = false, listed: Bool = false,
                        said: (() -> (noun: Bool, verb: Bool)?)? = nil) -> [String] {
        var tags = (EnglishForms.irregular[f] ?? []).filter { $0.base == b }.map(\.tags)
        // (A prefixed verb's form as its core's: "retook", retake's past tense. F02)
        if tags.isEmpty { tags = EnglishForms.prefixedTags(f, base: b) }
        if tags.isEmpty {
            // An irregular verb's past made as a regular one's ("catched", "goed") is no form of it: `standard` says what is.
            guard !EnglishForms.regularized(f, base: b) else { return [] }
            tags = EnglishForms.regular(f, base: b, name: name, listed: listed)
            // Only an adjective or an adverb has degrees: "podcaster" is no comparative of podcast.
            if tags == ["comparative"] || tags == ["superlative"], !EnglishForms.hasDegrees(b, form: f, around: around) { tags = [] }
        }
        guard !tags.isEmpty else { return [] }
        var seen = Set<String>()
        return EnglishForms.narrowed(tags, form: f, around: around, said: said).filter { seen.insert($0).inserted }
    }

    // MARK: French

    static func french(_ f: String, base b: String, around: Around?) -> [String] {
        let verb = FrenchVerbs.tags(of: f, infinitive: b)
        if !verb.isEmpty { return FrenchForms.narrowed(verb, around: around) }
        return FrenchForms.nominal(f, base: b)
    }
}

/// English forms: the irregular ones by a list, the others by their endings.
enum EnglishForms {
    /// Irregular verbs: the base form, the past tense, the past participle ("/" between two in use).
    static let verbs = """
    arise arose arisen,awake awoke awoken,be was/were been,bear bore borne/born,beat beat beaten,become became become,begin began begun,\
    behold beheld beheld,bend bent bent,bet bet bet,bid bid bid,bind bound bound,bite bit bitten,bleed bled bled,\
    blow blew blown,break broke broken,breed bred bred,bring brought brought,broadcast broadcast broadcast,build built built,\
    burn burnt/burned burnt/burned,burst burst burst,buy bought bought,cast cast cast,catch caught caught,choose chose chosen,\
    cling clung clung,come came come,cost cost cost,creep crept crept,cut cut cut,deal dealt dealt,dig dug dug,\
    dive dove/dived dived,do did done,draw drew drawn,dream dreamt/dreamed dreamt/dreamed,drink drank drunk,drive drove driven,\
    dwell dwelt dwelt,eat ate eaten,fall fell fallen,feed fed fed,feel felt felt,fight fought fought,find found found,\
    flee fled fled,fling flung flung,fly flew flown,forbid forbade forbidden,forecast forecast forecast,foresee foresaw foreseen,\
    forget forgot forgotten,forgive forgave forgiven,freeze froze frozen,get got got/gotten,give gave given,go went gone,\
    grind ground ground,grow grew grown,hang hung/hanged hung/hanged,have had had,hear heard heard,hide hid hidden,hit hit hit,\
    hold held held,hurt hurt hurt,keep kept kept,kneel knelt knelt,know knew known,lay laid laid,lead led led,\
    lean leant/leaned leant/leaned,leap leapt/leaped leapt/leaped,learn learnt/learned learnt/learned,leave left left,\
    lend lent lent,let let let,lie lay lain,light lit lit,lose lost lost,make made made,mean meant meant,meet met met,\
    mislead misled misled,mistake mistook mistaken,misunderstand misunderstood misunderstood,overcome overcame overcome,\
    oversee oversaw overseen,overtake overtook overtaken,overthrow overthrew overthrown,pay paid paid,prove proved proven/proved,\
    put put put,quit quit quit,read read read,rebuild rebuilt rebuilt,redo redid redone,repay repaid repaid,rewrite rewrote rewritten,\
    rid rid rid,ride rode ridden,ring rang rung,rise rose risen,run ran run,say said said,see saw seen,seek sought sought,\
    sell sold sold,send sent sent,set set set,sew sewed sewn/sewed,shake shook shaken,shed shed shed,shine shone shone,\
    shoot shot shot,show showed shown/showed,shrink shrank/shrunk shrunk,shut shut shut,sing sang sung,sink sank/sunk sunk,sit sat sat,\
    slay slew slain,sleep slept slept,slide slid slid,sling slung slung,slit slit slit,smell smelt/smelled smelt/smelled,\
    sow sowed sown/sowed,speak spoke spoken,speed sped sped,spell spelt/spelled spelt/spelled,spend spent spent,\
    spill spilt/spilled spilt/spilled,spin spun spun,spit spat spat,split split split,spoil spoilt/spoiled spoilt/spoiled,\
    spread spread spread,spring sprang/sprung sprung,stand stood stood,steal stole stolen,stick stuck stuck,sting stung stung,\
    stink stank stunk,stride strode stridden,strike struck struck,string strung strung,strive strove striven,swear swore sworn,\
    sweep swept swept,swell swelled swollen/swelled,swim swam swum,swing swung swung,take took taken,teach taught taught,\
    tear tore torn,tell told told,think thought thought,throw threw thrown,thrust thrust thrust,tread trod trodden,\
    undergo underwent undergone,understand understood understood,undertake undertook undertaken,undo undid undone,\
    uphold upheld upheld,upset upset upset,wake woke woken,wear wore worn,weave wove woven,weep wept wept,win won won,\
    wind wound wound,withdraw withdrew withdrawn,withhold withheld withheld,withstand withstood withstood,wring wrung wrung,\
    write wrote written,forsake forsook forsaken,smite smote smitten,sneak sneaked/snuck sneaked/snuck,\
    plead pleaded/pled pleaded/pled
    """

    /// Verbs made of a word and an irregular verb, conjugated as that verb is: "babysit" (babysat), "proofread" (proofread),
    /// "troubleshoot" (troubleshot), "handwrite", "breastfeed", "forgo" (forwent, forgone), "partake". A list — the first
    /// part, then the verb —, for nothing in the spelling tells them from the words that only end so, or are regular all
    /// the same: "visit" is no sitting and "target" no getting, "thread", "dread" and "bread" no reading; "highlight",
    /// "grandstand", "welcome" are made of an irregular verb and have highlighted, grandstanded, welcomed; "podcasted" and
    /// "telecasted" are in use. (None was known: "babysitted" was babysit's past tense on a page that says "babysat", and
    /// "babysat" only "a form of" it — the review of 002d542, G03.)
    static let compounds: [String: (prefix: String, core: String)] = {
        let list = """
        baby sit,house sit,proof read,lip read,sight read,trouble shoot,hand write,type write,ghost write,sky write,co write,\
        breast feed,spoon feed,bottle feed,force feed,for go,for swear,for bear,for do,par take,off set,in set,type set,\
        sub let,in lay,way lay,gain say,nay say,sooth say,brow beat,spell bind,jail break,house break,back slide,\
        cross breed,in breed,inter breed,inter weave,inter cut,cross cut,back bite,frost bite,ham string,counter sink,\
        sight see,type cast
        """
        var m: [String: (prefix: String, core: String)] = [:]
        for pair in list.split(separator: ",") {
            let p = pair.split(separator: " ").map(String.init)
            if p.count == 2 { m[p[0] + p[1]] = (p[0], p[1]) }
        }
        return m
    }()

    /// Each irregular verb's past tenses and past participles, as `verbs` lists them ("go": went; gone).
    static let parts: [String: (past: [String], participle: [String])] = {
        var m: [String: (past: [String], participle: [String])] = [:]
        for line in verbs.split(separator: ",") {
            let p = line.split(separator: " ").map { $0.split(separator: "/").map(String.init) }
            guard p.count == 3, let base = p[0].first else { continue }
            m[base] = (p[1], p[2])
        }
        return m
    }()

    /// Pasts made as a regular verb's that are in use beside an irregular verb's own, or are another verb's of the same
    /// spelling: "lighted", "speeded", "shined" (polished), "ringed" (encircled), "lied" (told a lie), "teared" (up),
    /// "winded" (out of breath), "costed" (its cost worked out) — as the dictionaries list them.
    static let inUseToo: Set<String> = ["awaked", "bended", "betted", "broadcasted", "costed", "dwelled", "flied", "forecasted",
                                        "kneeled", "leaded", "lied", "lighted", "quitted", "ridded", "ringed", "shined", "slayed",
                                        "speeded", "spitted", "stringed", "strived", "teared", "treaded", "waked", "weaved", "winded"]

    /// Those of `inUseToo` that are another verb's, or a word of their own — "winded" (out of breath), "lied" (told a lie),
    /// "flied" (a ball, out), "stringed" (an instrument) —, which a verb made with the irregular one does not have:
    /// "unwinded", "underlied", "overflied", "restringed" are learners'.
    static let ofAnotherVerb: Set<String> = ["flied", "lied", "stringed", "winded"]

    /// An irregular verb's past made as a regular one's: "catched", "goed", "writed", "swimmed" — a learner's, and no form
    /// of the verb. (Not "dreamed", "learned", which `verbs` lists, nor those `inUseToo` names.) A prefixed verb's as its
    /// core's: "retaked" as "taked", "overeated" as "eated".
    static func regularized(_ f: String, base b: String) -> Bool {
        if parts[b] == nil, let (p, core) = prefixed(b) {
            guard f.hasPrefix(p) else { return false }
            let rest = String(f.dropFirst(p.count))
            // (Another verb's past is not the made one's: "winded" is of the wind that leaves one out of breath, and
            // "unwinded" of none — unwound.)
            return regularized(rest, base: core) || (ofAnotherVerb.contains(rest) && pastMadeRegular(rest, base: core))
        }
        guard parts[b] != nil, !inUseToo.contains(f), !(irregular[f] ?? []).contains(where: { $0.base == b }) else { return false }
        return pastMadeRegular(f, base: b)
    }

    /// A past made of a verb as a regular one's is, by a rule of the ending "-ed" — its own or not: "catched", "writed"
    /// and "writeed", "flyed" and "flied", "runned"; and "runed", "swimed", the ending put on as it is, where that is
    /// no word the analysis knows ("sited" is site's, "wined" wine's) nor the past so made of an irregular verb in "-e"
    /// ("rided" is ride's before it could be rid's).
    static func pastMadeRegular(_ f: String, base b: String) -> Bool {
        let c = Array(b)
        guard c.count >= 2, let last = c.last, !notForms.contains(f) else { return false }
        let stem = String(b.dropLast())
        let shape = c.count >= 3 && !vowels.contains(last) && !"wxy".contains(last) && vowels.contains(c[c.count - 2])
            && !vowels.contains(c[c.count - 3])
        if f == b + "ed" { return !(shape && syllableCount(b) == 1) || (analysed(f) == nil && principalParts(of: b + "e") == nil) }
        if last == "e", f == b + "d" { return true }
        if last == "y", !vowels.contains(c[c.count - 2]), f == stem + "ied" { return true }
        if shape, f == b + String(last) + "ed" { return true }
        return last == "c" && f == b + "ked"
    }

    /// The prefixes an irregular verb takes and stays irregular with: "retake" (retook, retaken), "overeat", "oversleep",
    /// "outdo", "misread", "foretell", "unwind", "beget". (Not known, "retaked" was retake's past tense, "overeated"
    /// overeat's — while the page under it said "retook": the review of 9dcfabb, F02.)
    static let prefixes = ["over", "under", "out", "mis", "fore", "with", "pre", "re", "un", "be", "up"]
    /// Verbs of their own, regular, that are made so: "relay" (relayed), "belay", "retread" (a tyre: retreaded), "behave",
    /// "output" (outputted), "belie" (belied: of the lie one tells).
    static let regularOfTheirOwn: Set<String> = ["relay", "belay", "retread", "behave", "output", "belie"]

    /// An irregular verb with a prefix, and its core: "retake" — re, take; one of `compounds` ("babysit": baby, sit); one
    /// written with a hyphen, which says where the verb begins ("spoon-feed": spoon-, feed; "re-lay", which has re-laid
    /// where "relay" has relayed). Nil for one `verbs` lists itself ("undertake"), and for those `regularOfTheirOwn` names.
    static func prefixed(_ b: String) -> (prefix: String, core: String)? {
        guard parts[b] == nil, !regularOfTheirOwn.contains(b) else { return nil }
        if let made = compounds[b] { return made }
        if let hyphen = b.lastIndex(of: "-") {
            let core = String(b[b.index(after: hyphen)...])
            return parts[core] != nil ? (String(b[...hyphen]), core) : nil
        }
        for p in prefixes where b.hasPrefix(p) {
            let core = String(b.dropFirst(p.count))
            if core.count >= 2, parts[core] != nil { return (p, core) }
        }
        return nil
    }

    /// A verb's past tenses and past participles: its own, as `verbs` lists them; a prefixed one's, its core's with the
    /// prefix ("retake": retook; retaken).
    static func principalParts(of b: String) -> (past: [String], participle: [String])? {
        if let own = parts[b] { return own }
        guard let (p, core) = prefixed(b), let c = parts[core] else { return nil }
        return (c.past.map { p + $0 }, c.participle.map { p + $0 })
    }

    /// What a prefixed irregular verb's form is to it, as its core's is to the core: "retook" retake's past tense, as
    /// "took" is take's; "overeaten" overeat's participle.
    static func prefixedTags(_ f: String, base b: String) -> [String] {
        guard let (p, core) = prefixed(b), f.hasPrefix(p) else { return [] }
        return (irregular[String(f.dropFirst(p.count))] ?? []).filter { $0.base == core }.map(\.tags)
    }

    /// A word of one syllable that ends in one vowel and one consonant: its last letter is doubled before an ending
    /// ("stop": stopped, stopping; "big": bigger) — so "writed" is no form of writ, nor "hoped" of hop.
    static func doubles(_ word: String) -> Bool {
        endsVowelConsonant(Array(word.lowercased())) && syllableCount(word) == 1
    }

    /// A word that ends in one vowel and one consonant, the consonant no w, x or y: "stop", "open", "begin" — and
    /// "quit", "equip", whose u is the q's. Not "crayon", "layer", "kayak", whose y is the vowel's before it.
    static func endsVowelConsonant(_ c: [Character]) -> Bool {
        guard c.count >= 3, let last = c.last, !vowels.contains(last), !"wxy".contains(last), vowels.contains(c[c.count - 2]) else { return false }
        let third = c[c.count - 3]
        if third == "y", c.count >= 4, vowels.contains(c[c.count - 4]) { return false }
        return !vowels.contains(third) || (third == "u" && c.count >= 4 && c[c.count - 4] == "q")
    }

    /// Other irregular forms, with what they are.
    static let others: [(String, String, String)] = {
        var m: [(String, String, String)] = [
            ("am", "be", "first-person singular present"), ("is", "be", "third-person singular present"), ("are", "be", "present"),
            ("was", "be", "past"), ("were", "be", "past"), ("been", "be", "past participle"), ("being", "be", "present participle"),
            ("has", "have", "third-person singular present"), ("had", "have", "past historic participle"),
            ("does", "do", "third-person singular present"), ("did", "do", "past"), ("done", "do", "past participle"),
            ("better", "good", "comparative"), ("best", "good", "superlative"), ("better", "well", "comparative"),
            ("best", "well", "superlative"), ("worse", "bad", "comparative"), ("worst", "bad", "superlative"),
            ("worse", "badly", "comparative"), ("worst", "badly", "superlative"), ("worse", "ill", "comparative"),
            ("worst", "ill", "superlative"), ("less", "little", "comparative"), ("least", "little", "superlative"),
            ("more", "much", "comparative"), ("most", "much", "superlative"), ("more", "many", "comparative"),
            ("most", "many", "superlative"), ("further", "far", "comparative"), ("furthest", "far", "superlative"),
            ("farther", "far", "comparative"), ("farthest", "far", "superlative"), ("elder", "old", "comparative"),
            ("eldest", "old", "superlative"),
        ]
        let plurals = """
        men man,women woman,children child,feet foot,teeth tooth,mice mouse,geese goose,people person,oxen ox,lice louse,\
        dice die,leaves leaf,lives life,wives wife,knives knife,halves half,wolves wolf,shelves shelf,selves self,calves calf,\
        loaves loaf,thieves thief,elves elf,scarves scarf,hooves hoof,data datum,criteria criterion,phenomena phenomenon,\
        analyses analysis,crises crisis,theses thesis,hypotheses hypothesis,bases basis,axes axis,cacti cactus,fungi fungus,\
        nuclei nucleus,radii radius,stimuli stimulus,alumni alumnus,curricula curriculum,media medium,bacteria bacterium,\
        appendices appendix,indices index,matrices matrix,vertices vertex
        """
        for pair in plurals.split(separator: ",") {
            let p = pair.split(separator: " ").map(String.init)
            if p.count == 2 { m.append((p[0], p[1], "plural")) }
        }
        return m
    }()

    /// Each irregular form, with the words it is a form of and what it is to each.
    static let irregular: [String: [(base: String, tags: String)]] = {
        var m: [String: [(base: String, tags: String)]] = [:]
        func add(_ form: String, _ base: String, _ tags: String) {
            guard form != base, !(m[form] ?? []).contains(where: { $0.base == base && $0.tags == tags }) else { return }
            m[form, default: []].append((base, tags))
        }
        for line in verbs.split(separator: ",") {
            let p = line.split(separator: " ").map { $0.split(separator: "/").map(String.init) }
            guard p.count == 3, let base = p[0].first else { continue }
            let past = p[1], participle = p[2]
            for f in Set(past + participle) {
                let a = past.contains(f), b = participle.contains(f)
                add(f, base, a && b ? "past historic participle" : a ? "past" : "past participle")
            }
        }
        // (A made verb's, as its core's: "babysat" is babysit's, "forwent" forgo's, "handwritten" handwrite's.)
        for (base, made) in compounds.sorted(by: { $0.key < $1.key }) {
            for (f, entries) in m.sorted(by: { $0.key < $1.key }) {
                for e in entries where e.base == made.core { add(made.prefix + f, base, e.tags) }
            }
        }
        for (f, b, t) in others { add(f, b, t) }
        return m
    }()

    /// The verbs made with an irregular one that a word is a past tense or a participle of, which the analysis of the
    /// word may not know: "handwrote" is handwrite's, "unwound" unwind's, "re-laid" re-lay's.
    static func madeBases(of form: String) -> [String] {
        var out = (irregular[form] ?? []).filter { compounds[$0.base] != nil && $0.tags.contains("past") }.map(\.base)
        var firsts = prefixes
        if let hyphen = form.lastIndex(of: "-") { firsts.insert(String(form[...hyphen]), at: 0) }
        for p in firsts where form.hasPrefix(p) {
            for core in verbBases(of: String(form.dropFirst(p.count))) where parts[core] != nil {
                let base = p + core
                if let made = prefixed(base), made.prefix == p, made.core == core, !out.contains(base) { out.append(base) }
            }
        }
        return out
    }

    static let vowels: Set<Character> = ["a", "e", "i", "o", "u"]

    /// Words of their own that look like another's form: "feed" is not fee's past, nor "need" nee's.
    static let notForms: Set<String> = ["feed", "need", "seed", "weed", "deed", "reed", "heed", "bleed", "breed", "speed", "creed",
                                        "greed", "steed", "tweed", "bed", "shed", "wed", "red", "news", "series", "species"]

    /// An adjective's or an adverb's: the sentence uses the word as one, or the base form alone is one.
    static func hasDegrees(_ base: String, form: String, around: FormTags.Around?) -> Bool {
        // "-er" and "-est" make the degrees of short words: one syllable, or two ending in -y, -ow, -le, -er, -et
        // ("big", "happy", "narrow", "simple", "clever", "quiet") — not "podcast", "upload", "comment".
        let syllables = syllableCount(base)
        guard syllables <= 1 || (syllables == 2 && ["y", "ow", "le", "er", "et"].contains { base.hasSuffix($0) }) else { return false }
        if let around {
            let lemma = around.lemma
            // The analysis reads it as the base form's: "a bigger house" (big), "cleverer" (clever, though it calls
            // it a noun).
            if lemma == base.lowercased() { return true }
            // A word it does not know ("the vlogger"), or one it reads as a noun or a verb of its own ("a teacher").
            guard lemma != nil else { return false }
            if let used = around.lexicalClass { return used == .adjective || used == .adverb }
        }
        // Alone: the analysis must read it as the base form's degree where only a degree would stand ("It is bigger
        // than that": big; "vlogger" it does not know).
        let frame = form.hasSuffix("st") ? "It is the \(form) of all." : "It is \(form) than that."
        guard let r = frame.range(of: form) else { return false }
        return Morphology.lemma(of: form, in: frame, range: r, language: "en")?.lowercased() == base.lowercased()
    }

    /// Groups of vowels, a final silent "e" left out: "code" 1, "happy" 2, "simple" 2, "podcast" 2.
    static func syllableCount(_ word: String) -> Int {
        let vowels = Set("aeiouy")
        var n = 0, previous = false
        for ch in word.lowercased() {
            let v = vowels.contains(ch)
            if v, !previous { n += 1 }
            previous = v
        }
        if word.hasSuffix("e"), !word.hasSuffix("le"), !word.hasSuffix("ee"), n > 1 { n -= 1 }
        return max(n, 1)
    }

    // MARK: Regular forms

    /// The endings a regular word takes: the plural's and the third person's, the past's, the participle's in "-ing",
    /// the comparative's, the superlative's.
    enum Ending: CaseIterable {
        case s, ed, ing, er, est

        /// What a form with it is to its base: both a plural and a verb's third person for "-s" (the sentence tells
        /// them apart), both a past tense and a participle for "-ed".
        var tags: [String] {
            switch self {
            case .s: return ["plural", "third-person singular present"]
            case .ed: return ["past historic participle"]
            case .ing: return ["present participle"]
            case .er: return ["comparative"]
            case .est: return ["superlative"]
            }
        }

        /// As it is written after a base it changes nothing in.
        var plain: String {
            switch self {
            case .s: return "s"
            case .ed: return "ed"
            case .ing: return "ing"
            case .er: return "er"
            case .est: return "est"
            }
        }
    }

    /// Verbs in "-ge" that may keep their e before "-ing": "ageing", "bingeing", "whingeing" — and "routeing", as British
    /// spelling tells it from routing. Two keep it always: "singeing", "swingeing" (singing and swinging are others').
    static let keepsE: Set<String> = ["age", "binge", "hinge", "tinge", "twinge", "whinge", "route"]
    static let alwaysKeepsE: Set<String> = ["singe", "swinge"]

    /// What the system's analysis of English makes of a word read alone, lower case: the word it is a form of
    /// ("studied": study), the word itself or another spelling of it where it knows it and reduces it no further
    /// ("travelled"), nil where it knows no such word ("studyed", "occured").
    static func analysed(_ word: String) -> String? {
        analysedLock.lock()
        if let hit = analysedWords[word] { analysedLock.unlock(); return hit }
        analysedLock.unlock()
        let lemma = Morphology.lemma(of: word, in: word, range: word.startIndex..<word.endIndex, language: "en")?.lowercased()
        analysedLock.lock()
        if analysedWords.count > 4096 { analysedWords.removeAll() }
        analysedWords[word] = .some(lemma)
        analysedLock.unlock()
        return lemma
    }
    private static let analysedLock = NSLock()
    private static var analysedWords: [String: String?] = [:]

    /// Of several spellings the rules cannot choose among, those the analysis knows — all of them where it knows
    /// them all, or none.
    static func known(among forms: [String]) -> [String] {
        let known = forms.filter { analysed($0) != nil }
        return known.isEmpty ? forms : known
    }

    /// The forms a word makes with an ending, as English spells them: "studies", "studied", "studying"; "loved",
    /// "loving"; "stopped"; "watches"; "panicked"; "dying" (die) and "dyeing" (dye). Several where two spellings are in
    /// use ("travelled", "traveled"; "buses", "busses"; "cueing", "cuing") — and where the spelling alone cannot tell
    /// (whether a word of several syllables doubles its last letter is its stress's to say: "occurred", "opened";
    /// whether one in -o or -ch takes "-es": "heroes", "photos", "stomachs"), those of them the analysis knows.
    /// - Parameter possible: every spelling the rules allow, whatever the analysis makes of them: what is not among
    ///   them is misspelt by the spelling alone ("stoped", "studyed" — not "occured", which only the stress refutes).
    static func made(_ b: String, _ ending: Ending, possible: Bool = false) -> [String] {
        let c = Array(b)
        guard c.count >= 2, let last = c.last else { return [] }
        let stem = String(b.dropLast()), before = c[c.count - 2]
        // ("soliloquy": its u is the q's.)
        let consonantY = last == "y" && (!vowels.contains(before) || (before == "u" && c.count >= 3 && c[c.count - 3] == "q"))
        let one = syllableCount(b) == 1
        switch ending {
        case .s:
            if consonantY { return [stem + "ies"] }
            if last == "s" || last == "z", endsVowelConsonant(c) {
                // "quizzes"; "buses" and "busses", "gases" and "gasses"; "topazes", "atlases" — "focusses", where the
                // analysis knows it.
                let doubled = b + String(last) + "es"
                if one { return last == "s" ? [b + "es", doubled] : [doubled] }
                return possible || analysed(doubled) != nil ? [b + "es", doubled] : [b + "es"]
            }
            if last == "s" || last == "z" || last == "x" || b.hasSuffix("sh") { return [b + "es"] }
            // What the spelling does not tell, the analysis does where it reads one as the word's: "watches" —
            // "stomachs", whose ch is a k; "heroes", "photos" — "echoes" and "echos"; "taxis" — and "taxies".
            func read(_ forms: [String]) -> [String] { possible ? forms : forms.filter { analysed($0) == b } }
            if b.hasSuffix("ch") { let r = read([b + "es", b + "s"]); return r.isEmpty ? [b + "es", b + "s"] : r }
            if last == "o" { let r = read([b + "s", b + "es"]); return r.isEmpty ? [b + "s", b + "es"] : r }
            if last == "i" { return [b + "s"] + read([b + "es"]) }
            return [b + "s"]
        case .ed:
            if last == "e" { return [b + "d"] }
            if consonantY { return [stem + "ied"] }
            return joined(c, "ed", hard: true, possible: possible)
        case .ing:
            if b.hasSuffix("ie") { return [String(b.dropLast(2)) + "ying"] }
            if last == "e" {
                if b.hasSuffix("ee") || b.hasSuffix("oe") || b.hasSuffix("ye") { return [b + "ing"] }
                // ("cueing" and "cuing", "queueing" and "queuing": words of that one sound — "arguing", "issuing".)
                let sounds = c.reduce(into: (n: 0, vowel: false)) { r, ch in
                    let v = vowels.contains(ch) || ch == "y"
                    if v, !r.vowel { r.n += 1 }
                    r.vowel = v
                }.n
                if alwaysKeepsE.contains(b) { return [b + "ing"] }
                if (b.hasSuffix("ue") && sounds == 1) || keepsE.contains(b) { return [stem + "ing", b + "ing"] }
                return [stem + "ing"]
            }
            return joined(c, "ing", hard: true, possible: possible)
        case .er, .est:
            let suffix = ending.plain
            if last == "e" { return [b + String(suffix.dropFirst())] }
            // ("happier" — "drier" and "dryer", "shyer" and "shier".)
            if consonantY { return one ? [stem + "i" + suffix, b + suffix] : [stem + "i" + suffix] }
            return joined(c, suffix, possible: possible)
        }
    }

    /// A base that ends in no "e", nor in "y" after a consonant, with an ending that begins with a vowel.
    /// - Parameter hard: a verb's ending, before which a c is kept hard by a k ("panicked" — not "chicer").
    static func joined(_ c: [Character], _ suffix: String, hard: Bool = false, possible: Bool = false) -> [String] {
        let b = String(c), last = c[c.count - 1]
        let plain = b + suffix, doubled = b + String(last) + suffix
        func known(among forms: [String]) -> [String] { possible ? forms : Self.known(among: forms) }
        if last == "c" {
            // A k keeps the c hard after a vowel ("panicked", "picnicking"); after a consonant either is written
            // ("arced", "synced" — "zincked"). An adjective's is left as it is ("chicer").
            guard hard else { return [plain] }
            let kept = b + "k" + suffix
            return vowels.contains(c[c.count - 2]) ? [kept] : known(among: [plain, kept])
        }
        if endsVowelConsonant(c) {
            // "stopped", "bigger": one syllable.
            if syllableCount(b) == 1 { return [doubled] }
            // More: the stress says ("occurred", "preferring" — "opened", "visiting"), which the spelling does not tell
            // — but after a doubled letter "-er" and "-en" have none ("cluttered", "offering", "flattened").
            if endsUnstressed(c) { return [plain] }
            // British spelling doubles an l whatever the stress ("travelled", beside "traveled").
            if last == "l" { return !possible && analysed(doubled) != nil && analysed(plain) == nil ? [doubled] : [plain, doubled] }
            return known(among: [plain, doubled])
        }
        // ("fuel", "dial", "equal": two vowels that are two syllables, and British spelling doubles the l all the same.)
        if last == "l", c.count >= 3, ["ue", "ia", "ua"].contains(String(c[(c.count - 3)...(c.count - 2)])) { return [plain, doubled] }
        return [plain]
    }

    /// A word in "-er" or "-en" after a doubled letter: its last syllable has no stress, and its last letter is never
    /// doubled ("clutter", "offer", "flatten").
    static func endsUnstressed(_ c: [Character]) -> Bool {
        c.count >= 4 && c[c.count - 3] == c[c.count - 4] && !vowels.contains(c[c.count - 3]) && c[c.count - 2] == "e"
            && (c[c.count - 1] == "r" || c[c.count - 1] == "n")
    }

    /// The ending a word puts on a base, whether or not it joins them as English does: "studied" and "studyed" both put
    /// "-ed" on study, "stopped" and "stoped" on stop; "loving" and "loveing" put "-ing" on love; "studies", "studys"
    /// and "studyes" "-s" on study. Nil: the word is the base with none of them.
    static func attempt(_ f: String, base b: String) -> Ending? {
        let c = Array(b)
        guard c.count >= 2, let last = c.last, f != b, !notForms.contains(f) else { return nil }
        let order: [Ending] = [.s, .ed, .ing, .er, .est]
        if let right = order.first(where: { made(b, $0).contains(f) }) { return right }
        let stem = String(b.dropLast()), doubled = b + String(last)
        // (A last letter doubled: a word's that ends as those that double do, or in the letters written both ways.)
        let doubles = endsVowelConsonant(c) || "lsz".contains(last)
        return order.first { ending in
            if ending == .s {
                return f == b + "s" || f == b + "es" || (f == doubled + "es" && (last == "s" || last == "z")) || (last == "y" && f == stem + "ies")
            }
            let suffix = ending.plain
            if f == b + suffix || (doubles && f == doubled + suffix) { return true }
            // (An e left out where it stays — "seing", "dying" of dye —, or the ending's own left out after it.)
            if last == "e", f == stem + suffix || f == b + String(suffix.dropFirst()) { return true }
            if last == "y", f == stem + "i" + suffix { return true }
            if last == "c", ending == .ed || ending == .ing, f == b + "k" + suffix { return true }
            return ending == .ing && b.hasSuffix("ie") && f == String(b.dropLast(2)) + "ying"
        }
    }

    /// A plural in "-ves" the list of irregular forms does not have, which the analysis reads as the word's:
    /// "housewives", "werewolves", "dwarves" — not "believes", which is no plural of belief.
    static func isPluralInVes(_ f: String, base b: String, listed: Bool = false) -> Bool {
        guard f.hasSuffix("ves") else { return false }
        let made = b.hasSuffix("fe") ? String(b.dropLast(2)) + "ves" : b.hasSuffix("f") ? String(b.dropLast()) + "ves" : ""
        return f == made && (listed || analysed(f) == b)
    }

    /// What a regular form is to its base, by its ending — where the ending is put on as English does: "studied" is
    /// study's past, "studyed" nothing (`misspelt` says what it stands for). A spelling the rules do not make is the
    /// base's form all the same where the analysis reads it as that: "singeing", "eying", "bused".
    /// Words of their own that look like another's form: "feed" is not fee's past, nor "need" nee's.
    /// (Any joint was taken for a form: the base with the ending as it is, and the base changed as another would be.
    /// "studyed" was study's past tense, "loveing" love's participle, "studyes" its third person — the review of
    /// e2174df, H02.)
    /// - Parameters:
    ///   - name: the word is written with a capital: a name's plural keeps its y ("the two Germanys").
    ///   - listed: a dictionary gives the word as a form of this one: a spelling in use, whatever the rules make of it
    ///     ("kidnaped", "focussed", "alkalies", "surveilled").
    static func regular(_ f: String, base b: String, name: Bool = false, listed: Bool = false) -> [String] {
        guard b.count >= 2, !notForms.contains(f) else { return [] }
        if isPluralInVes(f, base: b, listed: listed) { return ["plural"] }
        guard let ending = attempt(f, base: b) else { return [] }
        if made(b, ending).contains(f) { return ending.tags }
        // (What the analysis reads as the word's — but a last letter doubled where no stress allows it: it has
        // "declutterred", and no "decluttered".)
        let c = Array(b)
        if analysed(f) == b, !(endsUnstressed(c) && f == b + String(c[c.count - 1]) + ending.plain) { return ending.tags }
        if name, ending == .s, f == b + "s" { return ending.tags }
        if listed { return ending.tags }
        return []
    }

    /// What a word that puts an ending on its base as English does not stands for: the base's form with that ending
    /// ("studyed": studied; "loveing": loving; "stoped": stopped; "occured": occurred; "watchs": watches) — those the
    /// analysis knows, so that no form is offered that may not exist ("whys" is no whies). Nil for a form rightly made,
    /// for a word that puts no ending on the base, and for an irregular verb's past, which is its own (`regularized`).
    /// - Returns: `sure`: the spelling alone says so — the word is none of the spellings the rules allow ("stoped",
    ///   "studyed", "loveing"). Not so where the analysis chose among them ("occured": the stress doubles the r,
    ///   "watchs": its ch is no k), and it has its slips: it has "declutterred", and no "decluttered".
    static func misspelt(_ f: String, base b: String, name: Bool = false) -> (ending: Ending, forms: [String], sure: Bool)? {
        guard b.count >= 2, let ending = attempt(f, base: b), regular(f, base: b, name: name).isEmpty else { return nil }
        if ending == .ed, principalParts(of: b) != nil { return nil }
        // (Known as a word, whoever's the analysis says it is, read alone: "lives" is life's to it, "worried" its own.)
        let forms = made(b, ending).filter { analysed($0) != nil }
        return forms.isEmpty ? nil : (ending, forms, !made(b, ending, possible: true).contains(f))
    }

    /// The verbs an irregular form is a past tense or participle of ("broken": break).
    static func verbBases(of form: String) -> [String] {
        var seen = Set<String>()
        return (irregular[form] ?? []).filter { $0.tags.contains("past") }.map(\.base).filter { seen.insert($0).inserted }
    }

    /// A past participle: an irregular verb's, or a form in "-ed" ("written", "verified").
    static func isPastParticiple(_ word: String) -> Bool {
        let w = word.lowercased()
        if let known = irregular[w] { return known.contains { $0.tags == "past participle" || $0.tags == "past historic participle" } }
        return endsAsAPast(w)
    }
    /// "Stopped", "agreed" — not "need", "speed".
    static func endsAsAPast(_ w: String) -> Bool {
        w.count > 3 && w.hasSuffix("ed") && (!w.hasSuffix("eed") || ["agreed", "disagreed", "freed", "decreed", "guaranteed", "refereed"].contains(w))
    }

    /// "left", the side — which the analysis takes for leave's past: after an article or a possessive ("on the left",
    /// "to your left"), after a verb of turning or keeping to a side ("turn left", "keep left", "bear left", "go left",
    /// "look left", "swipe left"), from one side to the other ("from left to right", "right to left").
    static func isSide(_ around: FormTags.Around) -> Bool {
        let before = around.before(3), after = around.after(2).map(\.word)
        if after.count == 2, after[0] == "to", after[1] == "right", before.first == "from" { return true }
        if before.count >= 2, before[0] == "to", before[1] == "right" { return true }
        guard let previous = before.first else { return false }
        if ["the", "a", "my", "your", "his", "its", "our", "their"].contains(previous) { return true }
        // ("on her left" — not "found her left for dead".)
        if previous == "her" { return before.count > 1 && sideBefore.contains(before[1]) }
        // "turn sharp left", "bear slightly left".
        let verb = before.count > 1 && sideAdverbs.contains(previous) ? before[1] : previous
        // (Not what was left out, behind, over: "She looked left out".)
        return sideVerbs.contains(verb) && !(after.first.map { leftWith.contains($0) } ?? false)
    }
    static let sideBefore: Set<String> = ["on", "to", "at", "from", "by", "over", "toward", "towards", "near", "off"]
    static let sideAdverbs: Set<String> = ["sharp", "sharply", "slightly", "hard", "immediately", "straight", "then", "just", "far", "further"]
    static let sideVerbs: Set<String> = ["turn", "turns", "turned", "turning", "keep", "keeps", "kept", "keeping", "bear", "bears", "bore",
                                         "bearing", "go", "goes", "went", "going", "gone", "look", "looks", "looked", "looking",
                                         "swipe", "swipes", "swiped", "swiping", "veer", "veers", "veered", "veering", "swerve",
                                         "swerves", "swerved", "swerving", "steer", "steers", "steered", "steering", "scroll",
                                         "scrolls", "scrolled", "scrolling", "move", "moves", "moved", "moving"]
    static let leftWith: Set<String> = ["out", "behind", "over", "alone", "for", "unsaid", "undone", "untouched", "unattended",
                                        "open", "standing", "off", "with", "without"]

    /// Pasts that are verbs of their own as well, far less used than as the past ("found": to found; "saw": to saw) — or
    /// no verb of their own, which the analysis leaves as they are where it reads a verb ("bit": the mosquito bit me).
    /// Not those whose own verb is as common: "lay", "bore", "wound".
    static let pastFirst: Set<String> = ["found", "saw", "fell", "felt", "ground", "smelt", "spat", "dove", "rose", "lit",
                                         "left", "meant", "hid", "led", "bit"]
    /// … those of them that are no verb of their own, which the analysis may read as the thing where they are the past: "The
    /// dog bit my arm" has a noun for it. There what is done it to follows (`objectFollows`) — "The drill bit broke" has none.
    static let pastOnly: Set<String> = ["bit"]
    /// The word after is what something is done to: one of "me", "him", or the first word of a thing's name ("my arm", "the
    /// postman").
    static func objectFollows(_ around: FormTags.Around) -> Bool {
        guard let next = around.next?.word else { return false }
        return objects.contains(next) || possessives.contains(next) || indefinites.contains(next) || ["a", "an", "the", "you", "it"].contains(next)
    }

    /// The word follows its subject or an auxiliary: "I found", "who saw", "the price of oil fell", "had found", "was
    /// found" — not an article, an adjective or an object ("a felt hat", "gave me a red rose", "bought an electric saw").
    /// The analysis's own reading of the word is no guide: it makes "rose" a verb in "a red rose".
    static func followsSubject(_ around: FormTags.Around) -> Bool {
        let words = around.taggedBefore(10)
        var k = 0
        while k < words.count, between.contains(words[k].word) || words[k].tag == .adverb { k += 1 }
        guard k < words.count else { return false }
        let w = words[k]
        let names: Set<NLTag> = [.noun, .personalName, .placeName, .organizationName]
        let next = around.next
        let nounNext = next.map { n in n.tag.map { names.contains($0) } == true && !indefinites.contains(n.word) } ?? false
        let ns = around.text as NSString
        let word = NSMaxRange(around.range) <= ns.length ? Fold.punctuation(ns.substring(with: around.range)).lowercased() : ""
        // "What color rose should I buy?": a question's auxiliary and subject come after it.
        let ahead = around.after(2)
        if ahead.count == 2, auxiliaries.contains(ahead[0].word) || beForms.contains(ahead[0].word) || haveForms.contains(ahead[0].word),
           ["i", "you", "he", "she", "we", "they", "it"].contains(ahead[1].word) { return false }
        if subjects.contains(w.word) || haveForms.contains(w.word) || beForms.contains(w.word) { return true }
        if w.word.hasPrefix("'") || w.word.hasPrefix("’") {
            // "I've found", "she's found", "they'd felt": a participle after them — not "It's rose" (no participle), nor
            // before a mark ("It's felt, not leather", "It's felt-lined"), nor "are" and a noun ("They're felt tips").
            let mark = around.sentenceAfter.first.map { ",.;:!?-".contains($0) } ?? false
            let are = w.word.hasSuffix("re")
            if isPastParticiple(word), !mark, !(are && nounNext) {
                if w.tag == .verb { return true }
                // (Not a possessive's "'s": "John's saw is broken" — but "The cat's found a mouse".)
                if w.word.hasSuffix("s"), let n = next, n.tag.map({ [.determiner, .pronoun].contains($0) }) == true || indefinites.contains(n.word) { return true }
            }
        }
        // "the dog that found the bone", "what fell from the sky" — not "that saw", where "that" is its determiner: before
        // a noun ("that felt hat"), after a verb ("I planted that rose"), a question's ("Which saw is yours?").
        if ["that", "which", "what"].contains(w.word), w.tag == .pronoun, !nounNext {
            if k + 1 < words.count, let t = words[k + 1].tag, names.contains(t) || t == .pronoun { return true }
            let auxiliaryNext = next.map { beForms.contains($0.word) || haveForms.contains($0.word) || auxiliaries.contains($0.word) || $0.tag == .verb } ?? false
            if w.word != "that", !auxiliaryNext { return true }
        }
        // "He tripped and fell", "She smiled and felt relief", "He lost his balance and fell": a second past of the same
        // subject — not "measure and saw the boards", "cut and fell trees", "weeding and rose pruning".
        if ["and", "or", "but"].contains(w.word) {
            if k + 1 < words.count, words[k + 1].tag == .verb { return isPast(words[k + 1].word) }
            if next.map({ n in n.tag.map { [.determiner, .pronoun, .adverb, .adjective, .preposition, .noun].contains($0) } ?? false }) ?? true {
                var p = k + 1
                while p < min(words.count, k + 6), words[p].tag != .verb, !clauseStarts.contains(words[p].word) { p += 1 }
                if p < words.count, words[p].tag == .verb, isPast(words[p].word) { return true }
            }
        }
        guard let tag = w.tag, names.contains(tag), !objects.contains(w.word) else { return false }
        // Back over the noun's phrase ("the very old price of oil") to what stands before it: nothing, or a word that
        // begins a clause ("when the sun rose"), not a verb or a preposition whose object it is.
        var p = k + 1, nouns = 1
        while p < words.count {
            let x = words[p]
            if let t = x.tag, names.contains(t) { nouns += 1; p += 1; continue }
            if let t = x.tag, [.adjective, .determiner, .number, .adverb].contains(t) { p += 1; continue }
            // ("The company's profits rose", "John's dog found a bone".)
            if x.word == "of" || possessives.contains(x.word) || x.word == "'s" || x.word == "’s" { p += 1; continue }
            break
        }
        // One noun before it, then a verb of its own (an adverb, or a phrase of a preposition, between at most): the word
        // is that noun's head ("The Tudor rose is…", "The Tudor rose also appears", "The red rose in her hair was…", "Wool
        // felt is soft") — not "The sun rose early", "Mary felt betrayed", "Shares fell following the news", nor "All Tom
        // found was a note".
        if p >= words.count, nouns == 1, words.last?.word != "all" {
            let after = around.after(7)
            // (The analysis may take "is" for an adverb.)
            var v = after.firstIndex { $0.tag != .adverb || beForms.contains($0.word) || haveForms.contains($0.word) || auxiliaries.contains($0.word) } ?? after.endIndex
            var phrase = false
            if v < after.count, after[v].tag == .preposition, !["than", "as"].contains(after[v].word) {
                v += 1
                while v < after.count, v < 6, let t = after[v].tag, [.determiner, .adjective, .noun, .number].contains(t) || possessives.contains(after[v].word) { v += 1 }
                phrase = true
            }
            if v < after.count {
                let x = after[v]
                let finite = beForms.contains(x.word) || haveForms.contains(x.word) || auxiliaries.contains(x.word)
                // ("A red rose means love", "The tea rose blooms in May": a verb the analysis takes for a plural — after
                // "rose" and "fell", which take no object; not "The sun rose hours later".)
                let third = !phrase && x.tag == .noun && x.word.hasSuffix("s") && !x.word.hasSuffix("ss") && ["rose", "fell"].contains(word)
                    && !measures.contains(x.word) && !Phrases.amounts.contains(x.word)
                if finite || third || (!phrase && x.tag == .verb && !x.word.hasSuffix("ing") && !isPastParticiple(x.word)) { return false }
            }
        }
        guard p < words.count else { return true }
        // "Have the police found anything?": a question's "have" before its subject.
        if haveForms.contains(words[p].word), p + 1 >= words.count || questionWords.contains(words[p + 1].word)
            || clauseStarts.contains(words[p + 1].word) { return true }
        return clauseStarts.contains(words[p].word) || words[p].tag == .conjunction
    }
    /// What a rise or a fall is measured in: "rose hours later", "fell points".
    static let measures: Set<String> = ["seconds", "minutes", "hours", "days", "weeks", "months", "years", "decades", "centuries",
                                        "times", "percent", "points", "degrees", "meters", "metres", "feet", "inches", "yards", "miles",
                                        "kilometers", "kilometres", "centimeters", "centimetres", "places", "notches", "levels", "steps",
                                        "floors", "stories", "storeys", "pounds", "dollars", "euros", "cents", "pence", "ranks", "spots"]
    /// Pronouns the analysis may take for nouns: "He looked around and saw nobody".
    static let indefinites: Set<String> = ["nobody", "nothing", "nowhere", "somebody", "someone", "something", "anybody", "anyone",
                                           "anything", "everybody", "everyone", "everything", "none"]
    static let objects: Set<String> = ["me", "him", "her", "us", "them"]
    static let possessives: Set<String> = ["my", "your", "his", "her", "its", "our", "their"]
    static let clauseStarts: Set<String> = ["and", "but", "or", "nor", "so", "yet", "then", "when", "while", "whilst", "after", "before",
                                            "because", "since", "until", "till", "as", "if", "though", "although", "once", "that",
                                            "where", "whereas", "unless", "whether", "what"]

    /// Only a base form can stand here: after "to", a modal, or "do" ("to found a school", "will saw the logs").
    static func baseFormBefore(_ around: FormTags.Around) -> Bool {
        let words = around.before(3).filter { $0 != "not" }
        guard let w = words.first else { return false }
        // "You'd better saw it straight", "I'd rather walk".
        if w == "better" || w == "rather", words.count > 1, ["had", "would"].contains(words[1]) { return true }
        return w == "to" || auxiliaries.contains(w)
    }

    /// Words after which "have" and its subject change places: "Never have I felt so alive".
    static let inverting: Set<String> = ["never", "rarely", "seldom", "neither", "nor", "only", "hardly", "scarcely", "little"]

    /// A past tense: "tripped", "heard", "ate".
    static func isPast(_ w: String) -> Bool {
        if let known = irregular[w], known.contains(where: { $0.base != w && ($0.tags == "past" || $0.tags == "past historic participle") }) { return true }
        return endsAsAPast(w)
    }

    static let haveForms: Set<String> = ["have", "has", "had", "having"]
    static let beForms: Set<String> = ["be", "am", "is", "are", "was", "were", "been", "being"]
    static let getForms: Set<String> = ["get", "gets", "got", "gotten", "getting"]
    static let subjects: Set<String> = ["i", "you", "he", "she", "it", "we", "they", "who"]
    static let auxiliaries: Set<String> = ["do", "does", "did", "will", "would", "can", "could", "shall", "should", "may", "might", "must"]
    static let questionWords: Set<String> = ["what", "where", "why", "how", "when", "who", "whom", "whose", "which", "so", "now",
                                             "well", "oh", "yes", "no", "please"]
    /// Verbs that take an object and the state it is in: "keep you posted", "want it finished", "had it fixed", "found
    /// it closed", "consider it done".
    static let objectAndState: Set<String> = [
        "keep", "keeps", "kept", "keeping", "want", "wants", "wanted", "wanting", "get", "gets", "got", "gotten", "getting",
        "have", "has", "had", "having", "need", "needs", "needed", "needing", "like", "likes", "liked", "prefer", "prefers",
        "preferred", "leave", "leaves", "left", "leaving", "find", "finds", "found", "finding", "make", "makes", "made",
        "making", "consider", "considers", "considered", "order", "orders", "ordered",
    ]
    /// Words that may stand between an auxiliary and the participle ("has not yet seen").
    static let between: Set<String> = ["not", "n't", "never", "just", "already", "also", "always", "ever", "still", "only", "even", "really",
                                       "recently", "yet", "since", "often", "once", "all", "both"]

    /// Those that stand before a verb alone, after whoever does it: "John still lives here" — not "members only events".
    static let still: Set<String> = ["still", "also", "always", "never", "already", "often", "ever", "really", "just"]

    /// The analyses the sentence leaves: "-ed" after "have" or "be" is the participle, right after its subject the
    /// past tense; "-s" is the plural of a noun, the third person of a verb. Without a sentence, the word alone says
    /// what it can. A word its own entries have as a noun alone has no third person, a verb alone no plural (`said`):
    /// the analysis, given nothing but the word, takes "abacuses", "flowcharts" and "soliloquies" for verbs.
    static func narrowed(_ tags: [String], form: String, around: FormTags.Around?,
                         said: (() -> (noun: Bool, verb: Bool)?)? = nil) -> [String] {
        var out: [String] = []
        for t in tags {
            if t == "past historic participle", let around {
                out.append(contentsOf: pastOrParticiple(around) ?? [t])
            } else {
                out.append(t)
            }
        }
        if out.contains("plural"), out.contains("third-person singular present") {
            if let base = said?(), base.noun != base.verb {
                return out.filter { $0 != (base.noun ? "third-person singular present" : "plural") }
            }
            // (What the one before it does, whatever a tagger takes the word for: "The bus stops outside my house" was
            // read as a noun's plural.)
            if let around, case let third = thirdPerson(around), third != .open {
                return out.filter { $0 != (third.isVerb ? "plural" : "third-person singular present") }
            }
            let c = around?.lexicalClass ?? Morphology.lexicalClass(in: form, range: form.startIndex..<form.endIndex, language: "en")
            if c == .noun { out.removeAll { $0 == "third-person singular present" } }
            if c == .verb { out.removeAll { $0 == "plural" } }
        }
        return out
    }

    // MARK: A thing and what it does

    /// The thing named right before a word: "the city bus" before "stopped" in "Then the city bus stopped".
    struct Thing {
        /// The words of its name, nearest first ("bus", "city", "the"), what the sentence uses each as, where each begins (UTF-16).
        let name: [(word: String, tag: NLTag?, at: Int)]
        /// The words of the clause before its name, nearest first ("then"), and where each begins.
        let rest: [(word: String, tag: NLTag?, at: Int)]
        /// The numbers in its name that say what one is like, by their place in it: "the 10-piece set", "a four-point plan", "the $10 device", "the
        /// 1973 act", "the iPhone 18 Pro".
        var measures: Set<Int> = []
        /// The thing itself: "bus".
        var word: String { name[0].word }
        var start: Int { name[name.count - 1].at }
        /// One of its kind ("a", "this", "every"), and which one or whose ("the", "my", "Tom's").
        var isOne: Bool { name.dropFirst().contains { ["a", "an", "this", "that", "each", "every", "another", "one"].contains($0.word) } }
        var isKnown: Bool { name.dropFirst().contains { $0.word == "the" || possessives.contains($0.word) || $0.word.hasPrefix("'") || $0.word.hasPrefix("’") } }
        /// Several of them: "a few phone", "two", "both", "these" — not the "5" of "the number 5 bus".
        var isSeveral: Bool {
            name.indices.dropFirst().contains { i in
                let w = name[i].word
                // (Not "many an evening".)
                if ["few", "dozen", "couple", "several", "many", "both", "these", "those", "various", "numerous"].contains(w) { return !["a", "an"].contains(name[i - 1].word) }
                return name[i].tag == .number && w != "one" && !measures.contains(i)
                    && !(i + 1 < name.count && ["number", "no", "line", "route", "platform", "gate", "flight", "channel"].contains(name[i + 1].word))
            }
        }
    }
    /// - Parameter passing: so many words right before the word are none of its name ("still").
    static func thingBefore(_ around: FormTags.Around, passing: Int = 0) -> Thing? {
        let before = Array(around.placedBefore(10 + passing, clause: true).dropFirst(passing))
        guard before.first?.tag == .noun else { return nil }
        // A time said before the name is none of it: "This morning trains were late", "Every year heart attacks kill thousands".
        func when(_ i: Int) -> Bool {
            guard Phrases.whens.contains(before[i].word), i + 1 < before.count else { return false }
            let w = before[i + 1].word
            return Phrases.timeOpeners.contains(w) || w == "any" || Phrases.timePrepositions.contains(w)
        }
        var k = 1
        while k < before.count, k <= 5, !when(k), case let (w, tag, _) = before[k],
              Phrases.determiners.contains(w) || Phrases.quantifiers.contains(w) || (["'s", "’s", "'", "’"].contains(w) && tag != .verb)
                || tag.map({ [.determiner, .adjective, .noun, .number].contains($0) }) == true {
            // ("He knows that milk runs through…", "the rooms that shop assistants sleep in": what opens the clause.)
            if w == "that", k + 1 < before.count { break }
            // (No name has a plural after its noun: "The plant manufactures plastic buttons", which a tagger takes for one.)
            // (Nor one before two nouns more, of which the first is what they do: "Footballers use shin guards".)
            if tag == .noun, isSeveral(w), k >= 2 || (k + 1 < before.count && (before[k + 1].tag == .noun || before[k + 1].word == "that")) { return nil }
            k += 1
            // (Its article begins the name, but for "all the", "both the": "In winter the bus stops here" is the bus.)
            if ["the", "a", "an"].contains(w) || possessives.contains(w), k == before.count || !Phrases.quantifiers.contains(before[k].word) { break }
        }
        let name = Array(before.prefix(k)), written = around.text as NSString
        let measures = name.indices.dropFirst().filter { i in
            guard name[i].tag == .number else { return false }
            let end = name[i].at + (name[i].word as NSString).length
            return (end < written.length && ["-", "‑"].contains(written.substring(with: NSRange(location: end, length: 1))))
                || (name[i].at > 0 && ["$", "£", "€"].contains(written.substring(with: NSRange(location: name[i].at - 1, length: 1))))
                || Int(name[i].word).map { (1500...2100).contains($0) } == true || (i + 1 < name.count && name[i + 1].tag == .noun)
        }
        return Thing(name: name, rest: Array(before.dropFirst(k)), measures: Set(measures))
    }

    /// Whether a clause has a verb for the thing named before it, a word after that name set aside with it: "The bus stops near
    /// my house | are closed" has one, and the bus stops are things; "The bus stops | outside my house." has none, and stopping
    /// is what the bus does. Neither can be told where another clause may begin ("The bus stops and the passengers get off").
    /// `likely`: one it may have, right after, that may be a noun as well — "The exam results shock parents", "The team needs help".
    /// `perhaps`: a word that may be one, after what says where or when they are — "The bus stops near the school close at night".
    enum OwnVerb { case found, likely, missing, unsure, perhaps }
    /// - Parameters:
    ///   - rest: the clause after them, read with a pronoun in their place (`FormTags.Around.rest`): "We close at six" for
    ///     "The coffee shops close at six", where "close" is no verb to the system's analysis.
    ///   - opened: a word of when, if or why begins the clause: "When the bus stops, get off".
    ///   - named: the words written with a capital, a name's.
    /// What names people and is a verb too, besides `Phrases.someones`: "school heads", "ski guides".
    static let whoTheyAre: Set<String> = ["heads", "guides", "stars", "hands", "cooks", "chiefs", "models", "stewards", "scouts", "tutors", "ushers", "rebels", "champions", "recruits",
                                          "escorts", "butchers", "fans", "spies", "pages", "clerks", "rangers"]
    static func ownVerb(in rest: [(word: String, tag: NLTag?)], opened: Bool = false, named: Set<String> = [], ofPeople: Bool = false) -> OwnVerb {
        let auxiliary = beForms.union(haveForms).union(auxiliaries).union(["'re", "'ve", "'ll", "'d", "ca", "wo"])
        // A verb several things, or one after "does" or "let", may have: none in "-s" ("when it rains"), nor in "-ing".
        func finite(_ i: Int) -> Bool {
            guard i < rest.count else { return false }
            let (w, tag) = rest[i]
            if w == "be" { return true }
            if isDoing(w) || noVerbs.contains(w) || ["been", "am", "is", "was", "has", "does", "'s"].contains(w) { return false }
            // ("The cook uses can openers".)
            if w == "can", i + 1 < rest.count, rest[i + 1].tag == .noun, rest[i + 1].word.hasSuffix("s"), !rest[i + 1].word.hasSuffix("ss") { return false }
            if auxiliary.contains(w) { return tag != .noun }
            // ("Two guests left early": an adverb to a tagger — "with nothing left over".)
            if w == "left", tag == .adverb, i > 0, rest[i - 1].tag == .noun, i + 1 < rest.count, !["over", "behind", "and", "or", ","].contains(rest[i + 1].word) { return true }
            // ("The bus stops at the town square too": the end of a place's name, a verb to a tagger.)
            if i > 2, endsNames.contains(w), rest[i - 1].tag == .noun, Phrases.determiners.contains(rest[i - 2].word), Phrases.prepositions.contains(rest[i - 3].word),
               i + 1 == rest.count || [".", "!", "?", ",", "too", "twice", "again", "down"].contains(rest[i + 1].word) || Phrases.placePrepositions.contains(rest[i + 1].word) { return false }
            // ("The coffee shops in the south vanished", "The side doors at the back closed": "the south vanished" is one thing to a tagger.)
            if i > 2, tag != .verb, isPast(w), rest[i - 2].word == "the", [.adjective, .adverb].contains(rest[i - 1].tag ?? .otherWord),
               !(i + 1 < rest.count && [.noun, .adjective].contains(rest[i + 1].tag ?? .otherWord)) { return true }
            // (A participle within what it does: "his supposed skills", "the hormone not bound to proteins", "a house built in 1970".)
            // (Not after its own subject, "where we met", nor before whom it does it to, "worried him".)
            if i > 0, isPastParticiple(w), !EnglishForms.subjects.contains(rest[i - 1].word),
               !(i + 1 < rest.count && ["me", "him", "us", "them"].contains(rest[i + 1].word)), rest[..<i].contains(where: { $0.tag != .adverb && !between.contains($0.word) }) { return false }
            // (Nor after an adverb of its own, before a thing's name: "The shop stocks freshly baked bread", "The firm makes specially designed shoes".)
            if i > 0, isPastParticiple(w), !ofTheWhole.contains(rest[i - 1].word), rest[i - 1].word.hasSuffix("ly") || ["well", "all", "both", "only", "newly"].contains(rest[i - 1].word),
               i + 1 < rest.count, [.noun, .adjective].contains(rest[i + 1].tag ?? .otherWord) || (rest[i + 1].word == "and" && i + 2 < rest.count && isPastParticiple(rest[i + 2].word)) { return false }
            // ("Did it last long?" — not "Did it stop last night?")
            if w == "last", rest[..<i].allSatisfy({ $0.tag == .adverb }) { return isDone(i, in: rest) || !(i + 1 < rest.count && Phrases.whens.contains(rest[i + 1].word)) }
            // ("The side effects really matter", "The bus stops still work": after a word that stands before a verb alone, though a tagger has a
            // noun there. "Just" may stand before a thing: "The plant needs just water". Not "Anna stays always calm with us".)
            if i > 0, tag != .verb, rest[i - 1].word != "just", still.contains(rest[i - 1].word), isVerbToo(w), !w.hasSuffix("s"),
               tag != .adjective || !soToo.contains(w) || ["open", "close"].contains(w) { return true }
            if isAfterOnly(i, in: rest) || isOfANumber(i, in: rest) { return true }
            // ("The street lights usually cause trouble", "The road signs both need paint" — "The shop sells both water and wine".)
            if i > 0, tag != .verb, !w.hasSuffix("s"), !isDoing(w), howOften.contains(rest[i - 1].word) && isVerbToo(w) && (tag != .adjective || mayTakeOne(w, tag, after: rest[i - 1].word))
                || (rest[i - 1].word.hasSuffix("ly") && (i == 1 || rest[i - 2].tag == .noun) && i + 1 < rest.count && rest[i + 1].tag == .noun && lone(w) == .verb && mayTakeOne(w, tag, after: rest[i - 1].word))
                || (i == 1 && ["all", "both"].contains(rest[0].word) && (lone(w) == .verb || w == "close")) { return true }
            // ("Their phone calls upset everyone" — "The school needs money everyone wants".)
            if i == 0, [.noun, .adjective].contains(tag ?? .otherWord), !w.hasSuffix("s"), rest.count > 2, ["everyone", "everybody"].contains(rest[1].word), isVerbToo(w),
               [".", "!", "?", ","].contains(rest[2].word) || Phrases.prepositions.contains(rest[2].word) { return true }
            // ("The night shifts tire me", a noun to a tagger.)
            if tag == .noun, !w.hasSuffix("s"), i == 0 || rest[i - 1].tag == .noun, i + 1 < rest.count, ["me", "him", "us", "them"].contains(rest[i + 1].word) { return true }
            // ("The phone calls to remember help nobody", "The road signs lying around need work", "The bus stops to avoid surprised us", things to a tagger — not
            // "in need of care", "the last matter", "its subject matter".)
            if i > 0, tag != .verb, isDone(i, in: rest) || (isPast(w) && i + 1 < rest.count && ["me", "him", "us", "them"].contains(rest[i + 1].word)),
               case let before = rest[i - 1], ![.determiner, .number].contains(before.tag ?? .otherWord), !Phrases.determiners.contains(before.word),
               // (Nor whoever or whatever else does it in a clause of its own: "The letter claims workers last longer", "The judge rules not all shops need help".)
               !(isSeveral(before.word) && rest[..<(i - 1)].allSatisfy { [.noun, .adjective, .number, .determiner, .adverb].contains($0.tag ?? .otherWord) && !Phrases.determiners.contains($0.word) }),
               !["no", "in", "of", "at", "to", "with", "without"].contains(before.word), !(w == "matter" && (before.tag == .adjective || (before.tag == .noun && !isSeveral(before.word) && !endsATime(i - 1, in: rest)))) { return true }
            guard tag == .verb, !w.hasSuffix("s") || w.hasSuffix("ss") else { return false }
            // (Right after the pronoun it takes these for verbs too: "We outside my house".)
            return !(i == 0 && (Phrases.prepositions.contains(w) || Phrases.placePrepositions.contains(w) || Phrases.placeAdverbs.contains(w)
                || Phrases.clauseOpeners.contains(w) || Phrases.particles.contains(w) || ["past", "opposite", "next", "me", "home", "back", "away"].contains(w)))
        }
        func adverbsPassed(_ i: Int) -> Int {
            var i = i
            while i < rest.count, rest[i].tag == .adverb || between.contains(rest[i].word) || ["\"", "“", "”"].contains(rest[i].word) { i += 1 }
            return i
        }
        let subjects: Set<String> = ["i", "he", "she", "it", "we", "they", "you"], ends: Set<String> = [".", "!", "?", ";", ":"]
        let pauses: Set<String> = [",", "—", "–", "-", "--"], joins: Set<String> = ["and", "or", "but", "nor", "so", "yet"]
        /// Someone there, whatever says which or how many: "most guests", "old men", "three small boys", "hundreds of fans", "one of them", "no one".
        func isSomeone(_ j: Int) -> Bool {
            var k = j
            while k + 1 < rest.count, k < j + 4, [.determiner, .number, .adjective].contains(rest[k].tag ?? .otherWord) || Phrases.quantifiers.contains(rest[k].word)
                || (rest[k].word == "of" && k > j) || (rest[k + 1].word == "of" && crowds.contains(rest[k].word)) { k += 1 }
            return Phrases.namesSomeone(rest[k].word)
                || (k > j && (rest[k - 1].word == "of" ? ["us", "you", "them"].contains(rest[k].word) : rest[k - 1].word == "no" && rest[k].word == "one"))
        }
        /// What "and" goes on with, from its next word: another thing the one before does ("The bus stops and waits"), or another
        /// clause ("The phone rings and nobody answers") — or one more thing, and their verb ("The phone calls and emails were
        /// leaked", "The rocker arms and rotating lobes create friction"). nil where either may be.
        func joined(_ i: Int) -> OwnVerb {
            // ("The price rises and longer waits have annoyed customers": how the next are, an adverb to a tagger.)
            let much = i + 1 < rest.count && rest[i].tag == .adverb && isSeveral(rest[i + 1].word) && (["more", "less", "most"].contains(rest[i].word)
                || (rest[i].word.hasSuffix("er") && !["never", "ever", "later", "earlier", "sooner", "after", "over", "under", "together", "however", "rather", "either"].contains(rest[i].word)))
            // ("The bus stops and longer waits annoyed people".)
            if much, i + 2 < rest.count, (i + 2..<rest.count).contains(where: { isPast(rest[$0].word) && !ends.contains(rest[$0 - 1].word) }) { return .found }
            let i = much ? i + 1 : i, of = i + 1 < rest.count && ["both", "all", "half"].contains(rest[i].word) && [.determiner, .noun, .adjective, .number].contains(rest[i + 1].tag ?? .otherWord)
            let j = of ? i : adverbsPassed(i)
            guard j < rest.count else { return .unsure }
            let (n, t) = rest[j]
            // ("The menu changes regularly, and there are daily specials.")
            if n == "there", j + 1 < rest.count, beForms.contains(rest[j + 1].word) { return .missing }
            // ("The train leaves early and if it rains people have to walk", "… and what we need is a car".)
            if ["if", "when", "whenever", "while", "because", "although", "unless", "what", "why", "how", "where"].contains(n) { return .missing }
            // ("Head starts and handicaps make the race fairer": a thing's name, for its verb comes next — "The shop washes and helps dry cars".)
            if j == i, t == .verb, n.hasSuffix("s"), finite(j + 1), !isPast(rest[j + 1].word), !causing.contains(n), !joiningAVerb.contains(n), isSeveral(n) { return .unsure }
            // ("The night nurses and I played cards": one more of them — "The bus stops and I get off".)
            if ofPeople, i == 1, j == i, subjects.contains(n) { return .perhaps }
            if j > i || subjects.contains(n) || indefinites.contains(n) || (t == .verb && !finite(j) && !isDoing(n)) { return .missing }
            // ("Tax cuts and price rises clearly worried ministers", how they are to a tagger.)
            let later = (j..<rest.count).contains { finite($0) || (rest[$0].tag == .verb && isPast(rest[$0].word))
                || ($0 > j + 1 && ofTheWhole.contains(rest[$0 - 1].word) && rest[$0 - 2].tag == .noun && isPast(rest[$0].word) && pastOfThings($0, in: rest) == .found) }
            // ("Tax cuts at home and tariffs abroad worry economists".)
            let end = (j..<rest.count).first { ends.contains(rest[$0].word) || pauses.contains(rest[$0].word) } ?? rest.count
            // (Or a thing to a tagger, right after the ones "and" adds: "Coffee shops and bus lanes help people" — "The show starts at six and bus lanes …".)
            let head = i == 1 ? (j..<end).first { rest[$0].tag == .noun && isSeveral(rest[$0].word) || ![.determiner, .adjective, .noun, .number].contains(rest[$0].tag ?? .otherWord) } ?? end : end
            let perhaps = !later && (t == .noun && (j + 1..<Swift.max(end, j + 1)).contains { k in
                rest[k].tag == .adjective && !rest[k].word.hasSuffix("s") && [.noun, .adverb].contains(rest[k - 1].tag ?? .otherWord) && k + 1 < rest.count && lone(rest[k].word) == .verb }
                || (head + 2 < end && rest[head].tag == .noun && [.adjective, .noun, .adverb].contains(rest[head + 1].tag ?? .otherWord) && !rest[head + 1].word.hasSuffix("s")
                    && !between.contains(rest[head + 1].word) && !Phrases.placeAdverbs.contains(rest[head + 1].word) && isVerbToo(rest[head + 1].word)))
            // ("The bus stops and people get off": someone else, of whom another clause may tell.)
            // ("The shop closes early and Tom and Ann go home", "The bus stops here or some people get off" — "The coffee shops in Leeds and York have closed".)
            if later, !ofPeople, (named.contains(n) && (i < 2 || !named.contains(rest[i - 2].word)))
                || (i > 1 && Phrases.quantifiers.contains(n) && j + 1 < rest.count && Phrases.namesSomeone(rest[j + 1].word)) { return .unsure }
            // ("The night shifts and both boys wore her out" — "The show starts and both sides left": no word of how, and either may be.)
            if perhaps || of || !later { return perhaps || (of && later) ? .perhaps : .missing }
            // ("The school heads in the north and many parents protested": people and people — "The bus stops here and many people get off".)
            if ofPeople, isSomeone(j) { return .perhaps }
            if Phrases.determiners.contains(n) || finite(j) || (t == .number && i > 1 && j + 1 < rest.count && rest[j + 1].tag == .noun) || Phrases.namesSomeone(n) { return .unsure }
            // ("The lift stops there and old men go in", "The door opens and hundreds of fans walk out" — "The price rises and angry guests worry him".)
            return isSomeone(j) ? .perhaps : .found
        }
        /// Whether one past verb ends a clause and the next one is another's: "after he vanished | turned up", "as the siege wore on | stretched back" — not "got
        /// hurt", "grew tired", "kept asked".
        func endsAClause(_ i: Int, before j: Int) -> Bool {
            var i = i
            while i > 0, [.adverb, .particle].contains(rest[i].tag ?? .otherWord) { i -= 1 }
            return rest[j].tag == .verb && isPast(rest[j].word) && !auxiliary.contains(rest[j].word) && rest[i].tag == .verb && isPast(rest[i].word) && !auxiliary.contains(rest[i].word)
                && !becoming.contains(rest[i].word)
        }
        /// The last word of the verb that begins there: "are closed", "have never been used", "help build" — not "where we met | are
        /// gone", "we have made | are expensive".
        func wholeVerb(_ i: Int) -> Int {
            var i = i, last = rest[i].word
            while i + 1 < rest.count, rest[i + 1].tag == .verb || between.contains(rest[i + 1].word) || ["been", "being"].contains(rest[i + 1].word)
                    || (auxiliary.contains(last) && rest[i + 1].tag == .adverb),
                  auxiliary.contains(last) || !auxiliary.contains(rest[i + 1].word), !endsAClause(i, before: i + 1) {
                i += 1
                if !between.contains(rest[i].word), rest[i].tag != .adverb { last = rest[i].word }
            }
            return i
        }
        var openers = 0, maybe = 0, verbs = 0, i = 0, doubt = false, either = false, likely = false, others = false, told = false
        while i < rest.count {
            let (w, tag) = rest[i]
            defer { i += 1 }
            if ends.contains(w) { break }
            // ("When the coffee shops close nobody sleeps", how they are to a tagger.)
            if opened, i == 0, ["close", "open"].contains(w), rest.count > 2, indefinites.contains(rest[1].word), rest[2].word.hasSuffix("s") { return .found }
            // ("When the toy shops close, the bears dance" — "When the storm comes close, we hide": either.)
            if opened, i == 0, w == "close", rest.count > 1, rest[1].word == "," { return .perhaps }
            if w == "(" { while i < rest.count, rest[i].word != ")" { i += 1 }; continue }
            if pauses.contains(w) {
                // The end of a clause said first, what comes next another: "When the bus stops, get off."
                if opened { return likely ? .likely : .missing }
                if i + 1 < rest.count, ["but", "so", "yet", "then"].contains(rest[i + 1].word) {
                    return likely ? .likely : joined(i + 2) == .missing ? .missing : .unsure
                }
                // ("The boat hooks, ropes and fenders live under the bench": several things, and what they all do — "The machine washes, rinses and spins".)
                if i == 0, let a = rest.firstIndex(where: { $0.word == "and" }), a > 1, let e = (a + 1..<rest.count).first(where: { ![.noun, .adjective].contains(rest[$0].tag ?? .otherWord) }),
                   e > a + 1, finite(e), !isPast(rest[e].word), isSeveral(rest[e - 1].word), isSeveral(rest[a - 1].word), !(isVerbToo(String(rest[e - 1].word.dropLast())) && isVerbToo(String(rest[a - 1].word.dropLast()))),
                   rest[1..<a].allSatisfy({ [.noun, .adjective].contains($0.tag ?? .otherWord) || $0.word == "," }) { return .found }
                // Or its verb after what commas set apart: "The power plants, built in the 1970s, are old." (Not a participle that
                // goes on: "Coffee breaks even, helped by the sale of cakes.")
                for c in i..<rest.count where pauses.contains(rest[c].word) {
                    let j = adverbsPassed(c + 1)
                    guard j < rest.count else { break }
                    // ("The tax cuts, along with the noise, upset her", how she is to a tagger.)
                    if c > i, rest[j].tag != .verb, j + 1 < rest.count, ["me", "him", "us", "them", "her"].contains(rest[j + 1].word), !rest[j].word.hasSuffix("s"), isVerbToo(rest[j].word) { return .found }
                    // ("The dog barks all night, can you help?": another clause, which asks — "The flower beds, do you think, look better?")
                    if auxiliary.contains(rest[j].word), j + 1 < rest.count, rest[j + 1].word != "they", subjects.contains(rest[j + 1].word) {
                        if rest[j...].contains(where: { pauses.contains($0.word) }) { continue }
                        return likely ? .likely : .missing
                    }
                    // (— "The feeling passes, I promise, just breathe", an order: said to someone.)
                    if finite(j), auxiliary.contains(rest[j].word) || !(isPast(rest[j].word) || isPastParticiple(rest[j].word)) {
                        return !auxiliary.contains(rest[j].word) && (i + 1..<Swift.max(c, i + 1)).contains { subjects.contains(rest[$0].word) } ? .unsure : .found
                    }
                    // ("The safety checks - all nine of them - took longer", "The tax cuts, along with the noise, upset the town".)
                    if i == 0, c > i, rest[j].tag == .verb, isPast(rest[j].word), !isPastParticiple(rest[j].word) || pastOfThings(j, in: rest) == .found { return .found }
                    // ("The court records, though incomplete, name sixty women": a thing to a tagger.)
                    if i == 0, c > i, [.noun, .adjective].contains(rest[j].tag ?? .otherWord), !rest[j].word.hasSuffix("s"), !isDoing(rest[j].word), j + 1 < rest.count, isVerbToo(rest[j].word),
                       !isPastParticiple(rest[j].word), rest[j].tag == .adjective && lone(rest[j].word) == .verb || Phrases.determiners.contains(rest[j + 1].word) || rest[j + 1].tag == .number || rest[j + 1].word == "at" { return .perhaps }
                    if rest[j].tag == .verb, rest[j].word.hasSuffix("s"), !finite(j) { return likely ? .likely : .missing }
                }
                // ("The coffee shops, as a rule, close early": an adverb to a tagger.)
                if i == 0, rest.count > 1, rest[1].tag == .preposition, let c = rest.dropFirst().firstIndex(where: { pauses.contains($0.word) }), c + 1 < rest.count,
                   case let w = rest[c + 1].word, lone(w) == .verb || w == "close", !w.hasSuffix("s"), !isPastParticiple(w) { return .unsure }
                // ("The washing machine washes, rinses and spins the laundry"; "The magpie chatters, perched on a branch.")
                if (i + 1..<rest.count).contains(where: { rest[$0].tag == .verb && !finite($0) && rest[$0].word.hasSuffix("s")
                    && (pauses.contains(rest[$0 - 1].word) || joins.contains(rest[$0 - 1].word)) })
                    || (i + 1 < rest.count && [.verb, .adverb, .preposition, .conjunction].contains(rest[i + 1].tag ?? .otherWord)
                        && !(i + 2..<Swift.max(rest.count, i + 2)).contains(where: { finite($0) || (rest[$0].tag == .verb && isPast(rest[$0].word)) })
                        && (rest[i + 1].tag != .verb || !finite(i + 1) || isPast(rest[i + 1].word) || isPastParticiple(rest[i + 1].word))) {
                    return likely ? .likely : .missing
                }
                // ("The coffee shops in Leeds, York and Hull are closed": names alone up to it.)
                // (— "School runs for a week, and pupils can leave", another clause.)
                if let v = (i..<rest.count).first(where: { auxiliary.contains(rest[$0].word) && finite($0) }), !joins.contains(rest[i + 1].word), (i..<v).allSatisfy({
                    pauses.contains(rest[$0].word) || joins.contains(rest[$0].word) || [.noun, .adjective, .adverb].contains(rest[$0].tag ?? .otherWord) }) { return .found }
                return likely ? .likely : .unsure
            }
            if joins.contains(w), w != "so", w != "yet" {
                // (Within a clause of its own, what it does besides: "stops when you ring and wait".)
                guard openers > 0 else { return likely ? .likely : joined(i + 1) }
                if finite(adverbsPassed(i + 1)) { i = wholeVerb(adverbsPassed(i + 1)) }
                continue
            }
            // (What it goes with is no verb of its own — "The shops I went to | are closed" has one.)
            // ("Hopes to eventually hatch one", "plans to help shape the code".)
            if w == "to" {
                let j = adverbsPassed(i + 1)
                if j < rest.count, rest[j].tag == .verb, !auxiliary.contains(rest[j].word) || ["be", "have", "do"].contains(rest[j].word) {
                    // ("Needs to have had a rest", "to be left alone".)
                    i = ["have", "be"].contains(rest[j].word) ? wholeVerb(j) : joiningAVerb.contains(rest[j].word) && j + 1 < rest.count && rest[j + 1].tag == .verb ? j + 1 : j
                }
                continue
            }
            let clause = i + 1 < rest.count && subjects.contains(rest[i + 1].word)
            if ["when", "whenever", "while", "whilst", "if", "unless", "because", "although", "though", "whereas", "where", "wherever", "who", "which",
                "whose", "whom", "what", "how", "why", "whether"].contains(w)
                || (w == "that" && (tag != .determiner || clause || i == 0) && !(i + 1 < rest.count && (i == 0 ? tag == .determiner && Phrases.whens.contains(rest[i + 1].word) : Phrases.timeUnits.contains(rest[i + 1].word) || Phrases.partsOfDays.contains(rest[i + 1].word)))) {
                openers += 1; others = false
                if clause {
                    i += 1
                    // (One's verb, which `finite` passes over: "when she was away", "when it rains".)
                    let j = adverbsPassed(i + 1)
                    if j < rest.count, !finite(j), rest[j].tag == .verb || ["is", "was", "has", "does", "am", "'s"].contains(rest[j].word)
                        // ("If you book late", a thing to a tagger.)
                        || (rest[j].tag == .noun && ["i", "we", "you", "they"].contains(rest[i].word) && !isSeveral(rest[j].word)) { verbs += 1; i = j }
                }
            } else if w == "like", i > 0, i + 1 < rest.count, clause || indefinites.contains(rest[i + 1].word) {
                // ("The phone rings at night like it does every day", "The dog barks at the door like nobody hears it".)
                openers += 1
                i += 1
            } else if isMoreThanDoubled(i, in: rest) {
                return .found
            } else if ["before", "after", "since", "until", "till", "as", "so", "once", "than"].contains(w) {
                // (A clause's, or a preposition: "stops before the lights change", "the shops after the bridge are closed".)
                // (Neither in "the day before".)
                // (Nor before a time's name: "The phone calls before Christmas | worried me", "The price rises since 2010 | have hurt families".)
                if clause { openers += 1; i += 1 } else if i == 0 || !Phrases.timeUnits.contains(rest[i - 1].word),
                    !(i + 1 < rest.count && w != "as" && w != "than" && w != "so" && endsATime(i + 1, in: rest) || doNotAgree(after: i, in: rest)
                        // ("The bus tours once went up there", "The weather reports since have been right".)
                        || (i + 1 < rest.count && (w == "once" ? finite(i + 1) : ["since", "before"].contains(w) && auxiliary.contains(rest[i + 1].word)))) { maybe += 1 }
            } else if subjects.contains(w) {
                // ("The shops near you | are closed", "The degree qualifies you to teach": whom or what the preposition is said of, or they do it to.)
                // (— "When the boss calls in | he will leave".)
                if ["it", "you"].contains(w), (i > 0 && (Phrases.prepositions.contains(rest[i - 1].word) || Phrases.placePrepositions.contains(rest[i - 1].word)))
                    || (i + 1 < rest.count && rest[i + 1].word == "to") { continue }
                openers += 1
                // (Its own verb, whatever the analysis makes of it: "the shops we like | are closed", "the games he plays | are violent".)
                let j = adverbsPassed(i + 1)
                if j < rest.count { verbs += 1; i = wholeVerb(j); told = i < rest.count && takingAClause.contains(rest[i].word + "s"); others = told || (i < rest.count && causing.contains(rest[i].word)) }
            } else if i == 1, tag == .adjective || tag == .noun, ofTheWhole.contains(rest[0].word) || still.contains(rest[0].word), !w.hasSuffix("ed"), !w.hasSuffix("s"),
                      isVerbToo(w), i + 1 < rest.count, !isDoing(w), !finite(i) {
                // ("The phone calls clearly upset her", "The price rises really hurt families" — "The shop sells really hot tea".)
                let next = rest[i + 1]
                if Phrases.determiners.contains(next.word) || Phrases.objectPronouns.contains(next.word) { return .found }
                if next.tag == .noun, lone(w) == .verb || ofTheWhole.contains(rest[0].word) || ["always", "never", "often"].contains(rest[0].word) { either = true }
            } else if i == 1, allDid(rest) {
                return .found
            } else if i > 0, tag == .verb || tag == .adjective, isPast(w), !auxiliary.contains(w), !noVerbs.contains(w),
                      (tag == .verb && (rest[i - 1].tag == .noun || between.contains(rest[i - 1].word) && rest[i - 1].word != "not")) || (i == 1 && ofTheWhole.contains(rest[0].word))
                        || (i == 1 && tag == .verb && rest[0].tag == .adverb && rest[0].word.hasSuffix("ly") && !finite(i)) {
                // ("The isotopes in these samples remained untouched", "The bus stops near a house built in 1970": their verb, or a
                // participle's.)
                // (With how often right after the form, it is no participle: "The phone calls never stopped".)
                // (— "The report notes rarely used roads".)
                if i == 1, ["never", "always", "often", "rarely", "seldom", "finally", "soon", "suddenly", "eventually", "usually", "sometimes"].contains(rest[0].word),
                   !(saidAfterIt.contains(w) && i + 1 < rest.count && rest[i + 1].tag == .noun) { return .found }
                // ("The phone calls just stopped" — "The bakery sells just baked bread".)
                if i == 1, rest[0].word == "just", !(i + 1 < rest.count && [.noun, .adjective].contains(rest[i + 1].tag ?? .otherWord)) { return .found }
                // (Before a thing's name it says which: "The table lists all supported formats" — "The price rises clearly worried ministers".)
                // ("The tax cuts largely benefited big firms", "The office stocks recently printed forms": either.)
                // ("The truck stops where my father used to eat are gone": the clause's own — "near a barn used to store hay".)
                if w == "used", openers > verbs, i + 2 < rest.count, rest[i + 1].word == "to", rest[i + 2].tag == .verb { verbs += 1; i += 2; continue }
                // (— "The roof leaks over his bed never seemed to bother him".)
                let did = rest[i - 1].tag == .noun || ofTheWhole.contains(rest[i - 1].word) || !isPastParticiple(w) || ofItself.contains(w) ? pastOfThings(i, in: rest)
                    : rest[i - 1].tag == .adverb && rest[i - 1].word.hasSuffix("ly") && !ofMaking.contains(rest[i - 1].word) ? .perhaps : .missing
                if did == .missing { doubt = true } else if verbs + 1 <= openers + maybe { verbs += 1 } else if did == .perhaps { either = true } else { return .found }
            } else if i > 1, openers + maybe > 0, endsAClause(i - 1, before: i) {
                // ("The house searches after he vanished turned up forty shoes".)
                return .perhaps
            } else if w == "like", i > 0, finite(i), rest[i - 1].tag != .adverb, i + 1 < rest.count, Phrases.determiners.contains(rest[i + 1].word) {
                // ("The dog runs through the park like a mad thing" — "The bus drivers in the south like a long lunch".)
                either = true
            } else if finite(i) {
                // (What one makes, sees or thinks others do: "When the bus stops I see people get off".)
                // (Not "The reports he got | were poor", "The error messages I get when I log in | make no sense" — "I know people are awake".)
                if others, told || !auxiliary.contains(w) { others = false; i = wholeVerb(i); continue }
                verbs += 1
                if verbs > openers + maybe {
                    // ("The peg legs give it its style": whom or what they do it to follows — "Our cook needs help this morning".)
                    // ("Before the school plays end, take a photo": the clause said first ends with it.)
                    if likely || i > 0 || auxiliary.contains(w) || isPast(w) || isPastParticiple(w) || (opened && i + 1 < rest.count && rest[i + 1].word == ",")
                        || (i + 1 < rest.count && (["a", "an", "the"].contains(rest[i + 1].word) || !beginsATime(i + 1, in: rest)) && (Phrases.determiners.contains(rest[i + 1].word) || Phrases.objectPronouns.contains(rest[i + 1].word))) { return .found }
                    likely = true
                    verbs -= 1
                }
                i = wholeVerb(i)
            }
        }
        return likely ? .likely : verbs > openers ? .unsure : either ? .perhaps : doubt ? .unsure : .missing
    }
    /// "The side gates only | open with a key", "The snow ploughs only | clear the main road": what they do, how they are to a tagger — "The shop sells only clean water".
    static func isAfterOnly(_ i: Int, in rest: [(word: String, tag: NLTag?)]) -> Bool {
        guard i > 0, i + 1 < rest.count, rest[i].tag == .adjective, rest[i - 1].word == "only", isVerbToo(rest[i].word) else { return false }
        let next = rest[i + 1].word
        return Phrases.determiners.contains(next) || Phrases.prepositions.contains(next) || opensClause(next)
    }
    /// "The shift changes at six | block the car park", "The grades six to eight | need theory": no one thing goes with a number of several — "a 1998 cut the prices", "a six
    /// pack every night".
    static func isOfANumber(_ i: Int, in rest: [(word: String, tag: NLTag?)]) -> Bool {
        guard i > 0, i + 1 < rest.count, case let (w, tag) = rest[i], tag == .noun, rest[i - 1].tag == .number, !["one", "1"].contains(rest[i - 1].word),
              Int(rest[i - 1].word).map({ $0 < 100 }) != false, i < 2 || rest[i - 2].tag != .determiner, !isSeveral(w), isVerbToo(w) else { return false }
        return w == "need" || (Phrases.determiners.contains(rest[i + 1].word) && rest[i + 1].word != "that")
    }
    /// "The weather reports | all said rain", "The film stars | both came late" — "The shop sells both used and new books".
    static func allDid(_ rest: [(word: String, tag: NLTag?)]) -> Bool {
        guard rest.count > 2, ["all", "both", "each"].contains(rest[0].word), case let (w, tag) = rest[1], tag == .verb, isPast(w) else { return false }
        return sayingMore.contains(w) || !isPastParticiple(w) || !([.noun, .adjective].contains(rest[2].tag ?? .otherWord) || ["and", "or"].contains(rest[2].word))
    }
    /// "The water costs more | than doubled last year" — "costs more than planned".
    static func isMoreThanDoubled(_ i: Int, in rest: [(word: String, tag: NLTag?)]) -> Bool {
        i > 0 && i + 1 < rest.count && rest[i].word == "than" && rest[i - 1].word == "more" && ["doubled", "tripled", "trebled", "quadrupled", "halved"].contains(rest[i + 1].word)
    }
    /// Whether one thing stands after such a word, and then a verb of several, which is not that thing's: "The weather reports before the storm | were wrong", "The price
    /// rises since the war | have hurt us" — not "after the lights were out", nor "before the team have met", who are several.
    static func doNotAgree(after i: Int, in rest: [(word: String, tag: NLTag?)]) -> Bool {
        guard let t = rest.indices.dropFirst(i + 1).first(where: { ![.determiner, .adjective, .number, .noun].contains(rest[$0].tag ?? .otherWord) }), t > i + 1,
              case let (who, kind) = rest[t - 1], kind == .noun, !isSeveral(who), !groups.contains(who) else { return false }
        return ["are", "were", "have", "'re", "'ve"].contains(rest[t].word) || (rest[t].word == "do" && t + 1 < rest.count && ["not", "n't"].contains(rest[t + 1].word))
    }
    /// Pasts that how someone is comes after: "got hurt", "grew tired", "went unnoticed".
    static let becoming: Set<String> = ["got", "became", "grew", "felt", "looked", "seemed", "appeared", "kept", "stayed", "remained", "went", "left", "stood", "sat", "lay", "came", "ran", "fell",
                                        "turned", "sounded", "proved", "found", "helped", "saw", "heard", "made", "let", "wanted", "had", "said", "thought"]
    /// How many there are, said with a thing: "hundreds of fans", "a couple of boys".
    static let crowds: Set<String> = ["hundreds", "thousands", "dozens", "scores", "millions", "lots", "plenty", "crowds", "groups", "couple", "dozen", "handful", "number", "group", "crowd",
                                      "half", "none", "most", "all", "some", "many", "one"]
    static let groups: Set<String> = ["staff", "crew", "team", "band", "family", "couple", "government", "public", "audience", "crowd", "committee", "council", "company", "firm", "class",
                                      "club", "army", "navy", "press", "media", "data", "choir", "majority", "rest", "pair", "gang", "union", "board", "jury", "enemy", "side", "group", "party",
                                      "cabinet", "orchestra", "squad", "troop", "youth", "elite", "clergy", "personnel", "faculty", "management", "opposition", "bank", "school", "village", "town"]
    /// How things are, which ends as a past does: "The door hangs slightly crooked".
    static let noVerbs: Set<String> = ["crooked", "naked", "ragged", "rugged", "jagged", "sacred", "wretched"]
    /// Words said of the whole of what follows, before a verb and no thing's name: "clearly worried ministers" — not "freshly baked bread".
    static let ofTheWhole: Set<String> = ["clearly", "obviously", "certainly", "probably", "eventually", "finally", "suddenly", "immediately", "apparently", "reportedly",
                                          "allegedly", "inevitably", "surely", "also"]

    /// Words that say how a thing was made, or how long ago, before a participle of its name: "freshly baked bread", "widely used tools".
    static let ofMaking: Set<String> = ["freshly", "newly", "specially", "widely", "highly", "fully", "partly", "partially", "finely", "thinly", "thickly", "roughly", "poorly", "badly",
                                        "beautifully", "carefully", "neatly", "properly", "perfectly", "previously", "commonly", "completely", "heavily", "lightly", "locally",
                                        "professionally", "individually", "separately", "recently", "naturally", "artificially", "privately", "publicly", "commercially",
                                        "brightly", "tightly", "loosely", "deeply", "densely", "sparsely", "strangely", "oddly", "expertly", "lovingly", "traditionally"]
    /// What a past form is after a thing's name. What the things did (`found`): right after a time, which little is done to ("The price rises last year |
    /// forced families to cut back"); with whom or what they did it to after it ("shocked the town"); or a verb that takes nobody ("lasted an hour"). A
    /// participle said of what stands right before it (`missing`): "a house built in 1970", "children aged 5 to 12". Either (`perhaps`): "a shop closed
    /// at six", "the tickets sold out".
    static func pastOfThings(_ t: Int, in rest: [(word: String, tag: NLTag?)]) -> OwnVerb {
        let w = rest[t].word
        if !isPastParticiple(w) { return .found }
        // ("Starts each day cheered by the crowd" — "dropped by half".)
        if t + 2 < rest.count, rest[t + 1].word == "by", rest[t + 2].tag != .number, !eitherWay.contains(w) { return .missing }
        if t > 0, endsATime(t - 1, in: rest), !saidOfTime.contains(w) { return .found }
        if ofItself.contains(w) { return .found }
        guard t + 1 < rest.count, ![".", "!", "?", ","].contains(rest[t + 1].word) else { return saidAfterIt.contains(w) ? .missing : .perhaps }
        let (next, tag) = rest[t + 1]
        if takingTwo.contains(w) || beginsATime(t + 1, in: rest) { return .missing }
        if Phrases.determiners.contains(next) || Phrases.objectPronouns.contains(next) || indefinites.contains(next)
            || ["£", "$", "€", "no", "any", "some", "every", "each", "another", "several"].contains(next) { return .found }
        // ("The costume changes between the acts kept three mice busy" — "a house built two miles away".)
        guard !saidAfterIt.contains(w) else { return tag == .number && !(t + 3 < rest.count && ["away", "apart", "down", "up", "high", "deep", "long", "wide", "from"].contains(rest[t + 3].word)) && ["kept", "left", "made", "needed", "required", "involved", "affected", "included", "produced"].contains(w) ? .perhaps : .missing }
        if tag == .noun || tag == .number { return .found }
        if tag == .adjective, t + 2 < rest.count, [.noun, .adjective].contains(rest[t + 2].tag ?? .otherWord) { return .found }
        return tag == .particle || eitherWay.contains(w) ? .perhaps : .missing
    }
    /// Participles with more after them: "a man named Tom", "the people given a chance", "a job paid £5 an hour", "children aged 5 to 12".
    static let takingTwo: Set<String> = ["called", "named", "given", "sent", "offered", "shown", "told", "taught", "paid", "asked", "granted", "awarded", "denied",
                                         "owed", "considered", "dubbed", "titled", "labelled", "thought", "known", "elected", "aged", "rated", "priced", "valued",
                                         "ranked", "dated", "numbered", "reduced", "entitled", "nicknamed", "deemed"]
    /// Those that say what is done to the thing before them with nothing after, or how: "the area affected", "a house painted red", "the man found dead".
    static let saidAfterIt: Set<String> = takingTwo.union([
        "left", "made", "built", "born", "used", "needed", "required", "involved", "concerned", "affected", "provided", "mentioned", "described", "listed",
        "selected", "located", "based", "found", "held", "written", "painted", "said", "set", "run", "owned", "taken", "seen", "parked", "kept", "done", "produced",
        "published", "designed", "chosen", "obtained", "collected", "discussed", "proposed", "related", "associated", "linked", "included", "attached", "committed",
    ])
    /// … and said of a time: "the hours worked", "the time spent", "the year ended 31 March".
    static let saidOfTime: Set<String> = ["spent", "worked", "lost", "ended", "taken", "needed", "required", "wasted", "left", "allowed", "given", "saved", "missed", "known"]
    /// Pasts of verbs that take nobody to do them to: "lasted an hour", "vanished".
    static let ofItself: Set<String> = [
        "looked", "seemed", "appeared", "sounded", "smelled", "smelt", "tasted", "lasted", "belonged", "happened", "stayed", "remained", "died", "arrived", "disappeared",
        "vanished", "occurred", "depended", "resulted", "ranged", "existed", "stood", "sat", "slept", "failed", "glowed", "smiled", "laughed", "crashed", "collapsed",
        "exploded", "waited", "protested", "resigned", "led", "got", "healed", "itched", "ached", "faded", "flickered", "hummed", "roared", "creaked", "rattled", "trembled",
        "wilted", "subsided", "persisted", "varied", "differed", "rang", "shone",
    ]
    /// … and of those that may take someone, or no one: "The shops in the town closed at six" — "near a shop closed for repairs".
    static let eitherWay: Set<String> = [
        "opened", "closed", "started", "stopped", "finished", "moved", "changed", "dropped", "increased", "decreased", "improved", "continued", "returned", "turned",
        "met", "melted", "ended", "felt", "worked", "lived", "voted", "agreed", "cried", "doubled", "slowed", "spread", "burst", "burned", "burnt", "split", "hurt",
    ]
    /// The word at `t` ends the name of a time: "last year", "in May", "in 2017", "that night", "each morning".
    static func endsATime(_ t: Int, in rest: [(word: String, tag: NLTag?)]) -> Bool {
        let w = rest[t].word, before = t > 0 ? rest[t - 1].word : ""
        if w == "yesterday" || w == "ago" || Phrases.weekdays.contains(w) { return true }
        if let year = Int(w), (1000...2100).contains(year) { return ["in", "of", "since", "by", "from", "and"].contains(before) }
        guard Phrases.whens.contains(w) || w == "may" else { return false }
        return Phrases.timePrepositions.contains(before) || Phrases.timeOpeners.contains(before) || ["the", "a", "early", "late", "mid", "christmas"].contains(before)
    }
    /// The words from `t` name a time: "last week", "every day", "a few minutes later", "all the time", "two years ago".
    static func beginsATime(_ t: Int, in rest: [(word: String, tag: NLTag?)]) -> Bool {
        // ("That weekend" — "shows that weekends are busy".)
        if t + 1 < rest.count, rest[t].word == "that", rest[t + 1].word.hasSuffix("s") { return false }
        var i = t
        while i < rest.count, i < t + 4 {
            let (w, tag) = rest[i]
            if Phrases.whens.contains(w), !Phrases.occasions.contains(w) { return true }
            guard Phrases.timeOpeners.contains(w) || Phrases.determiners.contains(w) || Phrases.quantifiers.contains(w) || Phrases.whichPeriod.contains(w)
                || tag == .number || ["half", "couple", "of", "whole", "other"].contains(w) else { return false }
            i += 1
        }
        return false
    }
    /// The things' own verb after what says where or when they are, which the analysis has for another word there: "The car parks in the centre | close
    /// at midnight", "The data points on the graph | represent one day each". Found where what follows it can only follow a verb; else `perhaps`, where
    /// it is a word that is a verb more than a thing ("The market stalls in the square | sell fish" — "The bus stops near the school gate").
    /// - Parameters:
    ///   - start: where what says so begins, a preposition or a time.
    ///   - named: the words written with a capital, a name's.
    static func ownVerbAfterAPhrase(_ rest: [(word: String, tag: NLTag?)], from start: Int = 0, named: Set<String> = []) -> OwnVerb {
        guard start + 1 < rest.count, case let first = rest[start].word,
              Phrases.prepositions.contains(first) || Phrases.placePrepositions.contains(first) || headingPrepositions.contains(first)
                || Phrases.placeAdverbs.contains(first) || beginsATime(start, in: rest) else { return .missing }
        var perhaps = false, t = start + 1
        while t < rest.count {
            defer { t += 1 }
            let (w, tag) = rest[t], (before, kind) = rest[t - 1]
            // ("In 2010 and 2015", "on Mondays and Fridays" — not "The lift stops here and four men | get out", "… here and soon people | get out".)
            if w == "and", t + 1 < rest.count, (Phrases.whens.contains(rest[t + 1].word) && rest[t + 1].tag != .adverb) || endsATime(t + 1, in: rest)
                || (rest[t + 1].tag == .number && !(t + 2 < rest.count && [.noun, .adjective].contains(rest[t + 2].tag ?? .otherWord))) { continue }
            if [".", "!", "?", ";", ":", ",", "—", "–", "-", "--", "(", "and", "or", "but", "nor", "yet", "who", "which", "whose", "whom", "what"].contains(w)
                || (opensClause(w) && w != "that") || (w == "that" && !beginsATime(t, in: rest)) || (w == "like" && t + 1 < rest.count && indefinites.contains(rest[t + 1].word))
                || (subjects.contains(w) && !(Phrases.prepositions.contains(before) || Phrases.placePrepositions.contains(before))) { break }
            // The word before it ends a name: a thing's, a time's, whoever's ("near you"), or of what an adjective may be ("in the back", "in red", "in
            // the centre"). (Or says how after one: "the shops in the museum usually close at five".)
            var j = t - 1
            if kind == .adverb, before.hasSuffix("ly") || still.contains(before), j > start + 1 { j -= 1 }
            // (Or what a determiner comes right after does it to someone: "The tax cuts for the rich harm the poor".)
            // (No number that counts what comes after it: "at two small islands", "about four hundred parcels" — "in 2010 | shocked", "on line 3 | need".)
            let counting = rest[j].tag == .number && [.noun, .adjective, .number].contains(tag ?? .otherWord) && (j == 0 || rest[j - 1].tag != .noun) && !(Int(rest[j].word).map { (1000...2100).contains($0) } ?? false)
            let ended = rest[j].tag == .noun || (rest[j].tag == .number && !counting)
                || (j > start + 1 && rest[j].tag == .adjective && rest[j - 1].word == "the" && tag == .noun && t + 1 < rest.count && rest[t + 1].word != "that" && Phrases.determiners.contains(rest[t + 1].word)) || endsATime(j, in: rest) || Phrases.placeAdverbs.contains(rest[j].word)
                || (j > start && Phrases.objectPronouns.contains(rest[j].word) && !["this", "that", "these", "those"].contains(rest[j].word) && !(rest[j].word == "her" && tag == .noun))
                || (j > start && [.adjective, .adverb].contains(rest[j].tag ?? .otherWord) && (rest[j - 1].word == "the" || Phrases.prepositions.contains(rest[j - 1].word)) && mayBeAThing(rest[j].word))
            // ("Signs in blue ink" — "The data points in red represent errors", "The seat belts in the back lock".)
            let last = t + 1 >= rest.count || [".", "?", "!", ","].contains(rest[t + 1].word) || Phrases.prepositions.contains(rest[t + 1].word)
            guard ended, !named.contains(w), !(last && tag == .noun && colours.contains(rest[j].word) && rest[j].tag != .noun && !["back", "front", "square"].contains(rest[j].word)) else { continue }
            // ("That class ends after people get tired", "The pump works after the staff went home": what they do — "The insurance claims before the judge | are old".)
            if tag == .verb, ["after", "before", "since", "until", "till", "as", "once"].contains(first), Phrases.namesSomeone(before), !["are", "were", "have"].contains(w) || isSeveral(before),
               rest[(start + 1)..<t].allSatisfy({ [.determiner, .adjective, .number, .noun].contains($0.tag ?? .otherWord) }) { continue }
            if isPast(w), tag == .verb || endsATime(j, in: rest) {
                switch pastOfThings(t, in: rest) {
                case .found: return .found
                case .perhaps: perhaps = true
                default: continue
                }
            }
            let next = t + 1 < rest.count ? rest[t + 1] : nil
            if let next, withTheirPreposition.contains(w + " " + next.word) || isDone(t, in: rest) { return .found }
            guard w.count > 2, w.allSatisfy(\.isLetter), !w.hasSuffix("s") || w.hasSuffix("ss"), !isDoing(w), !Phrases.isFunctionWord(w), !Phrases.whens.contains(w),
                  !Phrases.prepositions.contains(w), !Phrases.placePrepositions.contains(w), !Phrases.placeAdverbs.contains(w), !Phrases.particles.contains(w),
                  !["past", "opposite", "next", "per", "plus", "too", "sharp"].contains(w), !(w == "close" && ["to", "by"].contains(next?.word)), isVerbToo(w) else { continue }
            // ("Runs through the park like a mad thing", "rings at night like it does every day" — either, "runs down the street like crazy" and "The film
            // stars in London like tea", but "in places like public baths".)
            if w == "like", let next {
                if !Phrases.determiners.contains(next.word), !subjects.contains(next.word), !isSeveral(before) { perhaps = true }
                continue
            }
            guard let next, !beginsATime(t + 1, in: rest) else { if isMostlyAVerb(w) || ["start", "end", "stop", "open"].contains(w) { perhaps = true }; continue }
            // Whom or what they do it to, how much, how: "summarise the chapter", "bore me", "charge £5", "scare people", "represent one day each", "break
            // easily", "sound frightening", "fold down"; "date from 1950", "point to a problem".
            let verb = lone(w), several = next.tag == .noun && isSeveral(next.word)
            if ["the", "a", "an", "these", "those", "its", "their"].contains(next.word) || (Phrases.objectPronouns.contains(next.word) && next.word != "her")
                || indefinites.contains(next.word) || next.word == "you" || ["£", "$", "€"].contains(next.word) || (several && Phrases.namesSomeone(next.word)) {
                // ("The bus stops at the train station the city built": two things, and who built the last.)
                if verb == .noun, rest[(t + 1)...].contains(where: { $0.tag == .verb }) { perhaps = true; continue }
                return .found
            }
            // ("Fold down", "lock up at night".)
            if ["down", "up", "out", "off", "away", "together", "apart"].contains(next.word), !endsNames.contains(w),
               t + 2 >= rest.count || [".", "!", "?", ","].contains(rest[t + 2].word) || beginsATime(t + 2, in: rest) || Phrases.prepositions.contains(rest[t + 2].word) { return .found }
            if [.number, .adjective, .adverb, .particle].contains(next.tag ?? .otherWord) || Phrases.determiners.contains(next.word),
               [.verb, .adjective, .adverb].contains(verb), !["centre", "center", "light", "house", "place", "square"].contains(w) { return .found }
            if several, verb == .verb, !endsNames.contains(w) { return .found }
            // ("Sense salt", "trap heat": three things in a row are seldom one's name.)
            // (Nor "round the corner face delays", "with green doors work for years", "these days stop traffic".)
            if isMostlyAVerb(w) || isSeveral(before) || (next.tag == .noun && (several || !endsNames.contains(w))) { perhaps = true }
        }
        return perhaps ? .perhaps : .missing
    }
    static let withTheirPreposition: Set<String> = ["date from", "date back", "point to", "point out", "belong to", "lead to", "range from", "stem from", "depend on",
                                                    "consist of", "suffer from", "refer to", "relate to", "apply to", "amount to", "differ from", "come from",
                                                    "smell of", "taste of", "stink of", "reek of", "help with", "cope with"]
    /// What a word is to the analysis with nothing to tell: "The people close", "… need" — "The people gate", "… station" are two things.
    static func lone(_ w: String) -> NLTag {
        FormTags.Around(text: "The people \(w).", range: NSRange(location: 11, length: w.utf16.count), language: "en").lexicalClass ?? .otherWord
    }
    /// Whether several things may do what the word after them says, a noun to the analysis: "The greenhouse gases | trap heat".
    /// - Parameter isVerb: whether a dictionary has a word as a verb ("trap", which the analysis knows for a thing alone).
    static func mayDoTheNext(_ around: FormTags.Around, isVerb: (String) -> Bool) -> Bool {
        let after = around.sentenceAfter
        guard let next = around.next, next.tag == .noun, !around.isBeforeACapital, let at = after.range(of: next.word) else { return false }
        // (Whom or what they do it to right after it — "The bus stops traffic at the lights" has none.)
        let place = NSRange(location: NSMaxRange(around.range) + at.lowerBound.utf16Offset(in: after), length: (next.word as NSString).length)
        guard NSMaxRange(place) <= (around.text as NSString).length else { return false }
        return FormTags.Around(text: around.text, range: place, language: "en").next?.tag == .noun && isVerb(next.word)
    }
    /// Whether a word is a verb rather than a thing: "close", "sell", "need" — not "gate", "station", nor "end", "match", which a thing's name ends in
    /// as often.
    static func isMostlyAVerb(_ w: String) -> Bool { !endsNames.contains(w) && [.verb, .adjective, .adverb].contains(lone(w)) }
    /// Whether what a sentence has as an adjective is a thing's name too: "in the back", "in the centre", "in red" — not "in the next".
    static func mayBeAThing(_ w: String) -> Bool {
        colours.contains(w) || FormTags.Around(text: "We are in the \(w).", range: NSRange(location: 14, length: w.utf16.count), language: "en").lexicalClass == .noun
    }
    static let colours: Set<String> = ["red", "blue", "green", "yellow", "black", "white", "grey", "gray", "orange", "purple", "brown", "pink", "bold", "square", "back", "front"]
    static let endsNames: Set<String> = [
        "square", "centre", "center", "light", "end", "side", "match", "show", "work", "start", "break", "walk", "run", "ride", "drive", "park", "shop", "class", "film", "play",
        "game", "view", "stand", "stop", "point", "line", "store", "market", "house", "place", "ground", "yard", "block", "head", "hand", "face", "bank", "floor",
        "stage", "order", "call", "strike", "attack", "crash", "fall", "drop", "rise", "cut", "race", "fight", "talk", "test", "trip", "trade", "deal", "screen",
    ]

    /// Whether a word that names a thing as well is what several things do there, by what comes after it: "The coffee breaks the firm allows | last ten minutes",
    /// "The bus rides my son takes | cost fifty pounds", "… | need more money", "… | start at six" — not "bikes built last year", "in need of care".
    static func isDone(_ t: Int, in rest: [(word: String, tag: NLTag?)]) -> Bool {
        guard t + 1 < rest.count else { return false }
        let (next, tag) = rest[t + 1]
        switch rest[t].word {
        case "last": return tag == .number || howLong.contains(next) || Phrases.spans.contains(next)
        case "cost": return tag == .number || costing.contains(next) || (["as", "so"].contains(next) && t + 2 < rest.count && ["much", "little", "many"].contains(rest[t + 2].word))
        case "need": return ["more", "less", "to", "no", "some"].contains(next) || Phrases.determiners.contains(next) || tag == .noun
        case "help": return indefinites.contains(next) || Phrases.objectPronouns.contains(next)
        case "matter": return [".", "!", "?", ","].contains(next)
        case "start", "end", "begin", "finish":
            return ["at", "in", "on", "around", "after", "before", "from"].contains(next) && t + 2 < rest.count && (rest[t + 2].tag == .number || Phrases.whens.contains(rest[t + 2].word) || rest[t + 2].word == "may")
        default: return false
        }
    }
    static let howLong: Set<String> = ["a", "an", "for", "until", "till", "forever", "long", "longer", "too", "so", "as", "up", "about", "around", "over", "under", "only", "just", "almost",
                                       "nearly", "at", "less", "more", "much", "well", "half", "all", "several", "many", "from", "through", "throughout", "into", "beyond", "between", "no", "ages",
                                       "indefinitely", "roughly", "exactly", "barely", "quite"]
    static let costing: Set<String> = ["a", "the", "us", "me", "them", "him", "her", "more", "less", "nothing", "extra", "too", "about", "over", "up", "£", "$", "€", "millions", "thousands",
                                       "hundreds", "billions"]

    /// What one does to the left or right.
    static let turning: Set<String> = ["turns", "bears", "veers", "swings", "curves", "bends", "swerves", "steers", "heads", "goes", "looks", "keeps", "moves", "leans", "points", "drifts",
                                       "pulls", "branches", "forks", "slides", "swipes", "winds"]

    /// Whether the clause right after things says which of them, and what they do comes after it: "The side effects you describe | go away", "The coffee
    /// shops where we met | closed", "The tax cuts the government promised | never came". What a thing does is followed by one verb at most ("The noise
    /// wakes the man who is ill", "The bus stops where we live"), and what is said first by another clause ("When the phone rings she answers it").
    /// - Parameters:
    ///   - opened: a word of when, if or why stands before the things, or a time ("The moment the bus stops").
    ///   - surely: only with the things' own verb right after the clause's, or be, have, will after a place or a time: "The phone calls the minister
    ///     made | cost him his job".
    ///   - said: after what a clause may follow as well, whether this one has a verb and another comes after it: "The insurance claims the company received |
    ///     were useless" — and "The report claims the man injured in the crash | died".
    ///   - either: also where two nouns may be one thing's name: "The weather reports the station broadcasts | are wrong".
    static func saysWhich(_ rest: [(word: String, tag: NLTag?)], form: String, opened: Bool, surely: Bool = false, said: Bool = false, either: Bool = false, named: Set<String> = []) -> Bool {
        let auxiliary = beForms.union(haveForms).union(auxiliaries).union(["'re", "'ve", "'ll", "'d", "ca", "wo"])
        let subjects: Set<String> = ["i", "he", "she", "we", "they"], openers: Set<String> = ["that", "which", "whom", "where", "when"]
        var i = rest.first.map { openers.contains($0.word) } == true ? 1 : 0
        guard i < rest.count, !(said && i == 1 && ["where", "when"].contains(rest[0].word)) else { return false }
        // (After these a whole clause may follow, which misses nothing: "The report claims we eat fish", "The bus stops where people leave work late",
        // "The teacher lets the kids start work". There only what is surely a verb, right after the first, is the things'.)
        let strict = !said && (opened || takingAClause.contains(form) || causing.contains(form) || (i == 1 && ["where", "when"].contains(rest[0].word)))
        func passed(_ i: Int) -> Int {
            var i = i
            while i < rest.count, between.contains(rest[i].word) || (rest[i].tag == .adverb && rest[i].word.hasSuffix("ly")) { i += 1 }
            return i
        }
        /// A verb several things may have, there: none in "-s" or "-ing", nor a participle of the thing before it ("the man dressed in black").
        func isTheirs(_ t: Int, right: Bool) -> Bool {
            guard t < rest.count else { return false }
            let (w, tag) = rest[t], after = t + 1 < rest.count ? rest[t + 1] : nil
            if auxiliary.contains(w) { return tag != .noun && !["is", "was", "has", "does", "am", "'s"].contains(w) }
            guard !isDoing(w), !w.hasSuffix("s") || w.hasSuffix("ss") else { return false }
            if tag == .verb { return true }
            // (Not after what one does it to: "The panic attacks she suffers | began after the crash".)
            if right, !strict, isPast(w), !isPastParticiple(w) { return true }
            if right, isDone(t, in: rest) { return true }
            // ("The tax rates we pay rise every year", "The phone calls she made cost a lot", nouns to a tagger.)
            guard right, !strict, let after, [.noun, .adjective].contains(tag ?? .otherWord) || w == "close", !["to", "by"].contains(after.word), isVerbToo(w), !Phrases.timeOpeners.contains(w) else { return false }
            return w == "close" || [.determiner, .noun, .adverb, .pronoun, .number, .adjective].contains(after.tag ?? .otherWord) || (after.tag == .preposition && isMostlyAVerb(w))
        }
        // Whoever does it: a pronoun, or a thing with what stands before it.
        let byPronoun = subjects.contains(rest[i].word) || (["you", "it"].contains(rest[i].word) && passed(i + 1) < rest.count && rest[passed(i + 1)].tag == .verb)
        if byPronoun {
            i = passed(i + 1)
            guard i < rest.count, !isDoing(rest[i].word), !Phrases.prepositions.contains(rest[i].word) || rest[i].word == "like" else { return false }
        } else {
            let from = i
            // ("The insurance claims voters want": verbs both to a tagger.)
            while i < rest.count, i == from && (Phrases.determiners.contains(rest[i].word) || (said && Phrases.namesSomeone(rest[i].word)))
                    || [.adjective, .noun, .number].contains(rest[i].tag ?? .otherWord) { i += 1 }
            // ("The guest lists Anna and I drew up | had four names in common".)
            if i > from, i + 2 < rest.count, rest[i].word == "and", subjects.contains(rest[i + 1].word) || (named.contains(rest[i + 1].word) && named.contains(rest[i - 1].word)) { i += 2 }
            guard i > from, i < rest.count else { return false }
            // ("The side effects the drug causes | are mild": two nouns to a tagger, of which the second is what the first does.)
            if !strict, !surely, i > from + 2, rest[i - 1].word.hasSuffix("s"), isTheirs(i, right: true),
               isVerbToo(String(rest[i - 1].word.dropLast())) || isVerbToo(String(rest[i - 1].word.dropLast(2))) { return true }
            // ("The TV shows my mother watches | are old", "The insurance claims the clerk lost | have gone": two nouns to a tagger. "The weather reports the station
            // broadcasts | are wrong" may be either.)
            if said, i > from + 1, rest[i - 1].tag == .noun, case let (who, does) = (rest[i - 2], rest[i - 1].word), !isSeveral(who.word),
               Phrases.namesSomeone(who.word) || indefinites.contains(who.word) || (either && who.tag == .noun && i > from + 2),
               does.hasSuffix("s") ? isVerbToo(String(does.dropLast())) || isVerbToo(String(does.dropLast(2))) : isPast(does) { i -= 1 } else {
                i = passed(i)
                guard i < rest.count, rest[i].tag == .verb || rest[i].word == "like", !isDoing(rest[i].word) else { return false }
            }
        }
        // The whole of what it does: "have made", "helped build", "was never paid".
        // ("The pocket watches he collects | no longer work".)
        if i + 3 < rest.count, rest[i + 1].word == "no", rest[i + 2].word == "longer", rest[i + 3].word.first?.isLetter == true, !rest[i + 3].word.hasSuffix("s") { return true }
        let own = i
        while i + 1 < rest.count {
            let w = rest[i].word, (next, tag) = rest[i + 1]
            guard (haveForms.contains(w) ? between.contains(next) || (tag == .verb && isPastParticiple(next)) : auxiliary.contains(w) || (i > own && between.contains(w)))
                    && (tag == .verb || between.contains(next)) || (joiningAVerb.contains(w) && tag == .verb && !isPast(next)) else { break }
            i += 1
        }
        // What comes after it, up to the end of the clause.
        let last = i
        i += 1
        // (Not another thing of the same kind: "The saleslady wears a cloth mask, …", two nouns of which the second is a verb to a tagger.)
        if surely {
            // ("The bus stops the city has built": what it has built is missing after it — not "The shop closes when the staff have left".)
            guard i < rest.count, ![".", "!", "?"].contains(rest[i].word) else { return !said && own < last && haveForms.contains(rest[own].word) && !["when", "where"].contains(rest[0].word) }
            guard !["and", "or", "nor", ",", "(", "—", "–"].contains(rest[i].word) else { return false }
            // ("The street lights the company sells | break easily", "… | cost a lot", "… | close at noon": a thing or how it is, to a tagger.)
            let after: (word: String, tag: NLTag?) = i + 1 < rest.count ? rest[i + 1] : ("", nil)
            // (Not "a protein called …", nor "which songs are worth further thought".)
            let w = rest[i].word, how = after.word == "well" || (after.tag == .adverb && after.word.hasSuffix("ly")) || indefinites.contains(after.word)
                || Phrases.determiners.contains(after.word) || ([.preposition, .adjective, .noun].contains(after.tag ?? .otherWord) && lone(w) == .verb)
            // (Not "The shop closes when the boss is away and the staff go home".)
            let clause = ["when", "where"].contains(rest[0].word) ? rest[i...].prefix { !["and", "or", "but"].contains($0.word) } : rest[i...]
            if surelyHasTheirVerb(Array(clause)) || isDone(i, in: rest) || (how && [.noun, .adjective].contains(rest[i].tag ?? .otherWord) && !w.hasSuffix("s") && w != "like" && isVerbToo(w)
                && !isPastParticiple(w) && !takingTwo.contains(rest[last].word) && !auxiliary.contains(rest[last].word)) { return true }
            guard said else { return false }
            // ("The phone calls Tom made that week | last ten minutes", "The insurance claims we sent in | surprised everyone".)
            func whom(_ t: Int) -> Bool {
                t + 1 < rest.count && (indefinites.contains(rest[t + 1].word) || Phrases.determiners.contains(rest[t + 1].word) || ["me", "him", "us", "them"].contains(rest[t + 1].word))
            }
            // ("… we saw | surprised everyone", "… she filed last year | never work", "… he made in the nineties | no longer matter".)
            if isPast(w), whom(i) { return true }
            // (No "perhaps" after what was done to someone: "features a nun played by Rosie O’Donnell".)
            let later = ownVerbAfterAPhrase(rest, from: i, named: named)
            if later == .found || (later == .perhaps && (byPronoun || !isPastParticiple(rest[own].word))) { return true }
            // ("… she filed last year | never work", "… he made in the nineties | no longer matter": not "The paper reports he said two men never pay".)
            if let t = rest.indices.dropFirst(i + 1).first(where: { rest[$0].tag == .verb && !isDoing(rest[$0].word) && (!rest[$0].word.hasSuffix("s") || rest[$0].word.hasSuffix("ss")) }) {
                let b = still.contains(rest[t - 1].word) ? t - 2 : rest[t - 1].word == "longer" && rest[t - 2].word == "no" ? t - 3 : -1
                if b >= i, endsATime(b, in: rest) || (rest[b].tag == .noun && !isSeveral(rest[b].word)), !rest[i..<t].contains(where: { [",", "and", "or", "but"].contains($0.word) }) { return true }
            }
            guard w != "to", Phrases.prepositions.contains(w) || Phrases.particles.contains(w) else { return false }
            // ("We grew up with | need more work", "everyone talks about | no longer matter", "the landlord asked for | caused trouble".)
            var t = i + 1
            if t < rest.count, Phrases.prepositions.contains(rest[t].word), Phrases.particles.contains(w) { t += 1 }
            if t + 1 < rest.count, rest[t].word == "no", rest[t + 1].word == "longer" { t += 2 } else { t = passed(t) }
            guard t < rest.count, case let (v, tag) = rest[t], !isDoing(v), !v.hasSuffix("s") || v.hasSuffix("ss") else { return false }
            return isDone(t, in: rest) || tag == .verb || ((isPast(v) || isVerbToo(v)) && whom(t))
                // ("… we grew up with | make me laugh", "… we sent in | look strange" — "nuggets breaded with tortilla chips".)
                || (tag != .adverb && !named.contains(v) && lone(v) == .verb
                    && (byPronoun || !isPastParticiple(rest[own].word) || (t + 1 < rest.count && [.adverb, .determiner].contains(rest[t + 1].tag ?? .otherWord))))
        }
        // (Nothing: "the old monkey suits our waiters wear", "The question marks we saw" — not "The law protects the people injured", "The
        // bank loans the money people need".)
        if !strict, i == rest.count || [".", "!", "?"].contains(rest[i].word) {
            return byPronoun || (rest[..<own].filter { $0.tag == .noun }.count == 1)
        }
        // ("The phone calls he made that night | were recorded", "The bus stops they built in May | cost £50,000".)
        if !strict, ownVerbAfterAPhrase(rest, from: last + 1, named: named) == .found { return true }
        while i < rest.count {
            let (w, tag) = rest[i]
            if [".", "!", "?", ";", ":", ",", "—", "–", "-", "--", "(", "and", "or", "but", "nor", "yet"].contains(w) { return false }
            // ("The space flights he took part in | made history".)
            // (… "The coffee shops we met at | close early".)
            if !strict, i > last + 1, rest[i - 1].tag == .preposition, (tag == .verb && isPast(w)) || (i == last + 2 && isVerbToo(w) && isMostlyAVerb(w)
                && i + 1 < rest.count && [.adverb, .adjective, .preposition].contains(rest[i + 1].tag ?? .otherWord)) { return true }
            if ["who", "which", "whose", "whom", "what", "how", "why", "whether"].contains(w) || (w == "that" && !beginsATime(i, in: rest))
                || (opensClause(w) && (!openersOrPrepositions.union(["until", "till"]).contains(w) || (i + 1 < rest.count && EnglishForms.subjects.contains(rest[i + 1].word)))) { return false }
            if w == "to", i + 1 < rest.count, rest[i + 1].tag == .verb, !isPast(rest[i + 1].word) { i += 2; continue }
            let right = i == last + 1 || (last + 1..<i).allSatisfy { [.particle, .adverb].contains(rest[$0].tag ?? .otherWord) }
            if isTheirs(i, right: right) { return true }
            if strict, !(tag == .particle || tag == .adverb) { return false }
            i += 1
        }
        return false
    }
    /// Verbs that take someone and what they do: "makes the firms pay", "helps you learn", "lets it ring".
    static let causing: Set<String> = ["make", "makes", "made", "let", "lets", "help", "helps", "helped", "see", "sees", "saw", "hear", "hears", "heard", "watch",
                                       "watches", "watched", "feel", "feels", "felt", "have", "has", "had", "get", "gets", "got", "notice", "notices", "noticed"]
    /// Verbs right before another: "helped build it", "go get it".
    static let joiningAVerb: Set<String> = ["help", "helps", "helped", "let", "lets", "go", "goes", "went", "come", "comes", "came", "dare", "dares", "need"]
    /// Verbs a clause may follow with no "that": "The report claims we eat too much", "The sign reads you must stop".
    static let takingAClause: Set<String> = [
        "says", "thinks", "knows", "means", "hopes", "claims", "shows", "feels", "believes", "finds", "sees", "hears", "fears", "reports", "wishes", "guesses",
        "bets", "states", "notes", "rules", "promises", "warns", "argues", "hints", "reckons", "suggests", "suspects", "insists", "admits", "agrees", "announces",
        "assumes", "complains", "concludes", "confirms", "decides", "declares", "denies", "discovers", "doubts", "dreams", "ensures", "estimates", "expects",
        "explains", "forgets", "implies", "imagines", "indicates", "learns", "mentions", "notices", "predicts", "proves", "realises", "realizes", "recalls",
        "recommends", "regrets", "remembers", "repeats", "replies", "requires", "reveals", "senses", "swears", "supposes", "teaches", "tells", "understands",
        "worries", "writes", "demands", "requests", "asks", "proposes", "advises", "cries", "shouts", "jokes", "boasts", "threatens", "vows", "signals", "reads",
        "responds", "discloses", "alleges", "contends", "testifies", "acknowledges", "asserts", "emphasizes", "emphasises", "clarifies", "observes", "concedes",
        "demonstrates", "illustrates", "establishes", "guarantees", "checks", "orders", "maintains", "stresses", "adds", "answers", "whispers", "laughs",
        "specifies", "stipulates", "hypothesizes", "hypothesises", "theorizes", "theorises", "speculates", "submits", "dictates", "recognizes", "recognises",
        "determines", "underscores", "underlines", "conveys", "certifies", "pleads", "preaches", "attests", "verifies", "presumes", "foresees", "affirms",
        "laments", "infers", "deduces", "intends", "prefers", "prays", "resolves", "surmises", "posits", "hates", "loves",
    ]

    /// … whose plural names things as often: "weather reports", "insurance claims", "TV shows".
    static let whatIsSaid: Set<String> = [
        "reports", "claims", "shows", "estimates", "promises", "notes", "demands", "requests", "hopes", "fears", "doubts", "dreams", "states", "rules", "wishes",
        "bets", "hints", "guesses", "senses", "worries", "replies", "cries", "shouts", "jokes", "boasts", "vows", "signals", "answers", "orders", "checks",
        "stresses", "guarantees", "whispers", "laughs", "regrets", "resolves", "loves", "finds", "wins", "throws", "lets",
    ]

    /// A verb's form in -ing: "stopping" — not "sing", "bring", which have no verb without it.
    static func isDoing(_ w: String) -> Bool { w.hasSuffix("ing") && w.dropLast(3).contains { vowels.contains($0) || $0 == "y" } }

    /// Whether what comes after "Does it", "Can it", "Let it" is the verb these ask for, or a word that can only stand for one:
    /// "How does it work?", "Can it cause death?", "Did it last long?", "Does it still work?" — "Does it here?", "Did it you?",
    /// "Does it at the station?", "Did it last night?" have none.
    static func beginsWithAVerb(_ rest: [(word: String, tag: NLTag?)]) -> Bool {
        func none(_ w: String) -> Bool {
            Phrases.prepositions.contains(w) || Phrases.placePrepositions.contains(w) || Phrases.placeAdverbs.contains(w) || Phrases.particles.contains(w)
                || Phrases.whens.contains(w) || indefinites.contains(w) || openingAdverbs.contains(w) || ["enough", "past", "opposite"].contains(w)
        }
        var i = 0
        while i < rest.count, rest[i].tag == .adverb, !none(rest[i].word) { i += 1 }
        // ("Does it running?": of "When does the bus stop running?".)
        guard i < rest.count, let tag = rest[i].tag, [.verb, .noun, .adjective].contains(tag), !none(rest[i].word), !isDoing(rest[i].word) else { return false }
        return !(Phrases.timeOpeners.contains(rest[i].word) && i + 1 < rest.count && Phrases.whens.contains(rest[i + 1].word))
    }

    /// Whether what comes after these words, nearest first, begins its clause: after none; after a word that joins or
    /// opens one; after a word of how or when ("Then the bus stops"), or when it is said first ("In winter the bus stops
    /// here", "Every night the cold sets in").
    static func beginsClause(after rest: [(word: String, tag: NLTag?, at: Int)]) -> Bool {
        guard let first = rest.first else { return true }
        if opensClause(first.word) || ["and", "but", "or"].contains(first.word) || takesAClause(rest) { return true }
        // ("Now the bus stops here", "And then the bus stops", "how often the bus stops", "what time the bus stops".)
        // (Not what a tagger takes for one: "thicker skirt steaks", "Fasten your seat belts".)
        if (first.tag == .adverb && (first.word.hasSuffix("ly") || between.contains(first.word) || openingAdverbs.contains(first.word))) || first.word == "time",
           rest.count == 1 || opensClause(rest[1].word) || ["and", "but", "or", "what"].contains(rest[1].word) { return true }
        // ("On leave the crew sleeps late" — "Leave the phone calls to me", an order.)
        return Phrases.whens.contains(first.word) && (rest.count > 1 || !Phrases.occasions.contains(first.word)) && rest.dropFirst().allSatisfy {
            Phrases.timePrepositions.contains($0.word) || Phrases.determiners.contains($0.word) || Phrases.quantifiers.contains($0.word)
                || Phrases.whens.contains($0.word) || Phrases.timeOpeners.contains($0.word) || $0.tag == .number || $0.tag == .adjective }
    }
    static let openingAdverbs: Set<String> = [
        "then", "now", "here", "there", "today", "tonight", "tomorrow", "yesterday", "sometimes", "soon", "again", "meanwhile", "however", "perhaps", "maybe",
        "instead", "first", "second", "third", "next", "later", "thus", "so", "too", "therefore", "moreover", "besides", "otherwise", "afterwards", "nowadays",
        "outside", "inside", "upstairs", "downstairs", "long", "much", "far", "soon", "well", "fast", "early", "late",
    ]
    /// A word that opens a clause within a sentence: "when the bus stops", "that the bus stops", "how the bus stops".
    static func opensClause(_ w: String) -> Bool { Phrases.clauseOpeners.contains(w) || ["that", "how", "why", "whether"].contains(w) }
    /// Whether the words before, nearest first, are said of a whole clause, with no "that" between: "I think the bus stops here", "She
    /// says…", "I'm sure…", "It seems…", "He told me…" — not of a thing, as "I like the bus stops here", "I know…", "I heard…" may be, nor
    /// "“It is wrong,” said the rights groups".
    static func takesAClause(_ rest: [(word: String, tag: NLTag?, at: Int)]) -> Bool {
        guard rest.count > 1, let first = rest.first else { return false }
        if ["me", "us", "him", "her", "them", "you"].contains(first.word) { return ["tell", "tells", "told", "remind", "reminds", "reminded"].contains(rest[1].word) }
        return thinking.contains(first.word)
    }
    private static let thinking: Set<String> = [
        "think", "thinks", "thought", "hope", "hopes", "hoped", "guess", "guessed", "suppose", "supposes", "supposed", "believe", "believes", "believed",
        "suspect", "suspects", "suspected", "assume", "assumes", "assumed", "bet", "wish", "wishes", "wished", "say", "says", "said", "seems", "seemed",
        "sure", "certain", "afraid", "glad", "sorry", "convinced",
    ]
    /// Those that may be a preposition as well: "as silver bullets", "before the phone calls".
    static let openersOrPrepositions: Set<String> = ["as", "before", "after", "since"]

    /// Whether a thing's name may be one more of several before it, or follow a preposition, rather than begin a clause: "soaps
    /// and shower gels", "such as Petri dishes", "gnats, mosquitoes, crane flies" — not after what is said first of when or
    /// where ("In winter, the bus stops here"), nor after a clause ("The door opens and the bus stops").
    static func mayBeOneMore(_ thing: Thing, in text: String) -> Bool {
        let ns = text as NSString
        // ("… and even vacuum flasks", "or more pollen grains", "not paper clips".)
        if thing.rest.first?.word == "not" { return true }
        if let w = thing.rest.first(where: { $0.tag != .adverb })?.word, ["and", "or"].contains(w),
           let k = thing.rest.firstIndex(where: { $0.word == w }) {
            guard let before = thing.rest.dropFirst(k + 1).first else { return !isAtHead(thing.rest[k].at, of: text) }
            return !((before.tag == .verb && !isDoing(before.word)) || Phrases.particles.contains(before.word) || before.word.hasSuffix("ly"))
        }
        // ("As soon as the bus stops", "as long as the phone rings" — "as far as the bus stops".)
        if let w = thing.rest.first?.word, !(w == "as" && thing.rest.count > 1 && ["soon", "long"].contains(thing.rest[1].word)) {
            if openersOrPrepositions.contains(w), !isAtHead(thing.rest[0].at, of: text) { return true }
        }
        // What stands right before it, and what it ends, up to the sentence's head.
        func mark(before at: Int) -> (at: Int, mark: Unicode.Scalar)? {
            var i = at - 1
            while i >= 0, [32, 0xA0].contains(ns.character(at: i)) { i -= 1 }
            return i < 0 ? nil : (i, Unicode.Scalar(ns.character(at: i)) ?? " ")
        }
        guard let (i, m) = mark(before: thing.start) else { return false }
        if ["(", "/", "-"].contains(m) { return true }
        guard m == "," else { return false }
        var j = i - 1
        while j >= 0, i - j < 90, !",.!?;:\n".unicodeScalars.contains(Unicode.Scalar(ns.character(at: j)) ?? " ") { j -= 1 }
        guard j < 0 || ns.character(at: j) != 44 else { return true }
        let said = ns.substring(with: NSRange(location: j + 1, length: i - j - 1)).lowercased().split(whereSeparator: { !$0.isLetter && $0 != "'" }).map(String.init)
        guard let first = said.first else { return true }
        return !(opensClause(first) || Phrases.prepositions.contains(first) || ["thanks", "due", "despite", "given", "without", "like", "unlike", "just", "according"].contains(first) || Phrases.timePrepositions.contains(first) || Phrases.placePrepositions.contains(first)
            || (Phrases.timeOpeners.contains(first) && said.contains(where: Phrases.whens.contains)) || (said.count == 1 && (Phrases.whens.contains(first) || first.hasSuffix("ly") || clauseStarts.contains(first)
                || ["first", "now", "today", "however", "sometimes", "often", "still", "next", "here", "there", "instead", "meanwhile"].contains(first))))
    }
    /// A word at a sentence's head: nothing before it, or the mark that ends another.
    static func isAtHead(_ at: Int, of text: String) -> Bool {
        let before = (text as NSString).substring(to: at).last { !" \u{A0}\"“‘'(".contains($0) }
        return before.map { ".!?;\n".contains($0) } ?? true
    }

    /// Adjectives that name people after "the": "The poor live on", "The dead end up in heaven".
    static let peopleByAnAdjective: Set<String> = [
        "poor", "rich", "wealthy", "old", "elderly", "young", "dead", "living", "sick", "ill", "wounded", "injured", "blind", "deaf", "disabled",
        "homeless", "unemployed", "jobless", "hungry", "needy", "strong", "weak", "brave", "faithful", "innocent", "guilty", "famous", "powerful",
    ]
    /// Whether a word is what one thing does or did: the verb's third person in -s, or its past ("sets", "set").
    static func isThirdPersonOrPast(_ form: String, of verb: String) -> Bool {
        if form != verb, made(verb, .s).contains(form) || made(verb, .ed).contains(form) { return true }
        return principalParts(of: verb)?.past.contains(form) == true
    }

    /// An adjective may name the thing, too, after "the" at the beginning of its clause: "The cold sets in at night" — with no
    /// verb after for the clause to have ("The best man up there is Bob"; but "When the cold sets in the birds leave"), and
    /// where the word after it does something (the engine asks the dictionaries).
    static func adjectiveMayNameTheThing(_ around: FormTags.Around) -> Bool {
        let before = around.placedBefore(8, clause: true)
        guard before.count >= 2, before[0].tag == .adjective, before[1].word == "the" else { return false }
        let rest = Array(before.dropFirst(2))
        return beginsClause(after: rest) && (rest.first.map { Phrases.clauseOpeners.contains($0.word) } == true
            || ownVerb(in: around.rest(from: before[1].at, read: "we")) != .found)
    }

    /// Verbs whose third person is another noun's plural: "leaves" is leave's and leaf's.
    static let verbLikeAPlural: [String: [String]] = ["leaves": ["leave"], "lives": ["live"], "shelves": ["shelve"], "halves": ["halve"],
                                                      "calves": ["calve"], "thieves": ["thieve"], "analyses": ["analyse", "analyze"]]
    /// … and whose plural it is.
    static let pluralLikeAVerb: [String: String] = ["leaves": "leaf", "lives": "life", "shelves": "shelf", "halves": "half", "calves": "calf",
                                                    "thieves": "thief", "analyses": "analysis"]

    /// What has leaves that one names by it: "mint leaves".
    static let plants: Set<String> = [
        "mint", "basil", "rosemary", "sage", "thyme", "parsley", "coriander", "cilantro", "oregano", "dill", "tarragon", "marjoram", "sorrel", "fennel",
        "chervil", "bay", "curry", "tea", "tobacco", "coca", "khat", "betel", "stevia", "cannabis", "hemp", "spinach", "lettuce", "cabbage", "kale", "chard",
        "watercress", "celery", "beet", "beetroot", "turnip", "radish", "endive", "chicory", "artichoke", "dandelion", "nettle", "clover", "fern", "ivy", "holly",
        "oak", "maple", "birch", "beech", "elm", "poplar", "willow", "aspen", "chestnut", "walnut", "sycamore", "hawthorn", "palm", "banana", "coconut", "fig",
        "vine", "grape", "olive", "laurel", "lemon", "lime", "mango", "strawberry", "raspberry", "blackberry", "mulberry", "eucalyptus", "ginkgo", "lotus", "lily",
        "pandan", "neem", "moringa", "tomato", "potato", "pumpkin", "cassava", "taro", "aloe", "agave", "rhubarb", "lemongrass", "bamboo", "rose", "hibiscus", "magnolia",
    ]
    /// Verbs of seeming, whose "like" is no verb: "The alarm sounds like a siren" — "The bus drivers like coffee".
    static let seemingLike: Set<String> = ["looks", "sounds", "feels", "tastes", "smells", "seems", "acts", "behaves", "works", "runs", "reads", "flies"]
    /// Words that set a thing apart from its kind: "The best coffee shops in Paris" names several as well as "The best team wins" one.
    static let settingApart: Set<String> = ["best", "worst", "top", "most", "least", "latest", "newest", "biggest", "largest", "greatest", "top-rated"]

    /// What a compound adjective begins and ends with: "first-degree", "long-term", "two-bedroom".
    static let compoundHeads: Set<String> = ["first", "second", "third", "fourth", "fifth", "last", "next", "high", "low", "long", "short", "full", "part", "half",
                                             "top", "mid", "multi", "single", "double", "large", "small", "real", "one"]
    static let compoundMeasures: Set<String> = ["degree", "year", "day", "hour", "minute", "month", "week", "mile", "metre", "meter", "foot", "inch", "level", "class",
                                                "hand", "time", "term", "quality", "speed", "rate", "price", "cost", "grade", "stage", "person", "page", "storey", "star",
                                                "bedroom", "point", "pound", "dollar", "party", "range", "scale", "size", "way", "piece", "lane", "figure", "profile",
                                                "risk", "income", "generation", "century"]
    /// Prepositions that open no clause: "In their past lives", "At what time" — not "After the bus stops".
    static let headingPrepositions: Set<String> = ["in", "on", "at", "by", "with", "from", "to", "of", "under", "over", "through", "near", "behind", "during",
                                                   "into", "without", "within", "between", "among", "against", "around", "for"]
    /// Whether a word may be a verb, whatever the sentence uses it as: "flicker" ("They flicker it") — not "software".
    static func isVerbToo(_ w: String) -> Bool {
        ["clear", "dirty", "tire"].contains(w)
            || FormTags.Around(text: "They \(w) it.", range: NSRange(location: 5, length: w.utf16.count), language: "en").lexicalClass == .verb
    }

    /// Several words that open a clause as "when" does, read as that: "every time | he calls", "the moment | the lights go out", "by the time | we left", "in case | it rains",
    /// "the way | she likes it", "however hard | they try". Not "the second floor", "the way to the park", "the day trips".
    static func whenever(_ rest: [(word: String, tag: NLTag?)]) -> [(word: String, tag: NLTag?)] {
        func isSubject(_ t: Int, orThings: Bool) -> Bool {
            guard t + 1 < rest.count, case let (w, tag) = rest[t] else { return false }
            return subjects.contains(w) || indefinites.contains(w) || w == "people" || (tag == .determiner && !["of", "that", "this"].contains(w))
                || (rest[t + 1].word == "of" && ["most", "all", "some", "many", "few", "none", "half", "both", "one", "two", "three", "several", "each", "any"].contains(w))
                || (orThings && (tag == .number ? rest[t + 1].tag == .noun : tag == .noun && isSeveral(w) && (rest[t + 1].tag == .verb || beForms.contains(rest[t + 1].word))))
        }
        func opener(_ i: Int) -> Int {
            let words = rest[i...].prefix(3).map(\.word)
            // (Not "during the night both …", "until the day he left".)
            guard words.count == 3, words[0] != "the" || i == 0 || !["in", "of", "by", "on", "at", "during", "until", "till", "since", "from", "to", "for", "about", "before", "after"].contains(rest[i - 1].word) else { return 0 }
            switch (words[0], words[1]) {
            case ("the", "moment"), ("the", "minute"), ("the", "second"), ("the", "instant"), ("every", "time"), ("each", "time"), ("any", "time"), ("in", "case"): return isSubject(i + 2, orThings: true) ? 2 : 0
            case ("the", "way"): return isSubject(i + 2, orThings: false) ? 2 : 0
            case ("the", let w) where Phrases.timeUnits.contains(w) || Phrases.whens.contains(w): return isSubject(i + 2, orThings: false) ? 2 : 0
            case ("the", "first"), ("the", "last"), ("the", "next"): return words[2] == "time" && isSubject(i + 3, orThings: true) ? 3 : 0
            case ("by", "the"): return words[2] == "time" && isSubject(i + 3, orThings: true) ? 3 : 0
            case ("however", _): return [.adjective, .adverb].contains(rest[i + 1].tag ?? .otherWord) && isSubject(i + 2, orThings: true) ? 2 : 0
            case ("whatever", _), ("whichever", _), ("whoever", _): return isSubject(i + 1, orThings: true) ? 1 : 0
            default: return 0
            }
        }
        guard rest.contains(where: { ["the", "every", "each", "any", "in", "by", "however", "whatever", "whichever", "whoever"].contains($0.word) }) else { return rest }
        var out: [(word: String, tag: NLTag?)] = [], i = 0
        while i < rest.count {
            let n = opener(i)
            if n > 0 { out.append(("when", .pronoun)); i += n } else { out.append(rest[i]); i += 1 }
        }
        return out
    }
    /// Where the verb of a clause of when, if or why stands, right after such a word: "when she | was away", "if the weather | is bad".
    static func verbOfWhen(_ rest: [(word: String, tag: NLTag?)]) -> Int? {
        let helping = beForms.union(haveForms).union(auxiliaries).union(["'re", "'ve", "'ll", "'d", "ca", "wo"])
        guard rest.count > 2, sayingWhen.contains(rest[0].word) else { return nil }
        // Who does what it tells: "she", "nobody", "the boss", "children", "the two of us".
        var t = 1
        let alone = subjects.contains(rest[1].word) || indefinites.contains(rest[1].word)
        if alone || rest[1].word == "there" { t = 2 } else {
            while t < rest.count, [.determiner, .number, .adjective, .noun].contains(rest[t].tag ?? .otherWord) || (t > 1 && rest[t].word == "of")
                    || (rest[t - 1].word == "of" && ["us", "you", "them"].contains(rest[t].word)) { t += 1 }
            guard t > 1, rest[t - 1].tag == .noun || rest[t - 2].word == "of" else { return nil }
            // ("While the city sleeps", "whenever my boss calls": two nouns to a tagger — not "when the phone calls are over", "when tea lovers have been waiting".)
            if t > 2, case let (who, does) = (rest[t - 2], rest[t - 1].word), who.tag == .noun, !isSeveral(who.word), does.hasSuffix("s"), !does.hasSuffix("ss"),
               !endsNames.contains(String(does.dropLast())) || Phrases.namesSomeone(who.word),
               FormTags.Around(text: "When the girl \(does) it is late.", range: NSRange(location: 14, length: does.utf16.count), language: "en").lexicalClass == .verb { return t < rest.count - 1 ? t - 1 : nil }
        }
        while t < rest.count, between.contains(rest[t].word) || rest[t].tag == .adverb { t += 1 }
        // ("When you ring", "if nobody answers", nouns to a tagger.)
        guard t + 1 < rest.count, case let v = rest[t].word, !isDoing(v), rest[t].tag == .verb || helping.contains(v)
                || (t == 2 && alone && (isVerbToo(v) || (v.hasSuffix("s") && isVerbToo(String(v.dropLast()))))) else { return nil }
        return t
    }
    /// "The phone calls when she was away | annoyed me", "The coffee shops, if the weather is bad | are closed": a whole clause of when, if or why, and after
    /// it a verb with no subject of its own, which is what the things do. Not "The bus stops when the lights are red", "The dog barks when it hears people
    /// laugh", nor "The shop closes when it rains and nobody minds".
    static func theirsAfterWhen(_ rest: [(word: String, tag: NLTag?)], _ form: String) -> Bool {
        let helping = beForms.union(haveForms).union(auxiliaries).union(["'re", "'ve", "'ll", "'d", "ca", "wo"])
        guard rest.count > 4, var t = verbOfWhen(rest) else { return false }
        let v = rest[t].word
        // ("When you need them | are wrong", "if nobody answers | are free": else what these take may be another clause.)
        if causing.contains(v) || takingAClause.contains(v) || takingAClause.contains(v + "s") || sayingMore.contains(v) {
            if Phrases.objectPronouns.contains(rest[t + 1].word) || rest[t + 1].word == "you" { t += 1 }
            return t + 1 < rest.count && ["are", "were", "have"].contains(rest[t + 1].word)
        }
        t += 1
        // (The rest of it: "is closed", "has been away", "will be late".)
        if helping.contains(v) {
            while t < rest.count, between.contains(rest[t].word) || ["be", "been", "being"].contains(rest[t].word) { t += 1 }
            if t < rest.count, rest[t].tag == .verb, !helping.contains(rest[t].word) { t += 1 }
        }
        var things = 0
        while t < rest.count {
            let (w, tag) = rest[t], before = rest[t - 1], next = t + 1 < rest.count ? rest[t + 1].word : ""
            // ("The guide says if prices fall people will buy": who or what does it — no one thing where several do, "The TV shows when she sees the doctor | are over".)
            if things > 0, takingAClause.contains(form), before.tag == .noun, tag == .verb || helping.contains(w),
               isSeveral(before.word) || isPast(w) || ["had", "did", "will", "would", "can", "could", "shall", "should", "may", "might", "must"].contains(w) { return false }
            if helping.contains(w) { return tag != .noun && !["is", "was", "has", "does", "am", "be", "been", "being"].contains(w) && !subjects.contains(next) }
            // (Not what is a thing, before another's clause: "says when everyone was in bed | the shop is closed".)
            let toSomeone = ["me", "him", "us", "them", "her"].contains(next) || (Phrases.determiners.contains(next) && !beginsATime(t + 1, in: rest) && (tag == .verb || isPast(w) || w == "upset" || lone(w) == .verb))
            // ("The doctor thinks because she is young she will be fine".)
            if ["i", "he", "she", "we", "they"].contains(w) { return false }
            // (Not "when they come help us", nor "while my aunt is at work the shop is closed".)
            if !isDoing(w), !w.hasSuffix("s") || w.hasSuffix("ss"), isPast(w) || !["to", "at", "for", "with", "into", "of", "from", "by"].contains(before.word), !(["go", "come", "goes", "comes", "went", "came"].contains(before.word) && !isPast(w) && (w == "help" || !isDone(t, in: rest))) {
                if isDone(t, in: rest) || (w == "close" && ["at", "on", "in", "early"].contains(next)) || (next == "well" && isVerbToo(w)) { return true }
                // (Not "when he lays siege to it", "when they give off too much heat".)
                let goesOn = isPast(w) || toSomeone || [.noun, .adjective, .adverb, .number].contains(t + 1 < rest.count ? rest[t + 1].tag ?? .otherWord : .otherWord)
                if isVerbToo(w), goesOn, tag == .verb || (toSomeone && [.noun, .adjective, .adverb].contains(tag ?? .otherWord)) {
                    return !isPastParticiple(w) || toSomeone || (ofItself.contains(w) && before.tag != .noun)
                }
            }
            // (Another clause, or one more of the same.)
            if [",", ".", "!", "?", ";", ":", "—", "–", "and", "or", "but", "so", "who", "which"].contains(w) || opensClause(w) { return false }
            if tag == .verb, before.word != "to" { return false }
            if beginsATime(t, in: rest) || Phrases.prepositions.contains(w) || Phrases.placePrepositions.contains(w) { things = 0 } else if tag == .noun, before.tag != .noun { things += 1 }
            // ("When they open the door the men painted".)
            if things > 0, before.tag == .noun, Phrases.determiners.contains(w), !beginsATime(t, in: rest) { return false }
            t += 1
        }
        return false
    }
    /// "The bus stops but not the trains | were late", "The phone calls as well as the visits | have ended", "The night shifts so far | have been quiet": one more thing
    /// set beside them, or a word of when, and a verb for all — not "The radio works as well as the old ones did".
    static func theirsAfterAnother(_ rest: [(word: String, tag: NLTag?)]) -> Bool {
        let theirs: Set<String> = ["are", "were", "have", "had", "will", "would", "can", "could", "should", "may", "might", "must"], words = rest.prefix(3).map(\.word)
        guard rest.count > 4 else { return false }
        var t = words.starts(with: ["but", "not"]) || words.starts(with: ["so", "far"]) ? 2 : words == ["as", "well", "as"] ? 3 : 0
        guard t > 0 else { return false }
        let from = t
        if words[0] != "so" {
            while t < rest.count, [.determiner, .adjective, .number, .noun].contains(rest[t].tag ?? .otherWord) { t += 1 }
            guard t > from else { return false }
        }
        return t < rest.count && (theirs.contains(rest[t].word) || isDone(t, in: rest))
    }
    /// "The phone calls my sister makes", "The gift shops the city has built": who does what to them, and nothing more. `perhaps` where the last word may be said of the
    /// thing before it: "The bus stops the council closed" — "The cook serves the fish grilled".
    static func onlySaysWhich(_ rest: [(word: String, tag: NLTag?)]) -> OwnVerb {
        guard let first = rest.first, first.tag == .determiner, first.word != "no" else { return .missing }
        let end = rest.last.map { [".", "!", "?"].contains($0.word) } == true ? rest.count - 1 : rest.count
        // ("The gift shops my mother visits", "The bus stops the council plans": one more thing to a tagger, and either may be.)
        if end > 2, rest[1..<end].allSatisfy({ [.adjective, .number, .noun].contains($0.tag ?? .otherWord) }), case let (who, does) = (rest[end - 2], rest[end - 1].word),
           Phrases.namesSomeone(who.word) || groups.contains(who.word), !isSeveral(who.word), does.hasSuffix("s"), !does.hasSuffix("ss"), isVerbToo(String(does.dropLast())) { return .perhaps }
        guard let t = rest.indices.dropFirst().first(where: { ![.adjective, .number, .noun].contains(rest[$0].tag ?? .otherWord) }), t > 1 else { return .missing }
        guard rest[t - 1].tag == .noun, !isSeveral(rest[t - 1].word), t < end else { return .missing }
        if ["has", "had", "was", "is"].contains(rest[t].word), t + 2 == end, rest[t + 1].tag == .verb { return .found }
        guard t + 1 == end, case let (w, tag) = rest[t], tag == .verb else { return .missing }
        if isPast(w) || isPastParticiple(w) { return isPastParticiple(w) ? .perhaps : .found }
        guard w.hasSuffix("s"), !w.hasSuffix("ss") else { return .missing }
        // (Or more things, verbs to a tagger: "The shop sells its bread rolls", "The city plans the beach walks".)
        return Phrases.namesSomeone(rest[t - 1].word) || !mayBeAThing(w) ? .found : .perhaps
    }
    static let sayingWhen: Set<String> = ["when", "whenever", "while", "whilst", "if", "unless", "because", "although", "though", "once", "until", "till", "before", "after", "since", "as"]
    /// Verbs after which another may be someone else's, in "-s" or past: "when he said they lied", "when you keep them warm".
    static let sayingMore: Set<String> = ["said", "thought", "knew", "told", "found", "felt", "hoped", "wished", "believed", "feared", "claimed", "keep", "keeps", "kept", "leave", "left",
                                          "want", "wants", "wanted", "like", "likes", "liked", "find", "need", "tell", "ask", "asked"]
    /// How surely a word in "-s" is one or the other: surely enough to set a dictionary's name of two words aside, or only to
    /// say what the word is where no such name is found.
    enum Reading: Int {
        case noun = -2, likelyNoun, open, likelyVerb, verb
        var isVerb: Bool { rawValue > 0 }
    }
    /// Whether a word in "-s" is what the one named before it does — a verb's third person: "The bus stops outside my house",
    /// "This bus stops here", "Every day starts with coffee", "He analyses the data" — or the plural of a thing's name:
    /// "The bus stops near my house are closed", "This morning trains were late", "A few phone calls later". Open where the
    /// words around don't tell ("I waited at the bus stops").
    ///
    /// The clause tells: it has a verb of its own for several things, or none but this word (`ownVerb`). A piece of text with
    /// no end mark may be a heading, "The best coffee shops in Paris", and one with no article names things, "Bee stings and
    /// insect bites": there, only what a tagger reads as a verb is one. (The review of e2174df, H03; an independent one of its
    /// repair, which read every plural after a time, a number or an adjective as a verb.)
    static func thirdPerson(_ around: FormTags.Around) -> Reading {
        let said = around.before(5, clause: true).drop { between.contains($0) || ($0.count > 3 && $0.hasSuffix("ly")) }
        if let w = said.first, ["he", "she"].contains(w) || (w == "it" && said.dropFirst().first.map { clauseStarts.contains($0) } != false) { return .verb }
        if around.followsACompoundAdjective { return .likelyNoun }
        guard let thing = thingBefore(around) else {
            // ("John still lives in London", "The shop also stocks bread": a word of how stands between it and what it does.)
            guard let w = around.placedBefore(1).first, still.contains(w.word), let who = thingBefore(around, passing: 1),
                  !who.isSeveral, !isSeveral(who.word), beginsClause(after: who.rest) else { return .open }
            let named = (around.text as NSString).substring(with: NSRange(location: who.start, length: 1)) != String(who.name.last!.word.prefix(1))
            return who.isOne || who.isKnown || named ? .verb : .open
        }
        // What a tagger reads as a verb is one, but for clear signs of the contrary. (A dozen thousand of a dictionary's own examples, read by eye:
        // what the rest of a sentence says against it was wrong twice in three.)
        let verbal = around.lexicalClass == .verb
        // ("Those phone calls", "the two office blocks" — "None of these firms seems to…", "The 512 model costs more": several things already
        // named, or what one is called.)
        if thing.isSeveral {
            return verbal && (isSeveral(thing.word) || Phrases.whens.contains(thing.word) || (thing.name.last?.word == "the" && thing.name.contains { Int($0.word) != nil })) ? .open : .noun
        }
        if ["dozen", "few", "pair", "hundred", "thousand", "million", "handful", "bunch"].contains(thing.word), !verbal { return .noun }
        let written = around.text as NSString, form = written.substring(with: around.range).lowercased()
        // ("A couple slices left" — "The couple lives in London", who are two.)
        if thing.word == "couple", thing.name.last?.word == "a", form != "lives", !verbal { return .noun }
        // (What a preposition at the clause's head is said of does nothing: "In their past lives they were kings" — "In the forest
        // lives a bear" is the bear.)
        if thing.rest.count == 1, headingPrepositions.contains(thing.rest[0].word),
           around.next.map({ subjects.contains($0.word) }) ?? around.isBeforeAComma { return .likelyNoun }
        // ("Garnish with mint leaves", "basil leaves and tomatoes" — "The mint leaves a cool taste", "Then Ivy leaves", who is someone.)
        if form == "leaves", plants.contains(thing.word), around.next.map({ !Phrases.determiners.contains($0.word) && !Phrases.objectPronouns.contains($0.word) }) != false {
            let what = NSRange(location: thing.name[0].at, length: (thing.word as NSString).length)
            if !ProperNames.isName(written.substring(with: what), at: what, in: around.text, language: "en", kinds: [.personalName]) { return .noun }
        }
        // ("The first thing the baby needs is milk", "The weight this bridge carries has doubled": one thing, right after what the clause tells of — "On Monday
        // the gas works was closed", "Cleaning the car windows is easy".)
        if let next = around.next?.word, ["is", "was", "has", "does"].contains(next), form != "works", thing.isOne || thing.isKnown {
            let end = thing.name.indices.dropFirst().first { [.determiner, .pronoun].contains(thing.name[$0].tag ?? .otherWord) } ?? thing.name.count - 1
            let of = end + 1 < thing.name.count ? thing.name[end + 1] : thing.rest.first
            if let of, of.tag == .noun, !isDoing(of.word), !Phrases.whens.contains(of.word), !Phrases.timeUnits.contains(of.word) { return .verb }
        }
        guard beginsClause(after: thing.rest) else {
            // ("Does it matter who the captain backs?", "It is what the doctor orders" — "what the exam results mean".)
            guard let w = thing.rest.first?.word, ["who", "whom", "what"].contains(w), thing.isOne || thing.isKnown, !isSeveral(thing.word),
                  case let rest = around.rest(from: thing.start, read: "we"), ownVerb(in: rest) == .missing, ownVerbAfterAPhrase(rest) == .missing else { return .open }
            return .likelyVerb
        }
        func capital(_ at: Int) -> Bool { CharacterSet.uppercaseLetters.contains(Unicode.Scalar(written.character(at: at)) ?? " ") }
        // (A name in capitals is one, whatever its ending: "The United States plans to…". A title has them all: "Cheap Hotel Rooms".)
        let title = capital(around.range.location), isNamed = capital(thing.name[0].at) && !title && (thing.name.count > 1 || !thing.rest.isEmpty)
        // ("The sports shops": several already — "One of the hunters says…", "Williams wants to…", of the one named before, or a name of its own.)
        if !isNamed, !verbal, isSeveral(thing.word) { return .noun }
        let rest = whenever(around.rest(from: thing.start, read: "we")), next = rest.first?.word ?? ""
        // (What a tagger says of "leaves" and "lives" is no proof without a sentence's end: "The tea leaves in the pot".)
        let ended = rest.last.map { [".", "!", "?"].contains($0.word) } == true
        let asVerb = verbal && (ended || verbLikeAPlural[form] == nil), determined = thing.isOne || thing.isKnown
        // In a clause that says more of the thing before it, a verb after it is that thing's: "The promises that everyone knows | are empty".
        // (Not of one that only reports: "He points out that guest rooms and kitchens have…".)
        let opening = thing.rest.first?.word ?? ""
        // ("It is as moving as the street fights in the first half hour": what it is like — "as soon as the bell rings", "as hard as the wind blows".)
        if opening == "as", thing.rest.count > 2, thing.rest[2].word == "as", !thing.rest[1].word.hasSuffix("ly"),
           !["soon", "long", "far", "often", "much", "many", "little", "fast", "quick", "early", "late", "hard", "well"].contains(thing.rest[1].word) { return .open }
        // ("Not the clock faces, the hands.")
        if opening == "not", thing.rest.count == 1, let which = thing.name.last?.word, which == "the" || possessives.contains(which) { return .likelyNoun }
        // (Or right after the things it tells of: "The charges Smith faces | carry a fine".)
        let tellingMore = ["which", "whom", "who", "what", "how", "why", "whether", "where"].contains(opening) || (thing.name.count > 1 && isSeveral(thing.name[1].word)
                && !["'", "’"].contains(written.substring(with: NSRange(location: min(thing.name[1].at + (thing.name[1].word as NSString).length, written.length - 1), length: 1))))
            || (opening == "that" && thing.rest.count > 1 && ([.noun, .pronoun, .determiner].contains(thing.rest[1].tag ?? .otherWord) || indefinites.contains(thing.rest[1].word)))
        // ("Choose pieces that last", "Avoid soaps with scent", "Use gloves to pick them": an order, and what it is done to.)
        if verbal, thing.name.count == 1, !mostlyDone.contains(form), !takingAClause.contains(form), ordering.contains(thing.word),
           thing.rest.isEmpty || ["and", "to", "or", "then"].contains(opening) { return .noun }
        // ("The house where Mary lives is old": the verb of what the clause says more of, one thing.)
        if ["is", "was", "has", "does"].contains(next), thing.rest.count > 1, thing.rest[1].tag == .noun,
           ["where", "when", "why", "how", "that", "which"].contains(thing.rest[0].word) { return .verb }
        // ("The first thing Tom needs is…", "The weddings Rosa films look…": someone, right after what the clause tells of.)
        let someone = capital(thing.name[0].at) && !title && thing.name.count > 1 && thing.name[1].tag == .noun && !capital(thing.name[1].at)
            && !((thing.word as NSString).length > 1 && capital(thing.name[0].at + 1)) && !(["and", "or", ","].contains(next) && rest.count > 1 && (rest[1].tag != .verb || isDoing(rest[1].word)))
        if someone, ["is", "was", "has", "does"].contains(next) { return .verb }
        if someone, isSeveral(thing.name[1].word), case let who = NSRange(location: thing.name[0].at, length: (thing.word as NSString).length),
           Phrases.namesSomeone(thing.word) || ProperNames.isName(written.substring(with: who), at: who, in: around.text, language: "en", kinds: [.personalName]),
           !rest.prefix(2).contains(where: { ["are", "were", "have"].contains($0.word) }) { return .verb }
        // ("The speech she makes is…", "promises that everyone knows are…": said of what a clause tells more of.)
        if verbal, ["is", "was", "has", "does"].contains(next) || (["are", "were", "have"].contains(next) && tellingMore) { return .open }
        // ("The beauty queens' mothers"; "The gas works was closed", a noun in -s that is one.)
        if ["'", "’", "is", "was", "has", "does", "are", "were", "have"].contains(next) { return .noun }
        // ("The car keys!")
        if next == "!", opener(of: thing, in: around.text) == nil { return asVerb ? .likelyVerb : .open }
        // (One thing, and what it does: "A bee stings when threatened" — a time does so too, or says when: "This morning trains…". Not
        // a name's own plural: "an earth sciences professor".)
        let more = mayBeOneMore(thing, in: around.text) && !(opening == "not" && ["every", "each"].contains(thing.name.last?.word))
        // ("Dogs chase cats", "The farmers plant crops": what several do, which a tagger has for one more noun of the name — not "The
        // arms trade kills people", whom it does it to right after.)
        if thing.name.count > 1, around.lexicalClass == .noun, rest.first?.tag != .noun, isSeveral(thing.name[1].word), isVerbToo(thing.word) { return .likelyNoun }
        if thing.isOne, thing.name.last?.word != "that", !Phrases.whens.contains(thing.word), asVerb || (rest.first?.tag != .noun && !more) { return .verb }
        if next == "like", seemingLike.contains(form) { return .verb }
        // ("The road turns left and climbs", "The path bends sharply right": a way to go, no verb — "The show's twists left the audience dazed".)
        if turning.contains(form), let at = rest.firstIndex(where: { !($0.tag == .adverb && $0.word.hasSuffix("ly")) }), ["left", "right"].contains(rest[at].word),
           at + 1 == rest.count || opensClause(rest[at + 1].word) || (!Phrases.determiners.contains(rest[at + 1].word) && !["by", "over", "out"].contains(rest[at + 1].word) && ![.noun, .pronoun, .adjective, .number].contains(rest[at + 1].tag ?? .otherWord)) { return verbal ? .verb : .likelyVerb }
        let opener = more ? nil : opener(of: thing, in: around.text)
        // (Said first, its clause ends at the comma: "When the bus stops, get off" — "studies show that personality disorders,
        // especially …" goes on after it. A noun alone after a preposition of time may be no clause: "Before safety razors, …".)
        let first = opener.map { o in
            isAtHead(o.at, of: around.text) || (thing.rest.count > 1 && thing.rest[1].tag == .adverb && isAtHead(thing.rest[1].at, of: around.text))
                || (o.word == "as" && thing.rest.count > 2 && isAtHead(thing.rest[2].at, of: around.text))
        } == true
        if first, !determined, let w = opener?.word, openersOrPrepositions.contains(w), next == "," { return .open }
        // ("After the tax cuts we went home": what one did then is told with no "cuts" — "When the bell rings we run".)
        if let w = opener?.word, openersOrPrepositions.contains(w), ["i", "we", "he", "she", "they"].contains(next), rest.count > 1, isPast(rest[1].word) { return .noun }
        // ("The train leaves, which means people have to walk": said of all that, no plural's.)
        if next == ",", rest.count > 3, rest[1].word == "which", ["is", "was", "has"].contains(rest[2].word) || (rest[2].tag == .verb && rest[2].word.hasSuffix("s") && !rest[2].word.hasSuffix("ss")) {
            return verbal ? .verb : .open
        }
        // ("The farmer shouts, “Shut the gate!”": what one says is no clause of the shouts'.)
        if next == ",", rest.count > 1, ["\"", "“", "‘"].contains(rest[1].word), asVerb || around.sentenceAfterAsWritten.drop(while: { !$0.isLetter }).first?.isUppercase == true { return asVerb ? .verb : .likelyVerb }
        // ("I said the car keys, not the house keys.")
        if next == ",", takesAClause(thing.rest) { return .open }
        // ("When the bus stops people get off", "If the lift breaks nobody will know", with no comma: someone else, who does something.)
        if first, let w = opener?.word, ["if", "when", "whenever", "once"].contains(w),
           someoneElseDoes(rest, named: Set(around.sentenceAfterAsWritten.split(whereSeparator: { !$0.isLetter }).prefix(1).filter { $0.first?.isUppercase == true }.map { $0.lowercased() })) {
            return asVerb ? .verb : .likelyVerb
        }
        // ("The guest names list was lost", "The county parks director resigned": a longer name, which has the verb.)
        if !takingAClause.contains(form), !causing.contains(form), case let within = verbOfALongerName(around, rest), within != .missing { return within == .found ? .noun : .open }
        // ("The seller claims both were tested": of whom or what it is told.)
        if verbal, whatIsSaid.contains(form), ["both", "all", "none", "neither", "each", "some", "many", "most", "others"].contains(next), rest.count > 1,
           beForms.contains(rest[1].word) || haveForms.contains(rest[1].word) || auxiliaries.contains(rest[1].word) { return .open }
        // (A name's words: "The bus stops at Oxford Circus".)
        let named = Set(around.sentenceAfterAsWritten.split(whereSeparator: { !$0.isLetter }).filter { $0.first?.isUppercase == true }.map { $0.lowercased() })
        let own: OwnVerb = {
            let own = ownVerb(in: rest, opened: first, named: named, ofPeople: Phrases.namesSomeone(form) || whoTheyAre.contains(form))
            guard own != .found else { return own }
            if saidInThePast(thing, rest) { return .found }
            let later = ownVerbAfterAPhrase(rest, named: named)
            return later == .missing || (later == .perhaps && own == .likely) ? own : later
        }()
        // ("If the bell rings shut the windows", "When the timer beeps cut the string": what to do then, no verb of several rings.)
        if own == .found, first, let w = opener?.word, ["if", "when", "whenever", "once"].contains(w), case let order = orderNext(in: rest), order != .missing { return order == .found && ended ? .likelyVerb : .open }
        // ("The phone calls when she was away | annoyed me" — "The study shows when they met | changed everything", a clause that does it.)
        // ("The bus stops but not the trains | were late", "The phone calls so far | have been short".)
        // ("The weather reports before the storm | were wrong".)
        if ["after", "before", "since", "until", "till", "once"].contains(next), doNotAgree(after: 0, in: rest) { return .noun }
        if theirsAfterWhen(rest, form) || theirsAfterAnother(rest) { return whatIsSaid.contains(form) ? .open : .noun }
        // ("The phone calls she made", "… that she made" — "The report says that she left", "The menu includes the wine we ordered".)
        let ofItsOwn = takingAClause.contains(form) || causing.contains(form) || mostlyDone.contains(form)
        // ("The talks having collapsed, he went home": what had happened first — "The boss admits having lied, but…".)
        if next == "having", !["admits", "denies", "regrets", "recalls", "remembers", "mentions", "hates", "resents"].contains(form), rest.count > 2, isPastParticiple(rest[1].word),
           let c = rest.firstIndex(where: { $0.word == "," }), c + 2 < rest.count, !["and", "but", "or", "so"].contains(rest[c + 1].word) { return ofItsOwn ? .open : .noun }
        let begun = next == "that" || (subjects.contains(next) && next != "it" && (next != "you" || (rest.count > 1 && !ofItsOwn && (isPast(rest[1].word) || ["have", "are", "were"].contains(rest[1].word)))))
        let opened = thing.rest.first.map { ($0.word != "that" && opensClause($0.word)) || Phrases.timeUnits.contains($0.word) } == true
        // ("The road signs whose names we know | are old" — "The rota shows whose turn it is".)
        if next == "whose", rest.indices.dropFirst(3).contains(where: { rest[$0 - 1].tag == .verb && (["are", "were", "have"].contains(rest[$0].word) || isDone($0, in: rest)) }) {
            return whatIsSaid.contains(form) ? .open : .noun
        }
        if !verbal || !ofItsOwn, saysWhich(rest, form: form, opened: opened, surely: verbal && !begun, named: named) { return .noun }
        // ("The phone calls my sister makes", "The bus stops the council closed", with no verb of theirs: a heading, or half a sentence.)
        if !ofItsOwn, case let only = onlySaysWhich(rest), only != .missing { return only == .found ? .noun : .open }
        // (Whatever comes later, no one thing does it right before "we" or "she", or "that we": "The coffee shops we went to start early", "The bus stops that
        // no one uses need repair" — "When the bus stops we get off", "The report says we eat too much".)
        let whose = ["that", "which", "whom"].contains(next) && rest.count > 1 ? rest[1].word : next
        if !opened, !ofItsOwn, ["i", "we", "he", "she", "they"].contains(whose) || (whose == "you" && rest.count > 1 && isPast(rest[1].word))
            || (whose != next && (subjects.contains(whose) || indefinites.contains(whose) || (whose == "no" && rest.count > 2 && rest[2].word == "one"))) { return verbal ? .open : .noun }
        // ("The overtime requests nobody answers end up here": what nobody does with them, a thing to a tagger.)
        if !opened, !ofItsOwn, indefinites.contains(next), rest.count > 2, rest[1].tag == .noun, isSeveral(rest[1].word) { return .open }
        // ("The tax cuts that the mayor wants fit well" — "The study hypothesises that the change may…", which no list has.)
        if !opened, !ofItsOwn, whose != next, Phrases.determiners.contains(whose) { return .open }
        // ("Simple measures such as rest", "the roars of howler monkeys", "traits that repel insects", "the soaps that are labelled mild".)
        if next == "such", rest.count > 1, rest[1].word == "as" { return .noun }
        if verbal, (next == "including" && !ofItsOwn) || (next == "of" && !withOf.contains(form) && form != "consists") { return .noun }
        if verbal, !ofItsOwn, ["that", "which", "who"].contains(next), rest.count > 1 {
            let (w, tag) = rest[1]
            if ["are", "were", "have", "had", "will", "would", "can", "could", "may", "might", "must", "should", "do", "did"].contains(w)
                || (tag == .verb && !isDoing(w) && (!w.hasSuffix("s") || w.hasSuffix("ss"))) { return .noun }
        }
        // ("The home helps who come to her are kind" — "The test shows who can drive", "The list shows who comes".)
        if verbal, ofItsOwn, next == "who", rest.count > 1, case let (w, tag) = rest[1], tag == .verb, !w.hasSuffix("s"), !isDoing(w), !isPast(w), !beForms.contains(w), !haveForms.contains(w),
           !auxiliaries.contains(w) { return .open }
        // ("The credit cards that charge fees are bad", "The street lights that work stay on": a verb that the analysis has for a thing — or this one, "The
        // shop sells that coffee machine". "The school rules that matter are few" too, though a court may rule that it is so.)
        if next == "that", rest.count > 2, [.noun, .adjective, .adverb].contains(rest[1].tag ?? .otherWord), !rest[1].word.hasSuffix("s"), !isDoing(rest[1].word), isVerbToo(rest[1].word),
           !ofItsOwn || (!verbal && ["rules", "orders", "checks", "signals", "answers"].contains(form)) {
            let theirs = beForms.union(haveForms).union(auxiliaries).union(["'re", "'ve"]).subtracting(["is", "was", "has", "does", "am"])
            // ("Disk drives that click or whine are about to fail".)
            var past = 2
            while past + 1 < rest.count, ["and", "or"].contains(rest[past].word), isVerbToo(rest[past + 1].word), !rest[past + 1].word.hasSuffix("s") { past += 2 }
            let clause = rest.dropFirst(past).prefix { ![",", ";", ".", "!", "?", "—", "–", "and", "or", "but", "so"].contains($0.word) && !opensClause($0.word) && !subjects.contains($0.word) }
            if clause.contains(where: { theirs.contains($0.word) && $0.tag != .noun }) { return ofItsOwn ? .open : .noun }
            if own != .missing || clause.contains(where: { $0.tag == .verb && !$0.word.hasSuffix("s") && !isDoing($0.word) && !isPastParticiple($0.word) }) { return .open }
        }
        // (These take a clause of its own, whose subject comes first: "weather reports that promise sun make…", "reality shows that humiliate people should…" are
        // things. "The study shows that work can be fun" keeps its label.)
        if verbal, ofItsOwn, next == "that", rest.count > 2, case let (w, tag) = rest[1], !w.hasSuffix("s") || w.hasSuffix("ss"), !isDoing(w) {
            if tag == .verb, !isPastParticiple(w) || ![.noun, .adjective].contains(rest[2].tag ?? .otherWord) {
                return whatIsSaid.contains(form) && rest.dropFirst(2).prefix(6).contains(where: { ["are", "were", "have"].contains($0.word) }) ? .noun : .open
            }
            if [.noun, .adjective].contains(tag ?? .otherWord), isVerbToo(w), rest.dropFirst(2).contains(where: { ["are", "were", "have", "should", "can", "will", "must"].contains($0.word) || ($0.tag == .verb && !$0.word.hasSuffix("s") && !isDoing($0.word)) }) { return .open }
        }
        // ("The study shows at home prices cost more", "The guide notes around 30 people fell": of whom or what it is may not be told.)
        if own == .found, verbal, whatIsSaid.contains(form), !beginsAnother(rest), mayBeginAnother(rest) { return .open }
        // (Not "My boss feels never sure", "The shop sells rarely used books".)
        if verbal, ofItsOwn, next != "that" || whatIsSaid.contains(form), rest.first?.tag != .verb || !(causing.contains(form) || mostlyDone.contains(form) || ["reads", "means", "needs", "dares"].contains(form)),
           rest.first?.tag != .adverb || !(mostlyDone.contains(form) || seemingLike.contains(form)),
           own == .found || !(Phrases.prepositions.contains(next) || ["and", "or", "nor"].contains(next)), verbOfWhen(rest) == nil, isFollowedByTheirs(rest) { return (determined && thing.word != "one") || whatIsSaid.contains(form) ? .noun : .open }
        // ("The phone calls our guests complain about | come at night".)
        // (Not "The man looks always lost", nor "The sun sets and the city sleeps".)
        if own == .found, verbal, !ofItsOwn, !tellingMore, !Phrases.namesSomeone(thing.word), rest.first?.tag != .adverb, !Phrases.prepositions.contains(next), !["and", "or", "nor"].contains(next), isFollowedByTheirs(rest) { return .noun }
        // ("The insurance claims the company received | were useless", "The TV shows my mother watches | make me laugh": the clause has a verb of its own, and
        // another follows. In "The report claims the man injured in the crash | died" too: either may be, and a name the dictionary has stays.)
        if whatIsSaid.contains(form) || !ofItsOwn, !opened, saysWhich(rest, form: form, opened: false, surely: true, said: true, either: verbal, named: named) { return .open }
        // (After these a clause of its own follows: "The report says residents can wait"; and the rest has the things' verb where it surely has.)
        if own == .found, verbal {
            // ("The weather reports on TV were wrong", "The film shows last week were packed", "The school reports he got were poor" — "No one knows
            // about it, have they".)
            // (— "The weather reports never mention fog", "The insurance claims led to trouble": things said, and what they do — not "The bridge, the
            // paper reports, will close".)
            if ofItsOwn, !(whatIsSaid.contains(form) && next != "having" && !beginsAnother(rest) && surelyHasTheirVerb(rest, opened: first)
                             && !(next == "," && opening == ",")) {
                // ("The film shows - all nine of them - took longer than planned" — "The new road, our mayor says, will help the shops".)
                let aside = [",", "-", "—", "–", "--"].contains(next) && isAtHead(thing.start, of: around.text)
                return aside || (whatIsSaid.contains(form) && (!mayTakeWhatFollows(rest) || allDid(rest))) ? .open : .verb
            }
            if tellingMore || !surelyHasTheirVerb(rest, opened: first) || (thing.rest.first.map { opensClause($0.word) } == true && ["and", "or", ","].contains(next)) { return .open }
        }
        // ("The law makes the firms pay tax", "The study shows people eat too much": what someone else does is no verb of the things'.)
        if own == .found, asVerb, !namesATime(rest.dropFirst()),
            ((takingAClause.contains(form) || causing.contains(form)) && [.noun, .adjective, .number, .pronoun].contains(rest[0].tag ?? .otherWord)
                // (Not "The weather reports yesterday | helped nobody".)
                && !(rest.count > 1 && rest[1].tag == .verb && beginsATime(0, in: rest))) { return .verb }
        // ("David lives on the coast", "My brother leaves at five", with no end mark: no thing is named by whoever it is and "lives" — "Human
        // lives in danger" are.)
        if own != .found, !ended, !title, verbLikeAPlural[form] != nil {
            let who = NSRange(location: thing.name[0].at, length: (thing.word as NSString).length)
            if (own == .missing && determined && Phrases.namesSomeone(thing.word)) || (thing.name.count > 1 && LookupEngine.titles.contains(thing.name[1].word))
                || ProperNames.isName(written.substring(with: who), at: who, in: around.text, language: "en", kinds: [.personalName]) { return .verb }
        }
        if own == .likely { return asVerb || (!more && takesTheNext(thing, rest)) ? .likelyVerb : .likelyNoun }
        // ("The street lights flicker at night": two nouns to a tagger, of which the second may be what they do, where a dictionary has
        // the name — not "The film stars Tom Hanks", "The bus stops people from smoking".)
        // (Nor "Farm hands shelter from the hail", who are people — "The board hosts talks in person".)
        if own == .missing, around.lexicalClass == .noun, rest.first?.tag == .noun, !around.isBeforeACapital, isVerbToo(next) {
            return (Phrases.namesSomeone(form) || whoTheyAre.contains(form)) && rest.count > 1 && Phrases.prepositions.contains(rest[1].word) ? .open : .likelyVerb
        }
        // ("The boss hopes after the war ends the trains will run".)
        if own == .found, verbal, takingAClause.contains(form), verbOfWhen(rest) != nil { return .open }
        // ("The shop stays closed", "Everything feels polished": how it is, no verb of several things'.)
        if own == .found { return asVerb && staying.contains(form) ? .likelyVerb : .noun }
        // ("The film shows how people lived": a clause that it takes, and that one's verb.)
        // ("When the storm comes close, we hide".)
        if own == .perhaps, next == "close", staying.contains(form) { return .verb }
        if own == .perhaps { return verbal && takingAClause.contains(form) && ["that", "how", "why", "what", "whether"].contains(next) ? .verb : .open }
        // Whom or what it does it to comes right after, before which no plural goes: "The tower houses the bells", "Fresh air strikes
        // me as important" — "cranberry beans which are…", "barn swallows that come back" say more of them, "the cards and
        // bond papers the next day" when.
        // ("The word means ‘cat’ in Malay", "the courtesy titles “Mr.” and “Mrs.”".)
        if ["\"", "“", "‘"].contains(next) { return asVerb ? .verb : determined && own == .missing ? .likelyVerb : .open }
        if ["me", "him", "us", "them"].contains(next) || (next == "one" && rest.count > 1 && rest[1].word == "of")
            || (next != "that" && Phrases.determiners.contains(next) && !namesATime(rest.dropFirst()))
            || (Phrases.predeterminers.contains(next) && rest.count > 1 && Phrases.determiners.contains(rest[1].word) && !namesATime(rest.dropFirst(2))) { return .verb }
        let relative = next == "," && rest.count > 1 ? rest[1].word : next
        // ("Research shows that eating late…", "Wilson believes that’s wrong".)
        // ("No one knows who was there", "The vote sets which of the two goes on".)
        if ["which", "who", "whose"].contains(relative) ? next == "," || !verbal : next == "that" && rest.count > 1 && rest[1].tag == .verb
            && !(verbal && (ofItsOwn || isDoing(rest[1].word) || ["is", "'s", "’s"].contains(rest[1].word))) { return .noun }
        if next == "of", !withOf.contains(form) { return .open }
        // (Within a longer name, which has the verb: "whether the town's street parking ban is fair".)
        if rest.first?.tag == .noun, let v = rest.first(where: { $0.tag != .noun }), v.tag == .verb,
           ["is", "was", "has", "does"].contains(v.word) || (v.word.hasSuffix("s") && !v.word.hasSuffix("ss")) { return .open }
        if more {
            if determined, asVerb { return .verb }
            // ("ten miles as the crow flies", "as the election approaches" — "known as the power plants".)
            let w = thing.rest.first?.word, before = thing.rest.dropFirst().first?.word ?? ""
            return w == "as" && thing.name.last?.word == "the" && own == .missing && ended && !beforeAs.contains(before) ? .likelyVerb : .open
        }
        // ("Hotel drinks? At those prices?")
        if !determined, !isNamed, next == "?", isAtHead(thing.start, of: around.text) { return .open }
        let vague = thing.name.contains { settingApart.contains($0.word) } && Phrases.prepositions.contains(next)
        guard own == .missing, opener != nil || ended, !title else {
            return !determined || title || vague || rest.isEmpty ? .open : asVerb ? .verb : own == .missing && verbLikeAPlural[form] != nil ? .likelyVerb
                : own == .unsure && ![",", "and", "or", "\"", "“"].contains(next) ? .likelyVerb : .open
        }
        // (After "say" and "think" as well things are named with no article: "Experts say cartels use car bombs".)
        // ("Nerves that transmit messages", "bacteria that defeat pathogens": the clause's own verb, taken for a thing's name — "firing missiles", "the
        // fund organised blood drives".)
        // (— "Apps that block phone calls", "tools that cut metal pipes".)
        if !verbal, !determined, ["that", "which", "who"].contains(opening), case let verb = thing.name[thing.name.count - 1].word,
           lone(verb) == .verb || (thing.name.count > 1 && thing.rest.count > 1 && isSeveral(thing.rest[1].word) && !verb.hasSuffix("s") && isVerbToo(verb)) { return .open }
        // (— "The building houses offices".)
        // (— nor "The painting hangs in our hall", a verb by itself.)
        if !verbal, (isDoing(thing.word) && !(determined && (thing.name.count == 2 && rest.first?.tag == .noun || isMostlyAVerb(String(form.dropLast()))))) || thing.name.indices.dropFirst().contains(where: { isPast(thing.name[$0].word) && $0 + 1 < thing.name.count && thing.name[$0 + 1].tag == .noun }) { return .open }
        // ("Few still believe the campaign promises", "It was not the strike but the fuel costs": things, or what one does.)
        if !asVerb, rest.allSatisfy({ [".", "!", "?"].contains($0.word) }), ["believe", "believes", "believed"].contains(opening)
            || (opening == "but" && thing.rest.prefix(9).contains { ["not", "n't"].contains($0.word) }) { return .open }
        // (Nor so surely after "all the", which "evidence" has — and "coffee shops"; nor before "that", which "work" or "charge" may go on with.)
        let maybe = !asVerb && (thing.name.contains { ["all", "both"].contains($0.word) } || (next == "that" && rest.count > 2 && rest[1].tag == .noun && !rest[1].word.hasSuffix("s") && isVerbToo(rest[1].word)))
        if (determined || isNamed || (opener != nil && !takesAClause(thing.rest))) && !vague || asVerb { return maybe ? .likelyVerb : .verb }
        let isSomeone = thing.name.count <= 2 && {
            let who = NSRange(location: thing.start, length: thing.name[0].at + (thing.word as NSString).length - thing.start)
            return ProperNames.isName(written.substring(with: who), at: who, in: around.text, language: "en", kinds: [.personalName, .placeName])
        }()
        // (A whole sentence has a verb: "Class size varies greatly", "Iron deficiency leads to anaemia" — not one that names several,
        // "All mod cons.", or what is done to them, "Trading dollars for euros is…".)
        let several = thing.name.contains { ["all", "no", "some", "most", "any", "other", "such", "more"].contains($0.word) }
        // ("Pull weeds up by hand": an order, and what it is done to; "Community meetings focus on the homeless": a verb of theirs that the
        // analysis took for a thing's name.)
        if !verbal, !(isSomeone || standsAlone(rest)) || ordering.contains(thing.name[thing.name.count - 1].word) { return .open }
        return vague || several || (thing.name.count == 1 && isDoing(thing.word)) || !isAtHead(thing.start, of: around.text) ? .open : .likelyVerb
    }
    /// Whether a word that a tagger has for no verb is one after a word of how or how often, before whom or what it is done to: "clearly upset her", "often
    /// cause trouble", "regularly mislead readers" — not "always fresh bread", "really close friends".
    static func mayTakeOne(_ w: String, _ tag: NLTag?, after before: String) -> Bool {
        if isDoing(w) || soToo.contains(w) || ofMaking.contains(before) { return false }
        return lone(w) == .verb || ["upset", "hurt", "cost"].contains(w) || (tag != .adjective && (ofTheWhole.contains(before) || howOften.contains(before)))
    }
    static let howOften: Set<String> = ["usually", "often", "sometimes", "always", "never", "rarely", "seldom"]
    /// How things are, and what one does to make them so: "really close friends".
    static let soToo: Set<String> = ["close", "clean", "clear", "slow", "open", "warm", "cool", "dry", "dirty", "quiet", "dull", "smooth", "empty", "complete", "correct", "direct",
                                     "level", "narrow", "perfect", "secure", "separate", "tame", "thin", "welcome", "wet", "calm", "free", "better", "fresh"]
    /// Whether what comes after "when the bell rings", with no comma, is what to do then: "shut the windows and go down", "just say we are out" — not where another
    /// clause follows, "When the phone calls upset her | she hangs up", or an order for what they do: "If the side effects hurt your back | call the doctor".
    static func orderNext(in rest: [(word: String, tag: NLTag?)]) -> OwnVerb {
        guard let i = rest.firstIndex(where: { !["just", "please", "then", "always", "never", "do", "not", "n't", "quickly", "simply"].contains($0.word) }), case let order = rest[i].word,
              isVerbToo(order), !order.hasSuffix("s"), !beForms.contains(order), !haveForms.contains(order), !auxiliaries.contains(order) else { return .missing }
        // ("Say I am out", "let the dog go out": more of the same order.)
        let telling = ["say", "tell", "ask", "remember", "check", "know", "think", "hope", "pretend"].contains(order)
        var either = false, more = ["let", "make", "help", "have"].contains(order)
        for t in rest.indices.dropFirst(i + 1) {
            let (w, tag) = rest[t], before = rest[t - 1], next = t + 1 < rest.count ? rest[t + 1] : nil
            if [",", ";", "—", "–"].contains(w) { return .missing }
            if telling || ["and", "or", "to", "not", "n't", "then"].contains(before.word) { continue }
            if let next, ["i", "we", "he", "she", "they", "it", "you"].contains(w), next.tag == .verb || isVerbToo(next.word) { return .missing }
            // ("When the school plays annoy her nobody sleeps", two nouns to a tagger.)
            if let next, indefinites.contains(w), next.word.hasSuffix("s") { return .missing }
            if tag == .verb, !isDoing(w) {
                guard more else { return .missing }
                more = false
                continue
            }
            // ("… hurt your back phone the office", "… get worse email us": things to a tagger. "… hurt your back rest" may be "press the red button".)
            if !isSeveral(w), [.noun, .adjective, .adverb, .pronoun].contains(before.tag ?? .otherWord) {
                let withWhom = next.map { Phrases.determiners.contains($0.word) || Phrases.objectPronouns.contains($0.word) || indefinites.contains($0.word) } == true && !beginsATime(t + 1, in: rest)
                if isVerbToo(w), withWhom { return .missing }
                either = either || isVerbToo(w) || (withWhom && tag == .noun && before.tag == .noun)
            }
        }
        return either ? .perhaps : .found
    }
    /// Whether someone or something else begins a clause after a preposition and its noun, no article between: "The report notes at night | the lights are off",
    /// "The study shows in most areas | prices have risen" — not "the weather reports in winter are", "the insurance claims by drivers have".
    static func beginsAnother(_ rest: [(word: String, tag: NLTag?)]) -> Bool {
        guard rest.count > 3, Phrases.prepositions.contains(rest[0].word) else { return false }
        var t = 1
        while t < rest.count, [.adjective, .number].contains(rest[t].tag ?? .otherWord) || Phrases.quantifiers.contains(rest[t].word) { t += 1 }
        while t + 1 < rest.count, rest[t].tag == .noun, rest[t + 1].tag == .noun, !isSeveral(rest[t].word), !Phrases.whens.contains(rest[t].word) { t += 1 }
        guard t + 1 < rest.count, rest[t].tag == .noun, !isOfANumber(t, in: rest) else { return false }
        let (w, tag) = rest[t + 1]
        // ("In most cases walks help", a verb to a tagger.)
        return (Phrases.determiners.contains(w) && !beginsATime(t + 1, in: rest)) || tag == .number || subjects.contains(w) || ((tag == .noun || (tag == .verb && w.hasSuffix("s"))) && isSeveral(w))
    }
    /// Whether someone or something else may begin a clause there, after a place or a time if one comes first, where the things may have its verb too: "The
    /// study shows at home | prices cost more", "… during the war | the shops…", "… around 30 people fell", "… much of the town…" — "The weather reports in
    /// the school papers | are wrong".
    static func mayBeginAnother(_ rest: [(word: String, tag: NLTag?)]) -> Bool {
        guard rest.count > 3 else { return false }
        func isSomeone(_ t: Int) -> Bool {
            guard t + 1 < rest.count, ![".", ",", "!", "?"].contains(rest[t + 1].word), case let (w, tag) = rest[t], !Phrases.whens.contains(w) else { return false }
            return subjects.contains(w) || tag == .number || Phrases.quantifiers.contains(w) || (Phrases.determiners.contains(w) && !beginsATime(t, in: rest))
                || (tag == .noun && isSeveral(w)) || (tag == .adjective && rest[t + 1].tag == .noun && isSeveral(rest[t + 1].word))
        }
        let first = rest[0].word
        if rest[1].word == "of" { return Phrases.quantifiers.contains(first) || ["much", "part", "half", "none"].contains(first) }
        if ["about", "around", "over", "under"].contains(first), rest[1].tag == .number { return rest[2].tag == .noun && isSeveral(rest[2].word) }
        let time = beginsATime(0, in: rest)
        guard time || Phrases.prepositions.contains(first) || Phrases.placePrepositions.contains(first) || Phrases.timePrepositions.contains(first) else { return false }
        // (The last word of the place or the time: "at home", "in the north", "in 2010", "next year".)
        var t = time ? 0 : 1
        while t + 1 < rest.count, t < 6 {
            let (w, tag) = rest[t]
            if tag == .noun || Phrases.whens.contains(w) || Phrases.weekdays.contains(w) || (tag == .number && Int(w).map { (1000...2100).contains($0) } == true)
                || (tag == .adjective && t > 0 && rest[t - 1].word == "the" && (["left", "right"].contains(w) || mayBeAThing(w))) {
                if isSomeone(t + 1) { return true }
                guard rest[t + 1].tag == .noun else { return false }
            } else if ![.determiner, .adjective, .number].contains(tag ?? .otherWord), !Phrases.quantifiers.contains(w) { return false }
            t += 1
        }
        return false
    }
    /// Whether the rest of a clause surely has the things' own verb: right after them, but for what says how or how often ("The oxygen masks suddenly
    /// drop", "The window displays never fail"), after one more thing ("The guest rooms and kitchens have…"), or one of be, have, will, can after
    /// a place or a time ("The power grids in the south are old"). Not a participle that says which thing is meant, "The school donates unused desks",
    /// nor a word no verb by itself, "Gold replaces graphene".
    /// - Parameter opened: a word of when, if or why begins the clause: "If the phone rings at night | answer it".
    static func surelyHasTheirVerb(_ rest: [(word: String, tag: NLTag?)], opened: Bool = false) -> Bool {
        let auxiliary = beForms.union(haveForms).union(auxiliaries).union(["'re", "'ve", "'ll", "'d", "ca", "wo"]).subtracting(["is", "was", "has", "does", "am"])
        // (What a tagger has for a word of how, right after one: "The door locks really matter".)
        func isTheirs(_ t: Int) -> Bool {
            guard t > 0, case let (w, tag) = rest[t], case let before = rest[t - 1].word, tag != .verb, !between.contains(w), !w.hasSuffix("s"), before != "just",
                  still.contains(before) || before.hasSuffix("ly") || ["longer", "seldom", "sometimes", "soon"].contains(before) else { return false }
            let next = t + 1 < rest.count ? rest[t + 1] : nil
            // ("The price rises clearly upset her", "The boat rides often cause trouble", "The bus stops regularly mislead readers".)
            if let next, next.tag == .noun || Phrases.determiners.contains(next.word) || Phrases.objectPronouns.contains(next.word), isVerbToo(w), mayTakeOne(w, tag, after: before) { return true }
            return (w == "matter" || (lone(w) == .verb && !soToo.contains(w))) && ![.noun, .adjective].contains(next?.tag ?? .otherWord)
        }
        // ("The film shows only open with a key", "The insurance claims more than doubled", "The news reports at six wake the baby".)
        if isAfterOnly(1, in: rest) || isMoreThanDoubled(1, in: rest) || rest.indices.contains(where: { v in
            isOfANumber(v, in: rest) && rest[..<v].allSatisfy { $0.tag == .number || ["at", "from", "to", "between", "and", "after", "before", "since", "until"].contains($0.word) } }) { return true }
        var i = 0
        while i < rest.count, rest[i].tag == .adverb || between.contains(rest[i].word) || (rest[i].word == "no" && i + 1 < rest.count && rest[i + 1].word == "longer") {
            if isTheirs(i) { return true }
            i += 1
        }
        guard i < rest.count else { return false }
        let (w, tag) = rest[i], next = i + 1 < rest.count ? rest[i + 1] : nil
        if auxiliary.contains(w) { return tag != .noun }
        // ("The door locks typically last a week".)
        if isTheirs(i) || (i > 0 && isDone(i, in: rest)) { return true }
        if tag == .verb, !isDoing(w), !w.hasSuffix("s") || w.hasSuffix("ss"), !["like", "home"].contains(w) {
            // ("The study shows sleep will change", "The chart shows work can help": a thing, which has its own.)
            if let next, auxiliary.contains(next.word) || ["is", "was", "has", "does"].contains(next.word), !isPast(w), !isPastParticiple(w) { return false }
            // ("Data shows both paid and unpaid work" has none, "The work plans made headlines" one.)
            if isPastParticiple(w) {
                if ofItself.contains(w) || ["made", "led", "got", "brought", "kept", "sent", "won", "held", "cost", "put", "meant", "caused"].contains(w) { return true }
                let more = ([.noun, .adjective].contains(next?.tag ?? .otherWord) && !(next.map { Phrases.quantifiers.contains($0.word) } ?? false)) || (next?.word == "and" && i + 2 < rest.count && (isPastParticiple(rest[i + 2].word) || rest[i + 2].tag == .adjective))
                return !more || (i > 0 && !["both", "only", "just", "well", "all", "newly"].contains(rest[i - 1].word) && (!rest[i - 1].word.hasSuffix("ly") || ofTheWhole.contains(rest[i - 1].word)))
            }
            // ("The school plays scare my dog", "bother her".)
            if let next, ["me", "him", "us", "them", "her", "it", "my", "your", "his", "our", "their", "its"].contains(next.word) { return true }
            return isPast(w) || i > 0 || lone(w) == .verb || (["close", "open"].contains(w) && next?.tag != .noun)
        }
        if ["and", "or", "nor", ",", "(", "—", "–"].contains(w) { return true }
        // ("Cost him his job", a noun to a tagger — and "grinds to a halt", "needs to be", which a verb goes with.)
        if let next, ["me", "him", "us", "them"].contains(next.word), isVerbToo(w) { return true }
        guard w != "to", next.map({ ["least", "most"].contains($0.word) }) != true || w != "at", Phrases.prepositions.contains(w) || Phrases.placePrepositions.contains(w) || headingPrepositions.contains(w) || beginsATime(i, in: rest) else { return false }
        for t in (i + 1)..<rest.count {
            let (w, tag) = rest[t]
            // ("The boat rides in Leeds, York and Hull are new".)
            if w == ",", rest[t - 1].tag == .noun, let v = (t..<rest.count).first(where: { auxiliary.contains(rest[$0].word) && rest[$0].tag != .noun }),
               (t..<v).allSatisfy({ rest[$0].tag == .noun || [",", "and"].contains(rest[$0].word) }), rest[t + 1].tag == .noun, (t..<v).contains(where: { rest[$0].word == "and" }) { return true }
            // ("The boat rides from last year still hang there", "from London arrive late": no verb of the one year or town — "in towns people rarely visit".)
            // (Not "with an antiseptic wipe to freshen", "a gel manicure", things to anyone but a tagger.)
            let how = still.contains(rest[t - 1].word), one = how ? t - 2 : t - 1
            if !opened, tag == .verb, one > i, rest[one].tag == .noun, !isSeveral(rest[one].word), !["staff", "crew", "team", "family"].contains(rest[one].word),
               how || (t + 1 < rest.count && (rest[t + 1].tag == .adverb || Phrases.determiners.contains(rest[t + 1].word) || Phrases.objectPronouns.contains(rest[t + 1].word))),
               !w.hasSuffix("s"), !isDoing(w), !isPast(w), !isPastParticiple(w), isMostlyAVerb(w), lone(w) == .verb { return true }
            // ("The weather reports at noon and at six are the best".)
            if w == "and", t + 1 < rest.count, headingPrepositions.contains(rest[t + 1].word) { continue }
            if [",", ";", ":", "—", "–", "(", "that", "which", "who", "whose", "whom", "what", "how", "and", "or", "but"].contains(w) || opensClause(w) { return false }
            if auxiliary.contains(w), tag != .noun { return true }
            // ("The dam breaks in Libya killed thousands", "The horse rides on the beach cost ten pounds", "The recalls in Arizona include poultry".)
            let after = tag == .verb && [.noun, .number].contains(rest[t - 1].tag ?? .otherWord)
            // (— "The weather reports from the hills always stayed the same".)
            if isPast(w) || isPastParticiple(w), after || endsATime(t - 1, in: rest) || (tag == .verb && between.contains(rest[t - 1].word) && ofItself.contains(w)), pastOfThings(t, in: rest) == .found { return true }
            // ("The insurance claims after the storm cost millions", a noun to a tagger.)
            // (Nor are "near the school close early", "about money bore me" verbs to it.)
            if rest[t - 1].tag == .noun, t + 1 < rest.count, case let to = rest[t + 1] {
                if w == "cost", isDone(t, in: rest) { return true }
                if ["close", "open"].contains(w), !opened, !isSeveral(rest[t - 1].word), ["early", "late", "at", "on", "for", "every", "soon", "later", "earlier"].contains(to.word) { return true }
                if tag == .noun, ["me", "him", "us", "them"].contains(to.word), !w.hasSuffix("s"), isVerbToo(w) { return true }
            }
            // (With whom or what they do it to: "ends on a surprisingly cheerful note." has a noun there. A noun to a tagger, it is their verb before
            // what no name goes on with: "The user accounts on this computer share one printer" — "abounds with creep shots of…".)
            guard t + 1 < rest.count else { continue }
            let to = rest[t + 1], surely = to.tag == .number || Phrases.determiners.contains(to.word) || Phrases.objectPronouns.contains(to.word) || Phrases.namesSomeone(to.word)
            if after || (tag == .noun && [.noun, .number].contains(rest[t - 1].tag ?? .otherWord) && surely), !isPast(w), !isPastParticiple(w), !isDoing(w), !w.hasSuffix("s"),
               surely || [.adjective, .noun].contains(to.tag ?? .otherWord) || isDoing(to.word), isMostlyAVerb(w) { return true }
        }
        return false
    }
    /// One of are, have, will, can right after a place or a time that says which things are meant, or after what someone did with them: "on TV | were
    /// wrong", "last week | were packed", "he got | were poor" — not the clause that a verb of saying takes: "The study shows in detail how…",
    /// "The doctor says he has been ill".
    /// (Nor does a clause begin with its verb, after "that" or not: "weather reports that promise sun", "insurance claims never seemed to get paid", "lottery
    /// wins make the news"; nor with "and": "insurance claims and complaints are handled…".)
    static func isFollowedByTheirs(_ rest: [(word: String, tag: NLTag?)]) -> Bool {
        let theirs = beForms.union(haveForms).union(auxiliaries).union(["'re", "'ve"]).subtracting(["is", "was", "has", "does", "did", "am", "be", "been", "being", "having"])
        func isTheirs(_ t: Int, any: Bool = true) -> Bool {
            guard t < rest.count, rest[t].tag != .noun else { return false }
            let (w, tag) = rest[t]
            return theirs.contains(w) || (any && tag == .verb && !isDoing(w) && !w.hasSuffix("s") && !beForms.contains(w) && !haveForms.contains(w)
                && (!isPast(w) || pastOfThings(t, in: rest) == .found))
        }
        // ("The weather reports that we use | are old", "… which we tested | failed".)
        if let first = rest.first?.word, ["that", "which"].contains(first), rest.count > 3 {
            return subjects.contains(rest[1].word) && isFollowedByTheirs(Array(rest.dropFirst()))
        }
        guard let first = rest.first?.word, rest.count > 2 else { return false }
        if ["and", "or", "nor"].contains(first) { return [.noun, .adjective].contains(rest[1].tag ?? .otherWord) }
        // ("Insurance claims require a police report" — "Her voice adds flavour to the show", a verb to a tagger.)
        if rest[0].tag == .verb, Phrases.determiners.contains(rest[1].word), !first.hasSuffix("s") || first.hasSuffix("ss"), !isDoing(first), !isPast(first), !isPastParticiple(first),
           !theirs.contains(first), lone(first) == .verb { return true }
        if ofTheWhole.contains(first) || ["never", "always", "often", "rarely", "seldom", "usually", "sometimes", "soon"].contains(first), rest[1].tag == .verb, isPast(rest[1].word), !(saidAfterIt.contains(rest[1].word) && rest[2].tag == .noun) { return true }
        // ("The birthday wishes you sent | made me laugh".)
        if subjects.contains(first), rest[1].tag == .verb, rest[2].tag == .verb, isPast(rest[1].word), !["got", "felt", "looked", "seemed", "became", "kept", "went", "came", "stayed", "remained", "appeared", "had", "was", "were", "did"].contains(rest[1].word),
           ["made", "led", "came", "took", "gave", "went", "kept", "cost", "brought", "did", "had"].contains(rest[2].word) { return true }
        // ("The insurance claims he sent in | were rejected", "The weather reports sailors depend on | come out every six hours".)
        if subjects.contains(first) && first != "it" || (isSeveral(first) && !joiningAVerb.contains(first)), !theirs.contains(rest[1].word), !beForms.contains(rest[1].word),
           !haveForms.contains(rest[1].word), rest[1].tag == .verb || rest[1].word == "like" {
            var t = 2
            // ("They gave us | were useless", "she told me about | were late".)
            while t < min(rest.count, 5), [.preposition, .particle, .adverb].contains(rest[t].tag ?? .otherWord) || (t == 2 && Phrases.objectPronouns.contains(rest[t].word)) { t += 1 }
            if t < rest.count, rest[t].word == "cost", isPast(rest[1].word) { return true }
            return isTheirs(t, any: false) || (t > 2 && isTheirs(t) && (rest[t - 1].tag == .preposition || (still.contains(rest[t - 1].word) && Phrases.prepositions.contains(rest[t - 2].word))))
                || (t == 2 && t < rest.count && isPast(rest[1].word) && ofItself.contains(rest[2].word))
        }
        // ("The cooking smells our neighbours complain about | come from the restaurant".)
        if ["the", "my", "his", "her", "our", "their", "your"].contains(first), rest.count > 5, rest[1].tag == .noun, isSeveral(rest[1].word), rest[2].tag == .verb, !isPast(rest[2].word),
           Phrases.prepositions.contains(rest[3].word) || rest[3].tag == .particle, isTheirs(4) { return true }
        // ("The insurance claims filed online | are quicker": what was done to them — "The paper reports stolen cars | were found".)
        if rest[0].tag == .verb, isPastParticiple(first), let v = rest.indices.dropFirst().prefix(7).first(where: { ["are", "were", "have"].contains(rest[$0].word) }), v > 1,
           [.preposition, .adverb].contains(rest[1].tag ?? .otherWord) || !(1..<v).contains(where: { isSeveral(rest[$0].word) }),
           !(1..<v).contains(where: { subjects.contains(rest[$0].word) || [",", "and", "that", "who", "which"].contains(rest[$0].word) }) { return true }
        // ("The weather reports the council approved | are gone": what one of them did, "council", and several things' verb.)
        if ["the", "my", "his", "her", "our", "their", "your"].contains(first), rest.count > 4, let v = rest.indices.dropFirst(2).first(where: { ![.noun, .adjective].contains(rest[$0].tag ?? .otherWord) }),
           v + 1 < rest.count, rest[v].tag == .verb, isPast(rest[v].word), rest[v - 1].tag == .noun, !isSeveral(rest[v - 1].word), ["are", "were", "have"].contains(rest[v + 1].word) { return true }
        if first != "to", Phrases.prepositions.contains(first), !["least", "most"].contains(rest[1].word) {
            // (Up to the noun it is said of, and no further: "shows in most areas prices have risen".)
            var t = 1
            while t < min(rest.count, 6), [.determiner, .adjective, .number].contains(rest[t].tag ?? .otherWord)
                    || (t + 1 < rest.count && rest[t].tag == .noun && rest[t + 1].tag == .noun && !isSeveral(rest[t].word) && !(Phrases.whens.contains(rest[t].word) && isSeveral(rest[t + 1].word))) { t += 1 }
            return t < rest.count && [.noun, .number, .pronoun, .personalName, .placeName, .organizationName].contains(rest[t].tag ?? .otherWord) && isTheirs(t + 1)
        }
        return Phrases.timeOpeners.contains(first) && Phrases.whens.contains(rest[1].word) && isTheirs(2, any: false)
    }
    /// Whether what comes right after a word that takes a clause may be one, or what someone hopes to do: "The report claims most drivers…", "The study shows
    /// how…", "The paper reports there are…", "The team hopes to begin soon" — not "The insurance claims waiting for help | get worse", "The weather reports
    /// from abroad | are late", "The court orders ready for the judge | are here", "The claims to pay for | are old".
    static func mayTakeWhatFollows(_ rest: [(word: String, tag: NLTag?)]) -> Bool {
        guard let (w, tag) = rest.first, rest.count > 1 else { return true }
        let next = rest[1].word
        if w == "there" { return beForms.contains(next) || auxiliaries.contains(next) }
        // ("At least two men were hurt", "Regrets having left".)
        if w == "having" || (w == "at" && ["least", "most"].contains(next)) { return true }
        if w == "to" {
            // (The first verb is what one hopes to do: "to one day start teaching". Another is the things': "to remember | need work".)
            guard let first = rest.firstIndex(where: { $0.tag == .verb }) else { return true }
            let theirs = beForms.union(haveForms).union(auxiliaries).subtracting(["is", "was", "has", "does", "am", "be", "been", "being"])
            return !rest.indices.dropFirst(first + 1).prefix { ![",", ";", ".", "!", "?", "and", "or", "but", "that", "who", "which"].contains(rest[$0].word) && !opensClause(rest[$0].word) }.contains { t in
                let (w, tag) = rest[t]
                return rest[t - 1].word != "to" && (theirs.contains(w) || isDone(t, in: rest) || (tag == .verb && !w.hasSuffix("s") && !isDoing(w))
                    || (isPast(w) && t + 1 < rest.count && ["me", "him", "us", "them"].contains(rest[t + 1].word)))
            }
        }
        if ["like", "worth", "each", "both", "themselves", "alone"].contains(w) || (next == "of" && tag != .noun && tag != .number) || beginsATime(0, in: rest) { return false }
        if isDoing(w), tag == .verb { return false }
        if tag == .adjective || tag == .adverb, Phrases.prepositions.contains(next) { return false }
        return !(Phrases.prepositions.contains(w) && !beginsAnother(rest)) && !Phrases.placeAdverbs.contains(w)
    }
    /// Whether nothing after a word may be the verb of several things: "Class size varies greatly", "Iron deficiency leads to anaemia" — not "Community
    /// meetings focus on the homeless", "Hair dryers, irons and curlers need care".
    static func standsAlone(_ rest: [(word: String, tag: NLTag?)]) -> Bool {
        // ("Price matters, but so does quality", "Priya studies all morning, then plays tennis": the next clause is another matter.)
        let end = rest.indices.first { rest[$0].word == "," && $0 + 1 < rest.count && ["but", "so", "yet", "then"].contains(rest[$0 + 1].word) } ?? rest.count
        return !rest.indices.prefix(end).contains { t in
            let (w, tag) = rest[t], before = t > 0 ? rest[t - 1].tag : nil
            if [",", ":", "—", "–", "…", "(", "that", "who", "which"].contains(w) { return true }
            // ("Anna stays always calm with us".)
            if before == .adverb, tag == .adjective, soToo.contains(w) { return false }
            return (tag == .noun || tag == .adjective) && !w.hasSuffix("s") && !isDoing(w) && ![.determiner, .preposition, .adjective, .number].contains(before ?? .otherWord) && lone(w) == .verb
        }
    }
    /// Verbs an order begins with, which the analysis takes for a thing's name: "Choose pieces that last".
    static let ordering: Set<String> = ["avoid", "bake", "bring", "build", "buy", "choose", "create", "cut", "draw", "drink", "eat", "enjoy", "find", "get", "give", "have",
                                        "keep", "make", "pick", "pull", "put", "read", "remove", "select", "sell", "send", "serve", "take", "use", "wear", "write"]
    /// Forms that are seldom a noun's plural: "The company wants workers trained by May", "The trick helps clear the mind".
    static let mostlyDone: Set<String> = [
        "helps", "wants", "takes", "gets", "gives", "keeps", "goes", "comes", "finds", "puts", "brings", "becomes", "begins", "remains", "seems", "lets", "sees", "holds",
        "allows", "includes", "provides", "requires", "contains", "follows", "says", "makes", "tells", "tends", "relies", "consists", "appears",
        "happens", "belongs", "depends", "exists", "loses", "wins", "sells", "buys", "eats", "sits", "speaks", "grows", "pays", "spends", "sends", "chooses", "throws",
    ]
    /// Whoever a clause may begin with, with no article: "nobody", "people", "children", "mum".
    static func mayBeginItself(_ w: String) -> Bool {
        indefinites.contains(w) || ["mum", "mom", "dad", "mummy", "daddy", "grandma", "grandpa", "granny", "god"].contains(w) || (Phrases.namesSomeone(w) && isSeveral(w))
    }
    /// Whether someone else comes right after "when the bus stops", with no comma between, and does something: "… people get off", "… nobody will know", "… Tom
    /// answers it" — "When the tax cuts people want | come" has another verb after it.
    static func someoneElseDoes(_ rest: [(word: String, tag: NLTag?)], named: Set<String>) -> Bool {
        guard rest.count > 2, mayBeginItself(rest[0].word) || (named.contains(rest[0].word) && rest[0].tag == .noun), rest[1].tag == .verb, !isDoing(rest[1].word) else { return false }
        let auxiliary = beForms.union(haveForms).union(auxiliaries).union(["'re", "'ve", "'ll", "'d", "'s", "ca", "wo"])
        var i = 1
        while i + 1 < rest.count, auxiliary.contains(rest[i].word) || between.contains(rest[i].word) || causing.contains(rest[i].word), rest[i + 1].tag == .verb || between.contains(rest[i + 1].word) { i += 1 }
        for t in rest.indices.dropFirst(i + 1) {
            let (w, tag) = rest[t], before = rest[t - 1]
            if [".", "!", "?", ",", ";", ":", "—", "–", "and", "or", "but"].contains(w) || opensClause(w) { return true }
            if auxiliary.contains(w) || (tag == .verb && !isDoing(w) && before.word != "to") { return false }
            // ("When the school trips children love end": a thing to a tagger.)
            if t == i + 1, !w.hasSuffix("s"), [.noun, .adjective].contains(tag ?? .otherWord), isVerbToo(w), !causing.contains(before.word) { return false }
        }
        return true
    }
    /// The verb of a longer name, of which the plural and the bare word after it are parts: "The guest names list | was lost", "The city parks
    /// department | planted trees", "The baby names list for 2025 | is out".
    static func verbOfALongerName(_ around: FormTags.Around, _ rest: [(word: String, tag: NLTag?)]) -> OwnVerb {
        guard let next = around.next, next.tag == .noun || (next.tag == .adjective && mayBeAThing(next.word)), !next.word.hasSuffix("s") || next.word.hasSuffix("ss"),
              // (Nor "If the lift breaks people will complain", "… nobody will know", "… mum will wait".)
              !Phrases.whens.contains(next.word), !around.isBeforeACapital, rest.count > 1, rest[0].word == next.word, !mayBeginItself(next.word) else { return .missing }
        // ("… for 2025", "… of the club": what is said of it.)
        var t = 1
        if ["of", "for", "in", "at", "on", "from"].contains(rest[1].word) {
            t = 2
            while t < rest.count, t < 6, Phrases.determiners.contains(rest[t].word) || [.noun, .number, .adjective].contains(rest[t].tag ?? .otherWord) { t += 1 }
        }
        guard t < rest.count else { return .missing }
        let (w, tag) = rest[t]
        if ["is", "was", "has", "does", "will", "can", "would", "could", "must", "should", "may", "might", "had"].contains(w) { return .found }
        return t == 1 && isPast(w) && (tag == .verb || t + 1 == rest.count || rest[t + 1].word == ".") ? pastOfThings(t, in: rest) : .missing
    }
    /// What is said with a verb in "-s" is no past: "The price rises last year", "The tax cuts two years ago" are things, and so are those of a clause of
    /// after, before, since or until whose sentence tells of the past — "After the price rises in May, sales fell", "Sales fell after the price rises".
    static func saidInThePast(_ thing: Thing, _ rest: [(word: String, tag: NLTag?)]) -> Bool {
        // (And "The power cuts last for hours", "The holidays last six weeks" are what those do.)
        if let w = rest.first?.word, w == "yesterday" || (w == "last" && rest.count > 1 && (Phrases.whens.contains(rest[1].word) || rest[1].word == "for" || rest[1].tag == .number)) { return true }
        if let ago = rest.prefix(4).firstIndex(where: { $0.word == "ago" }), beginsATime(0, in: rest), ago > 0 { return true }
        guard let opener = thing.rest.first?.word, ["after", "before", "since", "until", "till"].contains(opener) else { return false }
        func isPastVerb(_ w: String, _ tag: NLTag?) -> Bool? {
            if ["was", "were", "had", "did", "could", "would"].contains(w) { return true }
            if ["has", "have", "'s", "'ve"].contains(w) { return opener == "since" }
            return tag == .verb || auxiliaries.contains(w) || beForms.contains(w) ? isPast(w) && !beForms.contains(w) : nil
        }
        /// ("Stay seated until the bus stops": how one is.)
        func isHowOneIs(_ t: Int) -> Bool {
            t + 1 < thing.rest.count && isPastParticiple(thing.rest[t].word) && ["stay", "stays", "remain", "remains", "keep", "keeps", "be", "is", "are", "get", "gets", "sit", "sits"].contains(thing.rest[t + 1].word)
        }
        // (Said first, its clause ends at the comma.)
        if let comma = rest.firstIndex(where: { $0.word == "," }), let past = rest[(comma + 1)...].lazy.compactMap({ isPastVerb($0.word, $0.tag) }).first { return past }
        return thing.rest.indices.dropFirst().lazy.filter { !isHowOneIs($0) }.compactMap { isPastVerb(thing.rest[$0].word, thing.rest[$0].tag) }.first == true
    }
    /// The word that opens the clause right before the thing: "when" in "When the bus stops".
    static func opener(of thing: Thing, in text: String) -> (word: String, tag: NLTag?, at: Int)? {
        mayBeOneMore(thing, in: text) ? nil : thing.rest.first.flatMap { opensClause($0.word) || takesAClause(thing.rest) ? $0 : nil }
    }
    /// What "as" goes with that is no clause: "known as the power plants", "such as test tubes", "work as school teachers".
    static let beforeAs: Set<String> = ["such", "same", "known", "used", "use", "uses", "seen", "viewed", "regarded", "described", "defined", "serve", "serves",
                                        "served", "act", "acts", "acted", "work", "works", "worked", "treated", "named", "classed", "labelled", "well", "far", "long",
                                        "soon", "much", "many", "referred", "dressed", "function", "functions"]
    /// Whether a word right after one in "-s" that may be a verb or a noun is what is done, rather than what several do: "The boss
    /// heaps work on his staff", "The heater stores heat", "The service converts video files" — not "The bus drivers strike
    /// again", "The credit cards offer rewards". People don't name a thing's kind (a "farmer extract"), what no article
    /// goes before is a thing's stuff ("work", "light"), or a word no verb among things ("The things video files").
    static func takesTheNext(_ thing: Thing, _ rest: [(word: String, tag: NLTag?)]) -> Bool {
        // ("Most bus rides work well": theirs.)
        guard let next = rest.first?.word, rest.count > 1, !Phrases.determiners.contains(rest[1].word), !Phrases.objectPronouns.contains(rest[1].word),
              !["well", "again", "hard", "fine", "together", "better", "best"].contains(rest[1].word) else { return false }
        if stuffs.contains(next) { return true }
        guard thing.isOne || thing.isKnown else { return false }
        // ("The staff changes explain why nobody came", "The team coaches leave at eight", "The crew boats need more time": no thing — "The boss wants change".)
        if Phrases.someones.contains(thing.word) {
            return !isDone(0, in: rest) && !(next == "leave" && Phrases.prepositions.contains(rest[1].word)) && (rest[0].tag != .verb || mayBeAThing(next) || ["close", "last"].contains(next))
        }
        let said = "The things " + rest.map(\.word).joined(separator: " ")
        guard let r = said.range(of: next) else { return false }
        let tag = Morphology.lexicalClass(in: said, range: r, language: "en")
        return tag == .noun || tag == .adjective
    }
    /// Stuff, and what has no number, that is a verb's name as well.
    static let stuffs: Set<String> = ["work", "light", "help", "heat", "water", "oil", "fuel", "dust", "rain", "snow", "smoke", "paint", "sand", "salt", "sugar",
                                      "butter", "flour", "fear", "hope", "love", "interest", "pressure", "stress", "support", "respect", "trust", "credit",
                                      "control", "access", "research", "progress", "profit", "cash", "land", "glue", "ink", "steam", "sweat", "shade",
                                      "shelter", "space", "sound", "noise", "silence", "order", "sleep", "exercise", "trade", "travel", "surprise", "nonsense",
                                      "grace", "waste", "milk", "wax", "evidence", "damage", "reward", "comfort", "delight", "value", "power", "force"]
    static let staying: Set<String> = ["stays", "remains", "feels", "looks", "seems", "gets", "becomes", "appears", "sounds", "lies", "stands", "sits", "goes",
                                       "comes", "keeps", "proves", "tastes", "smells"]
    /// "next day", "other night", "week", "same evening": what an article makes a time of.
    static func namesATime(_ words: ArraySlice<(word: String, tag: NLTag?)>) -> Bool {
        let which: Set<String> = ["next", "following", "previous", "same", "other", "very", "whole", "entire", "first", "last", "second", "day", "night", "week", "few", "couple", "of"]
        return words.prefix(3).first { !which.contains($0.word) || Phrases.whens.contains($0.word) }.map { Phrases.whens.contains($0.word) } == true
    }
    /// Verbs one does "of" something: "The room smells of paint" — "the elephant birds of Madagascar" are things.
    static let withOf: Set<String> = ["thinks", "consists", "speaks", "smells", "dreams", "approves", "disapproves", "dies", "complains", "tastes", "boasts",
                                      "hears", "knows", "talks", "tells", "reeks", "disposes", "partakes", "tires", "warns", "stinks", "comes", "despairs",
                                      "smacks", "writes", "inquires", "allows", "admits", "savours", "savors", "repents", "avails", "bespeaks"]
    /// A word that names several by itself, or people: "sports", "arms", "police", "children" — not "news", "gas", "physics".
    static func isSeveral(_ word: String) -> Bool {
        if ["people", "police", "children", "men", "women", "cattle", "feet", "teeth", "mice"].contains(word) { return true }
        guard word.count > 3, word.hasSuffix("s"), !word.hasSuffix("ss") else { return false }
        guard let one = Morphology.lemma(of: word, in: word, range: word.startIndex..<word.endIndex, language: "en")?.lowercased(), one != word else {
            // (The system has no lemma for "neighbours", "theatres", "cheques": the American spelling's.)
            return american(word).map(isSeveral) ?? false
        }
        return made(one, .s).contains(word)
    }
    /// The American spelling of a plural in a British one.
    static func american(_ word: String) -> String? {
        if let known = ["cheques": "checks", "tyres": "tires", "kerbs": "curbs", "ploughs": "plows", "draughts": "drafts", "storeys": "stories", "pyjamas": "pajamas",
                        "aeroplanes": "airplanes", "artefacts": "artifacts", "sceptics": "skeptics", "moustaches": "mustaches", "nappies": "diapers"][word] { return known }
        for (british, american) in [("ours", "ors"), ("tres", "ters"), ("bres", "bers"), ("ences", "enses"), ("mmes", "ms"), ("llers", "lers"), ("llors", "lors")]
            where word.count > british.count + 1 && word.hasSuffix(british) { return word.dropLast(british.count) + american }
        return nil
    }

    /// A word after a thing's name says what the thing does, the two no name of two words: "The bus stopped outside my
    /// house", "The bee stung my hand", "The bus stops here", "Does the bus stop here?" are a bus that stops and a bee
    /// that stings — no "bus stop", no "bee sting", which "I waited at the bus stop", "It was a bee sting", "Both bus
    /// stops are closed" have (the review of e2174df, H03).
    /// A thing's name has no past and no form in -ing: written so, the word is a verb, and the thing what does it — or,
    /// said after the one who does it ("He test drove the car", "They have window shopped"), the first part of a verb of
    /// two words, which stays one, and an activity has no article ("I love power walking"). Written with -s: see
    /// `thirdPerson`. Written as it is, the word is the verb after one that asks or lets, with no verb after it for the
    /// thing to have ("Does the bus stop here?", "Let the bus stop" — not "Does the bus stop have a shelter?", "How does a
    /// credit card work?"; nor after "do" and "make", which one does to the thing: "Can you do the data entry?", "She made
    /// a phone call").
    /// - Parameters:
    ///   - form: the word as written, lower case; `base`: the word of the name it would stand for.
    static func saysWhatTheThingBeforeDoes(_ form: String, base: String, around: FormTags.Around) -> Bool {
        // (Which way it goes is nothing a thing does: "Let's fire up the coffeemaker", "Let the noise wash over you".)
        if Phrases.particles.contains(base) || Phrases.prepositions.contains(base) { return false }
        // ("This bird lives in Africa": no bird life.)
        if form != base, made(base, .s).contains(form) || verbLikeAPlural[form] != nil { return thirdPerson(around) == .verb }
        guard let thing = thingBefore(around) else { return false }
        if form == base {
            var rest = thing.rest
            if let w = rest.first?.word, w == "not" || w == "n't" { rest.removeFirst() }
            guard let asks = rest.first?.word else { return false }
            let after = around.rest(from: thing.start, read: "it")
            if ["let", "lets", "letting"].contains(asks) {
                // ("Let a police officer in", "Never let your credit card out of your sight".)
                if let w = after.first?.word, ["in", "out", "off", "through", "by", "down", "up", "into", "go"].contains(w) { return false }
            } else {
                // The question's own: first in its clause, after the word that asks ("Where does…", "How long did…"), or after
                // one that has them change places ("Never did…").
                // ("Do a blood test": one thing is asked about with "does".)
                guard auxiliaries.contains(asks), asks != "do" || isSeveral(thing.word) else { return false }
                // ("At what time does…", "In which street does…".)
                let before = rest.dropFirst().first?.word, first = rest.last { !headingPrepositions.contains($0.word) }?.word ?? ""
                guard before == nil || ["and", "but", "or"].contains(before!) || Phrases.clauseOpeners.contains(before!) || inverting.contains(before!)
                        || (questionWords.contains(first) && !["who", "please"].contains(before!)) else { return false }
            }
            return !beginsWithAVerb(after) && ownVerb(in: after) == .missing
        }
        let tags = FormTags.tags(of: form, base: base, language: "en")
        guard !tags.isEmpty, tags.allSatisfy({ $0.hasPrefix("past") || $0 == "present participle" }) else { return false }
        // An activity: "I love power walking", "Water skiing is fun" — "The bus stopping at every village" is what the bus does.
        // ("The tap dancing teacher", "the water skiing club": it says what kind.)
        if tags == ["present participle"], (!thing.isOne && !thing.isKnown) || around.next?.tag == .noun { return false }
        // The first part of a verb of two words: after the one who does it, or an auxiliary or a word of how after that
        // one ("He test drove", "They have window shopped", "She often hand washed" — not "Has traffic stopped?").
        if thing.name.count == 1, let w = thing.rest.first {
            if subjects.contains(w.word) { return false }
            if thing.rest.count >= 2, auxiliaries.contains(w.word) || haveForms.contains(w.word) || beForms.contains(w.word)
                || between.contains(w.word) || w.tag == .adverb { return false }
        }
        return true
    }

    /// The past tense or the participle, as the words before an "-ed" form say; nil when they don't.
    static func pastOrParticiple(_ around: FormTags.Around) -> [String]? {
        // (Its clause: "Mum, has he found his shoes?")
        let words = around.before(6, clause: true)
        var i = 0
        while i < words.count, between.contains(words[i]) { i += 1 }
        guard i < words.count else { return around.lexicalClass == .adjective ? ["past participle"] : nil }
        let w = words[i]
        if haveForms.contains(w) || beForms.contains(w) || getForms.contains(w) { return ["past participle"] }
        if subjects.contains(w) {
            // "Have you finished?", "Haven't you heard?", "What have you done?": a question's auxiliary comes before
            // its subject, opening the clause — not "The truth is we lost", where a clause follows "is".
            var k = i + 1
            while k < words.count, between.contains(words[k]) { k += 1 }
            let opens = k + 1 >= words.count || questionWords.contains(words[k + 1]) || clauseStarts.contains(words[k + 1])
                || inverting.contains(words[k + 1])
            if k < words.count, haveForms.contains(words[k]) || beForms.contains(words[k]), opens { return ["past participle"] }
            if k < words.count, auxiliaries.contains(words[k]) { return nil }
            // "keep you posted", "want it finished": after a verb that takes an object and its state, "it" and "you"
            // are the object — not after "hope" or "think" ("I hope you enjoyed it").
            if w == "it" || w == "you" {
                let tagged = around.taggedBefore(i + 2)
                if let p = tagged.firstIndex(where: { $0.word == w }), p + 1 < tagged.count, tagged[p + 1].tag == .verb,
                   objectAndState.contains(tagged[p + 1].word) { return ["past participle"] }
            }
            return ["past"]
        }
        // "Have the police found anything?", "Has your brother found a job?": the question's "have" opens the clause, its
        // subject between.
        let clause = around.before(12, clause: true)
        if let first = clause.last, haveForms.contains(first) || beForms.contains(first), clause.count <= 5,
           !clause.dropLast().contains(where: { ["that", "who", "which", "whom", "whose"].contains($0) || haveForms.contains($0) || beForms.contains($0) }) {
            return ["past participle"]
        }
        if around.lexicalClass == .adjective { return ["past participle"] }
        return nil
    }
}

/// French nouns and adjectives: the plural and the feminine by their endings, and the few that follow none.
enum FrenchForms {
    static let irregular: [String: [(base: String, tags: String)]] = {
        var m: [String: [(base: String, tags: String)]] = [:]
        for (f, b, t) in [("yeux", "œil", "plural"), ("cieux", "ciel", "plural"), ("aïeux", "aïeul", "plural"),
                          ("messieurs", "monsieur", "plural"), ("mesdames", "madame", "plural"),
                          ("mesdemoiselles", "mademoiselle", "plural"), ("bonshommes", "bonhomme", "plural"),
                          ("gentilshommes", "gentilhomme", "plural")] {
            m[f, default: []].append((b, t))
        }
        // "beau, bel, belle": the form before a vowel and the feminine of five adjectives.
        for (b, before, fem) in [("beau", "bel", "belle"), ("nouveau", "nouvel", "nouvelle"), ("vieux", "vieil", "vieille"),
                                 ("fou", "fol", "folle"), ("mou", "mol", "molle")] {
            m[before, default: []].append((b, "masculine singular"))
            m[fem, default: []].append((b, "feminine singular"))
            m[fem + "s", default: []].append((b, "feminine plural"))
        }
        return m
    }()

    static func plurals(of w: String) -> [String] {
        var r = [w + "s"]
        if w.hasSuffix("au") || w.hasSuffix("eu") { r.append(w + "x") }
        if w.hasSuffix("al") { r.append(String(w.dropLast(2)) + "aux") }
        if w.hasSuffix("ail") { r.append(String(w.dropLast(3)) + "aux") }
        if ["bijou", "caillou", "chou", "genou", "hibou", "joujou", "pou"].contains(w) { r.append(w + "x") }
        // Borrowed words keep their English plural: "matches", "sandwiches", "flashes".
        if ["ch", "sh", "x", "z"].contains(where: w.hasSuffix) { r.append(w + "es") }
        return r
    }

    static func feminines(of w: String) -> [String] {
        guard let last = w.last, !w.hasSuffix("e") else { return [] }
        var r = [w + "e"]
        let stem = String(w.dropLast())
        if w.hasSuffix("eux") || w.hasSuffix("oux") { r.append(stem + "se") }
        if w.hasSuffix("eur") { r.append(stem + "se") }
        if w.hasSuffix("teur") { r.append(String(w.dropLast(4)) + "trice") }
        if w.hasSuffix("er") { r.append(String(w.dropLast(2)) + "ère") }
        if last == "f" { r.append(stem + "ve") }
        if ["en", "on", "el", "et", "il", "ul"].contains(where: w.hasSuffix) { r.append(w + String(last) + "e") }
        if last == "s" { r.append(w + "se") }
        if last == "c" { r += [stem + "que", stem + "che"] }
        if last == "g" { r.append(w + "ue") }
        return r
    }

    static func nominal(_ f: String, base b: String) -> [String] {
        if let known = irregular[f]?.filter({ $0.base == b }).map(\.tags), !known.isEmpty { return known }
        if plurals(of: b).contains(f) { return ["plural"] }
        let fem = feminines(of: b)
        if fem.contains(f) { return ["feminine singular"] }
        if fem.flatMap(plurals).contains(f) { return ["feminine plural"] }
        return []
    }

    static let subjects: [String: (String, String)] = [
        "je": ("first-person", "singular"), "j'": ("first-person", "singular"), "tu": ("second-person", "singular"),
        "il": ("third-person", "singular"), "elle": ("third-person", "singular"), "on": ("third-person", "singular"),
        "nous": ("first-person", "plural"), "vous": ("second-person", "plural"),
        "ils": ("third-person", "plural"), "elles": ("third-person", "plural"),
    ]
    /// Verbs whose forms are other words as well ("sommes", "vis", "lit", "bois"), most used first: each form of
    /// theirs is known here.
    static let commonVerbs = ["être", "avoir", "aller", "faire", "dire", "pouvoir", "vouloir", "savoir", "devoir", "voir", "vivre",
                              "lire", "boire", "croire", "rire", "suivre", "plaire", "mourir", "naître", "valoir", "fuir"]

    /// The verb a form is after its subject, where the analysis reads it otherwise: as a verb that has no such form for
    /// that subject, or as no verb at all ("Nous sommes à Paris", "Nous y sommes" are être — "sommes" is sommer's for
    /// "tu" only; "Je vis à Lyon" is vivre, not a screw). Nil where the analysis agrees with the subject ("Il nous somme
    /// de partir"), where the word has no subject ("Les sommes sont élevées"), and where no verb known here has the form.
    static func verbAfterSubject(_ form: String, analysed: String?, around: FormTags.Around) -> String? {
        let words = around.before(8, clause: true)
        var i = 0
        while i < words.count, clitics.contains(words[i]) { i += 1 }
        var subject: (String, String)?
        if i < words.count, subjects[words[i]] != nil {
            // "il nous parle", "nous nous levons": "nous" or "vous" right before the verb is its object when a subject
            // stands before it.
            var s = i
            if words[i] == "nous" || words[i] == "vous" {
                var k = i + 1
                while k < words.count, words[k] == "ne" || words[k] == "n'" { k += 1 }
                if k < words.count, subjects[words[k]] != nil { s = k }
            }
            subject = subjects[words[s]]
        } else {
            // "Sommes-nous prêts ?", "Où en sommes-nous ?": the subject joined after the verb, whatever comes before.
            subject = invertedSubject(around)
        }
        guard let (person, number) = subject else { return nil }
        func agreeing(_ verb: String) -> [String] {
            FrenchVerbs.tags(of: form, infinitive: verb).filter { $0.contains(person) && $0.contains(number) && !$0.contains("imperative") }
        }
        if let analysed, !agreeing(analysed.lowercased()).isEmpty { return nil }
        let found = commonVerbs.map { ($0, agreeing($0)) }.filter { !$0.1.isEmpty }
        return (found.first { $0.1.contains { $0.contains("present indicative") } } ?? found.first)?.0
    }

    // MARK: "suis": être's or suivre's

    /// Things one follows, whoever says so: a course, advice, a road, the news. (Not what a person may be said to be —
    /// "Je suis le guide", "Je suis un exemple pour eux" are not told from their words.)
    static let followed: Set<String> = [
        "cours", "formation", "stage", "cursus", "étude", "séminaire", "atelier", "mooc", "enseignement", "leçon", "conférence",
        "programme", "module", "entraînement", "régime", "traitement", "thérapie", "cure", "procédure", "protocole", "recette",
        "méthode", "notice", "tutoriel", "instruction", "consigne", "conseil", "recommandation", "directive", "ordre", "règle",
        "règlement", "indication", "prescription", "panneau", "flèche", "balisage", "signalisation", "itinéraire", "parcours",
        "piste", "sentier", "chemin", "route", "voie", "trace", "actualité", "info", "information", "série", "feuilleton",
        "émission", "match", "championnat", "tournoi", "podcast", "débat", "procès", "affaire", "dossier", "tendance", "mode",
        "mouvement",
        // (The review of e2174df, H10: one thing followed — what is said, what is held, what moves ahead, what is drawn.)
        "conversation", "discussion", "réunion", "séance", "présentation", "cérémonie", "discours", "exposé", "épisode", "course",
        "étape", "voiture", "camion", "bus", "autobus", "taxi", "moto", "véhicule", "convoi", "cortège", "file", "ligne", "rivière",
        "fleuve", "côte", "rue", "avenue", "couloir", "suggestion", "proposition", "stratégie", "plan", "chaîne",
    ]
    /// … and what is followed where it is said whose or which it is ("Je suis ton exemple", "Je suis cette page") — with
    /// "un", "le", a person may be it ("Je suis un exemple pour eux", "Je suis une page blanche").
    static let followedOfTheirs: Set<String> = [
        "exemple", "avis", "idée", "cœur", "instinct", "intuition", "logique", "raisonnement", "regard", "compte", "page",
        "blog", "fil", "lien", "carrière", "travail", "progrès", "évolution", "progression", "aventure", "histoire",
        "rythme", "cadence",
    ]
    /// Nouns of time, which after "les", "tous les", "ce", "chaque" say when, and are no object: "Je suis tous les jours
    /// au bureau", "Je suis ces temps-ci très pris", "Je suis le lundi à Lyon".
    static let times: Set<String> = [
        "jour", "jours", "matin", "matins", "soir", "soirs", "nuit", "nuits", "semaine", "semaines", "mois", "an", "ans", "année",
        "années", "lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi", "dimanche", "lundis", "mardis", "mercredis", "jeudis",
        "vendredis", "samedis", "dimanches", "week", "weekend", "weekends", "temps", "heure", "heures", "minute", "minutes", "fois",
        "après", "midi", "moment", "moments", "instant", "instants", "été", "hiver", "printemps", "automne", "quarts", "journée",
        "journées", "soirée", "soirées", "matinée", "matinées", "siècle", "trimestre", "semestre",
    ]
    /// Adjectives that stand before their noun, and words of how many.
    static let beforeNouns: Set<String> = [
        "bon", "bonne", "bons", "bonnes", "grand", "grande", "grands", "grandes", "petit", "petite", "petits", "petites", "nouveau",
        "nouvel", "nouvelle", "nouveaux", "nouvelles", "premier", "première", "premiers", "premières", "dernier", "dernière",
        "derniers", "dernières", "prochain", "prochaine", "prochains", "prochaines", "même", "mêmes", "autre", "autres", "long",
        "longue", "longs", "longues", "court", "courte", "excellent", "excellente", "excellents", "excellentes", "vrai", "vraie",
        "seul", "seule", "seuls", "seules", "second", "seconde", "deuxième", "troisième", "ancien", "ancienne", "anciens", "anciennes",
        "vieux", "vieil", "vieille", "vieilles", "jeune", "jeunes", "beau", "bel", "belle", "beaux", "belles", "gros", "grosse",
        "double", "simple", "strict", "stricte", "deux", "trois", "quatre", "cinq", "six", "sept", "huit", "neuf", "dix", "quelques",
        "différents", "différentes", "divers", "diverses", "nombreux", "nombreuses",
    ]
    /// Words between a verb and its object that are not it: "Je ne suis pas les cours", "Je suis toujours tes conseils".
    static let asides: Set<String> = [
        "pas", "plus", "jamais", "guère", "point", "toujours", "souvent", "encore", "aussi", "déjà", "bien", "vraiment", "parfois",
        "rarement", "actuellement", "régulièrement", "attentivement", "scrupuleusement", "fidèlement", "également", "simplement",
        "seulement", "juste", "maintenant", "désormais", "donc", "alors", "ensuite", "enfin", "ici", "là",
    ]
    /// How one follows a person, said after "je te suis", "je le suis": "partout", "de près", "des yeux", "sur Instagram".
    static let trails: [[String]] = [["sur"], ["jusqu'"], ["jusque"]] + manners
    /// How, by what way and where one follows, whomever or whatever (the review of e2174df, H10). Not when or since when,
    /// which is said of what one is too: "Je suis le directeur depuis deux ans". After whom they say it depends: a name,
    /// "cette personne", "mon frère" are followed with any of them — "Je suis Marie en voiture", "Je suis Pierre sur les
    /// réseaux sociaux" —; with "un", "votre", "le" most of them say what kind of person one is: "Je suis une étudiante à
    /// distance", "Je suis votre guide à travers la ville", "Je suis l'homme à moto".
    static let manners: [[String]] = mannersOfFollowing + [["à", "travers"], ["à", "distance"], ["à", "pied"], ["à", "vélo"], ["à", "moto"]]
        + ["voiture", "moto", "vélo", "taxi", "scooter"].map { ["en", $0] }
        + ["instagram", "facebook", "twitter", "x", "tiktok", "youtube", "linkedin", "snapchat", "twitch", "internet"].map { ["sur", $0] }
        + [["sur", "les", "réseaux"], ["sur", "le", "web"]]
    /// … those said of someone or something known, "le", "la", and not of who one is: "Je suis la politique de loin" — and
    /// across what place, "Je suis le guide à travers la forêt" (`leadsSomewhere`).
    private static let mannersOfFollowing: [[String]] = closeManners + [["partout"], ["de", "loin"], ["sans", "bruit"], ["en", "silence"]]
    /// … and those that say of no one what they are, whatever stands before: "Je suis un inconnu à la trace" — "Je suis un
    /// étranger partout" is être's.
    private static let closeManners: [[String]] = [["de", "près"], ["des", "yeux"], ["du", "regard"], ["à", "la", "trace"], ["pas", "à", "pas"],
                                                   ["avec", "attention"], ["avec", "intérêt"]]
    /// Followed things that one may be oneself, or be to someone, where "un" says only of what kind, or "ton" whose with a
    /// denial: "Je ne suis pas un taxi", "Je suis une voiture autonome", "Je ne suis pas ton taxi".
    private static let mayBeOneself: Set<String> = ["voiture", "camion", "bus", "autobus", "taxi", "moto", "véhicule", "file", "rivière", "fleuve",
                                                    "côte", "rue", "avenue", "couloir", "étape"]
    /// Where one follows somebody to: "jusqu'à la gare", "jusqu'au sommet" — not until when, nor how far one is what one is
    /// ("Je suis le directeur jusqu'en juin", "Je suis un artiste jusqu'au bout des ongles").
    private static let placesReached: Set<String> = placesWithSides.union([
        "gare", "porte", "sortie", "entrée", "sommet", "voiture", "plage", "hôtel", "bureau", "chambre", "cuisine", "salle", "salon", "jardin",
        "refuge", "parking", "escalier", "escaliers", "ascenseur", "rue", "coin", "restaurant", "café", "bar", "magasin", "boutique", "marché",
        "grotte", "temple", "pont", "phare", "station", "arrêt", "métro", "train", "bateau", "école", "cave", "grenier", "toit", "étage",
        "carrefour", "croisement", "route", "chemin", "sentier", "ferme", "clairière", "source", "cascade", "col", "crête", "camp", "abri",
        "cimetière", "hôpital", "commissariat", "appartement", "quai", "piscine", "terrasse", "tunnel", "frontière", "ruisseau", "cabane",
        "foule", "couloirs", "rues", "bois", "champs", "ruelles", "couloir",
    ])
    /// - Parameter across: whether "à travers la forêt" counts too.
    private static func leadsSomewhere(_ words: ArraySlice<String>, as written: [String], across: Bool) -> Bool {
        guard words.count > 1 else { return false }
        var i = words.startIndex + 1
        if ["jusqu'", "jusque"].contains(words.first) {
            if words[i] == "chez" { return true }
            guard ["à", "au", "aux", "en", "dans", "sur"].contains(words[i]) else { return false }
        } else {
            guard across, words.first == "à", words[i] == "travers" else { return false }
        }
        i += 1
        while i < words.endIndex, determiners.contains(words[i]) || beforeNouns.contains(words[i]) { i += 1 }
        return i < words.endIndex && (written[i].first?.isUppercase == true || placesReached.contains(words[i]))
    }
    /// One of these words, written with capitals, is a name — "Marie", "Léa", "Macron" —: "Je suis Professeur", "Je suis
    /// Community Manager" are what one is.
    private static func isName(_ names: [String], after around: FormTags.Around) -> Bool {
        let text = around.text as NSString
        var from = NSMaxRange(around.range)
        return names.contains { name in
            let at = text.range(of: name, options: [], range: NSRange(location: from, length: text.length - from))
            guard at.location != NSNotFound else { return false }
            from = NSMaxRange(at)
            return ProperNames.isName(name, at: at, in: around.text, language: "fr", kinds: [.personalName])
        }
    }

    private enum Determiner { case several, theirs, the, some, of }
    private static let objectDeterminers: [String: Determiner] = {
        var m: [String: Determiner] = [:]
        for w in ["les", "mes", "tes", "ses", "nos", "vos", "leurs", "ces"] { m[w] = .several }
        for w in ["mon", "ma", "ton", "ta", "son", "sa", "notre", "votre", "leur", "ce", "cet", "cette"] { m[w] = .theirs }
        for w in ["le", "la", "l'"] { m[w] = .the }
        for w in ["un", "une", "des", "plusieurs", "quelques", "chaque", "certains", "certaines", "deux", "trois", "quatre", "cinq"] { m[w] = .some }
        for w in ["de", "d'"] { m[w] = .of }
        return m
    }()

    /// Whoever speaks says who they are: a greeting before it, or their name — "Moi c'est Paul, je suis Paulo sur Twitch" —, or what to do with
    /// them, or their own name after it: "ajoute-moi", "venez me voir", "mais mon vrai nom est Nadia".
    private static func saysWhoOneIs(_ around: FormTags.Around) -> Bool {
        let before = around.before(12)
        if before.contains(where: { ["bonjour", "bonsoir", "salut", "coucou", "hello", "hey"].contains($0) }) || (before.contains("moi") && before.contains("c'")) || (before.contains("m'") && before.contains("appelle")) { return true }
        let after = around.sentenceAfter
        return ["ajoute-moi", "ajoutez-moi", "écris-moi", "écrivez-moi", "contactez-moi", "contacte-moi", "suivez-moi", "suis-moi", "abonne", "venez me", "viens me", "mon vrai nom",
                "vraie vie", "m'avez", "m'as ", "je vends", "me trouver"].contains { after.contains($0) }
    }

    /// "suis" is être's for "je", and suivre's for "je", for "tu" and where it commands. Whose, as far as its sentence
    /// says: suivre's where "tu" is its subject or it commands ("Tu suis la route", "Suis-moi !", "toi qui suis les
    /// cours" — être has no such form); and after "je", where it has what one follows for its object: several things
    /// ("Je suis les instructions", "Je suis tes conseils" — one person is not several), "la" or "les" before it ("Je les
    /// suis de près"), "te" or "vous" and nothing more ("Je te suis."), or a thing that is followed ("Je suis un cours
    /// de français", "Je ne suis pas de régime"). Where it does not say — "Je suis le guide" —, it is not told: être's,
    /// far more often, as before.
    static func suisOfSuivre(_ around: FormTags.Around) -> Bool {
        let analyses = narrowed(FrenchVerbs.tags(of: "suis", infinitive: "suivre"), around: around)
        guard !analyses.isEmpty else { return false }
        if analyses.allSatisfy({ $0.contains("second-person") }) { return true }
        guard analyses.allSatisfy({ $0.contains("first-person") }) else {
            // Nothing says whose: "toi qui suis les cours" — and "moi qui suis…", which is être's.
            let b = around.before(2)
            return b.first == "qui" && b.dropFirst().first == "toi"
        }
        // The rest of its clause, in its words; the subject joined after it is none of them ("Suis-je les consignes ?").
        var rest = around.sentenceAfter
        if let cut = rest.firstIndex(where: { ",;:()«»\"“”".contains($0) }) { rest = String(rest[..<cut]) }
        var ws = FormTags.Around.words(in: rest)
        // (As written: a capital says a name. The same words, where lower case changed no letter count.)
        var written = FormTags.Around.words(in: String(around.sentenceAfterAsWritten.prefix(rest.count)))
        if written.count != ws.count { written = ws }
        if invertedSubject(around) != nil, !ws.isEmpty { ws.removeFirst(); written.removeFirst() }
        // The pronouns between "je" and the verb, nearest first.
        var pronouns: [String] = []
        let before = around.before(6, clause: true)
        if let je = before.firstIndex(where: { $0 == "je" || $0 == "j'" }), before[..<je].allSatisfy({ clitics.contains($0) || $0 == "nous" || $0 == "vous" }) {
            pronouns = Array(before[..<je])
        }
        func begins(_ words: ArraySlice<String>, with trail: [String]) -> Bool { words.count >= trail.count && Array(words.prefix(trail.count)) == trail }
        func saysHow(_ words: ArraySlice<String>, by ways: [[String]], across: Bool = false) -> Bool {
            ways.contains { begins(words, with: $0) } || leadsSomewhere(words, as: written, across: across)
        }
        if !pronouns.filter({ $0 != "ne" && $0 != "n'" }).isEmpty {
            // "Je me suis levé", "J'y suis", "J'en suis sûr": être's.
            if pronouns.contains(where: { ["me", "m'", "y", "en", "se", "s'", "lui", "leur", "nous"].contains($0) }) { return false }
            if pronouns.contains("la") || pronouns.contains("les") { return true }
            var k = 0
            while k < ws.count, negations.contains(ws[k]) { k += 1 }
            let said = ws[k...]
            // "Je te suis.", "Je vous suis partout" — not "Je vous suis reconnaissant", "Je le suis." (so I am).
            if pronouns.contains("te") || pronouns.contains("t'") || pronouns.contains("vous") {
                return said.isEmpty || trails.contains { begins(said, with: $0) } || said.first == "depuis"
            }
            if pronouns.contains("le") { return trails.contains { begins(said, with: $0) } }
            return false
        }
        var k = 0, denied = false
        while k < ws.count {
            if asides.contains(ws[k]) { denied = denied || negations.contains(ws[k]); k += 1; continue }
            if k + 1 < ws.count, ws[k] == "de", ws[k + 1] == "près" { k += 2; continue }
            // A person's name, with how or where one follows them: "Je suis Pierre sur les réseaux sociaux", "Je suis
            // Marie en voiture" — "Je suis Marie." is who one is, and so is a word of French written with a capital: "Je
            // suis Professeur à distance".
            if written[k].first?.isUppercase == true, objectDeterminers[ws[k]] == nil {
                var after = k + 1
                while after < ws.count, written[after].first?.isUppercase == true { after += 1 }
                // (Not whoever says who they are there: "Bonjour, je suis Nadia sur Instagram", "Je suis Nico sur Twitch, venez me voir".)
                return saysHow(ws[after...], by: manners) && isName(Array(written[k..<after]), after: around) && !(ws.count > after && ws[after] == "sur" && saysWhoOneIs(around))
            }
            // What it is said of: a determiner, the adjectives that stand before a noun, the noun.
            var j = k
            if ws[j] == "tous" || ws[j] == "toutes" || ws[j] == "tout" || ws[j] == "toute" { j += 1 }
            guard j < ws.count, let kind = objectDeterminers[ws[j]] else { return false }
            let determiner = ws[j]
            j += 1
            while j < ws.count, beforeNouns.contains(ws[j]) { j += 1 }
            guard j < ws.count else { return false }
            let head = ws[j]
            // When it is: "tous les jours", "ce matin", "ces temps-ci" — and the object may follow ("Je suis cette année
            // des cours du soir").
            if times.contains(head), kind != .of {
                k = j + 1
                if k < ws.count, ws[k] == "ci" || ws[k] == "là" { k += 1 }
                continue
            }
            let one = followed.contains(head) ? head : ["s", "x"].contains(String(head.suffix(1))) ? String(head.dropLast()) : head
            // ("Je suis le même homme partout", "la seule femme", "le bienvenu", "le patron partout": what one is, wherever it is.)
            let oneself = kind == .the && !followed.contains(one)
                && ((k..<j).contains { ["même", "seul", "seule"].contains(ws[$0]) } || ["bienvenu", "bienvenue", "patron", "patronne", "chef"].contains(head))
            if oneself, j + 1 < ws.count, ws[j + 1] == "partout" { return false }
            // How one follows it, said right after it: whatever it is, a person too ("Je suis le guide à travers la forêt"),
            // or several ("Je suis des gens sur Twitter": no one is). (Not after "le meilleur", "la pire": "Je suis le
            // meilleur de loin"; nor "des nôtres": "Je suis des vôtres à distance".)
            let known = ["ce", "cet", "cette", "mon", "ma"].contains(determiner) || mayBeOneself.contains(one)
                || (kind == .some && !["un", "une"].contains(determiner))
            if kind != .of, !["meilleur", "meilleure", "pire", "nôtres", "vôtres", "leurs"].contains(head),
               saysHow(ws[(j + 1)...], by: known ? manners : kind == .the ? mannersOfFollowing : closeManners, across: kind == .the) { return true }
            // ("Je suis la première ligne de défense", "votre ligne directe" — "la ligne blanche", "la ligne du parti".)
            if one == "ligne", (j + 1 < ws.count && ws[j + 1] == "directe") || (j + 2 < ws.count && ["de", "d'"].contains(ws[j + 1]) && ["défense", "assistance", "vie", "front"].contains(ws[j + 2])) { return false }
            // (Whoever drives it, or a game's piece: "Je suis votre taxi", "Je suis le taxi que vous avez commandé", "Je suis la voiture grise garée
            // devant chez toi", "Je suis toujours la voiture" — "le taxi qui nous précède", "la voiture devant moi".)
            if [.the, .theirs].contains(kind), one == "taxi", !(j + 1 < ws.count && ["qui", "devant", "jusqu'", "jusque"].contains(ws[j + 1])) { return false }
            if one == "voiture", (j + 1..<Swift.max(ws.count, j + 1)).contains(where: { ["garé", "garée", "stationnée", "commandée", "réservée"].contains(ws[$0]) })
                || (j + 1 == ws.count && k > 0 && ws[k - 1] == "toujours") { return false }
            // ("Je ne suis pas ton plan B": what one is to someone.)
            if one == "plan", j + 1 < ws.count, ws[j + 1] == "cul" || (ws[j + 1].count == 1 && written[j + 1].first?.isUppercase == true) { return false }
            switch kind {
            case .several: return true
            case .theirs: return (followed.contains(one) && !(denied && mayBeOneself.contains(one))) || followedOfTheirs.contains(one)
            case .some: return followed.contains(one) && !mayBeOneself.contains(one)
            case .the:
                // ("Je suis le chemin, la vérité et la vie": what one is, said one after the other.)
                guard followed.contains(one) else { return false }
                let listed = j + 1 < ws.count ? ws[j + 1] == "et" : around.sentenceAfter.contains(head + ",")
                return !listed
            case .of:
                // "Je ne suis pas de régime", "Je ne suis plus de cours" — not "Je ne suis pas de ton avis".
                return denied && j == k + 1 && followed.contains(one)
            }
        }
        return false
    }

    /// The word follows its subject or an auxiliary, pronouns and "ne … pas" between at most ("J'ai EU tort", "Il USA de
    /// son droit", "je ne l'ai pas EU"), or its subject is joined after it: a verb's form there.
    static func followsSubject(_ around: FormTags.Around) -> Bool {
        let words = around.before(8, clause: true)
        var i = 0
        while i < words.count, clitics.contains(words[i]) || negations.contains(words[i]) { i += 1 }
        if i < words.count, subjects[words[i]] != nil || auxiliaries.contains(words[i]) { return true }
        return invertedSubject(around) != nil
    }

    /// A form a verb has for "tu" alone, with no "tu" in its clause: it is no verb's there, whatever the analysis makes
    /// of it — "Il a perdu de grosses sommes", "De grosses sommes ont été perdues" are sums, not sommer, whose "sommes"
    /// is "tu sommes". (French says its subject; the imperative of such a verb has no "s".)
    static func lacksItsSubject(_ form: String, verb: String, around: FormTags.Around) -> Bool {
        let tags = FrenchVerbs.tags(of: form, infinitive: verb)
        guard !tags.isEmpty, tags.allSatisfy({ $0.contains("second-person") && $0.contains("singular") && !$0.contains("imperative") }) else { return false }
        // ("T'es où ?": "tu" as it is said.)
        if around.before(8, clause: true).contains(where: { $0 == "tu" || $0 == "t'" }) { return false }
        let ns = around.text as NSString
        let end = NSMaxRange(around.range)
        let after = end < ns.length ? ns.substring(with: NSRange(location: end, length: min(4, ns.length - end))).lowercased() : ""
        return !after.hasPrefix("-tu")
    }

    /// "Est" and "été" as things, no forms of être: "dans l'est de la France", "à l'est de Paris", "un vent d'est" — "il l'est
    /// de temps en temps" is être's —; "l'été de 2003", "un été de rêve" — "il a toujours été de bonne foi" être's
    /// (`isSummer`).
    static func isEastOrSummer(_ token: String, around: FormTags.Around) -> Bool {
        let t = Fold.punctuation(token).lowercased(), before = around.before(6, clause: true)
        switch t {
        case "d'est", "d'été", "l'été": return true
        case "l'est":
            // (Its article's place: after a preposition, or first — not after whoever it is said of.)
            guard let w = before.first else { return !["pas", "plus", "aussi", "encore", "toujours", "bien", "vraiment"].contains(around.next?.word ?? "") }
            return Phrases.frenchLinks.contains(w) && !["qui", "que", "où", "dont"].contains(w) || ["à", "et", "ou", "contre"].contains(w)
        // ("L'un est peintre", "Le plein est fait": être's.)
        case "est": return isEastSide(around) || ["cet", "grand"].contains(before.first) || (before.first == "un" && before.dropFirst().first != "l'")
            || (before.first == "plein" && before.dropFirst().first == "en")
        case "été": return isSummer(token, around: around)
        default: return false
        }
    }

    /// "Est" said of a side: "la côte est des États-Unis", "la rive est du lac", "une façade est." — a side of a place, or
    /// nothing more in its clause, or its verb after it ("La porte est du palais est murée", "L'aile est est fermée"); "la
    /// porte est de la même couleur", "la côte est belle" are être's.
    static func isEastSide(_ around: FormTags.Around) -> Bool {
        guard let side = around.before(1, clause: true).first, sides.contains(side) else { return false }
        let rest = around.sentenceAfterAsWritten.drop { $0 == " " || $0 == "\u{a0}" }
        guard let next = rest.first else { return true }
        if ".,;:!?)»”\"\n".contains(next) { return true }
        var words = FormTags.Around.words(in: String(rest.prefix { !",;:()«»\"“”".contains($0) }))
        guard let of = words.first, ["du", "des", "de", "d'"].contains(of) else { return words.first.map(itsVerbs.contains) ?? false }
        words.removeFirst()
        var ofThe = of == "du" || of == "des"
        if of == "de", let article = words.first, ["la", "l'"].contains(article) { words.removeFirst(); ofThe = true }
        if ofThe, let verb = words.firstIndex(where: itsVerbs.contains), !words[..<verb].contains(where: otherClauses.contains) { return true }
        // (Whose work a thing is, and of what time, is said so too: "La façade est de Gaudí", "… est du XVIIIe siècle", "… de
        // la Renaissance".)
        guard let place = words.first, !periods.contains(place), place.range(of: "^[IVXLC]+(e|er|ère|ème)?$", options: .regularExpression) == nil else { return false }
        return (place.first?.isUppercase == true && (ofThe || of == "d'" || !built.contains(side))) || placesWithSides.contains(place)
    }
    private static let periods: Set<String> = ["Renaissance", "Moyen", "Antiquité", "Empire", "Premier", "Second", "Directoire", "Consulat", "Régence",
                                               "Restauration", "Révolution", "Libération", "Réforme"]
    private static let itsVerbs: Set<String> = ["est", "était", "sera", "serait", "fut", "a", "avait", "aura", "aurait"]
    /// What another clause begins with, which has a verb of its own: "La porte est de la couleur qu'il a choisie".
    private static let otherClauses: Set<String> = ["qui", "que", "qu'", "dont", "où", "et", "ou", "mais", "car", "si", "s'", "comme", "quand", "lorsque",
                                                    "lorsqu'", "puisque", "puisqu'"]
    private static let built: Set<String> = ["façade", "mur", "porte", "entrée", "sortie", "aile"]
    private static let sides: Set<String> = ["côte", "côté", "rive", "façade", "partie", "moitié", "banlieue", "flanc", "versant", "aile", "bord",
                                             "zone", "frontière", "mur", "secteur", "littoral", "pointe", "extrémité", "périphérie", "lisière",
                                             "entrée", "sortie", "porte", "quartiers", "orienté", "orientée", "orientés", "orientées", "exposé",
                                             "exposée", "exposés", "exposées", "plein"]
    private static let placesWithSides: Set<String> = ["ville", "pays", "lac", "fleuve", "rivière", "île", "bâtiment", "immeuble", "village", "parc",
                                                       "département", "région", "continent", "château", "église", "cathédrale", "quartier", "site",
                                                       "massif", "vallée", "mer", "montagne", "golfe", "delta", "désert", "canal", "port", "maison",
                                                       "place", "bassin", "territoire", "province", "commune", "campus", "capitale", "archipel",
                                                       "péninsule", "forêt", "plaine", "plateau", "colline", "glacier", "stade", "aéroport",
                                                       "mont", "volcan", "cap", "palais", "gare", "hôpital", "musée", "abbaye", "monastère", "temple",
                                                       "citadelle", "forteresse"]

    /// "Été", the word alone, as the season — être's participle has a form of avoir before it in its clause, and nothing
    /// else has: "Il a longtemps été malade", "La Gaule eût été conquise", "Il a, hélas, été battu" (avoir before what commas
    /// set apart). The season after its articles ("Bon été !", "un bel été", "en été"), among the seasons ("Printemps, été,
    /// automne", "été comme hiver"), where the avoir before it has a participle ("Nous avons lancé la collection été") or
    /// there is none ("Soldes été", "Été 2024") — but for a clause without its beginning ("été élu en 2012", "Jamais été
    /// aussi content").
    private static func isSummer(_ token: String, around whole: FormTags.Around) -> Bool {
        let small = token.first?.isLowercase == true
        // (A line that ends before it ends no sentence: "Le maire a", and on the next "été élu".)
        let around = small ? FormTags.Around(text: whole.text.replacingOccurrences(of: "\n", with: " "), range: whole.range, language: "fr") : whole
        let before = around.before(24, clause: true), after = FormTags.Around.words(in: around.sentenceAfter)
        if before.first.map(seasons.contains) == true || after.first.map(seasons.contains) == true { return true }
        if after.count > 1, ["comme", "et", "ou"].contains(after[0]), seasons.contains(after[1]) { return true }
        // A capital inside its sentence is a name's: "Vous avez vu Été 85 ?".
        if !before.isEmpty, !small, token.contains(where: \.isLowercase) { return true }
        // Its article, the adjectives between them ("cet été", "votre plus bel été").
        var i = 0
        while i < before.count, beforeSummer.contains(before[i]) || (i > 0 && ["plus", "très", "si", "trop"].contains(before[i])) { i += 1 }
        // — no pronoun: "Ils ont l'un et l'autre été punis", "N'eût-ce été ton aide".
        let oneAndTheOther = before.count > 3 && before[0] == "autre" && ["et", "ou", "ni"].contains(before[2]) && ["un", "une"].contains(before[3])
        let inverted = (around.text as NSString).substring(to: around.range.location).trimmingCharacters(in: .whitespaces).lowercased().hasSuffix("-ce")
        if i < before.count, articlesOfSummer.contains(before[i]), !oneAndTheOther, !inverted { return true }
        // Avoir with no participle of its own after it, in its clause or before what commas set apart in it.
        func isParticiple(_ word: String) -> Bool {
            word.hasSuffix("é") && word != "malgré" || ["fait", "mis", "pris", "vu", "lu", "ouvert", "choisi", "fini", "reçu", "vendu"].contains(word)
        }
        if let a = before.firstIndex(where: avoirForms.contains) {
            return before[..<a].last(where: { !asides.contains($0) }).map(isParticiple) ?? false
        }
        // ("Il à été reçu", "Il ma été dit", "Il été reçu": avoir as it is misspelt, or left out.)
        if let w = before.first(where: { !asides.contains($0) }),
           ["à", "ma", "ta", "sa", "la", "j'", "tu", "il", "elle", "on", "ils", "elles"].contains(w) { return false }
        let set = around.partsBefore.dropFirst().contains { part in
            guard let a = part.firstIndex(where: avoirForms.contains) else { return false }
            return part[..<a].allSatisfy { asides.contains($0) || $0.hasSuffix("ment") }
        }
        if set, before.last.map(isParticiple) != true { return false }
        // Its clause without its beginning.
        if !before.isEmpty { return !before.allSatisfy(asides.contains) }
        let opens = !(around.text as NSString).substring(to: around.range.location).contains(where: \.isLetter)
        return !(small && opens && around.lexicalClass == .verb && after.first.map { w in participleEndings.contains { w.hasSuffix($0) } } == true)
    }
    private static let seasons: Set<String> = ["printemps", "automne", "hiver"]
    private static let participleEndings = ["é", "ée", "és", "ées", "i", "ie", "is", "ies", "u", "ue", "us", "ues", "it", "ite", "its", "ites", "ert", "erte"]
    /// What stands right before "été", or before its adjective: not "la", "ma", "ta", which are "l'a", "m'a", "t'a" written as
    /// they sound ("il ma été dit").
    private static let articlesOfSummer: Set<String> = ["en", "l'", "d'", "un", "cet", "ce", "mon", "ton", "son", "notre", "votre", "leur", "le",
                                                        "chaque", "quel", "aucun"]
    /// … and the adjectives that do: none that is an adverb too ("Il a même été élu").
    private static let beforeSummer: Set<String> = ["bon", "bel", "grand", "petit", "nouvel", "premier", "dernier", "prochain", "autre", "long",
                                                    "court", "excellent", "vrai", "second", "deuxième", "troisième", "plein", "magnifique",
                                                    "superbe", "merveilleux", "joyeux", "doux", "triste", "énième"]
    /// Avoir's forms, one of which its participle needs before it.
    private static let avoirForms: Set<String> = ["ai", "as", "a", "avons", "avez", "ont", "avais", "avait", "avions", "aviez", "avaient",
                                                  "eus", "eut", "eûmes", "eûtes", "eurent", "aurai", "auras", "aura", "aurons", "aurez",
                                                  "auront", "aurais", "aurait", "aurions", "auriez", "auraient", "aie", "aies", "ait", "ayons",
                                                  "ayez", "aient", "eusse", "eusses", "eût", "eussions", "eussiez", "eussent", "avoir", "ayant",
                                                  "eu"]

    /// Pronouns and "ne" that stand between a subject and its verb ("je ne le vois pas").
    static let clitics: Set<String> = ["ne", "n'", "me", "m'", "te", "t'", "se", "s'", "le", "la", "l'", "les", "lui", "leur", "y", "en"]
    static let auxiliaries: Set<String> = ["ai", "as", "a", "avons", "avez", "ont", "avais", "avait", "avions", "aviez", "avaient",
                                           "aurai", "auras", "aura", "aurons", "aurez", "auront", "aurais", "aurait", "aurions", "auriez",
                                           "auraient", "aie", "aies", "ait", "ayons", "ayez", "aient", "eu", "avoir", "ayant",
                                           "suis", "es", "est", "sommes", "êtes", "sont", "étais", "était", "étions", "étiez", "étaient",
                                           "serai", "seras", "sera", "serons", "serez", "seront", "serais", "serait", "serions", "seriez",
                                           "seraient", "sois", "soit", "soyons", "soyez", "soient", "été", "être", "étant"]

    /// The analyses of a verb form its sentence leaves: its subject's ("nous mangeons", "que je sois", "Viens-tu ?"),
    /// a participle after an auxiliary, the imperative where it opens its sentence or follows words called out
    /// ("Mélangez la farine", "Ne te lève pas !", "Pierre, mange ta soupe !"). None where its subject agrees with none
    /// of them: they are not this verb's ("nous sommes" is no form of sommer), and the page says "a form of".
    static func narrowed(_ tags: [String], around: FormTags.Around?) -> [String] {
        guard let around else { return tags }
        let parts = around.partsBefore, after = around.sentenceAfter
        let clause = parts.first ?? []
        // Its clause without the words that may begin a command ("Et", "Mais", "Allez"), in its order.
        let core = Array(clause.reversed().drop { leading.contains($0) || softLeading.contains($0) })
        // "Vas-y !", "Penses-y", "Parles-en à ton père": the imperative, its "s" kept before "y" and "en".
        if core.isEmpty, tags.contains("second-person singular present indicative"),
           (around.text as NSString).substring(with: around.range).lowercased().hasSuffix("s"),
           let rest = ["-y", "-en"].first(where: after.hasPrefix).map({ after.dropFirst($0.count) }),
           !(rest.first.map { $0.isLetter || $0 == "'" } ?? false) {
            return ["second-person singular imperative"]
        }
        guard tags.count > 1 else { return tags }
        // Its subject after it: "Viens-tu ?", "« Bonjour », dit-il."
        if let (person, number) = invertedSubject(around) {
            let mine = tags.filter { $0.contains(person) && $0.contains(number) && !$0.contains("imperative") && !$0.contains("participle") }
            let plain = mine.filter { !$0.contains("subjunctive") }
            return plain.isEmpty ? mine : plain
        }
        let words = around.before(24), sentence = words
        if let chosen = imperative(tags, around: around, parts: parts, core: core, after: after) { return chosen }
        var i = 0
        while i < words.count, clitics.contains(words[i]) { i += 1 }
        if i < words.count, subjects[words[i]] != nil {
            // "il nous parle", "je vous remercie", "nous nous levons": "nous" or "vous" right before the verb is its
            // object when a subject stands before it in its clause ("Avec elle, nous parlons" has none).
            var s = i
            if words[i] == "nous" || words[i] == "vous" {
                var k = i + 1
                while k < min(clause.count, words.count), words[k] == "ne" || words[k] == "n'" { k += 1 }
                if k < min(clause.count, words.count), subjects[words[k]] != nil { s = k }
            }
            guard let (person, number) = subjects[words[s]] else { return tags }
            let mine = tags.filter { $0.contains(person) && $0.contains(number) }
            guard !mine.isEmpty else {
                // "Les enfants nous regardent", "Cela vous concerne": "nous", "vous" the object of another subject, a
                // noun's or a word's like "cela", "qui" — a third person's.
                guard words[s] == "nous" || words[s] == "vous" else { return [] }
                let plain = tags.filter { !$0.contains("subjunctive") && !$0.contains("imperative") && !$0.contains("participle") }
                let third = plain.filter { $0.contains("third-person") }
                return third.isEmpty ? (plain.isEmpty ? tags : plain) : third
            }
            let j = s + 1
            let mood: [String]
            if j < words.count, ["quoique", "quoiqu'"].contains(words[j]) {
                mood = mine.filter { $0.contains("subjunctive") }
            } else if j < words.count, words[j] == "que" || words[j] == "qu'" {
                // "Que tu chantes bien !": an exclamation, not a wish.
                let exclaimed = exclaims(around) && (["tu", "vous"].contains(words[s]) || intensifiers.contains(around.next?.word ?? ""))
                let alternative = ["ou non", "ou pas", "ou que", "ou qu'", "ou bien"].contains { after.contains($0) }
                let subjunctive = subjunctiveBefore(words, at: j + 1, clause: clause.count, sentence: sentence.count,
                                                    asks: isQuestion(around, clause: false), exclaimed: exclaimed, alternative: alternative)
                mood = mine.filter { $0.contains("subjunctive") == subjunctive && !$0.contains("imperative") }
            } else {
                mood = mine.filter { !$0.contains("subjunctive") && !$0.contains("imperative") }
            }
            return mood.isEmpty ? mine : mood
        }
        if i < words.count, auxiliaries.contains(words[i]) || (i + 1 < words.count && auxiliaries.contains(words[i + 1])) {
            let participles = tags.filter { $0.contains("participle") }
            if !participles.isEmpty { return participles }
        }
        return tags
    }

    /// The imperative's analyses where nothing but a command's words stands before the verb in its sentence
    /// ("Mélangez la farine", "Allez, mange !", "S'il te plaît, ferme la porte.") or its clause after words called out
    /// ("Pierre, mange ta soupe !", "Les enfants, venez !"), or "ne" and its pronouns do ("Ne te lève pas", "Pierre, ne
    /// mange pas ça !"); where a pronoun is joined after it ("Quand tu arrives, appelle-moi."); a first or second person
    /// plural with no subject before it ("Dans un bol, mélangez la farine"). The others where the clause asks
    /// ("Mangez-vous ici ?"); nil where nothing says.
    static func imperative(_ tags: [String], around: FormTags.Around, parts: [[String]], core: [String], after: String) -> [String]? {
        let clause = parts.first ?? []
        func please(_ p: [String]) -> Bool { (p.first == "plaît" || p.first == "plait") && p.count <= 4 }
        // What stands before its clause: words that begin a command, "s'il te plaît", or words called out — with no
        // subject nor verb of their own ("Il entre, regarde…", "Mon frère, qui adore…, mange", "Le prof, furieux, crie").
        let earlier = parts.dropFirst().filter { p in
            !p.isEmpty && !p.allSatisfy { leading.contains($0) || softLeading.contains($0) } && !please(p)
        }
        let opensSentence = earlier.isEmpty
        let calledOut = earlier.count == 1 && !earlier[0].contains { subjects[$0] != nil || ["qui", "que", "qu'", "lui", "eux"].contains($0) }
        let negative = !core.isEmpty && (core.first == "ne" || core.first == "n'")
            && core.allSatisfy { clitics.contains($0) || $0 == "nous" || $0 == "vous" }
        let plural = tags.contains { $0.contains("plural imperative") }
        // A pronoun joined after it: "appelle-moi", "dis-lui", "Asseyez-vous" (a subject's are asked: "Viens-tu").
        let joined = ["-moi", "-toi", "-le", "-la", "-les", "-lui", "-leur", "-nous", "-vous", "-y", "-en", "-m'", "-t'"].contains { p in
            after.hasPrefix(p) && (p.hasSuffix("'") || !(after.dropFirst(p.count).first.map { $0.isLetter } ?? false))
        }
        // A subject set apart before it: "Nous, les Français, mangeons…".
        let apart = parts.dropFirst().contains { $0 == ["nous"] || $0 == ["vous"] }
        let command: Bool
        if negative {
            command = opensSentence || calledOut
        } else if core.isEmpty {
            // (Its sentence begun with "Et", "Puis", "Alors": only with "!" or a plural, "Alors commence la fête." telling.)
            let soft = clause.contains { softLeading.contains($0) } || parts.dropFirst().contains { $0.contains { softLeading.contains($0) } }
            let politely = parts.contains(where: please) || after.contains("s'il te pla") || after.contains("s'il vous pla")
            if opensSentence {
                command = !soft || exclaims(around) || plural || joined || politely
            } else if calledOut {
                command = exclaims(around) || politely || plural || joined
            } else {
                command = joined || (plural && !apart)
            }
        } else {
            command = false
        }
        guard command else { return nil }
        let asked = isQuestion(around)
        let chosen = tags.filter { $0.contains("imperative") != asked }
        return chosen.isEmpty ? tags : chosen
    }

    /// Words that may begin a sentence before an imperative: "Allez, mange !", "Oh, regarde !".
    static let leading: Set<String> = ["allez", "allons", "bon", "oh", "ah", "eh", "hé", "tiens", "voyons", "surtout"]
    /// Words that begin a command only in one that exclaims or says "vous" or "nous" ("Et mange ta soupe !", "Puis ajoutez
    /// le sel."), telling as often ("Alors commence la fête.", "Puis arrive l'hiver.").
    static let softLeading: Set<String> = ["et", "mais", "puis", "alors", "donc", "ensuite", "maintenant"]
    /// Words after a verb that make a sentence beginning with "que" an exclamation: "Que tu chantes bien !".
    static let intensifiers: Set<String> = ["bien", "mal", "vite", "fort", "dur", "beaucoup", "mieux", "souvent", "tard", "tôt", "longtemps"]

    /// A subject pronoun joined after the verb: "Viens-tu", "Mange-t-il", "dit-il" — "-nous" and "-vous" only where
    /// the sentence asks ("Mangez-vous ici ?", "Parlez-vous anglais, monsieur ?"), being objects as often ("Asseyez-vous",
    /// "Dépêchons-nous").
    static func invertedSubject(_ around: FormTags.Around) -> (String, String)? {
        let ns = around.text as NSString
        let end = NSMaxRange(around.range)
        guard end < ns.length else { return nil }
        let after = Fold.punctuation(ns.substring(with: NSRange(location: end, length: min(10, ns.length - end)))).lowercased()
        for p in ["-t-il", "-t-elle", "-t-on", "-je", "-tu", "-il", "-elle", "-on", "-ils", "-elles", "-nous", "-vous"] where after.hasPrefix(p) {
            if let c = after.dropFirst(p.count).first, c.isLetter || c == "'" { continue }
            if p == "-nous" || p == "-vous", !isQuestion(around, clause: false) { return nil }
            return p.split(separator: "-").last.flatMap { subjects[String($0)] }
        }
        return nil
    }

    /// The sentence ends with "!".
    static func exclaims(_ around: FormTags.Around) -> Bool {
        let ns = around.text as NSString
        let end = NSMaxRange(around.range)
        guard end <= ns.length else { return false }
        let after = ns.substring(with: NSRange(location: end, length: min(200, ns.length - end)))
        return after.first(where: { ".!?\n".contains($0) }) == "!"
    }

    /// Words before "que" that call for the subjunctive: "il faut que", "pour que", "bien que", "jusqu'à ce que" — not
    /// "est-ce que", "parce que", "je pense que", "le film que".
    static let subjunctiveTriggers: Set<String> = [
        "faut", "faudrait", "fallait", "faudra", "veux", "veut", "voulons", "voulez", "veulent", "voudrais", "voudrait", "voudrions",
        "voudriez", "voudraient", "voulais", "voulait", "aime", "aimerais", "aimerait", "souhaite", "souhaites", "souhaitons",
        "souhaitez", "souhaitent", "souhaiterais", "souhaiterait", "préfère", "préfères", "préférons", "préférez", "préfèrent",
        "préférerais", "préférerait", "exige", "exigent", "demande", "ordonne", "doute", "doutes", "peur", "crains", "craint", "pour",
        "afin", "avant", "bien", "sans", "moins", "important", "nécessaire", "possible", "impossible", "dommage", "essentiel", "urgent",
        "normal", "naturel", "content", "contente", "contents", "contentes", "heureux", "heureuse", "ravi", "ravie", "triste", "désolé",
        "désolée", "étonné", "étonnée", "surpris", "surprise", "attends", "attend", "attendez", "attendant", "suffit", "mieux", "semble",
        "quoi", "regrette", "temps", "pourvu", "rare", "condition", "peut", "vaut", "peine",
    ]
    /// Whether the "que" before `start` calls for the subjunctive: after a word that does, whatever stands between
    /// ("il ne faut pas que", "il faut absolument que", "Veux-tu que"), after an opinion denied ("je ne pense pas que",
    /// "je ne suis pas sûr que") in a sentence that does not ask, as a second "que" its first ("il faut que tu manges et
    /// que tu boives"), and opening its sentence ("Que tu manges ou non…") — not where the same word does not ("tu sais
    /// bien que", "si bien que", "il me semble que", "sans doute que", "le temps que", "il parle mieux que", "plus
    /// important que"), after a noun and a comma ("La pomme, que tu manges, est rouge"), nor in an exclamation ("Que tu
    /// chantes bien !").
    /// - Parameters:
    ///   - clause: how many words its clause has before the verb (up to a comma).
    ///   - sentence: how many its sentence has.
    ///   - asks: the sentence asks.
    ///   - exclaimed: the sentence exclaims about what is said ("Que tu chantes bien !").
    ///   - alternative: an alternative follows ("…, que tu restes ou non").
    static func subjunctiveBefore(_ words: [String], at start: Int, clause: Int, sentence: Int, asks: Bool = false,
                                  exclaimed: Bool = false, alternative: Bool = false) -> Bool {
        if start >= sentence { return !exclaimed }
        if start >= clause, alternative { return true }
        var k = start, negated = false
        // The subject of a question before it: "Veux-tu que", "Faut-il que", "Aime-t-il que".
        if k < words.count, subjects[words[k]] != nil { k += 1; if k < words.count, words[k] == "t" { k += 1 } }
        while k < words.count {
            let w = words[k], p = k + 1 < words.count ? words[k + 1] : ""
            if negations.contains(w) { negated = true; k += 1; continue }
            // A second "que": its first's ("il faut que tu manges et que tu boives").
            if ["et", "ou", "mais"].contains(w), let q = words[(k + 1)...].firstIndex(where: { $0 == "que" || $0 == "qu'" }) {
                return subjunctiveBefore(words, at: q + 1, clause: clause, sentence: sentence, asks: asks)
            }
            if w == "bien" {
                // "bien que" opening its clause concedes ("…, bien qu'il soit malade"), as after "et" or "mais", or a verb
                // that says nothing of a "que" ("Elle gagne peu bien qu'elle travaille beaucoup"); after "si" or "aussi"
                // it does not ("si bien que", "aussi bien que"); after a verb of knowing or saying it is the verb's ("tu
                // sais bien que"), and after one that calls for the subjunctive that verb's too ("je veux bien que").
                guard k + 1 < clause, k + 1 < words.count else { return true }
                if ["si", "aussi", "tant", "ou"].contains(p) || knowing.contains(p) { return false }
                if subjunctiveTriggers.contains(p) || negations.contains(p) { k += 1; continue }
                return true
            }
            // "quand même", "d'abord", "peut-être", "sans doute", "bien sûr" between ("il faut quand même que"). (Not
            // "sans doute que" opening its clause: nothing calls for the subjunctive then.)
            if (w == "même" && p == "quand") || (w == "abord" && p == "d'") || (w == "être" && p == "peut") || (w == "doute" && p == "sans")
                || (w == "sûr" && p == "bien" && !negated) {
                k += 2; continue
            }
            if degree.contains(w) { k += 1; continue }
            break
        }
        guard k < words.count else { return false }
        let w = words[k], p = k + 1 < words.count ? words[k + 1] : "", q = k + 2 < words.count ? words[k + 2] : ""
        if !asks {
            if negated, opinions.contains(w) { return true }
            // "je ne suis pas sûr que", "il n'est pas vraiment certain que".
            if certainty.contains(w), negations.contains(p) || (degree.contains(p) && negations.contains(q)) { return true }
        }
        // "plus important que", "aussi content que": a comparison.
        if ["plus", "moins", "aussi", "autant"].contains(p), w != "moins" { return false }
        // "la peur que", "le temps que", "la demande que": after a noun's article, "que" is a relative pronoun.
        if ["peur", "demande", "doute", "doutes", "temps"].contains(w), determiners.contains(p) { return false }
        switch w {
        case "semble": return !["me", "m'", "te", "t'", "lui", "nous", "vous", "leur"].contains(p)
        case "doute", "doutes": return !["sans", "nul", "aucun", "de", "d'"].contains(p)
        case "temps": return ["est", "grand", "était", "serait"].contains(p)
        case "mieux": return ["vaut", "vaudrait", "valait", "vaudra", "aime", "aimes", "aimons", "aimez", "aiment", "aimerais",
                              "aimerait", "aimerions", "aimeriez", "aimeraient", "aimais", "aimait"].contains(p)
        case "moins": return p == "à"
        // "à ce que" after a verb that takes it ("je tiens à ce que", "il s'attend à ce que"), not "je pense à ce que tu dis".
        case "ce": return p.hasPrefix("jusqu") || (p == "à" && takesACeQue.contains(q))
        case "condition": return ["à", "sous"].contains(p)
        case "peut": return p == "se"
        case "vaut": return p == "mieux"
        case "peine": return p == "la" && ["pas", "vaut", "valait", "vaudrait"].contains(q)
        default: return subjunctiveTriggers.contains(w)
        }
    }
    static let negations: Set<String> = ["pas", "plus", "jamais", "point", "guère", "rien"]
    /// Words that may stand between the word that calls for the subjunctive and "que": "il faut absolument que".
    static let degree: Set<String> = ["absolument", "vraiment", "tellement", "beaucoup", "toujours", "simplement", "seulement", "très",
                                      "surtout", "juste", "aussi", "encore", "déjà", "donc", "certes", "franchement", "sincèrement",
                                      "plutôt", "également", "maintenant", "désormais", "parfois", "enfin", "ainsi", "alors", "vite"]
    /// Opinions that call for the subjunctive denied: "je ne pense pas que", "il n'est pas sûr que".
    static let opinions: Set<String> = ["pense", "penses", "pensons", "pensez", "pensent", "pensais", "pensait", "crois", "croit",
                                        "croyons", "croyez", "croient", "croyais", "croyait", "trouve", "trouves", "trouvons",
                                        "trouvez", "trouvent", "dis", "dit", "disons", "dites", "disent", "imagine", "imagines",
                                        "imaginez", "suppose", "semble", "paraît", "espère", "espères", "espérons", "espérez"]
    /// Words of certainty denied after them: "je ne suis pas sûr que", "il n'est pas certain que".
    static let certainty: Set<String> = ["sûr", "sûre", "sûrs", "sûres", "certain", "certaine", "certains", "certaines", "vrai",
                                         "évident", "clair", "probable", "convaincu", "convaincue"]
    /// Verbs whose "bien que" is theirs: "tu sais bien que", "je vois bien que", "je me doute bien que".
    static let knowing: Set<String> = ["sais", "sait", "savons", "savez", "savent", "savais", "savait", "saviez", "savaient", "su",
                                       "sache", "sachez", "vois", "voit", "voyons", "voyez", "voient", "voyais", "voyait", "vu",
                                       "comprends", "comprend", "comprenons", "comprenez", "comprennent", "compris", "pense", "penses",
                                       "pensons", "pensez", "pensent", "crois", "croit", "croyons", "croyez", "croient", "doute",
                                       "doutes", "doutons", "doutez", "doutent", "sens", "sent", "sentons", "sentez", "sentent", "dis",
                                       "dit", "disons", "dites", "disent", "remarque", "remarquez", "note", "notez", "constate",
                                       "constatez", "imagine", "imaginez", "entends", "entend", "espère", "espères", "espérons",
                                       "espérez", "rappelle", "rappelez"]
    /// Verbs and words that take "à ce que" and the subjunctive: "je tiens à ce que", "il s'attend à ce que".
    static let takesACeQue: Set<String> = ["tiens", "tient", "tenons", "tenez", "tiennent", "tenais", "tenait", "tenu", "attends", "attend",
                                           "attendons", "attendez", "attendent", "attendais", "attendait", "attendu", "attendre",
                                           "veille", "veilles", "veillons", "veillez", "veillent", "veiller", "veillé", "consens",
                                           "consent", "consentez", "oppose", "opposes", "opposent", "opposé", "opposée", "refuse",
                                           "refuses", "refusent", "refusé", "cherche", "cherches", "cherchent", "contribue",
                                           "contribuent", "habitué", "habituée", "habitués", "prêt", "prête", "prêts", "intérêt",
                                           "travaille", "travaillent", "s'attendre", "tenir"]
    static let determiners: Set<String> = ["le", "la", "les", "l'", "un", "une", "des", "du", "au", "aux", "ce", "cet", "cette", "ces",
                                           "mon", "ma", "mes", "ton", "ta", "tes", "son", "sa", "ses", "notre", "nos", "votre", "vos",
                                           "leur", "leurs"]

    /// The sentence asks: a question mark, or the subject after the verb ("Manges-tu", "Mange-t-il").
    /// - Parameter clause: whether only its clause counts ("Regarde, tu vois le bateau ?" does not ask with "Regarde").
    static func isQuestion(_ around: FormTags.Around, clause: Bool = true) -> Bool {
        let ns = around.text as NSString
        let end = around.range.location + around.range.length
        guard end <= ns.length else { return false }
        var after = ns.substring(with: NSRange(location: end, length: min(160, ns.length - end)))
        if let cut = after.firstIndex(where: { ".!\n".contains($0) || (clause && ",:;".contains($0)) }) { after = String(after[..<cut]) }
        if after.contains("?") { return true }
        let lower = after.lowercased()
        return ["-t-", "-tu", "-il", "-elle", "-on", "-ils", "-elles"].contains { lower.hasPrefix($0) }
    }
}
