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

    public static func tags(of form: String, base: String, language: String?, context: String? = nil, range: NSRange? = nil) -> [String] {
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
        case "en": return english(f, base: b, around: around)
        case "fr": return french(f, base: b, around: around)
        default: return []
        }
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
        guard EnglishForms.regularized(f, base: b), let parts = EnglishForms.principalParts(of: b) else { return nil }
        let around = context.flatMap { c in range.map { Around(text: c, range: $0, language: "en") } }
        let tags = EnglishForms.narrowed(["past historic participle"], form: f, around: around)
        var forms: [String] = []
        for t in tags {
            let these = t == "past" ? parts.past : t == "past participle" ? parts.participle : parts.past + parts.participle
            for x in these where !forms.contains(x) { forms.append(x) }
        }
        // (Past tense and participle the same, "caught": one word, both.)
        return forms.isEmpty ? nil : (forms, tags)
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
        var sentenceAfter: String {
            let ns = text as NSString
            let end = NSMaxRange(range)
            guard end <= ns.length else { return "" }
            let s = ns.substring(with: NSRange(location: end, length: min(240, ns.length - end))).lowercased()
                .replacingOccurrences(of: "’", with: "'")
            if let cut = s.firstIndex(where: { ".!?\n".contains($0) }) { return String(s[...cut]) }
            return s
        }

        /// The words before, nearest first, with what the sentence uses each as ("keep" a verb in "keep you posted").
        func taggedBefore(_ n: Int) -> [(word: String, tag: NLTag?)] {
            guard let r = Range(range, in: text) else { return [] }
            return Morphology.wordsBefore(r, in: text, language: language, count: n)
        }

        /// The word's base form as the analysis reads the sentence, lower case.
        var lemma: String? {
            guard let r = Range(range, in: text) else { return nil }
            return Morphology.lemma(of: String(text[r]), in: text, range: r, language: language)?.lowercased()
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

    static func english(_ f: String, base b: String, around: Around?) -> [String] {
        var tags = (EnglishForms.irregular[f] ?? []).filter { $0.base == b }.map(\.tags)
        // (A prefixed verb's form as its core's: "retook", retake's past tense. F02)
        if tags.isEmpty { tags = EnglishForms.prefixedTags(f, base: b) }
        if tags.isEmpty {
            // An irregular verb's past made as a regular one's ("catched", "goed") is no form of it: `standard` says what is.
            guard !EnglishForms.regularized(f, base: b) else { return [] }
            tags = EnglishForms.regular(f, base: b)
            // Only an adjective or an adverb has degrees: "podcaster" is no comparative of podcast.
            if tags == ["comparative"] || tags == ["superlative"], !EnglishForms.hasDegrees(b, form: f, around: around) { tags = [] }
        }
        guard !tags.isEmpty else { return [] }
        var seen = Set<String>()
        return EnglishForms.narrowed(tags, form: f, around: around).filter { seen.insert($0).inserted }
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
            return regularized(rest, base: core) || (ofAnotherVerb.contains(rest) && regular(rest, base: core) == ["past historic participle"])
        }
        guard parts[b] != nil, !inUseToo.contains(f), !(irregular[f] ?? []).contains(where: { $0.base == b }) else { return false }
        return regular(f, base: b) == ["past historic participle"]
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
        let c = Array(word.lowercased())
        guard c.count >= 3, !vowels.contains(c[c.count - 1]), !"wxy".contains(c[c.count - 1]),
              vowels.contains(c[c.count - 2]), !vowels.contains(c[c.count - 3]) else { return false }
        return syllableCount(word) == 1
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

    /// What a regular form is to its base, by its ending: both a plural and a verb's third person for "-s"
    /// (the sentence tells them apart), both a past tense and a participle for "-ed".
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

    static func regular(_ f: String, base b: String) -> [String] {
        guard let last = b.last, b.count >= 2, !notForms.contains(f) else { return [] }
        let stem = String(b.dropLast())
        let consonantY = last == "y" && !vowels.contains(b[b.index(b.endIndex, offsetBy: -2)])
        // "stop" → "stopped": one vowel, then one consonant.
        let doubled: String? = {
            let c = Array(b)
            guard c.count >= 3, !vowels.contains(c[c.count - 1]), !"wxy".contains(c[c.count - 1]),
                  vowels.contains(c[c.count - 2]), !vowels.contains(c[c.count - 3]) else { return nil }
            return b + String(c[c.count - 1])
        }()
        func ends(_ suffix: String, e: String? = nil, y: String? = nil, double: Bool = true) -> Bool {
            // ("writed" is no form of writ, which would be "writted"; "hoped" none of hop.)
            if f == b + suffix { return !(double && doubles(b)) }
            if let e, last == "e", f == b + e { return true }
            if let y, consonantY, f == stem + y { return true }
            if double, let d = doubled, f == d + suffix { return true }
            return false
        }
        if f == b + "s" || f == b + "es" || (consonantY && f == stem + "ies") { return ["plural", "third-person singular present"] }
        if (last == "f" && f == stem + "ves") || (b.hasSuffix("fe") && f == String(b.dropLast(2)) + "ves") { return ["plural"] }
        if ends("ed", e: "d", y: "ied") || (last == "c" && f == b + "ked") { return ["past historic participle"] }
        if ends("ing", double: true) || (last == "e" && !b.hasSuffix("ee") && f == stem + "ing")
            || (b.hasSuffix("ie") && f == String(b.dropLast(2)) + "ying") || (last == "c" && f == b + "king") {
            return ["present participle"]
        }
        if ends("er", e: "r", y: "ier") { return ["comparative"] }
        if ends("est", e: "st", y: "iest") { return ["superlative"] }
        return []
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
        return w.count > 3 && w.hasSuffix("ed")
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

    /// Pasts that are verbs of their own as well, far less used than as the past ("found": to found; "saw": to saw).
    /// Not those whose own verb is as common: "lay", "bore", "wound".
    static let pastFirst: Set<String> = ["found", "saw", "fell", "felt", "ground", "smelt", "spat", "dove", "rose", "lit",
                                         "left", "meant", "hid", "led"]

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
        return w.count > 3 && w.hasSuffix("ed")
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
    static let between: Set<String> = ["not", "never", "just", "already", "also", "always", "ever", "still", "only", "even", "really",
                                       "recently", "yet", "since", "often", "once", "all", "both"]

    /// The analyses the sentence leaves: "-ed" after "have" or "be" is the participle, right after its subject the
    /// past tense; "-s" is the plural of a noun, the third person of a verb. Without a sentence, the word alone says
    /// what it can.
    static func narrowed(_ tags: [String], form: String, around: FormTags.Around?) -> [String] {
        var out: [String] = []
        for t in tags {
            if t == "past historic participle", let around {
                out.append(contentsOf: pastOrParticiple(around) ?? [t])
            } else {
                out.append(t)
            }
        }
        if out.contains("plural"), out.contains("third-person singular present") {
            let c = around?.lexicalClass ?? Morphology.lexicalClass(in: form, range: form.startIndex..<form.endIndex, language: "en")
            if c == .noun { out.removeAll { $0 == "third-person singular present" } }
            if c == .verb { out.removeAll { $0 == "plural" } }
        }
        return out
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
    ]
    /// … and what is followed where it is said whose or which it is ("Je suis ton exemple", "Je suis cette page") — with
    /// "un", "le", a person may be it ("Je suis un exemple pour eux", "Je suis une page blanche").
    static let followedOfTheirs: Set<String> = [
        "exemple", "avis", "idée", "cœur", "instinct", "intuition", "logique", "raisonnement", "regard", "compte", "page",
        "chaîne", "blog", "fil", "lien", "carrière", "travail", "progrès", "évolution", "progression", "aventure", "histoire",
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
    static let trails: [[String]] = [["partout"], ["de", "près"], ["de", "loin"], ["des", "yeux"], ["du", "regard"], ["à", "la", "trace"],
                                     ["sur"], ["jusqu'"], ["jusque"], ["pas", "à", "pas"]]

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
        if invertedSubject(around) != nil, !ws.isEmpty { ws.removeFirst() }
        // The pronouns between "je" and the verb, nearest first.
        var pronouns: [String] = []
        let before = around.before(6, clause: true)
        if let je = before.firstIndex(where: { $0 == "je" || $0 == "j'" }), before[..<je].allSatisfy({ clitics.contains($0) || $0 == "nous" || $0 == "vous" }) {
            pronouns = Array(before[..<je])
        }
        func begins(_ words: ArraySlice<String>, with trail: [String]) -> Bool { words.count >= trail.count && Array(words.prefix(trail.count)) == trail }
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
            // What it is said of: a determiner, the adjectives that stand before a noun, the noun.
            var j = k
            if ws[j] == "tous" || ws[j] == "toutes" || ws[j] == "tout" || ws[j] == "toute" { j += 1 }
            guard j < ws.count, let kind = objectDeterminers[ws[j]] else { return false }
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
            switch kind {
            case .several: return true
            case .theirs: return followed.contains(one) || followedOfTheirs.contains(one)
            case .some: return followed.contains(one)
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
