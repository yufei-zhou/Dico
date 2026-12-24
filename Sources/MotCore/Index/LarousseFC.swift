import Foundation

/// The Larousse French-Chinese dictionary (拉鲁斯法汉双解词典) in the form whose pages are
/// `<article class="casio-mdx larousse-fc">`.
///
/// Its entries are sound. Homographs are numbered ("1. manger", a plain "manger" leads to each),
/// words that change with gender are written with their ending ("actif, ive"; "active" leads
/// there), and expressions lead to the entry that explains them. Around them the conversion made:
///   · redirects out of scraps of etymologies, labels and endings: "du" leads to 25 entries whose
///     etymology begins "(du …", "de" to "gavroche", "le" to "je", "et" to "horodateur", and there
///     are keys such as "n. f. (lat. legatio" and "loc" (about 1 900 of its 43 600 redirects);
///   · keys with a space after an apostrophe or none after "à": "s' efforcer", "àl' insu de" — and
///     the verbs used only with "se" are filed only so ("s'absenter": no "absenter");
///   · beside nearly every key one without its accents ("contrefacon"), which the index finds anyway;
///   · pages that only point to another ("copine n. f. → copain", "1 la art. déf. → 1 le");
///   · headings it could not split, a whole paragraph in the line of the part of speech ("le",
///     "2. de"), and headwords with a blank after an apostrophe ("s' efforcer").
public enum LarousseFC {
    /// The index's note that a dictionary is this one.
    public static let profile = "larousse-fc"
    static let marker = "class=\"casio-mdx larousse-fc\""

    /// Added to the dictionary's stylesheet: a heading it could not split is read as text, not as
    /// the bold row of a part of speech. A conjugation model's page shows without its page name
    /// ("动词变位表:17 manger": the word is in Dico's header, the model in the page's first lines) and
    /// without its way back to the book's contents; its spellings beside their sounds (`conjugationTidied`).
    /// Its tinted labels — the pronunciation, "n. f.", "syn. …" — have as much over their letters as under them, and so
    /// has an example beside its bar: a line is as tall as its font, whose lowercase letters stand low in it.
    public static let css = ".larousse-fc div.pos-heading{display:block;font-weight:400;color:inherit;font-size:inherit}"
        + ".larousse-fc div.pronunciation{line-height:1.49;padding-bottom:.21em}"
        + ".larousse-fc span.grammar-label{line-height:1.24;padding-bottom:.21em}"
        + ".larousse-fc span.lexical-relation{padding:0 .25em .15em}"
        + ".larousse-fc div.example{padding-bottom:.15em;margin-bottom:.21rem}"
        + ".larousse-fc.conjugation>.guide-title,.larousse-fc.conjugation>.guide-back{display:none}"
        + ".larousse-fc .tense-block.mot-pairs{grid-column:1/-1;display:grid;grid-template-columns:1fr 1fr;column-gap:1rem;align-content:start}"
        + ".larousse-fc .mot-pairs>div{line-height:1.42}"

    /// A page as Mot shows it: its headword without the blank after an apostrophe; a conjugation
    /// model's spellings beside their sounds.
    public static func tidied(_ html: String) -> String {
        if html.contains("larousse-fc conjugation") { return conjugationTidied(html) }
        guard let a = html.range(of: "<h1 class=\"headword\">"),
              let b = html.range(of: "</h1>", range: a.upperBound..<html.endIndex) else { return html }
        let h = String(html[a.upperBound..<b.lowerBound])
        let fixed = h.replacingOccurrences(of: "&#x27; ", with: "&#x27;").replacingOccurrences(of: "' ", with: "'")
            .replacingOccurrences(of: "\u{2019} ", with: "\u{2019}")
        return fixed == h ? html : html.replacingCharacters(in: a.upperBound..<b.lowerBound, with: fixed)
    }

    /// A conjugation model of the first group as the book has it: what is written (left) beside how it
    /// sounds (right). The conversion left "Formes graphiques" empty and put both under "Prononciation",
    /// one line after the other — "•mang-/mange-( + a, o)", "[mãʒ-]", "ex. je mange; ns mangeons",
    /// "[mãʒ]; [mãʒɔ̃]"… — the sounds sometimes with a bullet ("•[bes]/[bɛs] + e muet") or going on
    /// ("ou [aʁɡ(ɥ)-]/[aʁɡy]"), once in the same line ("ex. j'avance; ns avançons[avãs]; [avãsɔ̃];").
    static func conjugationTidied(_ html: String) -> String {
        let empty = "<section class=\"tense-block\"><h3>Formes graphiques</h3></section>"
        let sounds = "<section class=\"tense-block\"><h3>Prononciation</h3>"
        guard let e = html.range(of: empty), html[e.upperBound...].hasPrefix(sounds),
              let end = html.range(of: "</section>", range: html.index(e.upperBound, offsetBy: sounds.count)..<html.endIndex)
        else { return html }
        let lines = all(String(html[e.upperBound..<end.lowerBound]), "<div class=\"conjugation-row single\">", "</div>")
        guard !lines.isEmpty else { return html }
        var pairs: [(written: String, said: String)] = []
        for line in lines {
            let bare = plain(line).drop { $0 == "•" || $0 == " " }
            if bare.hasPrefix("[") || bare.hasPrefix("ou [") {
                if let last = pairs.indices.last { pairs[last].said += (pairs[last].said.isEmpty ? "" : "<br>") + line }
                else { pairs.append(("", line)) }
            } else if let cut = line.firstIndex(of: "[") {
                var said = line[cut...].trimmingCharacters(in: .whitespaces)
                if said.hasSuffix(";") { said.removeLast() }
                pairs.append((line[..<cut].trimmingCharacters(in: .whitespaces), said))
            } else {
                pairs.append((line, ""))
            }
        }
        let cells = pairs.map { "<div>\($0.written)</div><div>\($0.said)</div>" }.joined()
        return html.replacingCharacters(in: e.lowerBound..<end.upperBound,
                                        with: "<section class=\"tense-block mot-pairs\"><h3>Formes graphiques</h3><h3>Prononciation</h3>\(cells)</section>")
    }

    /// Whether a dictionary is this one: its first long records are its pages.
    static func recognizes(_ file: MDictFile, keys: [String], offsets: [Int], lengths: [Int: Int]) -> Bool {
        var read = 0
        for i in keys.indices where read < 5 {
            guard let n = lengths[offsets[i]], n > 300, n < 200_000 else { continue }
            read += 1
            if let t = try? file.recordText(offset: offsets[i], length: n), t.contains(marker) { return true }
        }
        return false
    }

    /// What the index makes of each key (by its place in the dictionary's list of keys).
    struct Plan {
        /// Left out: a redirect to a page that does not name it, or a copy without accents.
        var skip = Set<Int>()
        /// Found, not suggested: "1. manger", "actif, ive" (the plain words are keys too).
        var hide = Set<Int>()
        /// The key as its words are written, where the dictionary writes it otherwise.
        var spelling: [Int: String] = [:]
        /// Words a key is found under besides: "efforcer" for "s' efforcer" (suggested where the
        /// word has no key of its own), "fier" for "se fier" (found beside the adjective).
        var extra: [Int: [(word: String, visible: Bool)]] = [:]
    }

    static func plan(_ file: MDictFile, keys: [String], offsets: [Int], lengths: [Int: Int]) -> Plan {
        var plan = Plan()
        func text(_ i: Int) -> String? {
            guard let n = lengths[offsets[i]] else { return nil }
            return try? file.recordText(offset: offsets[i], length: n)
        }
        // Redirects are a few bytes long; no page is that short.
        var links: [Int: String] = [:]
        for i in keys.indices {
            guard let n = lengths[offsets[i]], n < 300, let t = text(i), t.hasPrefix("@@@LINK=") else { continue }
            links[i] = t.dropFirst("@@@LINK=".count).split(whereSeparator: \.isNewline).first
                .map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
        }
        // A key that is both a page and redirects ("du"): the page.
        var byKey: [String: Int] = [:], byNorm: [String: Int] = [:]
        for (i, k) in keys.enumerated() {
            if let known = byKey[k] { if links[known] != nil, links[i] == nil { byKey[k] = i } } else { byKey[k] = i }
            let n = Fold.key(k)
            if let known = byNorm[n] { if links[known] != nil, links[i] == nil { byNorm[n] = i } } else { byNorm[n] = i }
        }
        // The page a key leads to, following redirects as the dictionary does.
        func page(_ i: Int) -> Int? {
            var at = i
            for _ in 0..<6 {
                guard let target = links[at] else { return at }
                guard let next = byKey[target] ?? byNorm[Fold.key(target)], next != at else { return nil }
                at = next
            }
            return nil
        }
        var leadsTo: [Int: Int] = [:]
        var byPage: [Int: [Int]] = [:]
        for i in keys.indices {
            let written = spelled(keys[i])
            if written != keys[i] { plan.spelling[i] = written }
            guard links[i] != nil else { leadsTo[i] = i; continue }
            // (One that leads nowhere is left as the dictionary has it.)
            guard let p = page(i) else { continue }
            leadsTo[i] = p
            byPage[p, default: []].append(i)
        }
        // Each page once, in the order the file keeps them.
        for p in byPage.keys.sorted(by: { offsets[$0] < offsets[$1] }) {
            let target = Page(key: keys[p], html: text(p) ?? "")
            for i in byPage[p] ?? [] where !target.isNamed(by: plan.spelling[i] ?? keys[i]) { plan.skip.insert(i) }
        }
        // A spelling without accents beside the one with them, both leading to one page: once
        // ("de" → "1. dé" is "dé" typed without its accent, not the word de).
        func ascii(_ s: String) -> Bool { s.unicodeScalars.allSatisfy(\.isASCII) }
        var accented = Set<String>()
        for i in keys.indices where !plan.skip.contains(i) {
            let k = withoutNumber(plan.spelling[i] ?? keys[i])
            if !ascii(k), let p = leadsTo[i] { accented.insert("\(p) " + Fold.key(k)) }
        }
        for i in links.keys where !plan.skip.contains(i) {
            let k = withoutNumber(plan.spelling[i] ?? keys[i])
            if ascii(k), let p = leadsTo[i], accented.contains("\(p) " + Fold.key(k)) { plan.skip.insert(i) }
        }
        // Not suggested: the numbered and the form-list keys of words that have a plain key.
        var norms = Set<String>()
        for i in keys.indices where !plan.skip.contains(i) { norms.insert(Fold.key(plan.spelling[i] ?? keys[i])) }
        for i in keys.indices where !plan.skip.contains(i) {
            let k = plan.spelling[i] ?? keys[i]
            if withoutNumber(k) != k { plan.hide.insert(i); continue }
            let parts = k.components(separatedBy: ", ")
            if parts.count > 1, parts.allSatisfy({ !$0.isEmpty && !$0.contains(" ") }), norms.contains(Fold.key(parts[0])) {
                plan.hide.insert(i)
                continue
            }
            // "s'absenter", "s' efforcer", "à l'insu de", "tandis que" (a page of its own): found under
            // their main word too. A verb with its pronoun also where the word is another's ("se fier"
            // beside "fier, fière").
            let reflexive = isReflexive(k)
            let expression = links[i] == nil && k.contains(" ")
            guard reflexive || expression || plan.spelling[i] != nil, let word = mainWord(of: k), word.count >= 3,
                  word.first?.isLetter == true, word.allSatisfy({ $0.isLetter || $0 == "-" }) else { continue }
            if norms.insert(Fold.key(word)).inserted { plan.extra[i, default: []].append((word, true)) }
            else if reflexive { plan.extra[i, default: []].append((word, false)) }
        }
        return plan
    }

    /// What a page names: the forms of its headword, the words of its heading and, for
    /// expressions, its text outside the etymology.
    final class Page {
        let key: String
        let html: String
        init(key: String, html: String) { self.key = key; self.html = html }
        lazy var forms: Set<String> = LarousseFC.forms(of: key)
        lazy var body: String = LarousseFC.withoutEtymology(html)
        lazy var heading: Set<String> = LarousseFC.headingWords(of: body)
        lazy var text: String = LarousseFC.squeezed(Fold.key(LarousseFC.plain(body)))
        lazy var bare: String = LarousseFC.outsideParentheses(text)

        /// Whether a redirect from this key is one: the page names what it is filed under.
        func isNamed(by key: String) -> Bool {
            let k = Fold.key(key)
            guard !k.isEmpty else { return false }
            if forms.contains(k) || LarousseFC.isCompoundPlural(k, of: forms) { return true }
            if LarousseFC.isScrap(key) { return false }
            // (Not what the page only mentions in brackets: "de affligere" in "(lat. afflictio, de affligere)".)
            if k.contains(" ") || k.contains("'") { return (k.contains("(") ? text : bare).contains(LarousseFC.squeezed(k)) }
            return heading.contains(k)
        }
    }

    /// A key the conversion made of a heading's grammar or etymology: "adj. et", "n. f. (anc. fr.
    /// Bobance", "v. t. (probabl. du rad. fris-", "du lat", "(de 2. rose)". (Its labels are in small letters.)
    static func isScrap(_ key: String) -> Bool {
        let labels: Set<String> = ["adj", "adv", "n", "v", "pron", "prep", "conj", "interj", "art", "loc", "pref", "suff",
                                   "symb", "abrev", "num", "onomat", "elem"]
        let tokens = key.split(separator: " ")
        guard let first = tokens.first else { return false }
        if first.hasPrefix("("), first.dropFirst().first?.isLowercase ?? true { return true }
        let bare = first.trimmingCharacters(in: CharacterSet(charactersIn: ".,"))
        if labels.contains(bare.folding(options: .diacriticInsensitive, locale: nil)), bare.count < first.count || tokens.count == 1 { return true }
        return tokens.prefix(2).contains { $0.trimmingCharacters(in: CharacterSet(charactersIn: ".,")) == "lat" }
    }

    /// A key without the number of its homograph: "2. manger" → "manger".
    static func withoutNumber(_ key: String) -> String {
        let s = Array(key)
        var i = 0
        while i < s.count, i < 2, s[i].isASCII, s[i].isNumber { i += 1 }
        guard i > 0, i + 2 < s.count, s[i] == ".", s[i + 1] == " ", s[i + 2].isLetter else { return key }
        return String(s[(i + 2)...])
    }

    /// The forms a headword names, folded: "1. actif, ive" → actif, active; "premier, ère" →
    /// premier, première; "banal, e, aux" → banal, banale, banaux; "gros, grosse" — and their plurals.
    static func forms(of key: String) -> Set<String> {
        let parts = withoutNumber(key).components(separatedBy: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard let first = parts.first else { return [] }
        let base = Fold.key(first)
        var forms: Set<String> = [base]
        for p in parts.dropFirst() where !p.contains(" ") { forms.insert(ending(Fold.key(p), of: base)) }
        var all = forms
        for f in forms {
            all.insert(f + "s")
            all.insert(f + "x")
            if f.hasSuffix("al") { all.insert(String(f.dropLast(2)) + "aux") }
            if f.hasSuffix("ail") { all.insert(String(f.dropLast(3)) + "aux") }
        }
        return all
    }

    /// A form written as an ending ("actif, ive"): it takes the place of the base's end from the
    /// last letter it begins with ("premier" + "ere" → "premiere"); "e" and "s" are added.
    static func ending(_ e: String, of base: String) -> String {
        guard let first = e.first, e != "e", e != "s", e != "es", let at = base.lastIndex(of: first) else { return base + e }
        return String(base[..<at]) + e
    }

    /// "porcs-epics" of "porc-epic", "sociaux-democrates" of "social-democrate".
    static func isCompoundPlural(_ k: String, of forms: Set<String>) -> Bool {
        guard k.contains("-") else { return false }
        let parts = k.split(separator: "-").map(String.init)
        return forms.contains { f in
            let base = f.split(separator: "-").map(String.init)
            return base.count == parts.count && zip(parts, base).allSatisfy { p, b in
                p == b || p == b + "s" || p == b + "x" || (b.hasSuffix("al") && p == String(b.dropLast(2)) + "aux")
            }
        }
    }

    /// A key as its words are written: "s' efforcer" → "s'efforcer", "àl' insu de" → "à l'insu de",
    /// "àla va-vite" → "à la va-vite".
    static func spelled(_ key: String) -> String {
        guard key.contains("'") || key.contains("\u{2019}") || key.contains("la ") else { return key }
        var k = key
        if let re = try? NSRegularExpression(pattern: "(^|\\s)([àa])(l'|l\u{2019}|la\\s)") {
            k = re.stringByReplacingMatches(in: k, range: NSRange(k.startIndex..., in: k), withTemplate: "$1$2 $3")
        }
        for gap in ["' ", "\u{2019} "] { while k.contains(gap) { k = k.replacingOccurrences(of: gap, with: String(gap.prefix(1))) } }
        return k
    }

    /// "s'absenter", "se méfier": a verb filed with its pronoun.
    static func isReflexive(_ key: String) -> Bool {
        let k = Fold.punctuation(key)
        let rest: Substring
        if k.hasPrefix("s'") { rest = k.dropFirst(2) } else if k.hasPrefix("se ") { rest = k.dropFirst(3) } else { return false }
        return rest.count > 1 && rest.allSatisfy { $0.isLetter || $0 == "-" }
    }

    /// The word an expression is about: "s'efforcer" → "efforcer", "à l'insu de" → "insu",
    /// "à la va-vite" → "va-vite". nil for a longer one.
    static func mainWord(of key: String) -> String? {
        let small: Set<String> = ["à", "a", "au", "aux", "la", "le", "les", "l'", "de", "d'", "du", "des", "s'", "se", "en", "un", "une"]
        var words: [String] = []
        for part in Fold.punctuation(key).split(separator: " ") {
            var w = Substring(part)
            while let q = w.firstIndex(of: "'"), w.index(after: q) < w.endIndex {
                words.append(String(w[...q]))
                w = w[w.index(after: q)...]
            }
            words.append(String(w))
        }
        guard words.count <= 5 else { return nil }
        return words.filter { !small.contains($0.lowercased()) }.max { $0.count < $1.count }
    }

    // MARK: Reading pages

    static func isHan(_ s: Unicode.Scalar) -> Bool {
        (0x3400...0x9FFF).contains(s.value) || (0xF900...0xFAFF).contains(s.value) || (0x20000...0x2FFFF).contains(s.value)
    }

    /// The text of some HTML: tags as spaces, entities as their characters, blanks collapsed.
    static func plain(_ html: String) -> String {
        var out = ""
        out.reserveCapacity(html.utf8.count)
        var inTag = false, space = true
        for c in html {
            if c == "<" { inTag = true; if !space { out.append(" "); space = true }; continue }
            if c == ">" { inTag = false; continue }
            if inTag { continue }
            if c.isWhitespace { if !space { out.append(" "); space = true } } else { out.append(c); space = false }
        }
        if out.contains("&") { out = decoded(out) }
        return out.trimmingCharacters(in: .whitespaces)
    }

    /// "&#x27;", "&#39;", "&amp;", "&nbsp;" … as the characters they stand for.
    static func decoded(_ s: String) -> String {
        let named = ["nbsp": " ", "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'"]
        var out = ""
        out.reserveCapacity(s.utf8.count)
        var i = s.startIndex
        while i < s.endIndex {
            if s[i] == "&", let semi = s[i...].prefix(10).firstIndex(of: ";") {
                let name = s[s.index(after: i)..<semi]
                var r: String?
                if name.hasPrefix("#x") || name.hasPrefix("#X") {
                    r = UInt32(name.dropFirst(2), radix: 16).flatMap(Unicode.Scalar.init).map { String(Character($0)) }
                } else if name.hasPrefix("#") {
                    r = UInt32(name.dropFirst()).flatMap(Unicode.Scalar.init).map { String(Character($0)) }
                } else {
                    r = named[String(name)]
                }
                if let r { out += r; i = s.index(after: semi); continue }
            }
            out.append(s[i])
            i = s.index(after: i)
        }
        return out
    }

    /// Text without what is in brackets: "peine (lat. afflictio, de affligere) profonde" → "peine
    /// profonde". (A bracket never closed stays.)
    static func outsideParentheses(_ s: String) -> String {
        var out = "", held = "", depth = 0
        for c in s {
            if c == "(" { depth += 1; held.append(c); continue }
            if depth > 0 {
                held.append(c)
                if c == ")" { depth -= 1; if depth == 0 { held = ""; out.append(" ") } }
                continue
            }
            out.append(c)
        }
        return squeezed(out + held)
    }

    /// Text with no blank next to a mark: "de (+ inf. )" and "de (+ inf.)" read alike.
    static func squeezed(_ s: String) -> String {
        let marks: Set<Character> = ["'", ",", "(", ")", "-", ".", ";", ":", "!", "?", "/"]
        var out = ""
        out.reserveCapacity(s.utf8.count)
        for c in s {
            if c == " ", let last = out.last, last == " " || marks.contains(last) { continue }
            if marks.contains(c), out.last == " " { out.removeLast() }
            out.append(c)
        }
        return out
    }

    /// A page without its etymologies (`<span class="source-metadata">(lat. …)</span>`).
    static func withoutEtymology(_ html: String) -> String {
        let open = "<span class=\"source-metadata\">"
        guard html.contains(open) else { return html }
        var out = html
        while let a = out.range(of: open) {
            var depth = 1, at = a.upperBound, end = out.endIndex
            while depth > 0 {
                guard let close = out.range(of: "</span>", range: at..<out.endIndex) else { end = out.endIndex; break }
                if let inner = out.range(of: "<span", range: at..<close.lowerBound) { depth += 1; at = inner.upperBound; continue }
                depth -= 1
                at = close.upperBound
                end = close.upperBound
            }
            out.removeSubrange(a.lowerBound..<end)
        }
        return out
    }

    /// The text between the first `open` and the `close` after it.
    static func between(_ s: String, _ open: String, _ close: String) -> String? {
        guard let a = s.range(of: open), let b = s.range(of: close, range: a.upperBound..<s.endIndex) else { return nil }
        return String(s[a.upperBound..<b.lowerBound])
    }

    /// The text between every `open` and the `close` after it.
    static func all(_ s: String, _ open: String, _ close: String) -> [String] {
        var out: [String] = []
        var from = s.startIndex
        while let a = s.range(of: open, range: from..<s.endIndex), let b = s.range(of: close, range: a.upperBound..<s.endIndex) {
            out.append(String(s[a.upperBound..<b.lowerBound]))
            from = b.upperBound
        }
        return out
    }

    /// The folded words of a page's heading: its headword and pronounced forms ("2 de, du"), the
    /// heads of its parts ("se fouler"), forms the heading lists when the conversion did not read
    /// it ("celle-là, celles-là pron. dém."), and the plurals it gives ("[pl. yeux]").
    static func headingWords(of html: String) -> Set<String> {
        var parts: [String] = []
        if let h = between(html, "<header class=\"entry-header\">", "</header>") { parts.append(plain(h)) }
        parts += all(html, "<span class=\"subentry-headword\">", "</span>").map(plain)
        if let d = between(html, "<div class=\"entry-meta pos-heading\">", "</div>") { parts.append(beforeGrammar(plain(d))) }
        if let d = between(html, "<div class=\"definition\">", "</div>").map(plain), d.hasPrefix(",") { parts.append(String(d.prefix { $0 != "→" })) }
        // "[pl. yeux]", "[pl. sacro-saints, es]": the plurals, not their endings.
        for p in all(html, "[pl.", "]").map(plain) {
            let pieces = p.components(separatedBy: ",")
            parts.append(([pieces[0]] + pieces.dropFirst().filter { $0.trimmingCharacters(in: .whitespaces).count > 3 }).joined(separator: ","))
        }
        var words = Set<String>()
        for p in parts {
            for w in Fold.key(p).split(whereSeparator: { !($0.isLetter || $0.isNumber || $0 == "-") }) {
                let t = w.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
                if !t.isEmpty { words.insert(t) }
            }
        }
        // ("enquêteur, euse et trice": what joins the forms is none of them.)
        return words.subtracting(["et", "ou"])
    }

    /// What a heading the conversion did not read says before its grammar and etymology:
    /// "celle-là, celles-là pron. dém." → "celle-là, celles-là"; "adj, et n. m. (du gr. …)" → "".
    static func beforeGrammar(_ heading: String) -> String {
        let labels: Set<String> = ["adj", "adv", "n", "v", "pron", "prép", "prep", "conj", "interj", "art", "loc", "préf", "suff",
                                   "symb", "abrév", "num", "onomat", "élém"]
        var kept: [Substring] = []
        for t in heading.prefix(while: { $0 != "(" }).split(separator: " ") {
            if labels.contains(t.trimmingCharacters(in: CharacterSet(charactersIn: ".,;:")).lowercased()) { break }
            kept.append(t)
        }
        return kept.joined(separator: " ")
    }

    /// The headword a page shows, without its number or its endings: "1 manger" → "manger",
    /// "actif, ive" → "actif", "*hache" → "hache", "s' efforcer" → "s'efforcer". nil for a page
    /// without one (the appendices).
    public static func headword(of html: String) -> String? {
        guard var h = between(html, "<h1 class=\"headword\">", "</h1>") else { return nil }
        for mark in ["homograph-number", "aspirated-h"] {
            while let inner = between(h, "<span class=\"\(mark)\">", "</span>") {
                h = h.replacingOccurrences(of: "<span class=\"\(mark)\">\(inner)</span>", with: "")
            }
        }
        let word = spelled(plain(h)).components(separatedBy: ",")[0].trimmingCharacters(in: .whitespaces)
        return word.isEmpty ? nil : word
    }

    /// Where a page that only points to another leads: "copine n. f. → copain" → "copain",
    /// "1 la art. déf. → 1 le" → "1. le". nil for a page with anything of its own.
    public static func pointer(in html: String) -> String? {
        guard html.utf8.count < 2_000, html.contains(marker), html.contains("class=\"xref\">→"),
              !html.contains("class=\"sense\""), !html.contains("class=\"example\""), !html.contains("subentry"),
              !plain(html).unicodeScalars.contains(where: isHan) else { return nil }
        let links = all(html, "href=\"entry://", "\"")
        if links.count == 1 { return links[0].removingPercentEncoding ?? links[0] }
        // (The conversion did not make a link of a numbered homograph: "→ <span>1</span>. le.")
        guard links.isEmpty, let n = between(html, "unresolved-xref\">", "</span>"), Int(n) != nil,
              let rest = between(html, "unresolved-xref\">\(n)</span></span>", "<") else { return nil }
        let word = rest.trimmingCharacters(in: CharacterSet(charactersIn: ". ").union(.whitespacesAndNewlines))
        return word.isEmpty || word.contains(" ") ? nil : "\(n). \(word)"
    }

    /// The Chinese of a heading the conversion did not read, which holds the definitions: its first
    /// gloss in brackets ("… [作为限定词用于名词或名词组前]: Le film …"), else its Chinese up to the
    /// first example.
    public static func headingChinese(_ text: String) -> String? {
        for inside in all(text, "[", "]") {
            let s = inside.trimmingCharacters(in: .whitespaces)
            if let first = s.unicodeScalars.first, isHan(first) { return s }
        }
        return chinese(of: text).map { String($0.prefix { $0 != ":" && $0 != "：" }) }
    }

    /// The Chinese of a definition that gives French then Chinese, without its labels:
    /// "Marcher sur 〈书〉行走在…上:" → "行走在…上"; "Note de musique 〔音〕A音" → "A音".
    /// nil when it has none.
    public static func chinese(of definition: String) -> String? {
        var s = withoutOrigin(definition)
        for (open, close) in [("〈", "〉"), ("〔", "〕")] {
            while let a = s.range(of: open), let b = s.range(of: close, range: a.upperBound..<s.endIndex) { s.removeSubrange(a.lowerBound..<b.upperBound) }
        }
        // A note in brackets that begins in French is about the French ("[De s'élide en d' …, 省略为 d']", "(Avec une
        // majuscule词首字母大写)", "(Souvent au pl.常用复数).").
        if s.contains("(") || s.contains("（") {
            s = s.replacingOccurrences(of: "[(（]\\s*[A-Za-zÀ-ÖØ-öø-ÿ][^()（）]*\\p{Han}[^()（）]*[)）]\\.?", with: " ", options: .regularExpression)
        }
        if s.contains("[") {
            var out = ""
            var rest = Substring(s)
            while let a = rest.firstIndex(of: "["), let b = rest[a...].firstIndex(of: "]") {
                out += rest[..<a]
                let inside = rest[rest.index(after: a)..<b].trimmingCharacters(in: .whitespaces)
                if let f = inside.unicodeScalars.first, isHan(f) { out += rest[a...b] }
                rest = rest[rest.index(after: b)...]
            }
            s = out + rest
        }
        let chars = Array(s)
        guard var start = chars.firstIndex(where: { $0.unicodeScalars.contains(where: isHan) }) else { return nil }
        // Capitals or figures that belong to the Chinese term: "A音", "X射线", "20世纪", "(1920年左右流行于美国的)狐步舞",
        // "(15—17世纪法国的)德籍雇佣骑兵", "(17、18世纪的)长剑".
        let range = "—–-~、"
        func figure(_ i: Int) -> Bool {
            chars[i].isASCII && (chars[i].isUppercase || chars[i].isNumber) || range.contains(chars[i]) && i > 0 && chars[i - 1].isNumber
        }
        var lead = start
        while lead > 0, figure(lead - 1) { lead -= 1 }
        if start - lead <= 3 || chars[lead..<start].allSatisfy({ $0.isNumber || range.contains($0) }), lead == 0 || " (（[［".contains(chars[lead - 1]) {
            start = lead
        }
        // And the brackets it opens on: "(鸡形目中的)公鸟", "(《圣经》中的)先知", "( 线条、色彩等的)调和" (a tag's space inside).
        var back = start
        while back > 0, " (（[［《“".contains(chars[back - 1]) { back -= 1 }
        while back < start, chars[back] == " " { back += 1 }
        start = back
        let zh = String(chars[start...]).replacingOccurrences(of: "(?<=[(（\\[［《“]) +", with: "", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: " :：;；.。,").union(.whitespacesAndNewlines))
        return zh.isEmpty ? nil : zh
    }

    // MARK: An expression inside an entry

    /// What a definition's html begins with, after the mark of a locution ("▸") and its labels ("FAM.", "〈俗〉", "〔解〕",
    /// "SPORTS."): its text up to the first tag, as it is written — with the two blanks the conversion left where an
    /// expression ended.
    static func lead(of definition: String) -> String {
        // (Its start, as a string of Swift's own: one that Foundation cut out of an entry is read slowly, character by
        // character. Its labels and the expression it may begin with stand well within that.)
        let whole = definition as NSString
        var head = whole.length > 2_000 ? whole.substring(to: 2_000) : definition
        head.makeContiguousUTF8()
        var s = Substring(head)
        let open = "<span class=\""
        while true {
            s = s.drop(while: \.isWhitespace)
            guard s.hasPrefix(open), let quote = s.dropFirst(open.count).firstIndex(of: "\"") else { break }
            let name = s[s.index(s.startIndex, offsetBy: open.count)..<quote]
            guard name == "locution-separator" || name.hasPrefix("french-label") || name == "register" || name == "subject-label",
                  let close = s.range(of: "</span>") else { break }
            s = s[close.upperBound...]
        }
        var text = decoded(String(s.prefix { $0 != "<" }))
        // (A label the conversion left as text: capitals and a full stop, before an expression that begins as one does.)
        while let space = text.firstIndex(of: " ") {
            let label = text[..<space], rest = text[space...].drop(while: { $0 == " " || $0 == "," })
            guard label.hasSuffix("."), label.dropLast().allSatisfy({ $0.isUppercase || $0 == "." }), label.contains(where: \.isLetter),
                  let first = rest.first, first.isUppercase, rest.dropFirst().first.map({ !$0.isUppercase && $0 != "." }) ?? false else { break }
            text = String(rest)
        }
        return text
    }

    /// The expression a definition begins with and goes on to explain — "Pomme de discorde,  sujet de querelle…",
    /// "FAM. Tomber dans les pommes,  s'évanouir." —: what stands before the two blanks the conversion left after its
    /// comma or full stop (the book prints it in another type). nil for a definition of the entry's own word, and for
    /// what only looks like one: a verb's preposition ("[de].  Manier un instrument"), one word alone (a name the
    /// entry's word is the singular of: "Chiroptères.  Ordre de mammifères…"), a remark after the Chinese ("… 丑女人
    /// Rem.  Le fém. laideronne est rare").
    static func leadingExpression(of definition: String) -> String? {
        let text = lead(of: definition) as NSString
        guard let m = expressionEnd.firstMatch(in: text as String, range: NSRange(location: 0, length: min(text.length, 140))) else { return nil }
        let e = text.substring(to: m.range.location).trimmingCharacters(in: .whitespaces)
        guard let first = e.first, first != "[", first != "(", !e.hasPrefix("ou "), !e.unicodeScalars.contains(where: isHan) else { return nil }
        let words = e.split(whereSeparator: { $0 == " " || $0 == "'" || $0 == "\u{2019}" || $0 == "-" }).filter { $0.contains(where: \.isLetter) }
        return words.count >= 2 ? e : nil
    }
    private static let expressionEnd = try! NSRegularExpression(pattern: "[,.]\\s{2,}(?=\\S)")

    /// The expression a definition explains, as it is written: the one it begins with (`leadingExpression`); of a
    /// locution's definition the conversion left without those two blanks ("▸ Âge d'or, temps heureux d'une
    /// civilisation…"), what stands before its first comma, colon or full stop, where that is words.
    static func expression(of definition: String) -> String? {
        if let e = leadingExpression(of: definition) { return e }
        guard definition.drop(while: \.isWhitespace).hasPrefix("<span class=\"locution-separator\"") else { return nil }
        let text = lead(of: definition)
        guard let end = text.firstIndex(where: { $0 == "," || $0 == ":" }) ?? text.range(of: ". ")?.lowerBound else { return nil }
        let e = text[..<end].trimmingCharacters(in: .whitespaces)
        let words = e.split(whereSeparator: { $0 == " " || $0 == "'" || $0 == "\u{2019}" || $0 == "-" }).filter { $0.contains(where: \.isLetter) }
        return words.count >= 2 && e.count <= 60 && !e.unicodeScalars.contains(where: isHan) ? e : nil
    }

    /// Whether a definition begins with an expression it goes on to explain (`leadingExpression`), not with what the
    /// entry's word means: "pomme" is 苹果 — 争端 is the "Pomme de discorde" of its fifth sense, 喉结 its "Pomme d'Adam".
    static func leadsWithExpression(_ definition: String) -> Bool { leadingExpression(of: definition) != nil }

    /// Whether a definition begins with this expression — a key that leads to its entry —: its words, then a comma, a
    /// full stop, a colon, an arrow or the end ("Pomme d'Adam.  Saillie…" for "Pomme d'Adam"; "▸ FAM. Donner la pièce à
    /// qqn, donner un pourboire à qqn." for "Donner la pièce à qqn") — at its start, or after labels and an origin the
    /// plain reading does not pass (`leadPastLabels`: "SPORTS. 〔体〕Carton jaune,  au football…" for "Carton jaune").
    static func definition(_ html: String, explains key: String) -> Bool {
        let k = Fold.key(key)
        return !k.isEmpty && (lead(Fold.key(lead(of: html)), explains: k) || lead(Fold.key(leadPastLabels(of: html)), explains: k))
    }

    /// The same, of what a definition begins with (`lead(of:)`, `leadPastLabels(of:)`) and a key, both folded as a key
    /// is. After the key's words: a comma, a full stop, a colon, an arrow, the end; a blank before the comma ("Avec
    /// perte et fracas , avec éclat"); a note in brackets ("Art corporel (en angl. body art), …"; the key may have been
    /// cut at it: "Arrêter de (" for "Arrêter de (+ inf. ), …"); another way to say it ("Au premier abord ou de prime
    /// abord, …"); anything after a key that ends as a cry does ("Bonne chance!  souhait de…").
    static func lead(_ lead: String, explains key: String) -> Bool {
        guard lead.hasPrefix(key) else { return false }
        let rest = lead.dropFirst(key.count)
        guard let next = rest.first else { return true }
        if ",.;:".contains(next) || rest.hasPrefix(" →") { return true }
        if let last = key.last, "!?".contains(last) { return next == " " }
        if key.hasSuffix("(") { return note(rest) }
        if rest.hasPrefix(" (") { return note(rest.dropFirst(2)) }
        if rest.hasPrefix(" ou "), let end = rest.prefix(60).firstIndex(where: { ",.".contains($0) }) { return !rest[..<end].contains(where: isHan) }
        return rest.hasPrefix(" ,")
    }

    /// What follows an open bracket is a note in the dictionary's own words, closed soon ("+ inf. ), …", "en angl. body
    /// art), …") — not the Chinese of a definition, which is the word's own sense: "Lutte entre personnes (人与人之间
    /// 的)斗争", the third thing "guerre" says, has a key too.
    private static func note(_ rest: Substring) -> Bool {
        let near = rest.prefix(80)
        guard let close = near.firstIndex(of: ")") else { return false }
        return near[..<close].contains { $0.isASCII && ($0.isLetter || $0 == "+") }
    }

    private static func isHan(_ c: Character) -> Bool {
        c.unicodeScalars.contains { $0.value >= 0x3400 && $0.value <= 0x9FFF }
    }

    /// What a definition begins with once all that stands before its words is passed: labels of several words, or left
    /// as text before one that is marked ("T. FAM. Allumer qqn,  provoquer…", "CH. DE F. Bielle d'accouplement,  …",
    /// "SPORTS. 〔体〕Carton jaune,  …"), and what the entry says of where its word comes from or how it is conjugated
    /// ("(ar. al-'anbar). Ambre jaune,  résine fossile…", "(…)[conj. 32]. LITT. Agonir qqn d'injures,  …"). Its text,
    /// tags apart, as it is written.
    ///
    /// Read only to find the definition that a key names (`definition(_:explains:)`): whether a definition begins with
    /// an expression at all is told by `leadingExpression`, which passes less — capitals may be an expression's own
    /// first word, and a bracket what a definition says.
    static func leadPastLabels(of definition: String) -> String {
        let whole = definition as NSString
        var head = whole.length > 1_200 ? whole.substring(to: 1_200) : definition
        head.makeContiguousUTF8()
        var text = ""
        var inTag = false
        for c in head {
            if c == "<" { inTag = true } else if c == ">" { inTag = false } else if !inTag { text.append(c) }
        }
        let all = decoded(text)
        var s = Substring(all)
        let pairs: [(open: Character, close: Character)] = [("(", ")"), ("[", "]"), ("〔", "〕"), ("〈", "〉"), ("《", "》")]
        /// A bracket and all it holds, if one opens here and closes within a few hundred characters.
        func group() -> Substring? {
            guard let first = s.first, let pair = pairs.first(where: { $0.open == first }) else { return nil }
            var depth = 0
            for i in s.indices.prefix(500) {
                if s[i] == pair.open { depth += 1 } else if s[i] == pair.close { depth -= 1; if depth == 0 { return s[s.index(after: i)...] } }
            }
            return nil
        }
        func capitals(_ token: Substring) -> Int? {
            let letters = token.filter(\.isLetter)
            guard !letters.isEmpty, letters.allSatisfy(\.isUppercase), token.allSatisfy({ $0.isLetter || $0 == "." || $0 == "-" || $0 == "," }) else { return nil }
            return letters.count
        }
        var passed = false
        while true {
            s = s.drop(while: { $0 == " " || $0 == "\u{00A0}" })
            guard let c = s.first else { break }
            if c == "▸" { s = s.dropFirst(); continue }
            if passed, c == "." || c == "," { s = s.dropFirst(); continue }
            if let after = group() { s = after; passed = true; continue }
            // A label: capitals that end in a full stop ("FAM.", "T.", "BX-A."), or, without one, capitals among
            // labels ("DE" in "CH. DE F.", "ART" before "CONTEMP.") — not an expression's own first word ("ADN
            // recombinant", "A la bonne heure"), nor a definition that is capitals alone.
            let token = s.prefix { $0 != " " && $0 != "\u{00A0}" }
            guard let letters = capitals(token) else { break }
            let rest = s[token.endIndex...].drop(while: { $0 == " " || $0 == "\u{00A0}" || $0 == "," })
            guard !rest.isEmpty else { break }
            let next = rest.prefix { $0 != " " && $0 != "\u{00A0}" }
            guard token.hasSuffix(".") || token.hasSuffix(".,") || (passed && letters >= 2) || capitals(next) != nil else { break }
            s = s[token.endIndex...]
            passed = true
        }
        // (What is left is capitals alone: they were no labels — "O. N. U.".)
        guard s.contains(where: \.isLowercase) else { return String(all.prefix(400)) }
        return String(s.prefix(400))
    }

    /// A definition without the language its word comes from, which comes before what it says: "《荷》" (an entry's
    /// whole first line), "《拉》Nuage blanc…", "Agnus Dei《拉》CATH. …", "《美英》[注册商品名称] Escalier…",
    /// "《庇卡底方言》或《普》 …". A title is a meaning: it follows the French it translates ("Livre saint 《圣经》",
    /// "… 《启示录》[《圣经·新约》的末卷]").
    static func withoutOrigin(_ definition: String) -> String {
        guard definition.contains("》") else { return definition }
        var s = definition as NSString
        for m in origin.matches(in: definition, range: NSRange(location: 0, length: s.length)).reversed() {
            let before = s.substring(to: m.range.location).trimmingCharacters(in: .whitespaces)
            let after = s.substring(from: NSMaxRange(m.range))
                .replacingOccurrences(of: "^(?:[\\s.,;:]|\\[[^\\]]*\\])+", with: "", options: .regularExpression)
            let french = after.unicodeScalars.first.map { ("a"..."z").contains($0) || ("A"..."Z").contains($0) || (0xC0...0x24F).contains($0.value) } ?? false
            if french || before.isEmpty && after.isEmpty { s = s.replacingCharacters(in: m.range, with: " ") as NSString }
        }
        return (s as String).trimmingCharacters(in: .whitespaces)
    }

    private static let origin = try! NSRegularExpression(pattern: "《[\\p{Han}\\-－—·]{1,12}》(?:或《[\\p{Han}\\-－—·]{1,12}》)*")
}
