import Foundation
import NaturalLanguage

/// Base-form candidates for inflected words (French, English, German, Spanish, Italian…).
/// Over-generation is fine: callers keep only candidates that exist in a dictionary.
public enum Morphology {
    public static let supported: Set<String> = ["fr", "en", "de", "es", "it", "pt", "nl", "ru"]
    private static let taggerLock = NSLock()
    private static let tagger = NLTagger(tagSchemes: [.lemma, .language, .lexicalClass])

    /// Best-guess language of a stretch of text, constrained to `allowed` when given.
    public static func language(of text: String, allowed: [String]) -> String? {
        let rec = NLLanguageRecognizer()
        let constraints = allowed.filter { supported.contains($0) }.map { NLLanguage($0) }
        if !constraints.isEmpty { rec.languageConstraints = constraints }
        rec.processString(text)
        return rec.dominantLanguage?.rawValue
    }

    static func lemma(of word: String, in text: String, range: Range<String.Index>, language: String?) -> String? {
        taggerLock.lock(); defer { taggerLock.unlock() }
        tagger.string = text
        if let language { tagger.setLanguage(NLLanguage(language), range: text.startIndex..<text.endIndex) }
        let options: NLTagger.Options = [.omitWhitespace, .omitPunctuation]
        // A word joined with hyphens is read as its parts: its base form is theirs, joined as they
        // were ("sous-marins" is "sous-marin", "passers-by" is "passer-by") — not the base form of
        // the part it begins with, which is another word ("sous", "passer").
        if text[range].contains(where: { $0 == "-" || Fold.hyphens.contains($0) }) {
            var joined = "", at = range.lowerBound, changed = false
            tagger.enumerateTags(in: range, unit: .word, scheme: .lemma, options: options) { tag, r in
                guard r.lowerBound >= at, r.upperBound <= range.upperBound else { return true }
                joined += text[at..<r.lowerBound]
                if let t = tag?.rawValue, !t.isEmpty, t != text[r] { joined += t; changed = true } else { joined += text[r] }
                at = r.upperBound
                return true
            }
            return changed ? Fold.punctuation(joined + text[at..<range.upperBound]) : nil
        }
        var result: String?
        tagger.enumerateTags(in: range, unit: .word, scheme: .lemma, options: options) { tag, r in
            if let t = tag?.rawValue, !t.isEmpty, r.overlaps(range) { result = t; return false }
            return true
        }
        return result
    }

    /// Whether the text uses the word as a verb ("il gare sa voiture", not "la gare").
    static func isVerb(in text: String, range: Range<String.Index>, language: String?) -> Bool {
        taggerLock.lock(); defer { taggerLock.unlock() }
        tagger.string = text
        if let language { tagger.setLanguage(NLLanguage(language), range: text.startIndex..<text.endIndex) }
        var verb = false
        tagger.enumerateTags(in: range, unit: .word, scheme: .lexicalClass, options: [.omitWhitespace, .omitPunctuation]) { tag, r in
            guard r.overlaps(range) else { return true }
            verb = tag == .verb
            return false
        }
        return verb
    }

    /// The words before a place in its sentence, nearest first, lower case, with what the text uses each as and where it
    /// begins (UTF-16).
    static func wordsBefore(_ range: Range<String.Index>, in text: String, language: String?, count: Int,
                            clause: Bool = false) -> [(word: String, tag: NLTag?, at: Int)] {
        let back = min(160, text.distance(from: text.startIndex, to: range.lowerBound))
        var start = text.index(range.lowerBound, offsetBy: -back)
        if let cut = text[start..<range.lowerBound].lastIndex(where: { ".!?;:\n".contains($0) || (clause && ",，".contains($0)) }) {
            start = text.index(after: cut)
        }
        guard start < range.lowerBound else { return [] }
        taggerLock.lock(); defer { taggerLock.unlock() }
        tagger.string = text
        if let language { tagger.setLanguage(NLLanguage(language), range: text.startIndex..<text.endIndex) }
        var out: [(word: String, tag: NLTag?, at: Int)] = []
        tagger.enumerateTags(in: start..<range.lowerBound, unit: .word, scheme: .lexicalClass, options: [.omitWhitespace, .omitPunctuation]) { tag, r in
            out.append((String(text[r]).lowercased(), tag, r.lowerBound.utf16Offset(in: text)))
            return true
        }
        return Array(out.suffix(count).reversed())
    }

    /// The rest of a sentence after a piece of it, as the analysis reads it where a pronoun stands for that piece: its words
    /// and marks in their order, lower case, the mark that ends it with them. After a pronoun the analysis knows a verb
    /// for what it is that it takes for another word after a noun: "How does it work?" for "How does a credit card work?",
    /// "We close at six" for "The coffee shops close at six".
    static func restOfSentence(after piece: NSRange, in text: String, read pronoun: String, language: String) -> [(word: String, tag: NLTag?)] {
        let ns = text as NSString
        guard piece.location >= 0, NSMaxRange(piece) <= ns.length else { return [] }
        let back = Swift.max(0, piece.location - 160), end = NSMaxRange(piece)
        var head = ns.substring(with: NSRange(location: back, length: piece.location - back))
        if let cut = head.lastIndex(where: { ".!?;:\n".contains($0) }) { head = String(head[head.index(after: cut)...]) }
        let tail = upToItsEnd(ns.substring(with: NSRange(location: end, length: Swift.min(240, ns.length - end))))
        let first = !head.contains(where: \.isLetter)
        let read = head + (first ? pronoun.prefix(1).uppercased() + pronoun.dropFirst() : pronoun), whole = read + tail
        taggerLock.lock(); defer { taggerLock.unlock() }
        tagger.string = whole
        tagger.setLanguage(NLLanguage(language), range: whole.startIndex..<whole.endIndex)
        var out: [(word: String, tag: NLTag?)] = []
        let from = whole.index(whole.startIndex, offsetBy: read.count, limitedBy: whole.endIndex) ?? whole.endIndex
        // (A hyphen within a word is none of the sentence's marks: "a well-to-do part of town" has no "do".)
        var reached = from, joined = false
        tagger.enumerateTags(in: from..<whole.endIndex, unit: .word, scheme: .lexicalClass, options: [.omitWhitespace]) { tag, r in
            guard r.lowerBound >= from else { return true }
            let word = String(whole[r]).lowercased().replacingOccurrences(of: "’", with: "'")
            if r.lowerBound == reached, !out.isEmpty, joined || ["-", "‑"].contains(word) {
                let next = r.upperBound < whole.endIndex ? whole[r.upperBound] : " "
                if joined || next.isLetter || next.isNumber {
                    out[out.count - 1] = (out[out.count - 1].word + word, .adjective)
                    joined = !joined
                    reached = r.upperBound
                    return true
                }
            }
            out.append((word, tag)); joined = false; reached = r.upperBound
            return true
        }
        return out
    }
    /// A text up to the end of the sentence it goes on with, its mark with it — not the point of "5.30", "Mr." or "St. James".
    static func upToItsEnd(_ s: String) -> String {
        var i = s.startIndex
        while i < s.endIndex {
            let c = s[i], next = s.index(after: i)
            if c == "\n" { return String(s[..<i]) }
            if "!?".contains(c) { return String(s[..<next]) }
            if c == ".", next == s.endIndex || !(s[next].isLetter || s[next].isNumber) {
                let word = s[..<i].reversed().prefix { $0.isLetter }.reversed()
                if !(["mr", "mrs", "ms", "dr", "st", "jr", "sr", "vs", "no"].contains(String(word).lowercased()) && next < s.endIndex) { return String(s[..<next]) }
            }
            i = next
        }
        return s
    }

    /// What the text uses the word as (noun, verb, adjective…), as the system's analysis reads it.
    static func lexicalClass(in text: String, range: Range<String.Index>, language: String?) -> NLTag? {
        taggerLock.lock(); defer { taggerLock.unlock() }
        tagger.string = text
        if let language { tagger.setLanguage(NLLanguage(language), range: text.startIndex..<text.endIndex) }
        var found: NLTag?
        tagger.enumerateTags(in: range, unit: .word, scheme: .lexicalClass, options: [.omitWhitespace, .omitPunctuation]) { tag, r in
            guard r.overlaps(range) else { return true }
            found = tag
            return false
        }
        return found
    }

    private static let nameLock = NSLock()
    nonisolated(unsafe) private static let nameTagger = NLTagger(tagSchemes: [.nameType])
    /// Whom or what the text names with the word, as the system reads it: a person's name is "Jack" of "The blow knocked Jack off
    /// balance" — not "Sign" of "Click Sign in to continue" —, a place's "Paris" of "We bought in Paris". nil where it is no name.
    static func nameClass(in text: String, range: Range<String.Index>, language: String) -> NLTag? {
        nameLock.lock(); defer { nameLock.unlock() }
        nameTagger.string = text
        nameTagger.setLanguage(NLLanguage(language), range: text.startIndex..<text.endIndex)
        let tag = nameTagger.tag(at: range.lowerBound, unit: .word, scheme: .nameType).0
        return tag.flatMap { [.personalName, .placeName, .organizationName].contains($0) ? $0 : nil }
    }

    public struct Candidate: Equatable, Sendable {
        public let form: String
        /// Language the form was derived in; nil when language-neutral (case variant, elision tail).
        public let language: String?
        /// The lemma in context (or a known irregular form): shown even when the word itself is a
        /// headword too ("Elle a…" → "a" and "avoir"; "il faut" → "faut" and "falloir").
        public var primary = false
        /// The text uses the word as a verb, and this is that verb.
        public var verb = false
    }

    /// Confident language of a context string (≥ 3 words and ≥ 75% probability), else nil.
    /// CJK text is ignored, so a French word quoted in a Chinese sentence isn't taken for Chinese.
    /// What stands between CJK counts only where three words stand together: a sentence quoted in a Chinese
    /// one ("他说：Je ne sais pas ce que tu veux dire，然后走了") says its language; names scattered through one
    /// ("把 Claude Sonnet 和 GPT Terra 放在一起比") are no sentence, whatever they look like together.
    public static func confidentLanguage(of raw: String, allowed: [String]) -> String? {
        var runs: [String] = []
        var run = String.UnicodeScalarView()
        for u in raw.unicodeScalars {
            switch u.value {
            case 0x3000...0x30FF, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xAC00...0xD7AF, 0xF900...0xFAFF, 0xFF00...0xFFEF:
                if !run.isEmpty { runs.append(String(run)); run = String.UnicodeScalarView() }
            default:
                run.append(u)
            }
        }
        if !run.isEmpty { runs.append(String(run)) }
        func words(_ s: String) -> [Substring] { s.split(whereSeparator: { $0 == " " || $0.isNewline }) }
        let text = runs.count <= 1 ? runs.first ?? ""
            : runs.filter { words($0).filter { $0.contains(where: \.isLetter) }.count >= 3 }.joined(separator: " ")
        guard words(text).count >= 3 else { return nil }
        let rec = NLLanguageRecognizer()
        let constraints = allowed.filter { supported.contains($0) }.map { NLLanguage($0) }
        if !constraints.isEmpty { rec.languageConstraints = constraints }
        rec.processString(text)
        guard let (lang, p) = rec.languageHypotheses(withMaximum: 1).first, p >= 0.75 else { return nil }
        return lang.rawValue
    }

    /// The likeliest of the allowed languages for a word or a few, and how sure that is (0…1).
    /// Of little worth below `plain`: "chose", "fit" and "tes" are coin tosses.
    public static func guess(of raw: String, allowed: [String]) -> (language: String, probability: Double)? {
        let text = String(String.UnicodeScalarView(raw.unicodeScalars.map { u -> Unicode.Scalar in
            switch u.value {
            case 0x3000...0x30FF, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xAC00...0xD7AF, 0xF900...0xFAFF, 0xFF00...0xFFEF: return " "
            default: return u
            }
        }))
        guard text.contains(where: \.isLetter) else { return nil }
        let rec = NLLanguageRecognizer()
        let constraints = allowed.filter { supported.contains($0) }.map { NLLanguage($0) }
        if !constraints.isEmpty { rec.languageConstraints = constraints }
        rec.processString(text)
        guard let (lang, p) = rec.languageHypotheses(withMaximum: 1).first else { return nil }
        return (lang.rawValue, p)
    }
    /// How sure a guess must be to be taken (the same for a sentence and for a word).
    public static let plain = 0.75

    /// The languages a word is a word of, as far as the system's word-form analysis knows: those
    /// in which it has a base form, be it the word itself. "portes" is French, "house" English,
    /// "pain" and "chose" both; a name or a misspelling may be neither. A word that begins with a
    /// capital is asked about without it first ("Even" is "even"), and as written when no
    /// language knows that. Empty for what the analysis takes apart (hyphens, apostrophes).
    public static func languages(knowing word: String, among languages: [String]) -> [String] {
        let w = Fold.punctuation(word).trimmingCharacters(in: .whitespacesAndNewlines)
        let langs = languages.filter { supported.contains($0) }
        guard !w.isEmpty, !w.contains(where: { $0 == "-" || $0 == "'" || $0 == " " || Fold.hyphens.contains($0) }) else { return [] }
        func knowing(_ f: String) -> [String] {
            langs.filter { l in
                if let known = irregular[f.lowercased()], known.language == l { return true }
                return lemma(of: f, in: f, range: f.startIndex..<f.endIndex, language: l) != nil
            }
        }
        let lower = w.lowercased()
        if lower != w {
            let plainer = knowing(lower)
            if !plainer.isEmpty { return plainer }
        }
        return knowing(w)
    }

    /// Base-form candidates in priority order (excluding the word itself).
    /// - Parameter contextLanguage: the language of the words around, when the caller knows it better
    ///   than a guess over the whole context would (the sentence, in a text that mixes languages).
    public static func candidates(for word: String, context: String? = nil, contextRange: NSRange? = nil,
                                  languages: [String] = [], contextLanguage: String? = nil) -> [Candidate] {
        let w = Fold.punctuation(word).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !w.isEmpty else { return [] }
        var out: [Candidate] = []
        func add(_ s: String?, _ lang: String?, primary: Bool = false, verb: Bool = false) {
            guard let s = s?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return }
            if s.caseInsensitiveCompare(w) != .orderedSame, !out.contains(where: { $0.form == s }) {
                out.append(Candidate(form: s, language: lang, primary: primary, verb: verb))
            }
        }

        var forms = [w]
        var langs = languages.filter { supported.contains($0) }
        if langs.isEmpty { langs = ["fr", "en"] }
        // An elided word ("qu'ils", "l'école") is French: analyse only its tail, only as French.
        let elided = WordAt.splitElision(w)
        if let tail = elided {
            forms = [tail]
            langs = ["fr"]
        }
        // The word without its article is the word pointed at ("l'orage" is "orage") — after the
        // verb the text makes of it, though: "c'est" is être before it is est (east), "j'ai" avoir.
        var tailAdded = false
        func addTail() {
            guard let tail = elided, !tailAdded else { return }
            tailAdded = true
            add(tail, "fr", primary: true)
        }

        let known = irregular[w.lowercased()] ?? irregular[forms[0].lowercased()]   // "qu'il faut", "qu'ils"
        // "suis" with what one follows for its object, after "tu", or as a command: suivre's — and être's beside it.
        if w.lowercased() == "suis", langs.contains("fr"), let context, let cr = contextRange,
           FrenchForms.suisOfSuivre(FormTags.Around(text: context, range: cr, language: "fr")) {
            add("suivre", "fr", primary: true, verb: true)
            add("être", "fr")
        } else if ["été", "est"].contains(forms[0].lowercased()), langs.contains("fr"), let context, let cr = contextRange,
                  case let around = FormTags.Around(text: context, range: cr, language: "fr"),
                  forms[0].lowercased() == "été" ? FrenchForms.isEastOrSummer(w, around: around) : elided == nil && FrenchForms.isEastSide(around) {
            // The summer and the east are words of their own, no forms of être there: "Bon été !", "Printemps, été,
            // automne", "la côte est des États-Unis".
            addTail()
            return out
        } else if let known { addTail(); add(known.form, known.language, primary: true) }
        // Letters English never uses: don't analyse "élevé" as English.
        if w.lowercased().unicodeScalars.contains(where: { "àâäçéèêëîïôöûùüÿœæñ".unicodeScalars.contains($0) }) && langs.count > 1 {
            langs.removeAll { $0 == "en" }
        }

        // 1. Lemma in context (most accurate: "nous sommes" → être, not somme).
        if known == nil, let context, let cr = contextRange, let r = Range(cr, in: context) {
            let lang = langs.count == 1 ? langs[0]
                : contextLanguage.flatMap { langs.contains($0) ? $0 : nil } ?? language(of: context, allowed: langs)
            if let lang { langs.removeAll { $0 == lang }; langs.insert(lang, at: 0) }
            // (After an elision the verb is the tail: "c'" is a pronoun.)
            var verbRange = r
            if let tail = elided {
                let n = (tail as NSString).length
                if cr.length > n, let t = Range(NSRange(location: cr.location + cr.length - n, length: n), in: context) { verbRange = t }
            }
            let verb = isVerb(in: context, range: verbRange, language: lang)
            if !verb { addTail() }
            var inContext = lemma(of: w, in: context, range: r, language: lang)
            // (The analysis reads "feed" as fee's past.)
            if lang == "en", EnglishForms.notForms.contains(w.lowercased()) { inContext = nil }
            // "on the left", "turn left": the side, which the analysis takes for leave's past.
            let side = lang == "en" && w.lowercased() == "left" && EnglishForms.isSide(FormTags.Around(text: context, range: cr, language: "en"))
            if side { inContext = nil }
            // What the one before it does, where the analysis reads another noun's plural: "The next bus leaves in ten
            // minutes" is leave's, "The couple lives in London" live's — "The leaves fall", "Their lives were saved" leaf's,
            // life's, and where it reads the verb "The oak leaves on the ground were wet" too.
            if lang == "en", let does = EnglishForms.verbLikeAPlural[w.lowercased()] {
                let reading = EnglishForms.thirdPerson(FormTags.Around(text: context, range: cr, language: "en"))
                if reading.isVerb {
                    for v in does { add(v, lang, primary: true, verb: true) }
                    inContext = nil
                } else if reading != .open, let noun = EnglishForms.pluralLikeAVerb[w.lowercased()] {
                    inContext = noun
                }
            }
            // French, after its subject: the verb that has this form for it, whatever the analysis makes of the word
            // ("Nous sommes à Paris" is être, which the analysis reads as sommer; "Je vis à Lyon" vivre).
            if lang == "fr", elided == nil,
               let said = FrenchForms.verbAfterSubject(w.lowercased(), analysed: inContext, around: FormTags.Around(text: context, range: cr, language: "fr")) {
                add(said, lang, primary: true, verb: true)
                inContext = nil
            }
            // … and a form its verb has for "tu" alone, where no "tu" is said: the noun it is the plural of ("de grosses
            // sommes" are sums, which the analysis reads as sommer).
            if lang == "fr", elided == nil, let analysed = inContext?.lowercased(), analysed != w.lowercased(), w.count >= 4, w.lowercased().hasSuffix("s"),
               FrenchForms.lacksItsSubject(w.lowercased(), verb: analysed, around: FormTags.Around(text: context, range: cr, language: "fr")) {
                add(String(w.lowercased().dropLast()), lang, primary: true)
                inContext = nil
            }
            if lang == "en", !side, case let bases = EnglishForms.verbBases(of: w.lowercased()), !bases.isEmpty {
                let said = inContext?.lowercased()
                if let said, said != w.lowercased(), !bases.contains(said) {
                    // An irregular verb's form is that verb's, whatever the analysis makes of it ("broken" is not brake's).
                    for b in bases { add(b, lang, primary: true, verb: verb) }
                    inContext = nil
                } else if said == nil || said == w.lowercased(), EnglishForms.pastFirst.contains(w.lowercased()),
                          case let around = FormTags.Around(text: context, range: cr, language: "en"),
                          verb || (EnglishForms.pastOnly.contains(w.lowercased()) && EnglishForms.objectFollows(around)),
                          !EnglishForms.baseFormBefore(around), EnglishForms.followsSubject(around) {
                    // A verb of its own and another's past, after its subject or an auxiliary: the past, far more
                    // often ("I found my keys", "the sun rose", "had found") — not where only a base form can stand
                    // ("to found a school"), nor in a noun phrase ("a red rose", "an electric saw", "a felt hat").
                    for b in bases { add(b, lang, primary: true, verb: true) }
                }
            }
            add(inContext, lang, primary: true, verb: verb)
        }
        addTail()
        // 2. Lemma of the bare word(s) in each candidate language. An English "lemma" that only
        //    adds letters ("haut" → "haute") is the tagger guessing at a foreign word.
        for f in forms {
            for lang in langs {
                guard let l = lemma(of: f, in: f, range: f.startIndex..<f.endIndex, language: lang) else { continue }
                if lang == "en", l.count > f.count, l.lowercased().hasPrefix(f.lowercased()) { continue }
                // Without context the bare lemma is the best guess, so show it next to the word ("est" + "être").
                add(l, lang, primary: context == nil)
            }
        }
        // 3. Suffix rules.
        for f in forms {
            let lf = f.lowercased()
            // ("seed" is no form of see, "feed" none of fee.) A learner's past of an irregular verb is that verb's: "goed",
            // go's (E12).
            if langs.contains("en"), !EnglishForms.notForms.contains(lf) {
                if let verb = FormTags.learnersPast(of: lf) { add(verb, "en") }
                // (A verb made with an irregular one: its form is not the analysis's to know — "handwrote", "unwound".)
                EnglishForms.madeBases(of: lf).forEach { add($0, "en") }
                // (Nor is every irregular verb's: it reads "bit" as itself, a verb in "The mosquito bit my hand" too — no
                // dictionary without the noun led to bite.)
                EnglishForms.verbBases(of: lf).forEach { add($0, "en") }
                englishRules(lf).forEach { add($0, "en") }
            }
            if langs.contains("fr") { frenchRules(lf).forEach { add($0, "fr") } }
        }
        return out
    }

    /// English words that are also forms of others, which the tagger, reading them alone, takes for words of their
    /// own ("found" is find's past as well as a verb; "saw" see's as well as a tool; "better" good's).
    public static func englishBases(of word: String) -> [String] { englishIrregular[word.lowercased()] ?? [] }

    static let englishIrregular: [String: [String]] = {
        var m: [String: [String]] = [:]
        let pairs = """
        found find,saw see,seen see,left leave,felt feel,lay lie,lain lie,ground grind,wound wind,bound bind,rose rise,fell fall,\
        fallen fall,bore bear,born bear,borne bear,spoke speak,spoken speak,tore tear,torn tear,lit light,dove dive,meant mean,\
        led lead,hid hide,hidden hide,shot shoot,struck strike,stuck stick,worn wear,wore wear,sworn swear,drew draw,drawn draw,\
        flew fly,flown fly,grew grow,grown grow,knew know,known know,shown show,threw throw,thrown throw,blew blow,blown blow,\
        hung hang,sprang spring,sprung spring,sang sing,sung sing,rang ring,rung ring,swung swing,stung sting,won win,wrote write,\
        written write,rode ride,ridden ride,drove drive,driven drive,took take,taken take,gave give,given give,came come,went go,\
        gone go,did do,done do,had have,has have,was be,were be,been be,made make,said say,told tell,thought think,brought bring,\
        bought buy,caught catch,taught teach,fought fight,sought seek,kept keep,slept sleep,wept weep,swept sweep,crept creep,\
        dealt deal,built build,sent send,spent spend,bent bend,lent lend,lost lose,held hold,sold sell,fed feed,fled flee,\
        bled bleed,bred breed,sped speed,met meet,sat sit,spat spit,began begin,begun begin,drank drink,drunk drink,swam swim,\
        shrank shrink,stank stink,chose choose,chosen choose,froze freeze,frozen freeze,broke break,broken break,woke wake,\
        woken wake,stole steal,stolen steal,forgot forget,forgotten forget,got get,gotten get,ate eat,eaten eat,beaten beat,\
        bitten bite,shaken shake,forgave forgive,forgiven forgive,understood understand,stood stand,slid slide,laid lay,paid pay,\
        heard hear,men man,women woman,children child,feet foot,teeth tooth,mice mouse,geese goose,people person,\
        better good,better well,best good,best well,worse bad,worst bad,less little,least little,further far,farther far,\
        leaves leaf,lives life,wives wife,knives knife,halves half,wolves wolf,shelves shelf,selves self,calves calf,\
        loaves loaf,thieves thief,elves elf,data datum,criteria criterion,phenomena phenomenon,analyses analysis,crises crisis
        """
        for pair in pairs.split(separator: ",") {
            let p = pair.split(separator: " ").map(String.init)
            guard p.count == 2 else { continue }
            m[p[0], default: []].append(p[1])
        }
        return m
    }()

    /// Forms the tagger gets wrong or can't know ("il faut" → falloir, not faillir).
    static let irregular: [String: Candidate] = {
        var m: [String: Candidate] = [:]
        for f in ["faut", "fallait", "faudra", "faudrait", "fallu", "faille", "fallut", "fallût"] {
            m[f] = Candidate(form: "falloir", language: "fr")
        }
        // Pronouns the analysis makes forms of "il": they are words of their own.
        for f in ["elle", "eux"] { m[f] = Candidate(form: f, language: "fr") }
        // "je suis" is être far more often than suivre, which the tagger prefers.
        m["suis"] = Candidate(form: "être", language: "fr")
        // The imperfect of être, which the tagger reads as étayer ("ils étaient").
        for f in ["étais", "était", "étions", "étiez", "étaient"] { m[f] = Candidate(form: "être", language: "fr") }
        // Pronoun forms dictionaries file under the singular masculine.
        for (forms, lemma) in [(["ils"], "il"), (["elles"], "elle"), (["ceux", "celle", "celles"], "celui"), (["vos"], "votre"),
                               (["laquelle", "lesquels", "lesquelles"], "lequel"), (["auxquels", "auxquelles", "à laquelle"], "auquel"),
                               (["desquels", "desquelles", "de laquelle"], "duquel")] {
            for f in forms { m[f] = Candidate(form: lemma, language: "fr") }
        }
        return m
    }()

    static func strip(_ w: String, _ suffix: String, _ replacement: String = "") -> String? {
        // Stems shorter than 3 letters are noise ("des" → "de", "les" → "le").
        guard w.hasSuffix(suffix), w.count - suffix.count + replacement.count >= 3 else { return nil }
        return String(w.dropLast(suffix.count)) + replacement
    }

    static func undouble(_ stem: String?) -> String? {
        guard let s = stem, s.count >= 3 else { return nil }
        let chars = Array(s)
        let a = chars[chars.count - 1], b = chars[chars.count - 2]
        guard a == b, !"aeiouls".contains(a) else { return nil }
        return String(chars.dropLast())
    }

    static func englishRules(_ w: String) -> [String] {
        var r: [String?] = []
        r += [strip(w, "ies", "y"), strip(w, "ied", "y"), strip(w, "ier", "y"), strip(w, "iest", "y"), strip(w, "ily", "y")]
        r += [strip(w, "es"), strip(w, "s")]
        // A word of one syllable that ends in one vowel and one consonant doubles it before an ending: "writed", "hoped",
        // "later" are write's, hope's, late's before they could be writ's, hop's, lat's (which would be "writted", "hopped").
        func ending(_ suffix: String) -> [String?] {
            let plain = strip(w, suffix), e = strip(w, suffix, "e")
            return plain.map(EnglishForms.doubles) == true ? [e, plain, undouble(plain)] : [plain, e, undouble(plain)]
        }
        r += ending("ed")
        r += ending("ing")
        r += ending("er") + ending("est")
        r += [strip(w, "ically", "ic"), strip(w, "ally"), strip(w, "ly"), strip(w, "ly", "le")]
        r += [strip(w, "'s"), strip(w, "s'")]
        return r.compactMap { $0 }
    }

    static func frenchRules(_ w: String) -> [String] {
        var r: [String?] = []
        r += [strip(w, "eaux", "eau"), strip(w, "aux", "al"), strip(w, "aux", "ail"), strip(w, "eux", "eu"), strip(w, "x")]
        r += [strip(w, "s"), strip(w, "es"), strip(w, "e")]
        for (suf, rep) in [("ives", "if"), ("ive", "if"), ("euses", "eur"), ("euse", "eur"), ("trices", "teur"), ("trice", "teur"),
                           ("ères", "er"), ("ère", "er"), ("iennes", "ien"), ("ienne", "ien"), ("onnes", "on"), ("onne", "on"),
                           ("elles", "el"), ("elle", "el"), ("ettes", "et"), ("ette", "et"), ("sses", "s"), ("sse", "s"),
                           ("ées", "er"), ("ée", "er"), ("és", "er"), ("é", "er"), ("ant", "er"), ("ies", "ir"), ("ie", "ir"),
                           ("is", "ir"), ("it", "ir"), ("ues", "re"), ("ue", "re"), ("us", "re"), ("u", "re")] {
            r.append(strip(w, suf, rep))
        }
        return r.compactMap { $0 }
    }
}
