import Foundation
import NaturalLanguage

/// Expressions around a word in running text: what a dictionary may list as an entry of its
/// own ("pomme de terre", "give up", "se rendre compte") or explain inside the entry of one of
/// its words.
public enum Phrases {
    public struct Candidate: Equatable, Sendable {
        public let text: String
        /// Two content words, or a verb with its particle: unlikely to be a chance sequence.
        public let strong: Bool
        /// Number of tokens of the text it was built from.
        public let length: Int
        /// The tokens it was built from: candidates of the same span are one expression in other forms
        /// ("carried out", "carry out").
        public var span: ClosedRange<Int> = 0...0
        /// An English comparative read as its base, in words that may name a thing ("a bigger city": big city): only a
        /// dictionary's idiom inside the adjective's entry is meant ("the bigger picture": the big picture).
        public var degree = false
    }

    /// Words that carry no meaning of their own: a sequence needs two others to count as strong.
    static let functionWords: Set<String> = [
        // French
        "le", "la", "les", "l", "un", "une", "des", "du", "de", "d", "au", "aux", "à", "et", "ou", "où", "en", "y",
        "que", "qu", "qui", "ce", "cet", "cette", "ces", "se", "s", "me", "m", "te", "t", "nous", "vous", "il", "elle",
        "ils", "elles", "on", "je", "j", "tu", "lui", "leur", "leurs", "son", "sa", "ses", "mon", "ma", "mes", "ton",
        "ta", "tes", "notre", "votre", "nos", "vos", "ne", "n", "pas", "dans", "sur", "pour", "par", "avec", "sans",
        "plus", "très", "c",
        // English
        "the", "an", "of", "and", "or", "to", "in", "on", "at", "by", "for", "with", "from", "as", "is", "are", "was",
        "were", "be", "been", "am", "it", "its", "this", "that", "these", "those", "he", "she", "they", "we", "you",
        "i", "him", "her", "them", "his", "their", "our", "your", "my", "us", "not", "no", "do", "does", "did",
        "have", "has", "had", "will", "would", "can", "could", "some", "any", "one", "there", "here", "than",
    ]
    private static let articles: Set<String> = ["the", "a", "an", "le", "la", "les", "un", "une"]

    /// "the worst", "la plupart": an article and a common word (not "the House").
    static func isArticleAndWord(_ phrase: String) -> Bool {
        let words = Fold.punctuation(phrase).split(separator: " ")
        guard words.count == 2, articles.contains(words[0].lowercased()), let initial = words[1].first else { return false }
        return !initial.isUppercase
    }
    static let particles: Set<String> = [
        "up", "off", "out", "in", "on", "down", "over", "away", "back", "through", "about", "around", "along",
        "across", "by", "for", "into", "to", "with", "at", "after", "forth", "apart", "aside", "together", "ahead",
        "upon", "round",
    ]
    /// The particles that say which way: after a thing they are the verb's before it, or say where ("threw the ball
    /// up in the air", "put the book down on the table") — not what the thing's name goes on with.
    static let wayParticles: Set<String> = ["up", "down", "over", "back", "away", "around", "round", "along", "through", "across"]
    /// What may stand between an English verb and its particle: "give it up", "take them off".
    static let objectPronouns: Set<String> = [
        "it", "them", "him", "her", "me", "you", "us", "this", "that", "these", "those", "one", "myself", "yourself",
        "himself", "herself", "itself", "ourselves", "themselves", "someone", "something", "everything", "everyone",
    ]
    /// What begins a thing's name between an English verb and its particle: "look the word up", "took her coat off".
    static let determiners: Set<String> = ["the", "a", "an", "this", "that", "these", "those", "my", "your", "his", "her", "its", "our", "their"]
    /// Words of how many that begin a thing's name between a verb and its particle: "turn two lights off", "switch both
    /// lamps on" (the review of 7fa7382, A08).
    static let quantifiers: Set<String> = ["both", "all", "some", "several", "many", "few", "each", "every",
                                           "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten"]
    /// Before an article: "turn all the lights off", "both the doors", "half the lights".
    static let predeterminers: Set<String> = ["all", "both", "half"]
    /// The particles a thing's name may stand before ("turn the light off"), when nothing of the thing's follows them.
    static let separable: Set<String> = ["up", "down", "off", "out", "on", "in", "over", "back", "away", "around", "round", "aside", "apart", "together"]
    /// The verbs and particles a thing's name goes between as one expression ("look the word up", "set a company up"):
    /// a learner's list of them. Not where the particle says which way the thing went or where it is ("threw the ball
    /// up in the air", "had a drink up on the roof"), which no list can tell from the words: the verbs left out.
    static let separableVerbs: Set<String> = Set("""
        back up, blow out, blow up, break down, bring about, bring along, bring back, bring down, bring in, bring out, bring up,
        brush off, burn down, call back, call in, call off, call up, calm down, carry out, carry over, check out, cheer up,
        chop up, clean out, clean up, clear away, clear out, clear up, close down, close off, cover up, cross off, cross out,
        cut back, cut down, cut off, cut out, cut up, dig up, do up, draw up, drop off, eat up, figure out, fill in, fill out,
        fill up, find out, fix up, fold up, follow up, gather up, give away, give back, give out, give up, hand back,
        hand down, hand in, hand out, hand over, hang up, heat up, hold back, hold down, hold up, hook up, keep away,
        keep back, keep down, keep in, keep off, keep out, keep up, kick out, knock down, knock out, knock over, lay down,
        lay off, lay out, leave behind, leave on, leave out, let down, let in, let off, let out, lift up, light up, lock in,
        lock out, lock up, look over, look up, make out, make up, mark down, mark up, mix up, move back, move up, note down,
        pack away, pack up, pass around, pass back, pass down, pass on, pass round, pass up, pay back, pay off, pick out,
        pick up, plug in, point out, print out, pull apart, pull down, pull off, pull on, pull out, pull up, push back,
        put aside, put away, put back, put down, put off, put on, put out, put together, put up, read out, ring up, rip off,
        rip up, roll up, rub out, rule out, save up, see off, sell off, send back, send off, send out, set aside, set back,
        set down, set off, set up, shut down, shut off, shut out, sign up, size up, slow down, sort out, speed up, start up,
        sum up, switch off, switch on, take apart, take away, take back, take down, take in, take off, take on, take out,
        take over, take up, talk over, tear down, tear off, tear up, think over, think through, think up, throw away,
        throw out, tidy up, tie up, track down, try on, try out, turn around, turn away, turn back, turn down, turn in,
        turn off, turn on, turn out, turn over, turn round, turn up, use up, wake up, warm up, wash off, wash out, wash up,
        wear out, wind up, wipe off, wipe out, work out, wrap up, write down, write off, write out, write up, zip up
        """.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) })
    static let reflexives: Set<String> = ["me", "te", "se", "nous", "vous"]
    /// The subject a pronoun must repeat to be reflexive: "je me lève", "nous nous levons" — not
    /// "il me voit", and not the subject itself in "nous mangeons".
    private static let reflexiveSubjects: [String: String] = ["me": "je", "te": "tu", "nous": "nous", "vous": "vous"]

    /// Whether the pronoun at `i` is reflexive: "se" always is; the others when their subject
    /// stands just before them ("je ne me", "nous allons nous").
    static func isReflexive(_ tokens: [TextSpan], at i: Int) -> Bool {
        let pronoun = Fold.punctuation(tokens[i].text).lowercased()
        guard reflexives.contains(pronoun) else { return false }
        guard let subject = reflexiveSubjects[pronoun] else { return true }
        return tokens[max(0, i - 3)..<i].contains { t in
            let w = Fold.punctuation(t.text).lowercased()
            return w == subject || (subject == "je" && w.hasPrefix("j'"))
        }
    }

    /// Whether an expression read in a text can be the one a dictionary files under `key`: where
    /// the dictionary writes a word after the first with a capital, the text must too ("the House"
    /// is Parliament; "the house" is not).
    public static func caseAgrees(_ phrase: String, with key: String) -> Bool {
        let a = Fold.punctuation(phrase).split(separator: " "), b = Fold.punctuation(key).split(separator: " ")
        guard a.count == b.count else { return true }
        for (x, y) in zip(a, b).dropFirst() {
            if let k = y.first, k.isUppercase, let t = x.first, t.isLowercase { return false }
        }
        return true
    }

    /// Verbs of going somewhere: their "to" says where ("went to the store", "flew to Paris").
    static let goingVerbs: Set<String> = ["go", "come", "walk", "run", "drive", "fly", "travel", "return", "move", "head", "ride",
                                          "sail", "swim", "hurry", "rush", "race", "climb", "jog", "cycle", "commute", "wander",
                                          "march", "crawl", "flee", "escape", "emigrate", "migrate", "relocate", "hike", "stroll",
                                          "dash", "drift", "float", "walk", "fly", "sprint", "trek", "journey", "roll", "slide"]

    /// What a verb of going's "to" comes to, not where it goes: "came to a hundred pounds", "ran to millions".
    static let amounts: Set<String> = ["hundred", "hundreds", "thousand", "thousands", "million", "millions", "billion", "billions",
                                       "dozen", "dozens", "total", "sum", "lot", "lots", "fortune", "nothing", "something", "more",
                                       "less", "about", "around", "almost", "nearly", "over", "under", "roughly", "some", "several",
                                       "much", "little", "half", "twice", "double", "fewer"]
    /// Verbs whose expression a passive keeps with its preposition and a noun phrase ("was locked in his room", "was
    /// mistaken for her sister", "was based on a true story", "was aimed at children") — where others' say where or
    /// what for ("was written in pencil", "left on the table", "sent for repairs", "shot at a studio").
    static let keptAfterPassive: [String: Set<String>] = [
        "in": ["lock", "shut", "seal", "box", "fence", "hem", "wall", "cage", "board", "rope"],
        "on": ["base", "centre", "center", "focus", "model", "pattern", "hinge", "rely", "depend", "pin", "blame", "impose", "bestow",
               "confer", "inflict", "frown", "dote", "prey"],
        "at": ["aim", "direct", "target", "level", "point", "gear"],
        "for": ["mistake", "take", "account", "provide", "allow", "care", "cater", "pay", "vote", "opt", "apply"],
    ]
    /// Verbs and the adjectives that make an expression with them whatever the noun after them: "make sure windows are
    /// locked", "put forward proposals", "cut short talks" — not "makes good bread", "runs short films".
    static let resultatives: [String: Set<String>] = [
        "make": ["sure", "certain", "clear", "known", "public", "plain"], "cut": ["short", "loose"], "put": ["forward"],
        "bring": ["forward"], "set": ["free", "loose"], "let": ["loose"], "break": ["open", "loose", "free"], "throw": ["open"],
        "fling": ["open"], "push": ["open"], "force": ["open"], "swing": ["open"], "burst": ["open"], "lay": ["bare"], "strip": ["bare"],
    ]
    /// Those as often a noun's own ("make certain changes", "made public statements", "cut loose threads"): the expression
    /// only before "of" ("made public details of the plan") or a verb ("make sure students arrive").
    static let attributive: Set<String> = ["certain", "public", "clear", "plain", "loose"]
    /// Comparatives of another word than their base: their idioms are entries of their own ("better off", "for the
    /// better"), and the base's mean otherwise ("feel better" is no feel good, "go further" no go far).
    static let suppletive: Set<String> = ["better", "best", "worse", "worst", "more", "most", "less", "least", "lesser", "further",
                                          "furthest", "farther", "farthest", "elder", "eldest"]

    /// A word joined with hyphens that ends in a particle or a word of no meaning of its own: "go-to", "write-in",
    /// "check-in" — a word of its own, not the words written apart ("goes to work"); not "long-distance", "at-home".
    static func endsInParticle(_ headword: String) -> Bool {
        guard let last = headword.split(separator: "-").last.map({ bare(String($0)) }), !last.isEmpty else { return false }
        return particles.contains(last) || isFunctionWord(last)
    }

    /// An English comparative or superlative of the word ("biggest", big; "better", good).
    static func isDegree(_ word: String, of lemma: String) -> Bool {
        let tags = (EnglishForms.irregular[word] ?? []).filter { $0.base == lemma }.map(\.tags) + EnglishForms.regular(word, base: lemma)
        return tags.contains("comparative") || tags.contains("superlative")
    }

    /// An English plural of the noun ("leaves", leaf).
    static func isPlural(_ word: String, of lemma: String) -> Bool {
        let tags = (EnglishForms.irregular[word] ?? []).filter { $0.base == lemma }.map(\.tags) + EnglishForms.regular(word, base: lemma)
        return tags.contains("plural")
    }

    /// An English plural that is no verb's form: "mice" (mouse), "feet" (foot), "leaves" of leaf — not "runs", which
    /// the verb has too.
    static func isPluralOnly(_ word: String, of lemma: String) -> Bool {
        let tags = (EnglishForms.irregular[word] ?? []).filter { $0.base == lemma }.map(\.tags) + EnglishForms.regular(word, base: lemma)
        return !tags.isEmpty && tags.allSatisfy { $0 == "plural" }
    }

    /// English verbs that take a person and what the person does: "made her turn", "saw her run".
    static let bareInfinitiveVerbs: Set<String> = ["make", "makes", "made", "making", "let", "lets", "letting", "see", "sees", "saw",
                                                   "seen", "seeing", "watch", "watches", "watched", "watching", "hear", "hears",
                                                   "heard", "hearing", "help", "helps", "helped", "helping", "have", "has", "had",
                                                   "having", "feel", "feels", "felt", "feeling", "notice", "notices", "noticed"]

    /// A headword begins with the word, or with what the word is the plural of: "run in", "run-up", "setup" for "run",
    /// "runs", "set" — not "see to" for "saw".
    static func begins(_ headword: String, with word: String) -> Bool {
        let h = Fold.punctuation(headword).lowercased()
        guard let first = h.split(whereSeparator: { $0 == " " || $0 == "-" }).first.map(String.init) else { return false }
        return first == word || isPlural(word, of: first) || (first.hasPrefix(word) && !h.contains(" ") && !h.contains("-"))
    }

    /// A headword that is a phrase's words written as one, joined by hyphens or closed up: "set-up", "setup" for
    /// "set up" — not "set up", nor the entry "set" the phrase is explained in.
    static func isJoined(_ headword: String, of phrase: String) -> Bool {
        let h = Fold.punctuation(headword).lowercased()
        func squeezed(_ s: String) -> String { s.filter { $0 != " " && $0 != "-" } }
        return !h.contains(" ") && squeezed(h) == squeezed(Fold.punctuation(phrase).lowercased())
    }

    /// English particles that are prepositions as well, beginning a phrase of their own ("in pencil", "with a knife").
    static let prepositions: Set<String> = ["in", "on", "at", "for", "with", "into", "onto", "to", "from", "about", "over", "through",
                                            "after", "upon", "across", "along", "by", "around", "round"]
    /// Words that end a phrase of time ("last night", "the next day"): after a passive verb and its particle, such a
    /// phrase says when, and leaves the expression whole ("was broken into last night").
    static let timeWords: Set<String> = ["night", "day", "days", "week", "weeks", "month", "months", "year", "years", "morning",
                                         "afternoon", "evening", "time", "times", "today", "yesterday", "tomorrow", "tonight",
                                         "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday", "weekend",
                                         "summer", "winter", "spring", "autumn", "fall", "hour", "hours", "minute", "minutes",
                                         "moment", "once", "twice", "again", "ago", "later", "soon", "now"]

    /// Words of how long a time is, counted: "two hours ago", "three times a day" (C05).
    static let timeUnits: Set<String> = ["second", "seconds", "minute", "minutes", "hour", "hours", "day", "days", "week", "weeks",
                                         "month", "months", "year", "years", "time", "times", "night", "nights", "moment", "moments",
                                         "morning", "mornings", "evening", "evenings", "weekend", "weekends"]
    /// Particles that are prepositions of time too: a time after them may be theirs ("in ten minutes", "on Monday").
    static let timePrepositions: Set<String> = ["in", "on", "at", "for", "over", "by", "through", "around", "round", "about", "after",
                                                "before", "until", "till", "since", "within", "during", "past"]
    /// What each preposition of time takes with nothing between: "on Monday", "at night", "in summer", "on time", "by
    /// Friday". Not "today", "tonight", "now", which no preposition goes before; nor "in Monday": "turn the essay in
    /// Monday" is turning it in. (After a verb's thing, the particle such a time follows was the verb's: "took a walk on
    /// Sunday" was take on, its walk a walk-on — the review of 9dcfabb, F11.)
    static let timesTaken: [String: Set<String>] = {
        let days: Set<String> = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday", "mondays", "tuesdays",
                                 "wednesdays", "thursdays", "fridays", "saturdays", "sundays", "weekend", "weekends"]
        let hours: Set<String> = ["night", "noon", "midnight", "dawn", "dusk", "daybreak", "sunrise", "sunset", "lunchtime", "bedtime",
                                  "dinnertime", "teatime"]
        let seasons: Set<String> = ["summer", "winter", "spring", "autumn", "fall", "january", "february", "march", "april", "june", "july",
                                    "august", "september", "october", "november", "december"]
        let feasts: Set<String> = ["christmas", "easter"]
        return ["on": days.union(["time"]), "at": hours.union(feasts).union(["weekend", "weekends", "times"]), "in": seasons.union(["time"]),
                "by": days.union(hours).union(seasons), "over": feasts.union(["time", "summer", "winter"]), "through": days,
                "around": hours.union(feasts), "round": hours.union(feasts), "about": hours, "after": days.union(hours).union(feasts),
                "before": days.union(hours).union(feasts), "until": days.union(hours), "till": days.union(hours),
                "since": days.union(feasts), "during": seasons]
    }()
    /// `word` a time `preposition` takes with nothing between (`timesTaken`): the preposition is the time's.
    static func takesTime(_ preposition: String, _ word: String) -> Bool { timesTaken[preposition]?.contains(word) == true }

    /// Days one names by what they are, and what one is away on: "on my birthday", "on two occasions", "on weekdays", "on
    /// holiday", "on a trip".
    static let occasions: Set<String> = ["birthday", "anniversary", "holiday", "holidays", "vacation", "occasion", "occasions",
                                         "weekday", "weekdays", "date", "eve", "schedule", "trip", "journey", "tour", "cruise",
                                         "honeymoon", "leave"]
    /// A word of when, whichever preposition it is said with: a day, a month, a feast, a part of the day, an occasion.
    static let whens: Set<String> = Set(timesTaken.values.joined()).union(timeWords).union(timeUnits).union(occasions)
    /// What one is on, somewhere: "on the train", "on a bus", "on the third floor", "on the way home", "on the roof" — after
    /// a verb and its particle, the place a thing happened, not whom it was done to ("He went off on the waiter").
    static let placesOn: Set<String> = ["train", "bus", "plane", "boat", "ship", "ferry", "flight", "tram", "subway", "metro", "tube",
                                        "coach", "bike", "bicycle", "motorbike", "floor", "street", "road", "avenue", "corner", "way",
                                        "roof", "rooftop", "balcony", "terrace", "stage", "platform", "deck", "beach", "island", "farm",
                                        "campus", "site", "hill", "mountain", "shore", "coast", "ground", "lawn", "porch", "sidewalk",
                                        "pavement", "bridge", "highway", "motorway", "freeway", "runway", "track", "path", "trail",
                                        "table", "desk", "shelf", "bed", "sofa", "couch", "wall", "ceiling", "planet", "moon"]
    /// Whom a thing is done to, said with a word that names no thing: "went off on me", "on someone".
    static let persons: Set<String> = ["it", "them", "him", "me", "you", "us", "myself", "yourself", "himself", "herself", "itself",
                                       "ourselves", "themselves", "someone", "somebody", "something", "everything", "everyone",
                                       "everybody", "anyone", "anybody", "nobody", "people"]
    static let possessives: Set<String> = ["my", "your", "his", "her", "its", "our", "their"]

    /// French verbs of coming into the world, whose "à" says where or when — "né à Paris", "à la maternité", "à cinq
    /// heures" — unless a thing one awakens to follows ("né à la musique": naître à).
    static let birthVerbs: Set<String> = ["naître", "renaître"]
    /// French: where one is born, lives or stays, and when — after "à" and an article at most.
    static let frenchPlacesAndTimes: Set<String> = ["maternité", "hôpital", "clinique", "maison", "domicile", "campagne", "ville", "village",
                                                    "ferme", "étranger", "hôtel", "bord", "mer", "montagne", "capitale", "frontière",
                                                    "époque", "moment", "heure", "heures", "aube", "aurore", "crépuscule", "midi",
                                                    "minuit", "terme", "date", "endroit", "lieu"]
    static let frenchNumerals: Set<String> = ["une", "deux", "trois", "quatre", "cinq", "six", "sept", "huit", "neuf", "dix", "onze",
                                              "douze", "treize", "quatorze", "quinze", "seize", "vingt", "midi", "minuit"]

    /// Words that begin a phrase of when that needs no preposition before it — "every day", "this morning", "next week",
    /// "all the time" —: after a verb, its thing and its particle, the particle is the verb's (the review of 24f0deb, B06).
    /// Not "the" ("in the morning": the particle is a preposition there, the time its own).
    static let timeOpeners: Set<String> = ["every", "each", "this", "that", "these", "those", "next", "last", "all", "one", "some", "most"]
    /// Words that begin a clause of when, if or why: "when we can", "whenever he can", "if we must", "because it is late"
    /// (B06). What a sentence goes on with there is no thing's name.
    static let clauseOpeners: Set<String> = ["when", "whenever", "while", "whilst", "if", "unless", "because", "since", "until", "till",
                                             "although", "though", "whereas", "where", "wherever", "so", "as", "before", "after", "once"]
    /// Prepositions of where a thing is, which a tagger may take for other words: "on and under the desk" (B06).
    static let placePrepositions: Set<String> = ["under", "underneath", "beneath", "below", "above", "behind", "beside", "besides", "near",
                                                 "inside", "outside", "between", "among", "against", "beyond", "within", "upon", "onto", "into"]

    static func bare(_ token: String) -> String {
        let t = Fold.punctuation(token).lowercased()
        return WordAt.splitElision(t)?.lowercased() ?? t
    }

    static func isFunctionWord(_ token: String) -> Bool {
        let t = Fold.punctuation(token).lowercased()
        if functionWords.contains(t) { return true }
        // "l'air" is a content word, "qu'il" is not.
        if let tail = WordAt.splitElision(t) { return functionWords.contains(tail.lowercased()) }
        return false
    }

    /// What joins a token to the next when both are words of one clause — nothing but a space, a
    /// hyphen or an apostrophe — as it is written in an expression; nil between clauses.
    static func joiner(after i: Int, in tokens: [TextSpan], of ns: NSString) -> String? {
        let a = tokens[i].range, b = tokens[i + 1].range
        let start = a.location + a.length
        guard b.location >= start else { return nil }
        let g = ns.substring(with: NSRange(location: start, length: b.location - start))
        guard !g.isEmpty, g.count <= 2,
              g.allSatisfy({ $0 == " " || $0 == "\u{00A0}" || $0 == "\u{202F}" || $0 == "-" || $0 == "'" || $0 == "\u{2019}" }) else { return nil }
        return g.contains("-") ? "-" : g.contains("'") || g.contains("\u{2019}") ? "'" : " "
    }

    /// Forms of avoir and of être, the auxiliaries of the French compound tenses.
    private static let avoirForms: Set<String> = [
        "ai", "as", "a", "avons", "avez", "ont", "avais", "avait", "avions", "aviez", "avaient", "eus", "eut", "eûmes", "eûtes",
        "eurent", "aurai", "auras", "aura", "aurons", "aurez", "auront", "aurais", "aurait", "aurions", "auriez", "auraient",
        "aie", "aies", "ait", "ayons", "ayez", "aient", "eusse", "eusses", "eût", "eussions", "eussiez", "eussent",
        "avoir", "ayant", "eu",
    ]
    private static let etreForms: Set<String> = [
        "suis", "es", "est", "sommes", "êtes", "sont", "étais", "était", "étions", "étiez", "étaient", "fus", "fut", "fûmes",
        "fûtes", "furent", "serai", "seras", "sera", "serons", "serez", "seront", "serais", "serait", "serions", "seriez",
        "seraient", "sois", "soit", "soyons", "soyez", "soient", "fusse", "fusses", "fût", "fussions", "fussiez", "fussent",
        "être", "étant", "été",
    ]
    /// What may stand between an auxiliary and its participle: "n'a pas encore mangé", "a bien dormi".
    private static let beforeParticiple: Set<String> = [
        "pas", "plus", "jamais", "rien", "point", "guère", "déjà", "bien", "mal", "encore", "toujours", "souvent", "tout",
        "trop", "beaucoup", "peu", "vraiment", "enfin", "même", "aussi", "presque", "longtemps",
    ]

    /// Whether the token at `i` of a French text is the auxiliary of a compound tense: a form of avoir
    /// or être before a past participle ("il a mangé", "elle n'est pas encore partie"). Like a word
    /// with no meaning of its own, it makes no expression: "a mangé" is a tense, "a faim" is "avoir faim".
    /// - Parameter lemmas: base forms of the token at an index, best first.
    static func isAuxiliary(_ i: Int, text: String, tokens: [TextSpan], lemmas: (Int) -> [String]) -> Bool {
        guard i >= 0, i < tokens.count else { return false }
        let ns = text as NSString
        let w = bare(tokens[i].text)
        let etre = etreForms.contains(w)
        guard etre || avoirForms.contains(w) else { return false }
        var j = i + 1
        while j < tokens.count, joiner(after: j - 1, in: tokens, of: ns) != nil, beforeParticiple.contains(bare(tokens[j].text)) { j += 1 }
        guard j < tokens.count, joiner(after: j - 1, in: tokens, of: ns) != nil else { return false }
        let p = Fold.punctuation(tokens[j].text).lowercased()
        // (A word with an article is no participle: "c'est l'été".)
        guard WordAt.splitElision(p) == nil else { return false }
        // A verb in -er: "mangé", "allées".
        if p.count > 2, ["é", "ée", "és", "ées"].contains(where: { p.hasSuffix($0) }) { return true }
        if let r = Range(tokens[j].range, in: text), Morphology.isVerb(in: text, range: r, language: "fr") { return true }
        // A participle read as a noun ("elle est partie"): after être, a word that ends as one does, of a
        // verb in -ir, -re or -oir.
        guard etre, ["i", "is", "it", "u", "us"].contains(where: { p.hasSuffix($0) || p.hasSuffix($0 + "e") || p.hasSuffix($0 + "es") })
        else { return false }
        return lemmas(j).contains { l in
            let l = l.lowercased()
            return l != p && (l.hasSuffix("ir") || l.hasSuffix("re"))
        }
    }

    /// Candidates containing the token at `center`, longest first; within a length, the text as
    /// written before its base-form variants.
    /// - Parameters:
    ///   - reach: how many tokens before and after the centre may take part.
    ///   - auxiliary: whether the token at an index is the auxiliary of a tense ("a" in "il a mangé"):
    ///     no word of an expression, like a word with no meaning of its own.
    ///   - lemmas: base forms of the token at an index, best first.
    /// - Parameter lexicalClass: in English, what the sentence uses each word as (noun, verb…); nil otherwise.
    public static func candidates(text: String, tokens: [TextSpan], center k: Int, reach: Int = 4, maxLength: Int = 5,
                                  auxiliary: (Int) -> Bool = { _ in false }, lemmas: (Int) -> [String],
                                  lexicalClass: ((Int) -> NLTag?)? = nil) -> [Candidate] {
        guard k >= 0, k < tokens.count else { return [] }
        let ns = text as NSString
        // The words of one clause: separated by nothing but a space, a hyphen or an apostrophe.
        func gap(after i: Int) -> String? { joiner(after: i, in: tokens, of: ns) }
        var lo = k, hi = k
        while lo > 0, k - lo < reach, gap(after: lo - 1) != nil { lo -= 1 }
        while hi + 1 < tokens.count, hi - k < reach, gap(after: hi) != nil { hi += 1 }
        guard hi > lo else { return [] }

        var out: [Candidate] = []
        var seen = Set<String>()
        var span = 0...0
        func add(_ s: String, strong: Bool, length: Int, degree: Bool = false) {
            let key = Fold.key(s)
            guard !key.isEmpty, seen.insert(s.lowercased()).inserted else { return }
            out.append(Candidate(text: s, strong: strong, length: length, span: span, degree: degree))
        }
        func compose(_ i: Int, _ j: Int, replacing: [Int: String] = [:], dropping: Set<Int> = []) -> String {
            var s = ""
            for t in i...j where !dropping.contains(t) {
                if !s.isEmpty { s += dropping.contains(t - 1) ? " " : (gap(after: t - 1) ?? " ") }
                s += replacing[t] ?? Fold.punctuation(tokens[t].text)
            }
            return s
        }

        /// A base form that stands for the word in an expression — in English, not a noun's singular for a plural that
        /// is its verb's subject ("the leaves fall" is not "leaf fall"; "rules of thumb" are rule of thumb).
        func stands(_ t: Int, _ lemma: String, last: Bool) -> Bool {
            guard let lexicalClass else { return true }
            let w = tokens[t].text.lowercased(), l = lemma.lowercased()
            if !last, lexicalClass(t) == .noun, lexicalClass(t + 1) == .verb, isPlural(w, of: l) { return false }
            return true
        }
        /// The base forms that stand for a word in an expression of `length` words: a comparative's only in one of three or
        /// more ("in the longer run", "closer to home", "the bigger picture" — not "come closer", "close over"), never one of
        /// another word ("feel better" is no feel good), and its first base only ("long", not "longe").
        func bases(_ t: Int, last: Bool, length: Int) -> [String] {
            guard lexicalClass != nil else { return lemmas(t) }
            let w = tokens[t].text.lowercased()
            var degreeSeen = false
            return lemmas(t).filter { l in
                guard stands(t, l, last: last) else { return false }
                guard isDegree(w, of: l.lowercased()) else { return true }
                defer { degreeSeen = true }
                return !degreeSeen && length >= 3 && !suppletive.contains(w)
            }
        }
        /// An adjective's comparative read as its base among nouns, an article at most before them: words that may name
        /// a thing ("the biggest city", "a bigger house") — not "in the longer run", "closer to home", "dig deeper into".
        func degree(_ i: Int, _ j: Int, _ replacing: [Int: String]) -> Bool {
            guard let lexicalClass,
                  let t = replacing.first(where: { isDegree(tokens[$0.key].text.lowercased(), of: $0.value.lowercased()) })?.key
            else { return false }
            return (i...j).allSatisfy { u in u == t || (u == i && articles.contains(bare(tokens[u].text))) || lexicalClass(u) == .noun }
        }

        /// The words between a verb at `i` and its particle at `j` name a thing: a plural alone ("look words up"); a
        /// determiner or a word of how many before a noun ("the lights", "two lights", "both lights"); a word between
        /// ("the kitchen lights", "the remaining lights"), or an article after all, both or half ("all the lights").
        func thing(_ i: Int, _ j: Int) -> Bool {
            guard let lexicalClass, j - i >= 2, j - i <= 4 else { return false }
            let w = ((i + 1)..<j).map { bare(tokens[$0].text).lowercased() }
            // (A determiner and its noun, whatever a tagger takes them for: "turn that light off" is read "that" and a
            // verb, "light". E07)
            guard lexicalClass(j - 1) == .noun
                    || (w.count == 2 && determiners.contains(w[0]) && [.verb, .adjective].contains(lexicalClass(j - 1)) && !w[1].hasSuffix("ing"))
            else { return false }
            let opens = { (x: String) in determiners.contains(x) || quantifiers.contains(x) }
            switch w.count {
            case 1: return w[0].hasSuffix("s") && !objectPronouns.contains(w[0])
            case 2: return opens(w[0])
            default:
                return (predeterminers.contains(w[0]) && determiners.contains(w[1]))
                    || (opens(w[0]) && ([.adjective, .noun].contains(lexicalClass(i + 2)) || w[1].hasSuffix("ing") || w[1].hasSuffix("ed")))
            }
        }
        /// A verb as the sentence uses it — or a word after "please", which asks for a thing done: "Please hand
        /// assignments in", "Please print both tickets out", whatever a tagger takes "hand assignments" for (A08).
        func verb(_ i: Int) -> Bool {
            guard let lexicalClass else { return false }
            return lexicalClass(i) == .verb || (i > 0 && gap(after: i - 1) != nil && bare(tokens[i - 1].text).lowercased() == "please")
        }
        /// The particle paired with the one at `j` ("up and down", "on or off"), if one is.
        func pairedParticle(after j: Int) -> String? {
            guard j + 2 < tokens.count, gap(after: j) != nil, ["and", "or"].contains(bare(tokens[j + 1].text).lowercased()) else { return nil }
            let s = bare(tokens[j + 2].text).lowercased()
            return separable.union(wayParticles).union(["forth"]).contains(s) ? s : nil
        }
        /// The verb (as written, or a base of it) makes an expression with each of two particles: "turn the lights on and
        /// off" is turning them on and off — not "looked the man up and down", whose particles say how he looked (R14).
        func goesWithBoth(_ verbs: [String], _ a: String, _ b: String) -> Bool {
            verbs.contains { separableVerbs.contains($0 + " " + a) && separableVerbs.contains($0 + " " + b) }
        }
        /// The words from `n` name a time: a word of when, a determiner, a word of how many or of which before it at most
        /// ("day", "the evening", "the time", "other day", "two weeks").
        func namesTime(from n: Int) -> Bool {
            guard let lexicalClass else { return false }
            var t = n
            while t < tokens.count, t < n + 3 {
                let w = bare(tokens[t].text).lowercased()
                if timeWords.contains(w) { return true }
                guard determiners.contains(w) || quantifiers.contains(w) || [.determiner, .adjective, .number].contains(lexicalClass(t)),
                      t + 1 < tokens.count, gap(after: t) != nil else { return false }
                t += 1
            }
            return false
        }
        /// The words from `n`, after "the", say which time: "next day", "following morning", "very next day", "day before
        /// yesterday", "same evening" — words of which before a word of when (E07). Not a thing's name: "the table". After a
        /// particle that is a preposition of time too, not a time alone, which is its own: "take a walk in the morning" is
        /// a walk in the morning, no take in.
        func saysWhichTime(from n: Int, after particle: String) -> Bool {
            var t = n
            while t < tokens.count, t < n + 3 {
                let w = bare(tokens[t].text).lowercased()
                if timeUnits.contains(w) || timeWords.contains(w) {
                    guard t == n, timePrepositions.contains(particle) else { return true }
                    let next = t + 1 < tokens.count && gap(after: t) != nil ? bare(tokens[t + 1].text).lowercased() : ""
                    let then = t + 2 < tokens.count && gap(after: t + 1) != nil ? bare(tokens[t + 2].text).lowercased() : ""
                    return ["before", "after"].contains(next) && ["yesterday", "tomorrow"].contains(then)
                }
                guard ["next", "following", "previous", "same", "other", "very", "whole", "entire", "first", "last", "second", "final",
                       "coming", "preceding"].contains(w), t + 1 < tokens.count, gap(after: t) != nil else { return false }
                t += 1
            }
            return false
        }
        /// Nothing of a thing's name follows the particle at `j` — it is the verb's —: the clause ends; a preposition, a word
        /// of how, a conjunction goes on ("in the dictionary", "quickly", "and left"); a word of when, or a phrase of when
        /// that needs no preposition ("yesterday", "twice a week", "every day", "this morning", "all the time"); an
        /// infinitive that says what for ("to save time"); a clause of when, if or why ("when we can", "whenever he can"); a
        /// request's "please". (Ended so, the expression was lost: "We turn the lights off every day", "… to save time",
        /// "… when we can" — the review of 24f0deb, B06.)
        func ends(after j: Int) -> Bool {
            guard let lexicalClass, j + 1 < tokens.count, gap(after: j) != nil else { return true }
            let n = j + 1, w = bare(tokens[n].text).lowercased()
            // (A preposition of time and its time: "on Sunday" is the time's — "took a walk on Sunday" is no take on. F11)
            if takesTime(bare(tokens[j].text).lowercased(), w) { return false }
            if timeWords.contains(w) || w == "please" || clauseOpeners.contains(w) { return true }
            if timeOpeners.contains(w), n + 1 < tokens.count, gap(after: n) != nil, namesTime(from: n + 1) { return true }
            if w == "the", saysWhichTime(from: n + 1, after: bare(tokens[j].text).lowercased()) { return true }
            if w == "to", n + 1 < tokens.count, gap(after: n) != nil, lexicalClass(n + 1) == .verb { return true }
            if saysWhen(after: j) { return true }
            return [.preposition, .adverb, .conjunction].contains(lexicalClass(n))
        }
        /// The words after `j` say when, how often or how, with a word of how many first: "two hours ago", "a few minutes
        /// later", "three times a day", "first thing in the morning", "one by one", "step by step", "one at a time". (They
        /// were taken for a thing's name: "We look the word up two hours ago" was no look up — the review of 3785dec, C05.)
        /// After a particle that is a preposition of time too ("in", "on", "over", "by"…) only a time said with how long
        /// ago or how often: "fill the form in ten minutes" is filling it within ten minutes.
        func saysWhen(after j: Int) -> Bool {
            guard let lexicalClass else { return false }
            func word(_ t: Int) -> String? {
                t < tokens.count && t > j && gap(after: t - 1) != nil ? bare(tokens[t].text).lowercased() : nil
            }
            let n = j + 1
            guard let w = word(n) else { return false }
            if ["first", "last"].contains(w), word(n + 1) == "thing" { return true }
            // How often, and a while after: "more than once", "once again", "a little later", "right after class",
            // "shortly afterwards". (After them, the particle was taken for one with a place: the review of a979dbf, E07.)
            if w == "more", word(n + 1) == "than", ["once", "twice"].contains(word(n + 2) ?? "") { return true }
            if ["once", "twice"].contains(w), ["again", "more"].contains(word(n + 1) ?? "") { return true }
            if ["a", "an"].contains(w), ["little", "bit", "while", "moment", "short", "few"].contains(word(n + 1) ?? ""),
               let then = (2...3).lazy.compactMap({ word(n + $0) }).first(where: { !["while", "time", "moments", "minutes"].contains($0) }),
               ["later", "earlier", "afterwards", "afterward", "after", "before"].contains(then) { return true }
            if ["right", "just", "shortly", "soon", "straight", "immediately", "directly", "long", "much"].contains(w),
               ["after", "before", "afterwards", "afterward", "later", "earlier", "away", "then"].contains(word(n + 1) ?? "") { return true }
            if let by = word(n + 1), ["by", "after"].contains(by), word(n + 2) == w { return true }
            if w == "one", word(n + 1) == "at", word(n + 2) == "a", word(n + 3) == "time" { return true }
            if w == "one", word(n + 1) == "after", ["another", "the"].contains(word(n + 2) ?? "") { return true }
            guard ["a", "an", "half"].contains(w) || quantifiers.contains(w) || lexicalClass(n) == .number else { return false }
            // The time's word, after words of how many ("a few", "a couple of", "two", "half an") at most.
            var t = n
            while let x = word(t), t < n + 4, !timeUnits.contains(x) {
                guard ["a", "an", "few", "couple", "of", "several", "many", "some", "more", "half", "last", "second", "third", "final"].contains(x)
                        || quantifiers.contains(x) || lexicalClass(t) == .number || lexicalClass(t) == .adjective else { return false }
                t += 1
            }
            guard let unit = word(t), timeUnits.contains(unit) else { return false }
            // ("a second time", "the last time": the word of how many, "second", is no unit there.)
            if let nx = word(t + 1), ["time", "times"].contains(nx) { return true }
            var after = word(t + 1)
            // ("a week and a half ago".)
            if after == "and", word(t + 2) == "a", word(t + 3) == "half" { after = word(t + 4) }
            if let after, ["ago", "later", "earlier", "before", "afterwards", "beforehand", "running"].contains(after) { return true }
            // How many times: "three times", "five times in a row", "a second time", "one more time" — how often, whatever
            // the particle (E07).
            if unit == "time" || unit == "times" { return true }
            // How often: "three times a day", "two hours a week", "once every day".
            if let after, ["a", "an", "per", "each", "every"].contains(after), let next = word(t + 2), timeUnits.contains(next) { return true }
            // ("put the meeting off a week": a time after a particle that is no preposition of time is when.)
            return !timePrepositions.contains(bare(tokens[j].text).lowercased()) && (unit != "time" && unit != "times")
        }
        /// A preposition joined to the particle at `j` by "and" or "or", the two before one place's name, which ends the
        /// clause: "put the books on and under the desk" — the particle is a preposition of where there, no put on (B06).
        /// Not before a time ("wrote the names down and at night read them"), nor a clause that goes on ("… and at the end we
        /// left"). (A particle the verb goes with as well: see `pairedParticle`.)
        func sharesPlace(after j: Int) -> Bool {
            guard let lexicalClass, j + 3 < tokens.count, gap(after: j) != nil, gap(after: j + 1) != nil, gap(after: j + 2) != nil,
                  ["and", "or"].contains(bare(tokens[j + 1].text).lowercased()) else { return false }
            let second = bare(tokens[j + 2].text).lowercased()
            // (Or a preposition of two words: "on or next to the window", "close to", "near to" — C04.)
            let two = ["next", "close", "near"].contains(second) && bare(tokens[j + 3].text).lowercased() == "to"
                && j + 4 < tokens.count && gap(after: j + 3) != nil
            guard two || lexicalClass(j + 2) == .preposition || placePrepositions.contains(second) || prepositions.contains(second),
                  !namesTime(from: two ? j + 4 : j + 3) else { return false }
            // The place's name: a determiner, words of which or how many, its noun — then the clause ends, or a preposition
            // or a phrase of when goes on.
            var t = two ? j + 4 : j + 3
            while t < tokens.count, t < j + (two ? 8 : 7) {
                let w = bare(tokens[t].text).lowercased()
                let c = lexicalClass(t)
                guard determiners.contains(w) || quantifiers.contains(w) || [.determiner, .adjective, .number, .noun].contains(c) else { break }
                if c == .noun, t + 1 >= tokens.count || gap(after: t) == nil || ends(after: t) { return true }
                guard t + 1 < tokens.count, gap(after: t) != nil else { break }
                t += 1
            }
            return false
        }

        /// The particle at `j` begins a phrase of when ("on Monday", "on Friday morning"), and one nearer the verb at `i`,
        /// that the verb goes with, ends a thing's name before it: "switched the radio off on Monday" is switching the radio
        /// off, on Monday — not switching it on, whatever a tagger takes "off" for. (It took it for a noun, the radio's: the
        /// thing was "the radio off", the particle "on" — the review of 9dcfabb, F03.)
        func nearerParticle(_ i: Int, _ j: Int, _ verbs: [String]) -> Bool {
            guard timePrepositions.contains(bare(tokens[j].text).lowercased()), j + 1 < tokens.count, gap(after: j) != nil,
                  namesTime(from: j + 1), j - i >= 3 else { return false }
            return ((i + 2)..<j).contains { m in
                let q = bare(tokens[m].text).lowercased()
                return separable.contains(q) && verbs.contains { separableVerbs.contains($0 + " " + q) } && thing(i, m)
            }
        }

        // Pointed at the second of two particles the verb goes with — "turn the lights on and off" at "off" —: the verb's
        // expression with it, as at the verb and the first. (The review of 7fa7382, A08)
        if lexicalClass != nil, k >= 4, separable.contains(bare(tokens[k].text).lowercased()), gap(after: k - 1) != nil, gap(after: k - 2) != nil,
           ["and", "or"].contains(bare(tokens[k - 1].text).lowercased()), separable.contains(bare(tokens[k - 2].text).lowercased()) {
            let p1 = bare(tokens[k - 2].text).lowercased(), p2 = bare(tokens[k].text).lowercased()
            // (Nothing of a thing's after it: see `ends`. Not one particle said twice: "over and over" is again and again.)
            let ended = p1 != p2 && ends(after: k)
            for i in stride(from: k - 4, through: max(0, k - 6), by: -1)
            where ended && verb(i) && (i..<(k - 2)).allSatisfy({ gap(after: $0) != nil }) && thing(i, k - 2) {
                let bases = lemmas(i).prefix(2).map { $0.lowercased() }
                guard goesWithBoth([bare(tokens[i].text).lowercased()] + bases, p1, p2) else { break }
                span = i...k
                let between = Set((i + 1)..<k)
                for l in bases where separableVerbs.contains(l + " " + p2) { add(compose(i, k, replacing: [i: l], dropping: between), strong: true, length: 2) }
                add(compose(i, k, dropping: between), strong: true, length: 2)
                break
            }
        }

        let longest = min(maxLength, hi - lo + 1)
        guard longest >= 2 else { return [] }
        for len in stride(from: longest, through: 2, by: -1) {
            for i in max(lo, k - len + 1)...min(k, hi - len + 1) {
                let j = i + len - 1
                span = i...j
                let words = (i...j).map { tokens[$0].text }
                // Words with no meaning of their own, a tense's auxiliary among them.
                let empty = (i...j).map { isFunctionWord(tokens[$0].text) || auxiliary($0) }
                let content = empty.filter { !$0 }.count
                let last = bare(words[len - 1])
                // "look at", "give up", "due to", "keen on": a word and its particle. Made from a base form, in English
                // only a verb's ("interested in" is no "interest in"), and not a verb of going's "to", where it goes
                // ("goes to work" is not go to).
                let particle = len == 2 && particles.contains(last) && !empty[0]
                let strong = content >= 2 || particle
                let strongBase = content >= 2 || (particle && (lexicalClass == nil || lexicalClass?(i) == .verb))
                // (A plural that is no verb's form is no verb before a particle: "two mice over there" is not mouse over,
                // nor "her feet up on the table" foot up.)
                let lifted = len == 3 && objectPronouns.contains(bare(words[1])) && particles.contains(last)
                let first = empty[0] ? [] : Array(bases(i, last: i == j, length: len)
                    .filter { !((particle || lifted) && lexicalClass != nil && isPluralOnly(bare(words[0]), of: $0.lowercased())) }.prefix(2))
                // "gave it up" → "give up" (before "give it up", which few dictionaries mean). Not with another particle the
                // verb has no expression with: "looked her up and down" (A08).
                // Not a particle a place's name follows, which is its preposition: "put it on the table", "put them in
                // the box" are no put on, put in (but "put it on", "put them on the next day", "pick it up from the
                // floor"). (The review of a979dbf, E06.)
                if len == 3, objectPronouns.contains(bare(words[1])), particles.contains(last), !empty[0],
                   lexicalClass == nil || !separable.contains(last.lowercased()) || (ends(after: j) && !(pairedParticle(after: j) == nil && sharesPlace(after: j))),
                   pairedParticle(after: j).map({ goesWithBoth([bare(words[0]).lowercased()] + first.map { $0.lowercased() }, last.lowercased(), $0) }) ?? true {
                    for l in first { add(compose(i, j, replacing: [i: l], dropping: [i + 1]), strong: true, length: 2) }
                    add(compose(i, j, dropping: [i + 1]), strong: true, length: 2)
                }
                // "look the word up", "set a new company up" → "look up", "set up": a verb, a thing's name (an article or
                // a possessive, a noun, a word before it at most), and a particle that nothing of the thing's follows —
                // the clause ends, or a preposition, a word of when goes on ("in the dictionary", "yesterday", "every day",
                // "to save time", "when we can": `ends`); not "put the book on the table". Pointed at the verb or the
                // particle: the thing's own words are themselves.
                // (Or things with no article: "look words up", "turn lights off" — the review of d647276, R14.)
                // (Or things with no article, or of how many: "look words up", "turn two lights off", "all the lights" —
                // R14, A08.)
                if k == i || k == j, verb(i), separable.contains(last.lowercased()), thing(i, j) {
                    let p = last.lowercased()
                    let verbs = [bare(words[0]).lowercased()] + first.map { $0.lowercased() }
                    let listed = verbs.contains { separableVerbs.contains($0 + " " + p) }
                    // (A request's "please" after it: "Can you turn the lights off please?" Not a particle paired with
                    // another, which says how the thing moves: "looked the man up and down" is no looking up — R14 —;
                    // unless the verb goes with both: "turn the lights on and off" — A08. Nor one said twice, which is
                    // an expression of its own: "turn pages over and over" is turning them again and again.)
                    // (Nor a preposition another joins, of a place's name after both: "on and under the desk" — B06.)
                    let paired = pairedParticle(after: j).map { $0 == p || !goesWithBoth(verbs, p, $0) } ?? sharesPlace(after: j)
                    // (Nor a preposition of time after the verb's own particle: "switched the radio off on Monday" — F03.)
                    if listed, !paired, ends(after: j), !nearerParticle(i, j, verbs) {
                        let thing = Set((i + 1)..<j)
                        for l in first { add(compose(i, j, replacing: [i: l], dropping: thing), strong: true, length: 2) }
                        add(compose(i, j, dropping: thing), strong: true, length: 2)
                    }
                }
                add(compose(i, j), strong: strong, length: len)
                for l in first { add(compose(i, j, replacing: [i: l]), strong: strongBase, length: len, degree: degree(i, j, [i: l])) }
                if k != i, !empty[k - i] {
                    let mid = Array(bases(k, last: k == j, length: len).prefix(2))
                    for l in mid { add(compose(i, j, replacing: [k: l]), strong: strong, length: len, degree: degree(i, j, [k: l])) }
                    for f in first.prefix(1) {
                        for l in mid.prefix(1) {
                            add(compose(i, j, replacing: [i: f, k: l]), strong: strongBase, length: len, degree: degree(i, j, [i: f, k: l]))
                        }
                    }
                }
                // "je me rends compte" → "se rendre compte".
                if isReflexive(tokens, at: i) {
                    for l in lemmas(i + 1).prefix(2) { add(compose(i, j, replacing: [i: "se", i + 1: l]), strong: strong, length: len) }
                    add(compose(i, j, replacing: [i: "se"]), strong: strong, length: len)
                }
            }
        }
        return out
    }
}
