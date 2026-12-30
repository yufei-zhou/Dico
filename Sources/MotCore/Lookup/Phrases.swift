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
        /// English, a word and the particle after it: the words right after the two that name a thing ("the car" of "stayed
        /// in the car"), if they do. The particle may be the thing's preposition.
        public var thing: ClosedRange<Int>? = nil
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
    /// mistaken for her sister", "was based on a true story", "was aimed at children", "are engaged in a battle") — where others' say where or
    /// what for ("was written in pencil", "left on the table", "sent for repairs", "shot at a studio").
    static let keptAfterPassive: [String: Set<String>] = [
        "in": ["lock", "shut", "seal", "box", "fence", "hem", "wall", "cage", "board", "rope", "engage", "invest", "steep", "ground", "root"],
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

    static let weekdays: Set<String> = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"]
    /// Words of how long a time is, counted: "two hours ago", "three times a day" (C05).
    static let timeUnits: Set<String> = ["second", "seconds", "minute", "minutes", "hour", "hours", "day", "days", "week", "weeks",
                                         "month", "months", "year", "years", "time", "times", "night", "nights", "moment", "moments",
                                         "morning", "mornings", "evening", "evenings", "weekend", "weekends"]
    /// Parts of a year, "this" or "next" before them: "this season", "next term".
    static let seasons: Set<String> = ["season", "summer", "winter", "spring", "autumn", "fall", "term", "semester", "quarter"]
    /// Units of time, several of each: after "in", how soon a thing is done ("built in weeks").
    static let spans: Set<String> = ["seconds", "minutes", "hours", "days", "weeks", "months", "years", "decades", "centuries"]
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
    /// What is one's own and one slips on, or on which: "slipped on his way home", "on her words".
    static let notWorn: Set<String> = ["way", "words", "word", "blood", "back", "knees", "face", "lines", "feet", "doorstep", "driveway", "porch", "promises", "commitments"]
    /// Words of which way something goes, after its verb: "Sparks flew up the chimney".
    static let directions: Set<String> = ["up", "down", "out", "off", "from", "into", "onto", "through", "over", "across", "towards", "toward", "past", "upward",
                                          "upwards", "everywhere"]

    /// Whom a thing is done to, named by what they are to someone or by what they do: "his boss", "her colleague", "the
    /// referee", "my kids" (the review of e2174df, H07). A learner's list, as `placesOn` is of places: no list has all of
    /// either.
    static let someones: Set<String> = [
        "mother", "father", "mom", "mum", "dad", "parent", "brother", "sister", "son", "daughter", "wife", "husband", "uncle", "aunt",
        "cousin", "nephew", "niece", "grandmother", "grandfather", "grandma", "grandpa", "kid", "child", "children", "baby", "family",
        "girlfriend", "boyfriend", "partner", "fiancé", "fiancée", "ex", "friend", "neighbour", "neighbor", "roommate", "flatmate",
        "classmate", "colleague", "coworker", "co-worker", "boss", "manager", "supervisor", "employee", "employer", "staff",
        "assistant", "secretary", "intern", "teacher", "professor", "tutor", "instructor", "student", "pupil", "coach", "player",
        "teammate", "team", "captain", "referee", "umpire", "waiter", "waitress", "driver", "cashier", "clerk", "receptionist",
        "doctor", "nurse", "dentist", "lawyer", "judge", "officer", "cop", "police", "customer", "reporter", "journalist",
        "interviewer", "guest", "man", "men", "woman", "women", "guy", "girl", "boy", "lady", "person", "people", "crowd", "audience",
        "stranger", "passenger", "opponent", "critic", "voter", "politician", "president", "mayor", "senator", "landlord", "tenant",
        "contractor", "plumber", "mechanic", "bartender", "barista", "chef", "crew", "actor", "actress", "director", "producer",
        "author", "writer", "editor", "singer", "artist", "musician", "worker", "soldier", "sergeant", "priest", "pastor",
        "owner", "seller", "salesman", "saleswoman", "attendant", "pilot", "headmaster", "dean", "committee", "jury",
        "government", "opposition", "protester", "heckler", "caller", "commentator", "candidate", "rival", "enemy", "bully",
        "thief", "prisoner", "suspect", "witness", "victim", "visitor", "tourist", "member", "leader", "chairman", "chairwoman",
        "spokesman", "spokeswoman", "spokesperson", "ambassador", "king", "queen", "prince", "princess", "mother-in-law",
        "father-in-law", "stepmother", "stepfather", "toddler", "teenager", "folks", "bride", "groom", "bridesmaid", "comedian", "clown",
        "congress", "congressman", "congresswoman", "authorities", "guard", "host", "hostess", "nanny", "babysitter", "newcomer", "recruit",
        "trainee", "client", "patient", "buyer", "viewer", "reader", "investor", "shareholder", "speaker", "scientist", "researcher", "expert",
        "detective", "inspector", "cyclist", "farmer", "servant", "maid", "builder", "carpenter", "electrician", "engineer", "developer",
        "designer", "minister", "chancellor", "sheriff", "sailor", "colonel", "lieutenant", "bouncer", "dancer", "winner", "loser", "follower",
        "immigrant", "refugee", "migrant", "goalkeeper", "keeper", "goalie", "fan", "surgeon", "barber", "deputy", "agent", "prosecutor", "defendant", "juror", "ally", "allies", "adult", "youngster", "resident", "citizen",
        "thieves", "burglar", "robber", "intruder", "firefighter", "rescuer",
    ]
    static let notMen: Set<String> = ["talisman", "ottoman", "specimen", "regimen", "abdomen", "acumen", "albumen", "bitumen", "cyclamen"]
    /// `word` names someone (`someones`), one or several.
    static func namesSomeone(_ word: String) -> Bool {
        someones.contains(word) || (word.hasSuffix("s") && someones.contains(String(word.dropLast())))
            || (word.hasSuffix("ies") && someones.contains(String(word.dropLast(3)) + "y"))
            || (word.hasSuffix("es") && someones.contains(String(word.dropLast(2))))
            // ("Policeman", "gentlemen", "saleswoman": whatever the man is of.)
            || (word.count > 5 && (word.hasSuffix("man") || word.hasSuffix("men")) && !notMen.contains(word))
    }
    /// Expressions of turning on someone whose verb and particle are, by themselves, what a thing does — an alarm goes
    /// off, a light goes on, a boiler blows up, rain comes down. A thing that does it does it somewhere or at some time,
    /// whatever follows the preposition: "The alarm went off on my phone", "on the fridge", "on arrival" (H07).
    static let turnedOn: Set<String> = ["go off on", "go on at", "blow up at", "come down on"]
    /// What goes off, goes on, blows up or comes down by itself, on whomever: "The sprinklers went off on the guests", "Snow came
    /// down on the crowd". What is none of them and is said to do so to someone, does it in anger: "The rapper went off on a
    /// fan" — no list of people has all who do.
    static let goesByItself: Set<String> = Set("""
        alarm alarms clock clocks bell bells siren sirens buzzer beeper pager phone phones notification notifications alert alerts reminder timer
        timers bomb bombs firework fireworks rocket rockets gun guns pistol rifle weapon weapons grenade grenades mine mines device devices
        explosive explosives charge flash light lights lamp lamps heating heat heater heaters boiler boilers furnace sprinkler sprinklers
        detector airbag airbags power electricity gas milk food party show concert match game meeting event lesson ceremony war fight argument
        debate discussion music noise performance film movie play festival procession talks tension tensions row dispute scandal crisis tyre tyres
        tire tires balloon balloons engine car cars ship ships plane planes factory building buildings house houses rain snow hail sleet ash rubble
        debris roof roofs ceiling ceilings tree trees branch branches wall walls curtain curtains price prices temperature fog mist night darkness
        water sunlight leaves rocks boom bridge fire tent volcano battery oven toaster kettle
        """.split(whereSeparator: { $0 == " " || $0 == "\n" }).map(String.init))
    /// Bodies that act as someone does: "The council should come down on noisy bars".
    static let bodies: Set<String> = ["council", "regulator", "regulators", "school", "class", "court", "courts", "state", "company", "firm", "bank", "agency",
                                      "ministry", "department", "union", "church", "league", "federation", "commission", "administration", "military", "army"]

    /// Numbers said in words, and the parts a whole is cut in: "by five degrees", "by half", "by a third".
    static let numberWords: Set<String> = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve",
                                           "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen", "twenty",
                                           "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety", "hundred", "thousand",
                                           "million", "billion", "dozen"]
    static let fractions: Set<String> = ["half", "third", "thirds", "quarter", "quarters", "fifth", "fifths", "tenth", "tenths", "double",
                                         "two-thirds", "three-quarters"]
    /// What a change or a size is counted in, after its number: "by five degrees", "by ten points", "about five miles".
    static let measures: Set<String> = ["percent", "per", "degree", "degrees", "point", "points", "dollar", "dollars", "euro", "euros",
                                        "pound", "pounds", "cent", "cents", "pence", "yen", "yuan", "bucks", "metre", "metres", "meter",
                                        "meters", "kilometre", "kilometres", "kilometer", "kilometers", "km", "mile", "miles", "foot",
                                        "feet", "inch", "inches", "yard", "yards", "centimetre", "centimetres", "centimeter",
                                        "centimeters", "cm", "mm", "kilo", "kilos", "kilogram", "kilograms", "kg", "gram", "grams",
                                        "ton", "tons", "tonne", "tonnes", "litre", "litres", "liter", "liters", "gallon", "gallons",
                                        "notch", "notches", "level", "levels", "size", "sizes", "vote", "votes", "seat", "seats",
                                        "goal", "goals", "place", "places", "position", "positions", "unit", "units", "factor"]

    /// What one has, takes or goes for, out somewhere: "a walk in the park", "a swim in the lake", "a drive along the
    /// coast". An idiom the dictionaries make of one — "a walk in the park", a thing done with ease — is that only where
    /// it is said of something (the review of e2174df, H09).
    static let outings: Set<String> = ["walk", "stroll", "run", "jog", "swim", "ride", "drive", "hike", "ramble", "wander", "picnic",
                                       "climb", "dip", "paddle", "cycle", "sail", "trek", "saunter", "outing", "jaunt"]
    /// Where an outing is had: the preposition its place is said with.
    static let outingPlaces: Set<String> = ["in", "on", "at", "by", "along", "around", "round", "through", "across", "near", "beside",
                                            "up", "down", "to", "into"]
    /// Verbs that say what a thing becomes or is taken for: "makes life a walk in the park", "found the exam a walk in the park".
    static let makingSuch: Set<String> = ["make", "makes", "made", "making", "find", "finds", "found", "finding", "consider", "considers", "considered",
                                          "considering", "think", "thinks", "thought", "call", "calls", "called", "calling", "deem", "deems", "deemed",
                                          "render", "renders", "rendered", "declare", "declares", "declared"]
    /// Verbs of being and of seeming: what comes after them is said of their subject — "was a walk in the park", "felt
    /// like a walk in the park".
    static let linkingVerbs: Set<String> = ["be", "am", "is", "are", "was", "were", "been", "being", "feel", "feels", "felt", "seem",
                                            "seems", "seemed", "look", "looks", "looked", "sound", "sounds", "sounded", "become",
                                            "becomes", "became", "prove", "proves", "proved", "remain", "remains", "remained",
                                            "appear", "appears", "appeared"]

    /// Expressions of a verb and a preposition whose words one says at least as often of a place, a time or a way: "She sat on
    /// the chair", "He works in a bank", "I'll do it in the morning" are sitting, working, doing (in the Oxford's own
    /// examples 19 to 1, 47 to 0, 16 to 0). By what each takes ("someone": a person too, "What does he see in her?");
    /// with any other thing the particle is that thing's. Where what an expression takes has no end — one waits on a
    /// delivery, leans on past experience, stirs in whatever the recipe has — its line begins with a star, and names, after
    /// a bar, what the preposition is said of besides the places every one goes with (`somewhere`): with any other thing it
    /// is the expression. (An independent review of the first list, which was all closed: "a lot riding on this project",
    /// "Stir in the vanilla extract", "I'm waiting on a delivery" had lost theirs.)
    static let taking: (takes: [String: Set<String>], but: [String: Set<String>]) = {
        let feelings = "feeling feelings emotion emotions anger rage laughter tears breath stomach tummy belly indignation sob sobs scream screams"
        let garments = "shoe shoes sneaker sneakers trainer trainers slipper slippers boot boots sandal sandals pumps loafers heels flip-flops clogs sock socks "
            + "stockings tights leggings coat overcoat raincoat jacket blazer cardigan sweater jumper pullover hoodie sweatshirt dress gown nightgown "
            + "nightdress robe dressing-gown bathrobe kimono skirt shirt t-shirt blouse top vest trousers pants jeans shorts pyjamas pajamas underwear bra "
            + "clothes uniform costume glove gloves mitten mittens ring rings watch bracelet necklace glasses sunglasses goggles mask helmet hat cap scarf "
            + "apron condom blindfold skates skate cleats"
        let ingredients = "egg eggs yolk yolks white whites flour butter margarine sugar cream milk vanilla cheese salt pepper herbs spices parsley basil "
            + "coriander cinnamon sauce water oil honey chocolate nuts raisins rice stock broth juice wine vinegar yogurt yoghurt garlic onion onions "
            + "mixture ingredients tomatoes vegetables fruit berries batter coffee syrup lemon"
        let table = """
            *beat in: \(ingredients) | time unison chest breast veins ears temples rhythm sync face heart hearts
            book on: course courses flight flights train tour tours trip trips cruise cruises workshop excursion class classes someone
            break in: \(garments) pair saddle horse horses pony colt car engine bat someone egg eggs leather belt brake brakes pads clutch tyres tires door doors window windows gate lock
            *build in: safeguard safeguards feature features check checks flexibility cupboard cupboards wardrobe wardrobes shelves protection protections time slack redundancy safety security support storage breaks allowances incentives delays margins room | style shape form way brick stone wood steel concrete glass bamboo lego layers stages phases sections response reaction collaboration partnership accordance front
            *buy in: food supplies supply drinks stock | haste belief hope name quantity quantities
            call over: waiter waitress someone server servers dog cat steward stewardess porter barman bartender
            *cash in: | hand circulation till register
            *check in: bag bags luggage baggage suitcase suitcases case cases passenger passengers guest guests book books item items coat coats phone phones bike bikes someone | mirror mirrors dictionary dictionaries index register records database system manual report diary calendar atlas log notes
            chew on: it idea ideas problem question thought thoughts proposal suggestion advice news information fact facts words remark offer plan issue this that development developments matter matters scenario data numbers
            close in:
            close on: midnight noon dawn dusk someone leader leaders car deal house sale property mortgage prey target home homes flat apartment loan
            come on: stage someone
            count in: someone drummer band choir orchestra
            *cram in: | corner cage cell space
            cut in: butter margarine fat shortening lard
            dig in: heel heels toe toes claws nails spurs elbow elbows compost manure fertilizer fertiliser
            *edge in: | fear
            do in: back knee knees shoulder ankle someone
            *draw in: crowd crowds audience audiences air smoke breath breaths light heat | pencil pencils ink pen crayon crayons charcoal chalk pastel pastels colour color perspective style margin margins class detail shade notebook sketchbook proportion scale
            drive on: someone
            *drink in: view views scene sights sight atmosphere beauty words scenery landscape air sun sunshine | moderation excess company honour honor memory gulp gulps sip sips
            *drop in: | ocean bucket value price prices temperature sales
            *fade in: | sun light wash distance memory
            feed in: data information figures document documents paper coins text wire cable numbers details parameters
            *fly in: | plane planes aeroplane airplane aircraft jet jets helicopter helicopters balloon glider formation direction directions circles class economy cockpit cabin darkness cloud clouds space weather face opposite v wake
            *fold in: \(ingredients) | prayer paper
            gather in: harvest crop crops tax taxes hay papers
            give in: homework essay essays assignment assignments work notice paper papers form forms project projects key keys badge pass weapons resignation petition claim application report
            go on: evidence information clue clues
            good on: someone
            grow on: someone
            hammer in: nail nails stake stakes post posts peg pegs tack tacks wedge spike spikes pole rivet rivets hook hooks bolt bolts message messages point lesson fact importance idea
            hand on: job business skill skills knowledge tradition traditions title baton information property land copy letter message farm secret secrets recipe recipes torch responsibility estate wisdom problem problems task job tasks
            *hang on: decision result results outcome vote word words answer | door doors hook hooks peg pegs nail nails line tree trees branch branches hanger hangers gate cross string rope chain clothesline handle pole lamp cable
            happen on: someone
            hold in: \(feelings) sneeze yawn cough fart farts pee gas air heat warmth
            hold on: hat lid helmet mask wig cover wheel cap
            *jump on: mistake mistakes error errors comment comments someone remark remarks opportunity opportunities chance chances idea offer word words bandwagon | trampoline trampolines pitch ball call sled skateboard spring springs roof bonnet hood back
            keep in: \(feelings) heat warmth moisture steam dust smell smells noise sound sounds air odour odours
            knock in: nail nails goal goals ball header stake stakes post posts peg pegs winner equaliser rebound penalty putt run runs someone
            knock on: ball
            land in: trouble jail prison court hospital mess debt difficulty difficulties
            lay in: supplies supply stock stocks food provisions fuel wood coal
            *lay on: transport bus buses coach coaches train trains boat boats ferry ferries minibus minibuses | altar grave coffin tracks stomach
            *lean on: family support company government someone | stick cane crutch crutches spade shovel rake broom rail parapet gate door doors window windows windowsill car sword rifle gun tree pole post lamppost bonnet horn lectern podium pillar column mantelpiece
            *log in: | book diary register journal
            leave in: detail details word words scene scenes sentence paragraph key keys plug battery batteries stitches typo typos mistake mistakes joke jokes seeds pips bones stems reference references comma commas passage quote quotes lenses earrings skin skins peel
            leave on: light lights lamp lamps tv television radio heating heater oven stove burner burners hob iron engine gas fan tap taps water music alarm computer screen monitor headlight headlights \(garments) make-up makeup lid lids cover covers film foil bandage bandages plaster plasters dressing label labels skin peel
            light on: idea plan solution name word
            live by: code codes rule rules principle principles motto word words sword faith pen wits creed values philosophy belief beliefs law laws mantra standard standards hunting fishing farming begging stealing teachings teaching calendar clock schedule gospel bible mantras it them
            *loop in: | order random sequence
            move in: circle circles society world troops tanks guns forces furniture equipment machinery belongings things stuff someone
            move on: someone
            nothing in: it that this
            order in: pizza food breakfast lunch dinner supper takeaway takeout sushi curry burgers sandwiches noodles chinese indian thai groceries meal meals
            *pack in: crowd crowds audience audiences job smoking fans tourists it | ice layers newspaper paper straw wrap foil plastic polystyrene tissue rows like
            pass in: test tests paper papers exam exams essay essays homework assignment assignments form forms
            pay in: cheque cheques check checks money wages salary takings earnings sum amount savings deposit
            *pile in: | corner corners
            *play on: fear fears emotion emotions feeling feelings weakness weaknesses sympathy sympathies guilt mind word words anxiety anxieties insecurity insecurities prejudice prejudices ignorance vanity nerves stereotypes someone | swing swings slide slides trampoline repeat loop team teams side drums drum piano guitar violin flute keyboard harp organ trumpet saxophone recorder clarinet cello fiddle whistle pipes instrument instruments console xbox playstation switch app clay tour wing record records album albums track tracks song songs channel hole course courses board tape stereo speakers system set device devices level mode pc mac smartphone tablet tablets phones machine machines
            *pour in: \(ingredients) | stream streams torrents hole region direction droves hundreds thousands motion
            read in: data file files values input record records name names line lines text numbers settings
            *ride on: result results outcome success decision interview future hopes reputation money | horseback wave elephant elephants tractor camel camels carousel wheel wheels crest tide coattails rails
            ring in: year years changes season millennium decade century era day victory birthday anniversary occasion season
            roll on: monday tuesday wednesday thursday friday saturday sunday weekend christmas easter summer spring autumn winter holiday holidays bedtime deodorant paint glue lipstick
            rolling in: it money cash dough wealth riches
            rough in: lettering outline outlines detail details shape shapes figure figures feature features plumbing wiring background
            run in: suspect suspects thief thieves burglar robber car engine
            run on:
            say over:
            screw in: bulb bulbs screw screws lightbulb leg legs hook hooks bolt bolts plug plugs fuse
            seal in: juice juices flavour flavours flavor flavors moisture heat freshness nutrients aroma envelope envelopes container containers coffin box bag bags jar jars packet tin foil plastic tomb vault hydration goodness softness colour color odour odours scent
            see in: year millennium someone
            set in:
            show in: guest guests visitor visitors someone
            sign in: guest guests visitor visitors member members someone
            sit on: application applications report reports news information evidence complaint complaints request requests proposal proposals letter letters results findings story offer email emails documents document file files idea ideas money data fortune committee committees jury juries panel panels council councils commission tribunal inquiry force cash profits gains secret board boards mine goldmine fortune discovery discoveries
            *slap in: | face head wrist wrists cheek
            sleep on: it that this idea problem decision proposal question matter offer plan things issue suggestion advice request
            *slip in: joke jokes remark reference references comment word | puddle blood oil polls rankings ratings charts estimation esteem standings
            slip on: \(garments) headphones headband cover covers lid case sleeve sleeves pillowcase harness collar lead leash
            smash in: door doors window windows windscreen windshield face head skull teeth nose gate lock
            *stand by: decision word promise promises statement story principles offer claim claims belief beliefs it them someone | door doors window windows gate gates car tree trees fire fireplace stove hearth stream grave graveside coffin entrance exit lift bedside pool fountain statue piano machine cradle curtain curtains tent cooker well roadside lakeside poolside
            stand on: ceremony principle principles dignity rights record achievements merit merits
            stay on: hour hours day days night nights week weeks fortnight month months term season year years while
            *stir in: \(ingredients) | me him her us them someone everyone sleep breeze wind direction motion circle circles dream dreams bushes trees leaves heart hearts soul breast memory
            *tie in: ends end | bow bows knot knots bun ponytail plaits bundle bundles
            *trade in: car cars van truck lorry bike bicycle motorbike motorcycle camper caravan boat phone phones computer laptop | goods commodities shares securities currencies
            vote in: party parties government governments law laws legislation measure measures coalition administration reform reforms policy tax rules rule change changes amendment committee someone conservatives democrats republicans socialists liberals tories labour greens
            *wait on: table tables result results decision reply answer news report approval someone | hold line ramp runway tarmac pier
            walk on:
            want in:
            welcome in: year spring season
            *wire in: | parallel series
            zoom in: camera lens image picture map
            work in: joke jokes reference references mention comment exercise \(ingredients) visit visits break breaks holiday nap workout trip
            work over: someone
            write in: name names word words answer answers score scores amount date dates number numbers address addresses total title details gap gaps postcode initials
            """
        var takes: [String: Set<String>] = [:], but: [String: Set<String>] = [:]
        for line in table.split(separator: "\n") {
            let parts = line.split(separator: ":", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
            let open = parts[0].hasPrefix("*"), key = open ? String(parts[0].dropFirst()) : parts[0]
            let sides = parts[1].split(separator: "|", omittingEmptySubsequences: false).map { Set($0.split(separator: " ").map(String.init)) }
            takes[key] = sides[0]
            if open { but[key] = sides.count > 1 ? sides[1] : [] }
        }
        return (takes, but)
    }()
    static var takes: [String: Set<String>] { taking.takes }
    /// Of those, the ones that take what has a determiner only: "trade in your iPhone", "drink in the view" — "trade in cars",
    /// "drink in silence" are trading, drinking —, and the ones that take a thing of the list without one ("build in extra time").
    static let takesTheNamed: Set<String> = ["trade in", "drink in", "fade in"], takesTheNamedOrListed: Set<String> = ["build in", "check in"]
    /// Where one is, sits, stands, waits, and what one puts things in: what a preposition is said of after any verb.
    static let somewhere: Set<String> = Set("""
        chair chairs armchair armchairs sofa sofas couch settee bench benches stool stools seat seats throne saddle lap laps bed beds bunk bunks
        hammock mattress cushion cushions pillow pillows blanket rug mat carpet floor floors ground grass lawn sand snow ice mud dirt soil earth
        rock rocks stone stones log logs table tables desk desks counter bar shelf shelves worktop sideboard mantelpiece windowsill sill ledge
        edge edges brink verge rim top bottom side sides end ends back front rear middle centre center heart corner corners step steps stairs
        staircase stair stairway landing ladder roof roofs rooftop balcony terrace porch veranda deck patio doorstep threshold wall walls fence
        fences railing railings rail rails bridge pier dock docks quay quayside jetty platform stage pitch court track field fields pavement sidewalk kerb
        curb road roads roadside street streets avenue lane lanes motorway highway freeway path trail line
        hill hills hillside mountain mountains mountainside slope slopes cliff cliffs bank banks river lake pond sea ocean water waters wave
        waves shore coast beach beaches island islands border horizon land farm farms ranch campus site premises estate plain plains moon planet
        world universe sky air sun shade shadow shadows dark darkness rain wind cold heat fog mist storm sunshine sunlight moonlight
        bus buses train trains tram plane planes flight boat boats ship ships ferry yacht canoe raft bike bikes bicycle motorbike motorcycle
        scooter horse horses pony donkey camel car cars taxi cab van truck lorry coach tractor sledge sled sleigh skateboard coaster
        rollercoaster swing seesaw trailer wagon cart lift elevator escalator subway underground tube metro ambulance helicopter
        room rooms kitchen bathroom bedroom lounge hall hallway corridor lobby office offices studio attic basement cellar garage shed garden
        gardens yard park parks square plaza house houses home homes flat flats apartment building buildings cottage hut tent hotel hotels
        hostel pub pubs bars cafe café restaurant restaurants shop shops store stores supermarket market markets mall factory warehouse
        school schools classroom college university library museum gallery theatre theater cinema church cathedral temple hospital clinic ward
        surgery prison jail cell station stations airport port harbour harbor barn stable cage zoo gym stadium arena
        city cities town towns village villages country countries region area areas district neighbourhood neighborhood suburb suburbs
        countryside forest woods wood jungle desert valley place places spot spots location position queue row rows
        lot lots box boxes bag bags case cases drawer drawers cupboard cupboards wardrobe closet basket baskets bin bins bowl bowls pan pans saucepan
        skillet pot pots jug jugs cup cups glass glasses mug mugs bottle bottles jar jars tin tins can cans tray trays dish container
        containers crate crates oven fridge freezer refrigerator microwave dishwasher blender mixer processor sink bath bathtub shower toilet
        tank bucket barrel envelope envelopes folder folders file files wallet purse pocket pockets suitcase suitcases trunk boot
        hand hands arm arms finger fingers head face mouth eye eyes ear ears nose neck throat chest foot feet leg legs knee knees heel
        heels toe toes elbow elbows shoulder shoulders stomach skin lip lips hair
        page pages screen website web internet phone telephone computer computers laptop radio television tv
        """.split(whereSeparator: { $0 == " " || $0 == "\n" }).map(String.init))
    /// What "in" is said of besides: how a thing is done, into what it is cut, and at what it is — "beaten in the final", "bought in
    /// bulk", "folded in half". (After "on" they are things: "a lot riding on this game", "waiting on parts".)
    static let someway: Set<String> = Set("""
        hurry rush panic way manner moment turn turns order advance person public private secret general particular full part parts half halves
        thirds quarters two three four five six pieces chunks strips slices cubes cash dollars euros pounds currency bulk kind instalments
        installments newspaper newspapers magazine magazines crowd crowds group groups pair pairs circle circles pile piles heap stack
        final finals semi-final semi-finals quarter-final quarter-finals game games match matches race races round rounds election elections
        referendum competition contest tournament league championship championships playoffs fight battle war poll polls season series sale
        sales auction
        """.split(whereSeparator: { $0 == " " || $0 == "\n" }).map(String.init))
    /// Words of how much, before "of" and the thing itself: "a pair of shoes", "a cup of sugar", "a lot of money".
    static let howMuch: Set<String> = [
        "pair", "pairs", "lot", "lots", "couple", "bunch", "number", "piece", "pieces", "bit", "bits", "cup", "cups", "teaspoon", "teaspoons",
        "tablespoon", "tablespoons", "spoonful", "spoonfuls", "handful", "handfuls", "pinch", "splash", "dash", "drop", "drops", "glass", "glasses",
        "bottle", "bottles", "jar", "jars", "tin", "tins", "packet", "packets", "slice", "slices", "litre", "litres", "liter", "liters", "gram",
        "grams", "kilo", "kilos", "ounce", "ounces", "series", "range", "variety", "load", "loads", "plenty", "amount", "amounts", "kind", "kinds",
        "sort", "sorts", "type", "types", "set", "sets", "half", "rest", "remainder", "team", "group", "groups", "host", "pile", "piles", "heap",
        "heaps", "stack", "wall", "part", "parts", "portion", "portions", "share", "fraction", "percentage", "proportion", "quarter", "third", "chunk",
        "chunks", "batch", "batches",
    ]
    /// Of those, what is a thing itself, that one falls over.
    static let lumps: Set<String> = ["piece", "pieces", "chunk", "chunks", "pile", "piles", "heap", "heaps", "stack"]
    /// Verbs that have a time of the year done to it, with their "in": "bring in the spring", "ring in the new year".
    static let ushering: Set<String> = ["bring", "usher", "see", "ring", "welcome"]
    /// The ways one turns up or down: "turned down the lane" — "The dig turned up a wall" found one.
    static let turnings: Set<String> = ["road", "street", "avenue", "lane", "alley", "path", "track", "trail", "drive", "driveway", "corridor",
                                        "hallway", "passage", "aisle", "tunnel", "hill"]
    /// What a thing is in, or on, without an article: "the check in place", "the phone in question" — "the check in desk" is no such.
    static let withoutArticle: [String: Set<String>] = [
        "in": ["place", "advance", "question", "use", "progress", "hand", "service", "operation", "general", "particular", "person", "private", "public",
               "full", "turn", "bed", "doubt", "return", "exchange", "front", "case", "time", "order", "fact"],
        "on": ["time", "display", "sale", "offer", "hold", "schedule", "top", "board", "duty", "loan", "record", "air", "earth"],
    ]
    /// What is gone over a room or a floor with, to clean it: "went over the floor with a mop".
    static let cleaners: Set<String> = ["mop", "duster", "cloth", "brush", "broom", "vacuum", "hoover", "sponge", "comb", "iron", "rag"]
    /// Verbs and an "off" or an "on" that take a thing, though the dictionaries write them with none: "log off the computer", "back
    /// off its threat to sue".
    /// What a name such as "trade-in" says the kind of, where its first word is a thing of its own that goes with the preposition as
    /// well: "the trade in value of your car", "a drop in centre", "a stand in teacher" — "the trade in ivory", "a drop in prices",
    /// "the work in schools", "a drag on growth" are not that. (`LookupEngine`'s `saysWhatKind`; "someone": whoever does it. Of a
    /// line with none, the two words are never one before a thing. The other names of the dictionaries — "log in", "check in",
    /// "knock on", "sit in" — are one before any one thing.)
    static let kinds: [String: Set<String>] = {
        let shows = "show shows programme programmes program programs", dates = "period periods date dates"
        let table = """
            trade in: value values price prices offer offers deal deals \(shows) allowance credit bonus quote vehicle vehicles car cars phone phones device devices model models event scheme
            drop in: center centre centers centres clinic clinics session sessions class classes visitor visitors shelter shelters daycare replacement
            break in: attempt attempts suspect suspects victim victims burglar burglars
            stand in: someone
            live in: nanny nannies maid maids housekeeper partner partners boyfriend girlfriend carer carers caregiver help helper lover tutor staff servant servants position someone
            drive in: movie movies theater theaters theatre theatres cinema cinemas restaurant restaurants screen
            walk in: closet closets wardrobe wardrobes clinic clinics shower showers customer customers patient patients freezer fridge refrigerator cooler pantry
            phone in: \(shows) poll polls competition competitions
            call in: \(shows) center centre
            plug in: hybrid hybrids device devices module modules charger heater car cars vehicle vehicles adapter adaptor appliance lamp
            tie in: deal deals product products promotion promotions novel book game merchandise event sale sales
            sign in: sheet sheets page screen form process desk
            move in: date day
            lock in: \(dates) agreement
            feed in: tariff tariffs
            burn in: test tests \(dates)
            fade in: effect effects animation transition
            bone in: ham steak steaks chicken breast breasts thighs pork rib ribs chop chops
            set in: sleeve sleeves pocket pockets
            tap in: goal header
            run on: sentence sentences
            spot on: description descriptions impression impressions impersonation analysis assessment assessments advice prediction predictions observation observations comment comments review timing accuracy guess answer answers performance casting diagnosis
            head on: collision collisions crash crashes impact clash clashes confrontation view attack tackle
            hands on: approach experience training learning activity activities role manager management style workshop workshops involvement exhibit exhibits practice skill skills course courses support teaching
            end on: collision view
            side on: collision collisions view impact
            clip on: tie ties earring earrings microphone microphones mic sunglasses lens light lamp bow fan
            bolt on: part parts acquisition acquisitions
            flow on: effect effects
            odds on: favourite favorite favourites favorites
            pin on: badge badges
            roll on: deodorant deodorants ferry ferries
            sign on: bonus bonuses fee fees screen page
            slip on: shoe shoes sneaker sneakers trainer trainers boots loafers
            snap on: lid lids tool tools
            spray on: tan deodorant sunscreen
            stick on: label labels badge badges soles nails moustache
            tie on: label labels
            walk on: part parts role roles appearance appearances player players
            turn around: time times
            change over: \(dates)
            hand over: \(dates) ceremony process
            cross over: episode event vehicle
            roll over: jackpot
            sleep over: party parties
            click through: rate rates
            drive through: restaurant restaurants window lane bank
            drive by: shooting shootings
            stand by: ticket tickets mode time passenger passengers generator flight flights list
            walk up: apartment apartments building window
            drive up: window
            jump off: point
            drop off: point points location locations time times area zone rate
            blow in:|cave in:|cash in:|lay in:|close in:|cut in:|deal in:|hem in:|hold in:|kick in:|lead in:|lick in:|lie in:|look in:|love in:|rub in:|run in:|shut in:
            sleep in:|smoke in:|stay in:|step in:|stick in:|stove in:|strike in:|strip in:|take in:|throw in:|tip in:|turn in:|work in:
            bank on:|button on:|drag on:|fire on:|mark on:|pass on:|pile on:|rat on:|step on:|take on:|tip on:|turn on:|two on:
            go around:|walk around:|work around:|boil over:|cab over:|call over:|mouse over:|pass over:|run over:|switch over:|turn over:|walk over:
            read through:|run through:|strike through:|walk through:|fly by:|face about:|fly about:|right about:|climb down:|run up:|fall off:
            """
        return Dictionary(uniqueKeysWithValues: table.split(whereSeparator: { $0 == "\n" || $0 == "|" }).map { line in
            let parts = line.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            return (parts[0], Set(parts.count > 1 ? parts[1].split(separator: " ").map(String.init) : []))
        })
    }()
    /// Expressions that are all one says with the verb, wherever that is or whatever it is about: "muddling through their 30s",
    /// "monkeying around the table", "dozed off the drink".
    static let wherever: Set<String> = ["muddle through", "slobber over", "monkey around", "doze off"]
    /// Where one hangs about: any place, and none of the body, nor a bed, which have things hang about them.
    static let hungAbout: Set<String> = somewhere.union(["property", "gate", "gates", "entrance", "grounds", "village", "attic", "camp"])
        .subtracting(["face", "head", "neck", "shoulder", "shoulders", "ear", "ears", "foot", "feet", "knee", "knees", "bed", "beds"])
    static let takesAnyway: Set<String> = ["log off", "log on", "sign off", "back off", "shear off", "follow on"]
    /// … and one that takes more than a list can have, by the places it is not said of: "They live on a farm", "on the third
    /// floor" (everything else is what one lives on: a pension, bread, burgers).
    static let saidOfPlaces: [String: Set<String>] = [
        "live on": ["floor", "floors", "storey", "level", "street", "streets", "road", "roads", "avenue", "lane", "square", "terrace", "block",
                    "corner", "side", "edge", "border", "outskirts", "coast", "coasts", "shore", "shores", "seafront", "beach", "island",
                    "islands", "isle", "farm", "farms", "ranch", "estate", "estates", "campus", "base", "boat", "boats", "ship", "houseboat",
                    "barge", "yacht", "canal", "river", "lake", "hill", "hills", "hillside", "mountain", "plain", "plains", "land", "ground",
                    "earth", "planet", "planets", "moon", "mars", "continent", "reservation", "reserve", "site", "premises", "property", "top"],
        "build on": ["site", "sites", "land", "slope", "rock", "hill", "coast", "plot", "island", "ground", "river", "stilts", "sand", "field",
                     "spot", "edge", "belt", "floodplain", "corner"],
        "draw on": ["wall", "walls", "paper", "board", "blackboard", "whiteboard", "page", "face", "sand", "window", "card", "table", "desk", "ground",
                    "pavement", "sidewalk", "skin", "arm", "hand", "screen", "napkin", "envelope", "canvas", "ceiling", "floor", "back"],
        "fall on": ["ice", "floor", "ground", "roof", "roofs", "pavement", "sidewalk", "path", "stairs", "steps", "page", "grass", "snow", "road", "street",
                    "streets", "head", "face", "knees", "back", "bottom", "nose", "arm", "leg", "land", "city", "town", "village", "mountains", "hills",
                    "garden", "field", "fields", "water", "sea", "sand", "stage", "track", "tracks", "table", "bed", "carpet", "mat", "rug", "sofa", "lawn"],
        "fit in": ["back", "boot", "bag", "box", "car", "pocket", "room", "hand", "space", "suitcase", "drawer", "trunk", "van"],
        "hit on": ["head", "nose", "arm", "shoulder", "leg", "back", "chin", "hand", "forehead"],
        "keep on": ["side", "path", "road", "track", "grass", "pavement", "sidewalk"],
        "stick on": ["roof", "ledge", "mountain", "island", "motorway", "highway", "road", "runway", "tarmac", "bridge", "train", "bus", "plane",
                     "boat", "ship", "lift", "elevator", "question", "problem", "exercise", "level", "clue", "chapter", "page"],
        "kick in": ["teeth", "stomach", "head", "face", "ribs", "shin", "shins", "groin", "back"],
        "mix in": ["bowl", "jug", "pan", "cup", "glass", "blender"],
        "put in": ["prison", "jail", "hospital", "place", "position", "charge", "danger", "touch", "bed", "box", "bag", "drawer", "pocket", "oven",
                   "fridge", "freezer", "water", "bin", "basket", "cupboard", "bath"],
        "throw in": ["jail", "prison", "cell", "dungeon", "river", "sea", "water", "lake", "pond", "fire"],
        "tuck in": ["bed", "pocket", "drawer", "bag", "envelope", "corner"],
        "type in": ["capitals", "caps", "bold", "italics"],
        "pull on": ["rope", "ropes", "lever", "handle", "cord", "chain", "string", "strings", "reins", "cigarette", "oars", "leash", "lead"],
        "settle on": ["face", "land", "surface", "coast", "branch", "shoulder", "shoulders", "floor", "ground", "roof", "skin", "lips", "bottom"],
        "trade on": ["market", "markets", "exchange", "floor"],
        "turn in": ["seat", "chair", "bed", "sleep", "grave", "circle", "circles", "loop", "saddle", "doorway", "direction", "air"],
        "turn on": ["heel", "heels", "side", "axis"],
        "live down": ["hall", "hallway", "corridor", "passage", "block", "lane", "alley", "avenue", "coast", "river", "valley", "hill", "track"],
        "look over": ["shoulder", "shoulders", "wall", "fence", "hedge", "edge", "side", "top", "rooftops", "valley", "sea", "bay", "river",
                      "lake", "city", "town", "garden", "park", "square", "water"],
        "talk over": ["noise", "music", "din", "sound", "lunch", "dinner", "breakfast", "supper", "tea", "coffee", "drink", "drinks", "meal",
                      "beer", "wine", "phone", "telephone", "radio", "intercom", "fence"],
    ]
    /// What one goes up or down, or comes to that way: "ran up the stairs", "tears ran down her cheeks" — where a verb of
    /// moving's "up" and "down" say which way along it (no "run up", as a bill is).
    static let waysUpAndDown: Set<String> = [
        "stairs", "stair", "staircase", "stairway", "stairwell", "step", "steps", "flight", "escalator", "ramp", "ladder", "rope", "hill", "hills",
        "hillside", "mountain", "mountains", "mountainside", "slope", "slopes", "cliff", "bank", "valley", "road", "street", "avenue", "lane",
        "alley", "path", "track", "trail", "drive", "driveway", "corridor", "hallway", "hall", "aisle", "tunnel", "passage", "river", "stream",
        "coast", "beach", "tree", "trunk", "pole", "wall", "walls", "chimney", "pipe", "hole", "well", "drain", "tower",
        "face", "cheek", "cheeks", "chin", "nose", "forehead", "neck", "throat", "back", "spine", "chest", "arm", "arms", "leg", "legs",
        "block", "line", "page", "side", "sides",
    ]
    /// Words of which one, in a name of when: "the last few years", "the early hours".
    static let whichPeriod: Set<String> = ["last", "past", "next", "first", "early", "late", "mid", "following", "previous", "preceding", "same", "coming",
                                           "recent", "few", "whole", "final", "later"]
    /// The ends of a name of when: "over the last few years", "in the early hours", "over a two-year period".
    static let periods: Set<String> = [
        "day", "days", "week", "weeks", "month", "months", "year", "years", "decade", "decades", "century", "centuries", "period", "periods",
        "morning", "mornings", "afternoon", "afternoons", "evening", "evenings", "night", "nights", "weekend", "weekends", "summer", "winter",
        "spring", "autumn", "season", "holiday", "holidays", "course", "term",
    ]
    /// What one crosses, going over or across it: "ran across the road", "went over the bridge" (no "run across", as one
    /// does an old friend).
    static let crossed: Set<String> = [
        "road", "street", "bridge", "field", "fields", "room", "floor", "lawn", "grass", "yard", "courtyard", "square", "park", "garden",
        "playground", "pitch", "court", "hall", "stage", "border", "frontier", "river", "sea", "ocean", "channel", "lake", "desert", "plain",
        "plains", "beach", "sand", "ice", "snow", "country", "continent", "city", "town", "hill", "hills", "mountain", "mountains", "wall",
        "fence", "edge", "line", "tracks", "ditch", "roof", "roofs",
    ]
    /// What one goes through, from one side to the other: "walked through the door", "went through the tunnel" (no "go
    /// through", as one does a bad time or a list).
    static let passedThrough: Set<String> = [
        "door", "doors", "doorway", "gate", "gates", "gateway", "entrance", "exit", "window", "windows", "hole", "gap", "wall", "walls", "fence",
        "hedge", "tunnel", "corridor", "corridors", "hall", "hallway", "room", "rooms", "house", "kitchen", "park", "garden", "gardens",
        "street", "streets", "town", "city", "centre", "center", "village", "villages", "forest", "forests", "wood", "woods", "jungle", "trees", "grass", "field",
        "fields", "countryside", "valley", "desert", "mountains", "crowd", "crowds", "snow", "mud", "rain", "fog", "mist", "air", "water",
        "puddle", "puddles", "sand", "undergrowth", "bushes", "arch", "archway", "ice", "roof", "ceiling",
    ]
    /// Verbs of moving, besides those of going somewhere (`goingVerbs`).
    static let movingVerbs: Set<String> = goingVerbs.union([
        "creep", "sneak", "fall", "tumble", "stumble", "stagger", "trudge", "stride", "step", "jump", "skip", "tiptoe", "scramble", "clamber",
        "charge", "gallop", "pour", "trickle", "stream", "flow", "drip", "slip", "skid", "spill", "lead", "turn", "pass", "get",
    ])
    /// What one goes, comes or sits around: "came round the corner", "sat around the table" (no "come round", as one does
    /// after a faint).
    static let turnedAround: Set<String> = ["corner", "corners", "bend", "bends", "curve", "table", "tables", "desk", "fire", "fireplace",
                                            "campfire", "bed", "circle", "track", "lake", "tree", "block"]
    /// Words of where that need no preposition, which a tagger may take for a thing's name: "Turn the lights off upstairs",
    /// "They were banging around upstairs", "What goes on backstage?"
    static let placeAdverbs: Set<String> = ["upstairs", "downstairs", "indoors", "outdoors", "inside", "outside", "here", "there", "everywhere",
                                            "somewhere", "anywhere", "nowhere", "elsewhere", "abroad", "overseas", "backstage", "offstage",
                                            "online", "offline", "downtown", "uptown", "overhead", "underneath", "sideways", "backwards", "backward",
                                            "forwards", "forward"]
    /// Verbs that say how long: "It takes about an hour", "We slept around six hours".
    static let lastingVerbs: Set<String> = ["take", "last", "wait", "spend", "need", "cost", "sleep", "get", "work", "allow", "give"]
    /// What takes a thing right after its "in", as an object — "hand in your essay", "fill in the form", "bring in a law" —
    /// or as what it is about: "believe in God", "result in a fight", "high in fat". After any other word the "in" is the
    /// thing's, whatever expression a dictionary has of the two: "dressed in black" is no dress in (to give a new prisoner
    /// his clothes, in Webster's), "painted in oils" no paint in, "talking in class" no talk in.
    static let takesAfterIn: Set<String> = [
        "abound", "bask", "believe", "confide", "consist", "culminate", "dabble", "deal", "delight", "disbelieve", "engage", "end", "excel", "feature",
        "figure", "gain", "glory", "ground", "indulge", "inhere", "interest", "invest", "involve", "luxuriate", "major", "minor", "nothing", "opt",
        "originate", "partake", "participate", "persist", "rejoice", "reside", "result", "revel", "root", "share", "specialise", "specialize",
        "steep", "succeed", "trust", "vest", "wallow", "high", "low", "rich", "poor",
        "add", "bash", "beat", "blend", "block", "book", "box", "break", "breathe", "brick", "bring", "build", "buy", "cage", "call", "cash", "check",
        "chip", "chuck", "clock", "color", "colour", "concrete", "copy", "count", "cram", "crowd", "cut", "dial", "dig", "do", "dob", "draft", "drag", "draw",
        "drink", "edge", "factor", "feed", "fence", "fetch", "fill", "fit", "fold", "gather", "get", "give", "gulp", "hammer", "hand", "haul", "hem", "hoe",
        "hold", "ink", "invite", "jack", "join", "keep", "key", "kick", "knock", "ladle", "land", "lay", "leave", "let", "lock", "log", "mix", "move", "nip",
        "order", "pack", "pay", "pen", "pencil", "phase", "phone", "pile", "pitch", "plough", "plow", "plug", "plumb", "pour", "pull", "pump", "punch",
        "push", "put", "rake", "read", "reel", "rein", "ring", "rope", "rough", "rub", "run", "scan", "screw", "seal", "see", "send", "set", "shade", "show",
        "shut", "sign", "sketch", "slap", "slip", "slot", "smash", "squeeze", "spoon", "stave", "stir", "stove", "strap", "suck", "swear", "take", "tap", "throw", "toss",
        "trade", "tuck", "turn", "type", "usher", "vote", "wall", "wheel", "whip", "work", "write",
    ]
    /// Two words that say nothing together right before a thing or a time, though a dictionary files an expression under
    /// them: "done by tomorrow", "be set by noon" (do by, "to treat": one does well by someone).
    static let apart: Set<String> = ["do by", "set by"]
    /// Verbs before "over" and a number, "more than" there: "have over ten years' experience", "got over 100 letters".
    static let overAnAmount: Set<String> = ["have", "do", "get", "make", "win", "work", "sleep", "earn", "spend", "lose", "last", "cost", "weigh",
                                            "measure", "live"]
    /// Words of how much before an adjective: "in very hot conditions", "in quite a hurry".
    static let degreeWords: Set<String> = ["very", "quite", "rather", "extremely", "really", "fairly", "highly", "such", "incredibly", "pretty"]
    /// How one travels: "went by train", "came by bus", "go by sea".
    static let transport: Set<String> = [
        "bus", "train", "car", "plane", "aeroplane", "airplane", "boat", "ship", "ferry", "bike", "bicycle", "motorbike", "motorcycle",
        "scooter", "taxi", "cab", "tram", "metro", "subway", "underground", "tube", "coach", "van", "truck", "lorry", "helicopter", "air",
        "sea", "land", "road", "rail", "water", "horse", "foot", "parachute", "post", "mail", "courier",
    ]

    /// What someone comes on, besides what takes them there: "came on a visit", "on the show", "on the wrong day" — "We came on an old church" is
    /// finding one.
    static let comingOn: Set<String> = transport.union(outings).union(whens).union(Set("""
        buses trains boats ships planes flight flights ferries bikes horses motorcycles visit visits trip trips tour tours mission missions holiday holidays vacation
        business errand errands journey voyage pilgrimage expedition cruise excursion safari adventure scholarship visa ticket invitation recommendation condition
        conditions loan course programme program show shows stage radio tv television telly phone telephone line screen air internet website site forum app chat call
        server way behalf own side team market scene board duty shift stream podcast pill period ride rides pitch field court ice mat deck island
        """.split(whereSeparator: \.isWhitespace).map(String.init)))
    /// Money, by its name: "paid in four hundred pounds" is what is paid — "paid in pounds" is how.
    static let currencies: Set<String> = ["pound", "pounds", "dollar", "dollars", "euro", "euros", "franc", "francs", "yen", "yuan", "rupees", "pesos", "roubles", "rubles", "quid", "bucks", "cents", "pence"]
    /// What someone breaks in, and in which something else breaks: "They broke in the door" — "The key broke in the lock".
    static let brokenIn: Set<String> = ["door", "doors", "window", "windows", "gate", "lock", "car", "engine", "clutch", "brake", "brakes", "leather"]
    /// Who falls on a place, and what they fall on: "The enemy fell on the village at dawn" — "Snow fell on the village".
    static let attackers: Set<String> = ["army", "armies", "enemy", "enemies", "soldiers", "troops", "raiders", "rebels", "horsemen", "crusaders", "mongols", "vikings", "invaders",
                                         "attackers", "cavalry", "forces", "bandits", "pirates", "warriors", "knights", "horde", "hordes", "barbarians", "tribesmen", "guerrillas",
                                         "insurgents", "mob", "wolves", "romans", "saxons", "huns", "cossacks"]
    static let attacked: Set<String> = ["village", "villages", "town", "towns", "city", "cities", "camp", "settlement", "settlements", "fort", "castle", "convoy", "column",
                                        "monastery", "farm", "farms", "ship", "ships", "flock", "herd", "sheep", "enemy", "army"]
    /// French verbs of coming into the world, whose "à" says where or when — "né à Paris", "à la maternité", "à cinq
    /// heures", "à côté de Paris" — unless a thing one awakens to follows ("né à la musique": naître à).
    static let birthVerbs: Set<String> = ["naître", "renaître"]
    /// French: what one is born to, awakening to it — an art, a study, a feeling, a belief, life itself: "né à la
    /// musique", "à la vie politique", "à l’amour", "à une nouvelle vie" (naître à). Where and when one is born are
    /// everything else, of which no list could be made (the review of e2174df, H08).
    static let awakenings: Set<String> = ["musique", "poésie", "philosophie", "politique", "peinture", "art", "arts", "littérature", "théâtre",
                                          "danse", "cinéma", "écriture", "lecture", "science", "sciences", "culture", "sculpture", "chant",
                                          "amour", "amitié", "tendresse", "passion", "désir", "sensualité", "sexualité", "foi", "religion",
                                          "spiritualité", "sagesse", "vérité", "beauté", "liberté", "conscience", "espoir", "espérance",
                                          "bonheur", "joie", "vie", "existence", "réalité", "modernité", "démocratie", "indépendance"]
    /// French words that begin what is said of the thing before them — of what, where, with what, when.
    static let frenchLinks: Set<String> = ["de", "du", "des", "en", "dans", "sur", "sous", "par", "pour", "avec", "sans", "chez", "vers",
                                           "près", "entre", "depuis", "pendant", "avant", "après", "où", "qui", "que", "dont"]

    /// Words that begin a phrase of when that needs no preposition before it — "every day", "this morning", "next week",
    /// "all the time" —: after a verb, its thing and its particle, the particle is the verb's (the review of 24f0deb, B06).
    /// Not "the" ("in the morning": the particle is a preposition there, the time its own).
    static let timeOpeners: Set<String> = ["every", "each", "this", "that", "these", "those", "next", "last", "all", "one", "some", "most"]
    /// Words that begin a clause of when, if or why: "when we can", "whenever he can", "if we must", "because it is late"
    /// (B06). What a sentence goes on with there is no thing's name.
    static let clauseOpeners: Set<String> = ["when", "whenever", "while", "whilst", "if", "unless", "because", "since", "until", "till",
                                             "although", "though", "whereas", "where", "wherever", "so", "as", "before", "after", "once"]
    /// What one calls those one speaks to, and the words an order or an outburst begins with: "Come on dude", "please come in everyone".
    static let spokenTo: Set<String> = ["everyone", "everybody", "guys", "folks", "dude", "dudes", "mate", "mates", "buddy", "pal", "bro", "sis", "babe",
                                        "baby", "honey", "darling", "sweetheart", "sweetie", "dear", "love", "loser", "losers", "champ", "lad", "lads", "gang", "team",
                                        "class", "people", "madam"]
    /// The verbs and particles said to someone by themselves, whatever comes next: "Come on mum hurry up".
    static let saidAlone: Set<String> = ["come on", "hold on", "hang on", "go on", "carry on", "come in", "get in", "sign in", "log in", "log on", "dig in", "sod off", "shove off",
                                         "push off", "piss off", "bugger off", "fuck off", "back off", "clear off", "buzz off"]
    /// What happens, "going on": "What's going on Friday?", "There's a lot going on that day".
    static let happening: Set<String> = ["what", "what's", "whats", "whatever", "something", "nothing", "anything", "everything", "lot", "lots", "much", "plenty", "else", "stuff"]
    /// What comes on, or goes on, by itself: "The heating came on Sunday morning", "The film comes on Saturday night".
    static let comesOn: Set<String> = ["light", "lights", "lamp", "lamps", "heating", "heat", "heater", "boiler", "power", "electricity", "tv", "television", "radio", "music", "alarm", "sirens",
                                       "show", "shows", "programme", "programmes", "program", "film", "movie", "episode", "series", "headache", "headaches", "migraine", "pain",
                                       "pains", "fever", "cramps", "symptoms", "labour", "labor", "contractions"]
    static let distances: Set<String> = ["metre", "metres", "meter", "meters", "kilometre", "kilometres", "kilometer", "kilometers", "km", "mile", "miles", "yard", "yards", "inch", "inches",
                                         "league", "leagues"]
    /// The word says which one in a row, or which day of the month: "the third", "the 5th".
    static func isOrdinal(_ w: String) -> Bool {
        (w.first?.isNumber == true && ["st", "nd", "rd", "th"].contains(String(w.suffix(2))))
            || ["first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth", "ninth", "tenth", "twentieth", "thirtieth", "last"].contains(w)
    }
    /// How far one goes on: "walked on a few steps", "read on a few pages", "went on a little way".
    static let steps: Set<String> = ["step", "steps", "pace", "paces", "way", "distance", "block", "blocks", "lap", "laps", "page", "pages", "chapter", "chapters", "line", "lines", "stop", "stops"]
    /// Parts of the week that come back: "most mornings", "every weekend", "each day".
    static let partsOfDays: Set<String> = ["day", "days", "night", "nights", "morning", "mornings", "afternoon", "afternoons", "evening", "evenings", "weekend", "weekends", "weekday", "weekdays"]
    static let leadsIn: Set<String> = ["please", "just", "oh", "ok", "okay", "well", "now", "so", "hey", "yes", "yeah", "no"]
    /// Words of when, or how far, that "on" makes an expression of its own with: "later on", "early on", "further on".
    static let saidOfWhen: Set<String> = ["later", "early", "earlier", "further", "farther"]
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
    /// - Parameter personsName: in English, whether the sentence names a person with the token at an index.
    public static func candidates(text: String, tokens: [TextSpan], center k: Int, reach: Int = 4, maxLength: Int = 5,
                                  auxiliary: (Int) -> Bool = { _ in false }, lemmas: (Int) -> [String],
                                  lexicalClass: ((Int) -> NLTag?)? = nil, personsName: (Int) -> Bool = { _ in false }) -> [Candidate] {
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
        var following: ClosedRange<Int>?
        func add(_ s: String, strong: Bool, length: Int, degree: Bool = false) {
            let key = Fold.key(s)
            guard !key.isEmpty, seen.insert(s.lowercased()).inserted else { return }
            out.append(Candidate(text: s, strong: strong, length: length, span: span, degree: degree, thing: following))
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
                // (Nor of another word made from it: "born on a Monday" is no bear on, "ran smoothly over the snow" no smooth over.)
                if w == "born" || (w.hasSuffix("ly") && !l.lowercased().hasSuffix("ly")) { return false }
                guard isDegree(w, of: l.lowercased()) else {
                    // (A word that only ends like one is no other's: "forest" is not for's, "corner" not corn's, "number" not numb's.)
                    return !(["er", "est"].contains(where: w.hasSuffix) && l.count < w.count - 1 && w.hasPrefix(l.lowercased()))
                }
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

        /// The base forms a word may stand for where a thing comes right after it: "Lay him down" is lay down, whose own past "lay" is of lie, which
        /// nothing is done to.
        func withAnObject(_ word: String, _ bases: [String]) -> [String] { bare(word).lowercased() == "lay" ? [] : bases }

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
                if timeWords.contains(w) || ["season", "semester", "term", "quarter", "decade", "century"].contains(w) { return true }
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
                    // ("moved in the day before", "set in the moment we left": a time the clause after it says, too.)
                    if ["before", "after"].contains(next), !w.hasSuffix("s") { return true }
                    if ["moment", "minute", "second", "instant", "day", "week", "month", "year", "night", "morning"].contains(w),
                       ["i", "you", "he", "she", "it", "we", "they"].contains(next) { return true }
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
            // ("Dinner comes in minutes", "built in weeks": how soon — "came in seconds before midnight" is not.)
            if spans.contains(w), bare(tokens[j].text).lowercased() == "in", !saysWhen(after: j) { return false }
            if timeWords.contains(w) || w == "please" || clauseOpeners.contains(w) { return true }
            if placeAdverbs.contains(w) || (w == "next" && n + 1 < tokens.count && bare(tokens[n + 1].text).lowercased() == "door") { return true }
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
            // ("Just drop in any time.")
            if w == "any", timeUnits.contains(word(n + 1) ?? "") || ["day", "afternoon", "week", "month"].contains(word(n + 1) ?? "") { return true }
            if ["right", "just", "shortly", "soon", "straight", "immediately", "directly", "long", "much"].contains(w),
               ["after", "before", "afterwards", "afterward", "later", "earlier", "away", "then"].contains(word(n + 1) ?? "") { return true }
            if let by = word(n + 1), ["by", "after"].contains(by), word(n + 2) == w { return true }
            // ("Dozed off moments before the crash", "set off minutes later".)
            if timeUnits.contains(w), w.hasSuffix("s"), ["before", "after", "later", "earlier", "ago"].contains(word(n + 1) ?? "") { return true }
            // ("The rain set in the moment we left", "The alarm went off the second I touched it": as soon as.)
            if w == "the", ["moment", "minute", "second", "instant"].contains(word(n + 1) ?? ""),
               ["i", "you", "he", "she", "it", "we", "they"].contains(word(n + 2) ?? "") { return true }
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
            if let after, ["ago", "later", "earlier", "before", "afterwards", "beforehand", "running", "late", "early", "after"].contains(after) { return true }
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

        /// The clause of the word at `i` is one of when, if or why: "When winter sets in …", "Once you settle in …" — or of the time something
        /// was, with what goes on at `end` no place: "Every time he came over the dog barked", "The night we moved in the heating failed" ("The
        /// day she stayed in the hospital was long" tells of the day).
        func inOpenedClause(_ i: Int, before end: Int) -> Bool {
            func word(_ t: Int) -> String { bare(tokens[t].text).lowercased() }
            var t = i - 1
            while t >= 0, t >= i - 10, gap(after: t) != nil {
                // ("With the clouds moving in rain is likely", "Without diving in her notes make no sense".)
                if clauseOpeners.contains(word(t)) || ["with", "without", "by"].contains(word(t)) { return true }
                // ("Now that he has moved in the house feels alive".)
                if word(t) == "that", t > 0, gap(after: t - 1) != nil, word(t - 1) == "now" { return true }
                if EnglishForms.subjects.contains(word(t)), t > 1, gap(after: t - 1) != nil, timeUnits.contains(word(t - 1)) {
                    return ["moment", "minute", "second"].contains(word(t - 1)) || ["every", "each"].contains(word(t - 2)) || !somewhere.contains(word(end))
                }
                t -= 1
            }
            return false
        }
        /// A word of when before a thing's name, which it is part of: "took on Saturday staff" — not "on Saturday night", nor "on
        /// Saturday people came", where the clause goes on after it.
        func saysWhichThing(_ n: Int) -> Bool {
            guard let lexicalClass, n + 1 < tokens.count, gap(after: n) == " ", lexicalClass(n + 1) == .noun else { return false }
            let next = bare(tokens[n + 1].text).lowercased()
            if whens.contains(next) || timeUnits.contains(next) || timeWords.contains(next) { return false }
            guard n + 2 < tokens.count, gap(after: n + 1) != nil else { return true }
            return !namesSomeone(next) && ![.verb, .noun, .pronoun].contains(lexicalClass(n + 2) ?? .otherWord)
        }
        /// The particle at `j` is the verb's, whatever comes right after it, which takes no such preposition: when ("came in late last night", "stays in most
        /// evenings", "comes in Mondays"), how much longer or farther ("went on another hour", "walked on a few steps"), how or which way ("things
        /// went on this way", "came in the back way"), in which place in a race ("came in a close second"), or whoever is spoken to and what is
        /// said next ("Come on mum hurry up", "hold on phone's ringing"). (An independent reading of 13,000 sentences: each was a thing the
        /// particle is said of.)
        func isTheVerbs(_ j: Int, from i: Int) -> Bool {
            guard let lexicalClass else { return false }
            let n = j + 1, particle = bare(tokens[j].text).lowercased(), verbs = Set([bare(tokens[i].text).lowercased()] + lemmas(i).prefix(2).map { $0.lowercased() })
            func word(_ t: Int) -> String { t >= n && t < tokens.count && gap(after: t - 1) != nil ? bare(tokens[t].text).lowercased() : "" }
            func before(_ t: Int) -> String { t >= 0 && gap(after: t) != nil ? bare(tokens[t].text).lowercased() : "" }
            func isNoun(_ t: Int) -> Bool { !word(t).isEmpty && [.noun, .personalName, .placeName, .organizationName].contains(lexicalClass(t)) }
            let first = word(n), next = word(n + 1), staying = !verbs.isDisjoint(with: ["go", "come", "carry", "log", "stay", "hold", "hang"])
            func isDay(_ w: String) -> Bool { weekdays.contains(w) || weekdays.contains(String(w.dropLast())) }
            /// The words from `t` name a thing, and what comes before says how much of it or which: "a day trip", "a ten mile hike", "a mile long
            /// beach", "last Easter Mass" — "another hour Monday".
            func isOfAThing(_ t: Int) -> Bool {
                let t = word(t) == "long" ? t + 1 : t
                return isNoun(t) && (!whens.contains(word(t)) || occasions.contains(word(t))) && !["east", "west", "north", "south", "home"].contains(word(t))
            }

            // ("That's check in luggage", "He's stand in goalkeeper": what kind of thing it is — "It's run on batteries", done to it.)
            if ["it's", "that's", "he's", "she's"].contains(before(i - 1).replacingOccurrences(of: "’", with: "'")), isNoun(n),
               lexicalClass(i) == .noun, lemmas(i).prefix(1).allSatisfy({ $0.lowercased() == bare(tokens[i].text).lowercased() }) { return true }
            // When. ("In late May", "in early 2019", "in early Monday trading", "on most days", "on Christmas Day" are the preposition's.)
            if ["late", "early", "later", "earlier"].contains(first) {
                if ["yesterday", "today", "tomorrow", "tonight"].contains(next) || timeOpeners.contains(next) { return true }
                if isDay(next) { return !(isNoun(n + 2) && !whens.contains(word(n + 2))) }
            }
            // ("Came on every day of the fair": what comes on by itself, below, "came on most evenings".)
            if ["most", "every", "each"].contains(first), partsOfDays.contains(next) || isDay(next) {
                if particle != "on" || (staying && !verbs.contains("come")) { return true }
                if !verbs.contains("come") { return false }
            }
            if isDay(first), particle == "in" { return true }
            if particle == "in", ["christmas", "easter", "boxing", "thanksgiving"].contains(first), ["day", "eve", "morning", "night", "sunday", "monday", "weekend"].contains(next) { return true }
            // ("Came in last April", "moved in next Christmas", "this May": no preposition goes before these.)
            if ["last", "next"].contains(first) || (first == "this" && particle == "in"), whens.contains(next) || next == "may", !timeUnits.contains(next), !isOfAThing(n + 2) { return true }
            if ["anytime", "sometime", "someday"].contains(first) { return true }
            // ("The minute the rain started", "moved in the day she was born": as soon as, when — "on the day she was born", "in the summer I turned
            // ten" have their preposition, but for moving, which one does in.)
            if first == "the", ["minute", "second", "moment", "instant"].contains(next)
                || (particle == "in" && (partsOfDays.contains(next) || isDay(next) || (verbs.contains("move") && whens.contains(next)))) {
                let whose = word(n + 2)
                // ("In the second row filled with children" is a row.)
                if determiners.contains(whose) || EnglishForms.subjects.contains(whose) || (isNoun(n + 2) && lexicalClass(n + 3) == .verb && (next != "second" || tokens[n + 2].text.first?.isUppercase == true)),
                   !word(n + 3).isEmpty { return true }
            }
            if particle == "on" {
                // How much longer or farther. ("Met on another day", "a house on a few acres of land".)
                let counted = ["a", "an", "another", "some"].contains(first) || quantifiers.contains(first) || numberWords.contains(first) || first.first?.isNumber == true
                if counted {
                    var t = n + 1
                    while t < n + 4, ["little", "few", "couple", "of", "more", "short", "good", "long", "half", "full", "whole", "hundred", "thousand"].contains(word(t)) || quantifiers.contains(word(t))
                        || numberWords.contains(word(t)) || word(t).first?.isNumber == true { t += 1 }
                    let unit = word(t), going = !verbs.isDisjoint(with: movingVerbs.subtracting(["slip", "fall", "stumble", "tumble", "skid", "turn", "get", "pass"]))
                    let farther = going || !verbs.isDisjoint(with: ["push", "press", "soldier", "struggle", "battle", "slog", "plod", "read", "skip", "flick", "leaf", "scroll"])
                    // ("Drove on another day", "walked on two feet", "stepped on a line" are when and where: "another hour", "a few feet", "a few lines" farther.)
                    let one = ["a", "an", "one"].contains(first) && next != "more" && !unit.hasSuffix("s")
                    let far = distances.contains(unit) || (["foot", "feet"].contains(unit) && !["a", "one", "two", "both"].contains(first) || unit == "feet" && next == "few")
                        || (steps.contains(unit) && (!one || ["way", "distance"].contains(unit)))
                    let long = timeUnits.contains(unit) && unit != "time" && (!going || unit.hasSuffix("s") || ["hour", "minute"].contains(unit) || staying) && !verbs.contains("come")
                    // ("A two mile walk": after more than one, a mile is how long something is.)
                    let several = (n..<t).contains { (numberWords.contains(word($0)) && !["one", "hundred", "thousand"].contains(word($0))) || (word($0).first?.isNumber == true && word($0) != "1") }
                    let whole = word(t + 1) != "of" && !isOfAThing(t + 1) && !(several && !unit.hasSuffix("s") && !["feet", "km"].contains(unit))
                    if whole, (long && (staying || farther)) || (farther && far) { return true }
                    // (So long again, whatever goes on: "dragged on another two hours", "played on another ten minutes" — "played on another day", when;
                    // "waited on another hour", "slept on another hour" are no "wait on" or "sleep on".)
                    if first == "another", whole, spans.contains(unit) || spans.contains(unit + "s") && !["day", "century"].contains(unit),
                       verbs.isDisjoint(with: ["wait", "sleep", "come"]) { return true }
                }
                // ("Things went on this way for years", "went on the same way as before", "went on this same way".)
                if (["this", "that"].contains(first) && next == "way") || (next == "same" && word(n + 2) == "way") { return true }
                // What happens on that day: "What's going on Friday?", "There's a lot going on that day" — "We're going on Friday".
                let when = isDay(first) || (timeOpeners.contains(first) && whens.contains(next))
                if when {
                    var b = i - 1
                    while b > i - 5, !before(b).isEmpty, EnglishForms.auxiliaries.union(EnglishForms.beForms).union(EnglishForms.haveForms).contains(before(b)) || lexicalClass(b) == .adverb { b -= 1 }
                    let who = before(b)
                    if verbs.contains("go"), (b..<i).contains(where: { happening.contains(before($0)) }) { return true }
                    // ("The heating came on Sunday", "The show comes on Thursday nights" — "The parcel came on Monday".)
                    if verbs.contains("come") || verbs.contains("go"), comesOn.contains(who) || (who == "it" && ["does", "did", "will"].contains(before(b - 1)) && before(b - 2) == "time") { return true }
                    // ("Turned on Monday Night Football" — "The tide turned on Friday".)
                    if !verbs.isDisjoint(with: ["log", "carry"]) || (!verbs.isDisjoint(with: ["turn", "switch"]) && !next.isEmpty && tokens[n + 1].text.first?.isUppercase == true) { return true }
                }
                // The day chosen, or relied on: "decided on Saturday for the wedding", "count on Friday being quiet" — "decided on Monday to leave".
                // ("Presented the budget plan on Friday", "the blood count on Monday" have none — "The organisers plan on Friday".)
                let named = lexicalClass(i) == .noun && ["plan", "plans", "count", "counts", "bank", "banks"].contains(before(i))
                    && [.noun, .adjective, .determiner].contains(lexicalClass(i - 1) ?? .other) && (!before(i - 1).hasSuffix("s") || (0..<i).contains { lexicalClass($0) == .verb })
                if isDay(first), !named, !verbs.isDisjoint(with: ["decide", "settle", "plan", "count", "bank"]) {
                    let then = word(whens.contains(next) ? n + 2 : n + 1)
                    return !["to", "that", "against", "whether", "what", "how", "who", "which", "in", "by"].contains(then) || verbs.contains("count") || verbs.contains("bank")
                }
            }
            if particle == "in" {
                if first == "the", ["back", "front", "side"].contains(next), word(n + 2) == "way" { return true }
                // "Came in second overall", "a distant third" — "in second place", "in a split second".
                if !verbs.isDisjoint(with: ["come", "finish", "get"]) {
                    let places: Set<String> = ["first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth", "ninth", "tenth", "last"]
                    func ends(_ t: Int) -> Bool { places.contains(word(t)) && (!isNoun(t + 1) || ["overall", "lol", "haha", "again", "today", "yesterday", "tonight"].contains(word(t + 1))) }
                    if ends(n) || (["a", "an"].contains(first) && lexicalClass(n + 1) != .noun && !places.contains(next) && ends(n + 2)) { return true }
                }
            }
            // Said to someone, or what one is told to do next, with no comma: "Come on Tom we're late", "come on help me out", "hold on phone's ringing",
            // "come on one more game" — "Come on the bus with us", "Go on holiday", "Come on Friday I'm free".
            guard i == 0 || gap(after: i - 1) == nil || leadsIn.contains(before(i - 1)),
                  verbs.contains(where: { saidAlone.contains($0 + " " + particle) }), !determiners.contains(first), !first.isEmpty else { return false }
            if first == "one", next == "more" { return true }
            if !verbs.isDisjoint(with: ["come", "go"]), whens.contains(first), ProperNames.isOne(first, language: "en") { return false }
            func opens(_ t: Int) -> Bool {
                let w = word(t)
                // ("Kids dinner's ready", "love it's time to go" — "Come on New Year's Day".)
                let whose = w.hasSuffix("'s") && isNoun(t + 1) && !EnglishForms.isDoing(word(t + 1)) && !EnglishForms.subjects.contains(String(w.dropLast(2)))
                    && !["that's", "there's", "here's", "what's", "who's", "let's", "everyone's", "someone's"].contains(w)
                return ["so", "or"].contains(w) ? opens(t + 1) : EnglishForms.subjects.contains(w) || (w.contains("'") && !whose) || ["please", "let", "lets", "lemme", "gimme", "dont", "im", "its"].contains(w)
                    || (lexicalClass(t) == .verb && !w.hasSuffix("ing"))
            }
            // ("Dinner's ready", "someone's at the door" — "Tom's birthday".)
            if first.contains("'") { return !next.isEmpty && (!isNoun(n + 1) || EnglishForms.isDoing(next)) }
            if next.isEmpty { return isSaidTo(n) }
            // (An order: "text me back", "work it out", "phone her", "talk to me", "cheer up", "lemme check" — "Come on holiday to Rome", "on board her
            // boat", "Go on walks up the hill".)
            let whom: Set<String> = ["me", "him", "it", "us", "them", "yourself", "yourselves"]
            func isWhom(_ t: Int) -> Bool { whom.contains(word(t)) || (word(t) == "her" && word(t + 1).isEmpty) }
            if ["lemme", "gimme"].contains(first) || isWhom(n + 1) || (next == "to" && isWhom(n + 2)) || (next == "up" && word(n + 2).isEmpty) { return true }
            // ("Come on Tom run" — "Go on London Bridge", a longer name.)
            return opens(n + 1)
                || (isSaidTo(n) && !next.hasSuffix("s") && tokens[n + 1].text.first?.isLowercase == true && EnglishForms.isVerbToo(next))
        }
        /// A word one calls someone by, or a name, in small letters too: "come on mum", "sod off tom", "come on england" — not "Come in person".
        func isSaidTo(_ n: Int) -> Bool {
            let w = bare(tokens[n].text).lowercased()
            return w != "person" && (namesSomeone(w) || spokenTo.contains(w) || ProperNames.isOne(w, language: "en"))
        }
        /// The words right after the particle at `j` that name a thing, whole, up to its noun: "the car", "my left hand", "small
        /// towns", "London", "it". nil where they name none: the clause ends or goes on otherwise (`ends`); a clause of its
        /// own begins ("When winter sets in the birds leave", "It came out that he lied"); they say how much ("went out a
        /// lot", "grew up a bit", "hang on a minute"), or what someone was then ("came in drunk").
        func named(after j: Int, from i: Int) -> ClosedRange<Int>? {
            guard let lexicalClass, j + 1 < tokens.count, gap(after: j) == " " else { return nil }
            let n = j + 1, particle = bare(tokens[j].text).lowercased()
            func word(_ t: Int) -> String { t < tokens.count ? bare(tokens[t].text).lowercased() : "" }
            func goesOn(_ t: Int) -> Bool { t + 1 < tokens.count && gap(after: t) != nil }
            if isTheVerbs(j, from: i) { return nil }
            // The day it was, "on that day", "on the same day", "on the night of the fire" — not "on the next day", when something
            // may go on —, and a time the preposition takes with nothing between: "moved in June", "moved on Monday".
            if particle == "on" {
                let days: Set<String> = ["day", "days", "date", "dates", "occasion", "occasions", "weekend", "weekends", "anniversary", "birthday"]
                let hours: Set<String> = ["night", "morning", "evening", "afternoon", "eve"]
                if ["that", "which", "each", "every", "such"].contains(word(n)), goesOn(n), days.contains(word(n + 1)) { return n...(n + 1) }
                if word(n) == "the", goesOn(n) {
                    if days.contains(word(n + 1)) || hours.contains(word(n + 1)), goesOn(n + 1), word(n + 2) == "of" { return n...(n + 1) }
                    if ["same", "first", "second", "third", "last", "final", "very", "opening"].contains(word(n + 1)), goesOn(n + 1),
                       days.contains(word(n + 2)) || hours.contains(word(n + 2)) { return n...(n + 2) }
                }
            }
            // (Not the time that says which things: "took on Saturday staff".)
            if takesTime(particle, word(n)), !saysWhichThing(n) { return n...n }
            // (How: "came in one by one", "two by two" — "went over the budget line by line" ends before it.)
            func byItself(_ t: Int) -> Bool { goesOn(t) && word(t + 1) == "by" && word(t + 2) == word(t) }
            if byItself(n) { return nil }
            // Into how many: "cut in two", "broke in half", "smashed in pieces". ("came in two minutes late" says when.)
            if particle == "in", ["two", "three", "four", "half", "halves", "quarters", "pieces", "bits"].contains(word(n)),
               !goesOn(n) || (lexicalClass(n + 1) != .noun && !timeUnits.contains(word(n + 1)) && lexicalClass(n + 1) != .number) { return n...n }
            // How, where the word is an adjective: "in public", "in full".
            if particle == "in", ["public", "private", "secret", "general", "particular", "full", "vain", "short", "common", "advance", "bulk",
                                  "person"].contains(word(n)),
               !goesOn(n) || ![.noun, .adjective].contains(lexicalClass(n + 1) ?? .otherWord) { return n...n }
            guard !ends(after: j) || (degreeWords.contains(word(n)) && goesOn(n) && lexicalClass(n + 1) == .adjective) else { return nil }
            func isName(_ t: Int) -> Bool {
                guard t < tokens.count else { return false }
                let k = lexicalClass(t)
                if [.noun, .personalName, .placeName, .organizationName].contains(k) { return true }
                let w = word(t)
                return k == .otherWord && w.count > 2 && w.allSatisfy(\.isLetter) && !isFunctionWord(w)
            }
            func isVerb(_ t: Int) -> Bool {
                t < tokens.count && (lexicalClass(t) == .verb || EnglishForms.beForms.contains(word(t)) || EnglishForms.haveForms.contains(word(t))
                    || EnglishForms.auxiliaries.contains(word(t)))
            }
            // (When: "trailed off mid-sentence", "moved on post-divorce", "scraping by post-apocalypse" — "in post-production", "on mid-century
            // furniture" are the preposition's.)
            if particle != "in", let prefix = ["mid", "post", "pre"].first(where: { word(n) == $0 || word(n).hasPrefix($0 + "-") }) {
                let whole = word(n) == prefix && n + 1 < tokens.count && gap(after: n) == "-" ? n + 1 : n
                if whole > n || word(n) != prefix, !(goesOn(whole) && (isName(whole + 1) || lexicalClass(whole + 1) == .adjective)) { return nil }
            }
            /// What the thing does is said right after it: "the birds leave", "the company soon moved".
            func does(_ end: Int) -> Bool {
                goesOn(end) && (isVerb(end + 1) || (lexicalClass(end + 1) == .adverb && goesOn(end + 1) && isVerb(end + 2))) && !word(end + 1).hasSuffix("ing")
            }
            /// … or after what is said of it: "the size of the bill doubled", "scenes and vivid memories are replaced" — not where the clause
            /// has another to do it: "(Later on) the train to London she read", "the morning of 5 May the army attacked".
            func doesLater(_ end: Int) -> Bool {
                if does(end) { return true }
                var t = end + 1
                while t < tokens.count, t <= end + 8, gap(after: t - 1) != nil {
                    let w = word(t), linked = lexicalClass(t - 1) == .preposition || ["and", "or", "of"].contains(word(t - 1))
                    if EnglishForms.subjects.contains(w) || clauseOpeners.contains(w) || ["that", "which", "who", "whom", "whose"].contains(w)
                        || (!linked && (determiners.contains(w) || persons.contains(w) || personsName(t))) { return false }
                    // (Not what the first does besides: "when she came around a corner and surprised us".)
                    if !["and", "or"].contains(w), does(t) { return true }
                    t += 1
                }
                return false
            }
            /// After a word of when, the clause it begins: "Later on the company moved to London", "but early on the promoters said no" — not
            /// "three years later on a ship bound for Boston", "on terms agreed by both sides", nor "harvesting too early on immature beds
            /// affects the grain".
            func doesWhatFollows(_ end: Int) -> Bool {
                guard particle == "on", saidOfWhen.contains(word(i)) else { return false }
                let before = i > 0 && gap(after: i - 1) != nil ? word(i - 1) : ""
                if before == "too" || timeUnits.contains(before) || spans.contains(before) { return false }
                if does(end), EnglishForms.isPast(word(end + 1)) || !EnglishForms.isPastParticiple(word(end + 1)), !(goesOn(end + 1) && word(end + 2) == "by") { return true }
                return (before.isEmpty || ["and", "but", "or", "so", "that", "then"].contains(before)) && doesLater(end)
            }
            let first = word(n)
            // ("Runners who are hanging in can rest", "The day winter set in was cold".)
            if tokens[n].text == first, EnglishForms.auxiliaries.contains(first) || EnglishForms.beForms.contains(first) || EnglishForms.haveForms.contains(first) { return nil }
            if ["it", "you"].contains(first), goesOn(n), isVerb(n + 1) || lexicalClass(n + 1) == .adverb && goesOn(n + 1) && isVerb(n + 2) { return nil }
            // (Said to someone: "Come in John!", "Hang on everyone", "Come on dude", "please come in Mr Smith", "Come on England!".)
            if i == 0 || gap(after: i - 1) == nil || leadsIn.contains(word(i - 1)), !goesOn(n) || (LookupEngine.titles.contains(first) && !goesOn(n + 1)),
               personsName(n) || namesSomeone(first) || spokenTo.contains(first) || LookupEngine.titles.contains(first)
                || (particle == "on" && ["come", "go", "hang", "hold", "carry"].contains(word(i)) && tokens[n].text.first?.isUppercase == true) { return nil }
            if persons.contains(first) { return doesWhatFollows(n) ? nil : n...n }
            // (Words that say why, or whatever happens: "went on thanks to the volunteers", "sets in no matter how hard one tries".)
            if goesOn(n), ["thanks to", "courtesy of", "no matter"].contains(first + " " + word(n + 1)) { return nil }
            // (What was done, early on: "The jokes early on reminded us of him".)
            if saidOfWhen.contains(word(i)), isVerb(n) { return nil }
            if first == "her", !(goesOn(n) && (isName(n + 1) || lexicalClass(n + 1) == .adjective)) { return n...n }
            if first == "that", !(goesOn(n) && (isName(n + 1) || (lexicalClass(n + 1) == .adjective && goesOn(n + 1) && isName(n + 2)))) { return nil }
            if ["this", "these", "those"].contains(first), !(goesOn(n) && (isName(n + 1) || [.adjective, .number, .determiner].contains(lexicalClass(n + 1) ?? .otherWord))) { return n...n }
            // (How much: "a bit", "a lot", "a little" — not "a little town", "a lot of people".)
            if ["a", "an", "quite", "just"].contains(first), goesOn(n) {
                let next = first == "a" || first == "an" ? n + 1 : n + 2
                if ["bit", "little", "lot", "while", "few", "deal"].contains(word(next)), !(goesOn(next) && (word(next + 1) == "of" || isName(next + 1) || lexicalClass(next + 1) == .adjective)) { return nil }
            }
            // (How it does: "coming on fine", "get along all right".)
            if ["fine", "great", "good", "strong", "alright", "ok", "okay", "right"].contains(word(first == "all" ? n + 1 : n)),
               !(goesOn(first == "all" ? n + 1 : n) && isName(first == "all" ? n + 2 : n + 1)) { return nil }
            var t = n, last: Int?
            while t < tokens.count, t < n + 7 {
                let w = word(t), k = lexicalClass(t)
                if t > n, byItself(t) { break }
                // (What the two words before it did: "The sit in lasted a week", "The drive in closed last year".)
                if last == nil, t > n, EnglishForms.isPastParticiple(word(t - 1)),
                   determiners.contains(w) || (["last", "next", "every", "each"].contains(w) && goesOn(t) && whens.contains(word(t + 1))) { return nil }
                // ("Waiting on some blood tests Thursday": when.)
                if last != nil, weekdays.contains(w), !goesOn(t) || !isName(t + 1) { break }
                // ("Went on talking", "kept on smiling" — "works in advertising".)
                if isName(t), !(t == n && particle != "in" && w.count > 5 && w.hasSuffix("ing")) { last = t }
                else if last != nil { break }
                else if tokens[t].text.first?.isNumber == true { last = t }
                else if !(determiners.contains(w) || quantifiers.contains(w) || [.determiner, .adjective, .number].contains(k)
                            || (k == .verb && (EnglishForms.isPastParticiple(w) || (t > n && w.hasSuffix("ing")))) || (t > n && k == .adverb && w != "right")
                            // ("in very hot conditions", "in remote or hybrid environments")
                            || (t == n && degreeWords.contains(w) && goesOn(t) && [.adjective, .determiner].contains(lexicalClass(t + 1) ?? .otherWord))
                            || (t > n && ["and", "or"].contains(w) && (lexicalClass(t - 1) == .adjective || EnglishForms.isPastParticiple(word(t - 1))) && goesOn(t) && lexicalClass(t + 1) == .adjective)) { break }
                guard goesOn(t) else { break }
                t += 1
            }
            guard var end = last ?? (determiners.contains(first) && goesOn(n) ? n + 1 : nil) else { return nil }
            // ("Got in very late last night": when.)
            if degreeWords.contains(first), timeUnits.contains(word(end)) || timeWords.contains(word(end)) { return nil }
            // (Whose it is: "the elephant's back", "my sister's couch".)
            while end + 1 < tokens.count, tokens[end].text.hasSuffix("'s") || tokens[end].text.hasSuffix("’s"), goesOn(end) {
                end += 1
                while !isName(end), goesOn(end), lexicalClass(end) == .adjective { end += 1 }
            }
            // How long it goes on: "went on two hours", "hang on a minute". ("in a minute" is the preposition's.)
            if particle == "on", timeUnits.contains(word(end)) || ["sec", "secs", "tick", "mo", "bit", "while"].contains(word(end)),
               ["a", "an", "one", "just"].contains(first) || quantifiers.contains(first) || lexicalClass(n) == .number { return nil }
            // By how much: "went up ten percent", "fell off two points".
            if !timePrepositions.contains(particle), lexicalClass(n) == .number || tokens[n].text.first?.isNumber == true || numberWords.contains(first),
               end == n || measures.contains(word(end)) { return nil }
            // A clause of its own after a clause of when: "When winter sets in the birds leave", "As time went on the size of it doubled".
            if inOpenedClause(i, before: end), doesLater(end) { return nil }
            // Or after an order: "Come on the bus is leaving", "Hold on my phone is ringing" ("Trade in the region grew" is none).
            if i == 0 || gap(after: i - 1) == nil, lexicalClass(i) == .verb, lemmas(i).allSatisfy({ $0.lowercased() == word(i) }), does(end) { return nil }
            if doesWhatFollows(end) { return nil }
            return n...end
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
                following = particle ? named(after: j, from: i) : nil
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
                    for l in withAnObject(words[0], first) { add(compose(i, j, replacing: [i: l], dropping: [i + 1]), strong: true, length: 2) }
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
                        for l in withAnObject(words[0], first) { add(compose(i, j, replacing: [i: l], dropping: thing), strong: true, length: 2) }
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
