import Foundation

/// The forms of a French verb with what each one is — "first-person plural present indicative", in Wiktionary's
/// words, as `GrammarNote` reads them: the verbs in -er and the -ir verbs of the second group by rule, those of
/// the third that follow a pattern ("rendre", "partir", "craindre", "conduire"…), and the common irregular ones
/// with the verbs made from them ("prendre": "comprendre"; "venir": "devenir"). No forms for a verb none of these
/// covers: a page says "a form of" rather than a wrong tense.
public enum FrenchVerbs {
    static let persons = ["first-person singular", "second-person singular", "third-person singular",
                          "first-person plural", "second-person plural", "third-person plural"]

    /// What a verb's forms are made from. Stems take their endings; a form or a list given whole stands as it is.
    struct Parts {
        var present: [String]
        var imperfect: String
        var future: [String]
        /// The past historic: its six forms.
        var historic: [String]
        /// The imperfect subjunctive: its six forms.
        var pastSubjunctive: [String]
        /// The present subjunctive's stems: for je, tu, il, ils — and for nous, vous.
        var subjunctive: (String, String)
        var imperative: [String]?
        var presentParticiple: String
        /// Masculine singular; nil for the others when it does not agree ("été", "pu").
        var pastParticiple: String
        var agrees = true
        /// The forms a few verbs have instead (être's subjunctive: "sois", not "soie").
        var subjunctiveForms: [String]?
        /// Some forms stand alone ("il faut", "il pleut"): only the third person singular.
        var impersonal = false
        /// -cer and -ger: "commençons", "mangeons" — a "c" or "g" before a, o, u is written "ç", "ge".
        var softens = false
    }

    /// The forms of a verb given by its infinitive, each with its tags; several when one form is several ("mange").
    public static func forms(of infinitive: String) -> [(form: String, tags: String)] {
        variants(of: normalized(infinitive)).flatMap(forms(from:))
    }

    static func forms(from p: Parts) -> [(form: String, tags: String)] {
        var out: [(String, String)] = []
        func add(_ f: String, _ t: String) { if !f.isEmpty { out.append((f, t)) } }
        func person(_ i: Int) -> String { persons[i] }
        let all = p.impersonal ? [2] : Array(0..<6)
        func join(_ stem: String, _ ending: String) -> String { p.softens ? soften(stem, ending) : stem + ending }
        for i in all { add(p.present[i], person(i) + " present indicative") }
        for i in all { add(join(p.imperfect, ["ais", "ais", "ait", "ions", "iez", "aient"][i]), person(i) + " imperfect indicative") }
        for i in all { add(p.historic[i], person(i) + " past historic") }
        for stem in p.future {
            for i in all { add(stem + ["ai", "as", "a", "ons", "ez", "ont"][i], person(i) + " future") }
            for i in all { add(stem + ["ais", "ais", "ait", "ions", "iez", "aient"][i], person(i) + " conditional") }
        }
        if let s = p.subjunctiveForms {
            for i in all { add(s[i], person(i) + " present subjunctive") }
        } else {
            let (s1, s2) = p.subjunctive
            for i in all { add(join(i == 3 || i == 4 ? s2 : s1, ["e", "es", "e", "ions", "iez", "ent"][i]), person(i) + " present subjunctive") }
        }
        for i in all { add(p.pastSubjunctive[i], person(i) + " imperfect subjunctive") }
        if !p.impersonal {
            let imperative = p.imperative ?? [p.present[1].hasSuffix("es") ? String(p.present[1].dropLast()) : p.present[1], p.present[3], p.present[4]]
            for (f, who) in zip(imperative, ["second-person singular", "first-person plural", "second-person plural"]) {
                add(f, who + " imperative")
            }
        }
        add(p.presentParticiple, "present participle")
        let pp = p.pastParticiple
        add(pp, "past participle")
        if p.agrees {
            let (fs, mp, fp) = agreement(of: pp)
            add(fs, "past participle feminine singular")
            if mp != pp { add(mp, "past participle masculine plural") }
            add(fp, "past participle feminine plural")
        }
        return out
    }

    /// The tags of a form of a verb (the same form may be several: "mange" is five).
    public static func tags(of form: String, infinitive: String) -> [String] {
        let f = form.lowercased()
        var seen = Set<String>()
        return forms(of: infinitive).filter { $0.form == f }.map(\.tags).filter { seen.insert($0).inserted }
    }

    static func normalized(_ infinitive: String) -> String {
        var w = Fold.punctuation(infinitive).lowercased().trimmingCharacters(in: .whitespaces)
        // "1. manger", "se lever", "s'asseoir"
        while let c = w.first, c.isNumber || c == "." || c == " " { w.removeFirst() }
        if w.hasPrefix("se ") { w.removeFirst(3) } else if w.hasPrefix("s'") { w.removeFirst(2) }
        return w
    }

    static func agreement(of pp: String) -> (String, String, String) {
        if pp.hasSuffix("û") { let s = String(pp.dropLast()) + "u"; return (s + "e", s + "s", s + "es") }   // dû: due, dus, dues
        let plural = pp.hasSuffix("s") || pp.hasSuffix("x") ? pp : pp + "s"
        return (pp + "e", plural, pp + "es")
    }

    /// A "c" or "g" ending a stem before a, o, u: "ç", "ge"; "ge" and "ç" before e, i: "g", "c".
    static func soften(_ stem: String, _ ending: String) -> String {
        guard let e = ending.first else { return stem }
        let hard = "aoâuû".contains(e)
        if stem.hasSuffix("g"), hard { return stem + "e" + ending }
        if stem.hasSuffix("c"), hard { return String(stem.dropLast()) + "ç" + ending }
        return stem + ending
    }

    // MARK: Patterns

    static func historic(_ stem: String, _ kind: Character) -> [String] {
        switch kind {
        case "a": return ["ai", "as", "a", "âmes", "âtes", "èrent"].map { stem + $0 }
        case "i": return ["is", "is", "it", "îmes", "îtes", "irent"].map { stem + $0 }
        default: return ["us", "us", "ut", "ûmes", "ûtes", "urent"].map { stem + $0 }
        }
    }

    static func pastSubjunctive(_ stem: String, _ kind: Character) -> [String] {
        switch kind {
        case "a": return ["asse", "asses", "ât", "assions", "assiez", "assent"].map { stem + $0 }
        case "i": return ["isse", "isses", "ît", "issions", "issiez", "issent"].map { stem + $0 }
        default: return ["usse", "usses", "ût", "ussions", "ussiez", "ussent"].map { stem + $0 }
        }
    }

    /// A verb of the third group by its pattern: the present, the stems, the past historic's kind, the participles.
    static func pattern(present: [String], imperfect: String, future: String, historic: String, kind: Character,
                        subjunctive: (String, String), participle: String, past: String, agrees: Bool = true) -> Parts {
        Parts(present: present, imperfect: imperfect, future: [future], historic: Self.historic(historic, kind),
              pastSubjunctive: pastSubjunctive(historic, kind), subjunctive: subjunctive, imperative: nil,
              presentParticiple: participle, pastParticiple: past, agrees: agrees)
    }

    static let vowels: Set<Character> = ["a", "e", "i", "o", "u", "y", "é", "è", "ê", "ë", "à", "â", "î", "ï", "ô", "û", "ù", "ü"]

    /// What a verb's forms are made from: several sets when it is spelt two ways ("paie" and "paye", "achète" and
    /// "achette" — the rule can't tell which a verb takes, and a form not in use is never read). None for a verb
    /// that follows no pattern here.
    static func variants(of v: String) -> [Parts] {
        if let p = irregular(v) { return [p] }
        if unknown.contains(v) || v.hasSuffix("oir") || v.hasSuffix("re") { return [] }
        if v.hasSuffix("er") { return firstGroup(v) }
        if v.hasSuffix("ir") { return secondGroup(v).map { [$0] } ?? [] }
        return []
    }

    /// Verbs of the third group no pattern here covers, which the rules for -er and -ir would get wrong.
    static let unknown: Set<String> = ["acquérir", "conquérir", "requérir", "quérir", "enquérir", "bouillir", "vêtir", "revêtir",
                                       "dévêtir", "assaillir", "tressaillir", "défaillir", "faillir", "saillir", "gésir", "férir"]

    /// The verbs in -er: "manger", "acheter" (achète), "appeler" (appelle), "préférer" (préfère), "payer" (paie).
    static func firstGroup(_ v: String) -> [Parts] {
        let s = String(v.dropLast(2))
        guard !s.isEmpty else { return [] }
        // The stem where the ending is silent (je, tu, il, ils, and the subjunctive's), and the future's:
        // "achèt" or "achett" for e and one consonant — whichever the verb takes — "préfèr", "paie" or "paye".
        var boots = [s], futures = [[v]]
        let chars = Array(s)
        var i = chars.count - 1
        while i >= 0, !vowels.contains(chars[i]) { i -= 1 }
        let consonants = i >= 0 ? String(chars[(i + 1)...]) : ""
        if i > 0, consonants.count == 1, chars[i] == "e" {
            let head = String(chars[..<i])
            boots = [head + "è" + consonants]
            if consonants == "l" || consonants == "t" { boots.append(head + "e" + consonants + consonants) }
            futures = boots.map { [$0 + "er"] }
        } else if i > 0, !consonants.isEmpty, chars[i] == "é" {
            let b = String(chars[..<i]) + "è" + consonants
            boots = [b]
            futures = [[v, b + "er"]]
        } else if s.hasSuffix("oy") || s.hasSuffix("uy") {
            let b = String(s.dropLast()) + "i"
            boots = [b]
            futures = [s.hasSuffix("envoy") ? [String(s.dropLast(5)) + "enverr"] : [b + "er"]]
        } else if s.hasSuffix("ay") {
            let b = String(s.dropLast()) + "i"
            boots = [b, s]
            futures = [[b + "er"], [v]]
        }
        let soft = s.hasSuffix("c") || s.hasSuffix("g")
        func j(_ stem: String, _ e: String) -> String { soft ? soften(stem, e) : stem + e }
        return zip(boots, futures).map { boot, future in
            var p = Parts(present: ["e", "es", "e", "ons", "ez", "ent"].enumerated().map { k, e in j(k == 3 || k == 4 ? s : boot, e) },
                          imperfect: s, future: future,
                          historic: ["ai", "as", "a", "âmes", "âtes", "èrent"].map { j(s, $0) },
                          pastSubjunctive: ["asse", "asses", "ât", "assions", "assiez", "assent"].map { j(s, $0) },
                          subjunctive: (boot, s), imperative: nil, presentParticiple: j(s, "ant"), pastParticiple: s + "é")
            p.softens = soft
            return p
        }
    }

    /// The -ir verbs of the second group: "finir", "finissons", "finissait".
    static func secondGroup(_ v: String) -> Parts? {
        let s = String(v.dropLast(2))
        guard s.count >= 2 else { return nil }
        return Parts(present: [s + "is", s + "is", s + "it", s + "issons", s + "issez", s + "issent"], imperfect: s + "iss",
                     future: [v], historic: historic(s, "i"), pastSubjunctive: pastSubjunctive(s, "i"),
                     subjunctive: (s + "iss", s + "iss"), imperative: nil, presentParticiple: s + "issant", pastParticiple: s + "i")
    }

    static let partirLike: Set<String> = ["partir", "repartir", "sortir", "ressortir", "dormir", "endormir", "rendormir", "sentir",
                                          "consentir", "pressentir", "ressentir", "servir", "desservir", "resservir", "mentir",
                                          "démentir", "repentir"]

    // swiftlint:disable:next cyclomatic_complexity function_body_length
    static func irregular(_ v: String) -> Parts? {
        func prefix(_ base: String) -> String? { v.hasSuffix(base) ? String(v.dropLast(base.count)) : nil }
        switch v {
        case "être":
            var p = Parts(present: ["suis", "es", "est", "sommes", "êtes", "sont"], imperfect: "ét", future: ["ser"],
                          historic: ["fus", "fus", "fut", "fûmes", "fûtes", "furent"],
                          pastSubjunctive: ["fusse", "fusses", "fût", "fussions", "fussiez", "fussent"], subjunctive: ("", ""),
                          imperative: ["sois", "soyons", "soyez"], presentParticiple: "étant", pastParticiple: "été", agrees: false)
            p.subjunctiveForms = ["sois", "sois", "soit", "soyons", "soyez", "soient"]
            return p
        case "avoir":
            var p = Parts(present: ["ai", "as", "a", "avons", "avez", "ont"], imperfect: "av", future: ["aur"],
                          historic: ["eus", "eus", "eut", "eûmes", "eûtes", "eurent"],
                          pastSubjunctive: ["eusse", "eusses", "eût", "eussions", "eussiez", "eussent"], subjunctive: ("", ""),
                          imperative: ["aie", "ayons", "ayez"], presentParticiple: "ayant", pastParticiple: "eu")
            p.subjunctiveForms = ["aie", "aies", "ait", "ayons", "ayez", "aient"]
            return p
        case "aller":
            return Parts(present: ["vais", "vas", "va", "allons", "allez", "vont"], imperfect: "all", future: ["ir"],
                         historic: historic("all", "a"), pastSubjunctive: pastSubjunctive("all", "a"), subjunctive: ("aill", "all"),
                         imperative: ["va", "allons", "allez"], presentParticiple: "allant", pastParticiple: "allé")
        case "falloir":
            var p = Parts(present: ["", "", "faut", "", "", ""], imperfect: "fall", future: ["faudr"],
                          historic: ["", "", "fallut", "", "", ""], pastSubjunctive: ["", "", "fallût", "", "", ""],
                          subjunctive: ("faill", "faill"), imperative: nil, presentParticiple: "", pastParticiple: "fallu", agrees: false)
            p.impersonal = true
            return p
        case "pleuvoir":
            var p = Parts(present: ["", "", "pleut", "", "", ""], imperfect: "pleuv", future: ["pleuvr"],
                          historic: ["", "", "plut", "", "", ""], pastSubjunctive: ["", "", "plût", "", "", ""],
                          subjunctive: ("pleuv", "pleuv"), imperative: nil, presentParticiple: "pleuvant", pastParticiple: "plu", agrees: false)
            p.impersonal = true
            return p
        case "pouvoir":
            var p = pattern(present: ["peux", "peux", "peut", "pouvons", "pouvez", "peuvent"], imperfect: "pouv", future: "pourr",
                            historic: "p", kind: "u", subjunctive: ("puiss", "puiss"), participle: "pouvant", past: "pu", agrees: false)
            p.imperative = []
            return p
        case "vouloir":
            var p = pattern(present: ["veux", "veux", "veut", "voulons", "voulez", "veulent"], imperfect: "voul", future: "voudr",
                            historic: "voul", kind: "u", subjunctive: ("veuill", "voul"), participle: "voulant", past: "voulu")
            p.imperative = ["veuille", "veuillons", "veuillez"]
            return p
        case "savoir":
            var p = pattern(present: ["sais", "sais", "sait", "savons", "savez", "savent"], imperfect: "sav", future: "saur",
                            historic: "s", kind: "u", subjunctive: ("sach", "sach"), participle: "sachant", past: "su")
            p.imperative = ["sache", "sachons", "sachez"]
            return p
        case "devoir", "redevoir":
            let x = prefix("devoir") ?? ""
            return pattern(present: ["dois", "dois", "doit", "devons", "devez", "doivent"].map { x + $0 }, imperfect: x + "dev",
                           future: x + "devr", historic: x + "d", kind: "u", subjunctive: (x + "doiv", x + "dev"),
                           participle: x + "devant", past: x + "dû")
        case "valoir":
            return pattern(present: ["vaux", "vaux", "vaut", "valons", "valez", "valent"], imperfect: "val", future: "vaudr",
                           historic: "val", kind: "u", subjunctive: ("vaill", "val"), participle: "valant", past: "valu")
        case "boire":
            return pattern(present: ["bois", "bois", "boit", "buvons", "buvez", "boivent"], imperfect: "buv", future: "boir",
                           historic: "b", kind: "u", subjunctive: ("boiv", "buv"), participle: "buvant", past: "bu")
        case "croire":
            return pattern(present: ["crois", "crois", "croit", "croyons", "croyez", "croient"], imperfect: "croy", future: "croir",
                           historic: "cr", kind: "u", subjunctive: ("croi", "croy"), participle: "croyant", past: "cru")
        case "mourir":
            return pattern(present: ["meurs", "meurs", "meurt", "mourons", "mourez", "meurent"], imperfect: "mour", future: "mourr",
                           historic: "mour", kind: "u", subjunctive: ("meur", "mour"), participle: "mourant", past: "mort")
        case "fuir", "enfuir":
            let x = prefix("fuir") ?? ""
            return pattern(present: ["fuis", "fuis", "fuit", "fuyons", "fuyez", "fuient"].map { x + $0 }, imperfect: x + "fuy",
                           future: x + "fuir", historic: x + "fu", kind: "i", subjunctive: (x + "fui", x + "fuy"),
                           participle: x + "fuyant", past: x + "fui")
        case "naître", "renaître":
            let x = prefix("naître") ?? ""
            return pattern(present: ["nais", "nais", "naît", "naissons", "naissez", "naissent"].map { x + $0 }, imperfect: x + "naiss",
                           future: x + "naîtr", historic: x + "naqu", kind: "i", subjunctive: (x + "naiss", x + "naiss"),
                           participle: x + "naissant", past: x + "né")
        case "résoudre":
            return pattern(present: ["résous", "résous", "résout", "résolvons", "résolvez", "résolvent"], imperfect: "résolv",
                           future: "résoudr", historic: "résol", kind: "u", subjunctive: ("résolv", "résolv"),
                           participle: "résolvant", past: "résolu")
        case "conclure", "exclure":
            let x = String(v.dropLast(3))   // "concl"
            return pattern(present: ["us", "us", "ut", "uons", "uez", "uent"].map { x + $0 }, imperfect: x + "u", future: x + "ur",
                           historic: x, kind: "u", subjunctive: (x + "u", x + "u"), participle: x + "uant", past: x + "u")
        case "vivre", "revivre", "survivre":
            let x = prefix("vivre") ?? ""
            return pattern(present: ["vis", "vis", "vit", "vivons", "vivez", "vivent"].map { x + $0 }, imperfect: x + "viv",
                           future: x + "vivr", historic: x + "véc", kind: "u", subjunctive: (x + "viv", x + "viv"),
                           participle: x + "vivant", past: x + "vécu")
        case "voir", "revoir", "entrevoir", "prévoir":
            let x = prefix("voir") ?? ""
            return pattern(present: ["vois", "vois", "voit", "voyons", "voyez", "voient"].map { x + $0 }, imperfect: x + "voy",
                           future: v == "prévoir" ? "prévoir" : x + "verr", historic: x + "v", kind: "i",
                           subjunctive: (x + "voi", x + "voy"), participle: x + "voyant", past: x + "vu")
        case "dire", "redire", "contredire", "dédire", "interdire", "médire", "prédire":
            let x = prefix("dire") ?? ""
            let vous = v == "dire" || v == "redire" ? "dites" : "disez"
            return pattern(present: ["dis", "dis", "dit", "disons", vous, "disent"].map { x + $0 }, imperfect: x + "dis",
                           future: x + "dir", historic: x + "d", kind: "i", subjunctive: (x + "dis", x + "dis"),
                           participle: x + "disant", past: x + "dit")
        case "faire", "défaire", "refaire", "satisfaire", "contrefaire", "parfaire":
            let x = prefix("faire") ?? ""
            return pattern(present: ["fais", "fais", "fait", "faisons", "faites", "font"].map { x + $0 }, imperfect: x + "fais",
                           future: x + "fer", historic: x + "f", kind: "i", subjunctive: (x + "fass", x + "fass"),
                           participle: x + "faisant", past: x + "fait")
        case "lire", "relire", "élire", "réélire":
            let x = prefix("lire") ?? ""
            return pattern(present: ["lis", "lis", "lit", "lisons", "lisez", "lisent"].map { x + $0 }, imperfect: x + "lis",
                           future: x + "lir", historic: x + "l", kind: "u", subjunctive: (x + "lis", x + "lis"),
                           participle: x + "lisant", past: x + "lu")
        case "rire", "sourire":
            let x = prefix("rire") ?? ""
            return pattern(present: ["ris", "ris", "rit", "rions", "riez", "rient"].map { x + $0 }, imperfect: x + "ri",
                           future: x + "rir", historic: x + "r", kind: "i", subjunctive: (x + "ri", x + "ri"),
                           participle: x + "riant", past: x + "ri", agrees: false)
        case "plaire", "déplaire", "complaire", "taire":
            let x = String(v.dropLast(4))   // "pl", "dépl", "t"
            return pattern(present: ["ais", "ais", v == "taire" ? "ait" : "aît", "aisons", "aisez", "aisent"].map { x + $0 },
                           imperfect: x + "ais", future: x + "air", historic: x, kind: "u", subjunctive: (x + "ais", x + "ais"),
                           participle: x + "aisant", past: x + "u", agrees: v == "taire")
        case "suivre", "poursuivre", "ensuivre":
            let x = prefix("suivre") ?? ""
            return pattern(present: ["suis", "suis", "suit", "suivons", "suivez", "suivent"].map { x + $0 }, imperfect: x + "suiv",
                           future: x + "suivr", historic: x + "suiv", kind: "i", subjunctive: (x + "suiv", x + "suiv"),
                           participle: x + "suivant", past: x + "suivi")
        default:
            break
        }
        // Families by their ending.
        if let x = prefix("prendre") {
            return pattern(present: ["prends", "prends", "prend", "prenons", "prenez", "prennent"].map { x + $0 }, imperfect: x + "pren",
                           future: x + "prendr", historic: x + "pr", kind: "i", subjunctive: (x + "prenn", x + "pren"),
                           participle: x + "prenant", past: x + "pris")
        }
        if let x = prefix("mettre") {
            return pattern(present: ["mets", "mets", "met", "mettons", "mettez", "mettent"].map { x + $0 }, imperfect: x + "mett",
                           future: x + "mettr", historic: x + "m", kind: "i", subjunctive: (x + "mett", x + "mett"),
                           participle: x + "mettant", past: x + "mis")
        }
        if let x = prefix("battre") {
            return pattern(present: ["bats", "bats", "bat", "battons", "battez", "battent"].map { x + $0 }, imperfect: x + "batt",
                           future: x + "battr", historic: x + "batt", kind: "i", subjunctive: (x + "batt", x + "batt"),
                           participle: x + "battant", past: x + "battu")
        }
        for base in ["venir", "tenir"] {
            if let x = prefix(base) {
                let t = x + String(base.prefix(1))   // "v", "dev", "t", "obt"
                var p = pattern(present: ["iens", "iens", "ient", "enons", "enez", "iennent"].map { t + $0 }, imperfect: t + "en",
                                future: t + "iendr", historic: "", kind: "i", subjunctive: (t + "ienn", t + "en"),
                                participle: t + "enant", past: t + "enu")
                p.historic = ["ins", "ins", "int", "înmes", "întes", "inrent"].map { t + $0 }
                p.pastSubjunctive = ["insse", "insses", "înt", "inssions", "inssiez", "inssent"].map { t + $0 }
                return p
            }
        }
        if let x = prefix("cevoir") {
            let t = x + "c"
            return pattern(present: ["çois", "çois", "çoit", "cevons", "cevez", "çoivent"].map { x + $0 }, imperfect: t + "ev",
                           future: t + "evr", historic: x + "ç", kind: "u", subjunctive: (x + "çoiv", t + "ev"),
                           participle: t + "evant", past: x + "çu")
        }
        if let x = prefix("crire") {
            let t = x + "cri"
            return pattern(present: ["s", "s", "t", "vons", "vez", "vent"].map { t + $0 }, imperfect: t + "v", future: t + "r",
                           historic: t + "v", kind: "i", subjunctive: (t + "v", t + "v"), participle: t + "vant", past: t + "t")
        }
        if v.hasSuffix("uire"), !["luire", "reluire", "nuire", "entrenuire"].contains(v) {
            let t = String(v.dropLast(2))   // "condui"
            return pattern(present: ["s", "s", "t", "sons", "sez", "sent"].map { t + $0 }, imperfect: t + "s", future: t + "r",
                           historic: t + "s", kind: "i", subjunctive: (t + "s", t + "s"), participle: t + "sant", past: t + "t")
        }
        if v.hasSuffix("indre") {
            let t = String(v.dropLast(4))   // "crai", "pei", "joi"
            return pattern(present: ["ns", "ns", "nt", "gnons", "gnez", "gnent"].map { t + $0 }, imperfect: t + "gn",
                           future: t + "ndr", historic: t + "gn", kind: "i", subjunctive: (t + "gn", t + "gn"),
                           participle: t + "gnant", past: t + "nt")
        }
        if let x = prefix("aître"), x.hasSuffix("conn") || x.hasSuffix("par") {
            let t = x
            var p = pattern(present: ["ais", "ais", "aît", "aissons", "aissez", "aissent"].map { t + $0 }, imperfect: t + "aiss",
                            future: t + "aîtr", historic: t, kind: "u", subjunctive: (t + "aiss", t + "aiss"),
                            participle: t + "aissant", past: t + "u")
            p.future.append(t + "aitr")
            return p
        }
        if v.hasSuffix("ompre") {
            let t = String(v.dropLast(2))   // "romp"
            return pattern(present: [t + "s", t + "s", t + "t", t + "ons", t + "ez", t + "ent"], imperfect: t, future: t + "r",
                           historic: t, kind: "i", subjunctive: (t, t), participle: t + "ant", past: t + "u")
        }
        if ["endre", "andre", "ondre", "erdre", "ordre"].contains(where: v.hasSuffix) {
            let t = String(v.dropLast(2))   // "rend", "perd"
            return pattern(present: [t + "s", t + "s", t, t + "ons", t + "ez", t + "ent"], imperfect: t, future: t + "r",
                           historic: t, kind: "i", subjunctive: (t, t), participle: t + "ant", past: t + "u")
        }
        if partirLike.contains(v) {
            let t = String(v.dropLast(2))   // "part"
            let short = String(t.dropLast())  // "par"
            return pattern(present: [short + "s", short + "s", short + "t", t + "ons", t + "ez", t + "ent"], imperfect: t, future: v,
                           historic: t, kind: "i", subjunctive: (t, t), participle: t + "ant", past: t + "i")
        }
        if v.hasSuffix("vrir") || v.hasSuffix("frir") {
            let t = String(v.dropLast(2))   // "ouvr"
            var p = pattern(present: ["e", "es", "e", "ons", "ez", "ent"].map { t + $0 }, imperfect: t, future: v,
                            historic: t, kind: "i", subjunctive: (t, t), participle: t + "ant", past: String(t.dropLast()) + "ert")
            p.imperative = [t + "e", t + "ons", t + "ez"]
            return p
        }
        if v.hasSuffix("cueillir") {
            let t = String(v.dropLast(2))   // "cueill"
            var p = pattern(present: ["e", "es", "e", "ons", "ez", "ent"].map { t + $0 }, imperfect: t, future: t + "er",
                            historic: t, kind: "i", subjunctive: (t, t), participle: t + "ant", past: t + "i")
            p.imperative = [t + "e", t + "ons", t + "ez"]
            return p
        }
        if let x = prefix("courir") {
            let t = x + "cour"
            return pattern(present: ["s", "s", "t", "ons", "ez", "ent"].map { t + $0 }, imperfect: t, future: t + "r",
                           historic: t, kind: "u", subjunctive: (t, t), participle: t + "ant", past: t + "u")
        }
        return nil
    }
}
