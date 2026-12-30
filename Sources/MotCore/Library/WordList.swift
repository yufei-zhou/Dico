import Foundation

/// A language as a list of words says it — "en", "EN", "en-US", "en_GB", "English", "anglais", "英语", "ger" — read as
/// the language the app knows it by ("en", "fr", "de") and, where the list said more or otherwise ("en-US", "English"),
/// what it said, which an export writes back. What says no language the app can tell ("xx-yy-zz", "Klingon") is kept
/// only as said: the word is in no language. (Kept as said, "en-US" was no language of the page's: the French "pain" of a
/// list opened the English one, and ⌘D saved a third "pain". The review of a979dbf, E05.)
public enum LanguageTag {
    public static func read(_ said: String?) -> (language: String?, tag: String?) {
        guard let t = said?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return (nil, nil) }
        let lower = plain(t)
        // ("NA", "und": said, and saying that it is not known — not Nauruan. `saysNone`)
        let language = none.contains(lower) ? nil : one(lower) ?? directed(lower)
        guard let language else { return (nil, t) }
        return (language, lower == language ? nil : t)
    }

    /// What a list may keep of what it said of a word's language: a label, not a column of something else. Longer, a
    /// language read from it is kept alone, and what is read as none is cut there. (Nothing over 20 characters was read
    /// at all: "pain" in "English (United States)" was a word of no language — and the French "pain" of the next line
    /// was taken for it, at its date. The review of 002d542, G01.)
    public static let longest = 80

    /// What a list says of a word's language, as it is kept: `read` reads it.
    public static func kept(_ said: String) -> String? {
        let t = said.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        guard t.count > longest else { return t }
        return read(t).language ?? String(t.prefix(longest)) + "…"
    }

    /// Said, and saying that it is not known ("unknown", "n/a", "—", "未知"): a word of no language, as one a list says
    /// nothing of — a list that says its language later says it of this word.
    public static func saysNone(_ said: String?) -> Bool {
        guard let said else { return true }
        let t = plain(said).trimmingCharacters(in: CharacterSet(charactersIn: "()[]<>.\"'").union(.whitespaces))
        return t.isEmpty || none.contains(t)
    }
    private static let none: Set<String> = [
        "unknown", "unk", "und", "n/a", "na", "n.a", "none", "null", "nil", "-", "--", "—", "?", "??", "???", "other", "undefined",
        "undetermined", "not set", "not specified", "inconnu", "inconnue", "aucune", "未知", "无", "無", "不详", "未指定",
    ]

    /// One language, however it is said.
    private static func one(_ lower: String) -> String? { names[lower] ?? code(lower) ?? qualified(lower) ?? joined(lower) }

    /// The language a word is in, said with the one it is put into: "English to Chinese", "en → zh", "fr->zh", "英译中"
    /// — the first, a language on each side of what says the direction. (Two languages, read as none: under a first line
    /// "Term,Language,Chinese meaning" such a column bore nothing out — "Term" was saved as a word, and the English and
    /// the French "pain" as one word of no language. The review of e2174df, H01.)
    private static func directed(_ lower: String) -> String? {
        for mark in [" to ", " into ", "→", "⇒", "➜", "➔", "⟶", "->", "=>", ">", "译", "譯"] {
            guard let r = lower.range(of: mark) else { continue }
            let from = lower[..<r.lowerBound].trimmingCharacters(in: .whitespaces)
            let to = lower[r.upperBound...].trimmingCharacters(in: .whitespaces)
            guard !from.isEmpty, !to.isEmpty, let language = one(from), one(to) != nil else { return nil }
            return language
        }
        return nil
    }

    /// Something a language is said in, whatever else it says: one of its words is a language's name or its code —
    /// "English / French", "EN+FR", "en (learning)". What a column of languages holds, as no other column does, where
    /// what it says is not one language (`read`).
    static func mentions(_ said: String) -> Bool {
        var word = "", found = false
        func end() {
            if !word.isEmpty, names[word] != nil || codes[word] != nil { found = true }
            word = ""
        }
        for ch in plain(said) { if ch.isLetter { word.append(ch) } else { end() } }
        end()
        return found
    }

    /// The language something names, and says nothing else: "English", "法语", "Chinese (Simplified)", "Français, Canada" — or,
    /// `codes`, its code: "fr", "en-US". (`read` takes any two letters for a code, and a language's name with a word or two
    /// after it for that language's region: "to" and "French toast", of a list of words, are no languages'.)
    static func named(_ said: String, codes: Bool = false) -> String? {
        let lower = plain(said)
        let name = lower.prefix { $0 != "(" && $0 != "," }.trimmingCharacters(in: .whitespaces)
        if name.count > 1, let l = names[name] { return l }
        return codes ? code(lower).flatMap { spoken.contains($0) ? $0 : nil } : nil
    }
    private static let spoken = Set(names.values)

    /// As names are compared: in lower case, its full-width forms — "（", "，", "ＥＮ", the wide space — as the plain ones.
    /// ("英语（美国）" was no language: its bracket parted nothing. G01)
    static func plain(_ s: String) -> String {
        var out = String.UnicodeScalarView()
        for u in s.lowercased().unicodeScalars {
            switch u.value {
            case 0xFF01...0xFF5E: out.append(Unicode.Scalar(u.value - 0xFEE0)!)
            case 0x3000: out.append(" ")
            case 0x3001: out.append(",")                                  // 、
            case 0x3010, 0x3014: out.append("(")                          // 【 〔
            case 0x3011, 0x3015: out.append(")")
            default: out.append(u)
            }
        }
        return String(out).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// A language said with its region, apart from it: "French (Canada)", "English (United States of America)",
    /// "Français, Canada", "fr CA", "Español de México", "英语（美国）", "English" and "US" on two lines — or with the
    /// region before it, as an adjective: "US English", "Canadian French". (Kept as said and read as no language, "pain"
    /// in "French (Canada)" put right later by a list of "fr-CA" was written back as "French (Canada)" — and read back
    /// from the backup in no language: the English page. The review of 9dcfabb, F04.) Two languages are neither:
    /// "English, French", "English (French)" — nor a label made of languages' names and codes alone, "en/fr", "EN, FR",
    /// "français, EN", "en and fr" (in brackets, a code is a country: "en (FR)" is English, in France). Nor is a language
    /// said with what is no region of it: "Old English".
    private static func qualified(_ s: String) -> String? {
        var words: [(text: String, bracketed: Bool)] = [], word = "", depth = 0
        func end() { if !word.isEmpty { words.append((word, depth > 0)); word = "" } }
        for ch in s {
            if ch.isLetter || ch.isNumber || ch == "'" || ch == "’" { word.append(ch); continue }
            end()
            if "([{".contains(ch) { depth += 1 } else if ")]}".contains(ch) { depth = max(0, depth - 1) }
        }
        end()
        guard words.count > 1 else { return nil }
        let first = words[0].text, last = words[words.count - 1].text
        var language: String?, rest = words[...]
        if let l = names[last], words.dropLast().allSatisfy({ regions.contains($0.text) }) {
            // ("US English": before "us" is taken for a code, as any two letters are.)
            language = l; rest = words.dropLast()
        } else if let l = names[first] {
            language = l; rest = words.dropFirst()
            guard rest.count <= 7 else { return nil }
        } else if let l = code(first) {
            // (Any two letters are a code: no more after it than a region is — "to be or not to be" is no language.)
            language = l; rest = words.dropFirst()
            guard rest.count <= 4 else { return nil }
        }
        guard let language else { return nil }
        if rest.contains(where: { names[$0.text].map { $0 != language } ?? false }) { return nil }
        // (Nothing but languages, by name or code, and what joins them: a list of them.)
        let said = rest.filter { !$0.bracketed && !joins.contains($0.text) }
        if !said.isEmpty, said.allSatisfy({ codes[$0.text] != nil || names[$0.text] != nil }),
           said.contains(where: { (codes[$0.text] ?? names[$0.text]) != language }) { return nil }
        return language
    }
    private static let joins: Set<String> = ["and", "or", "et", "ou", "und", "oder", "y", "o", "e", "和", "与", "及", "或"]

    /// A language's name in Chinese with its region written on to it: "美式英语", "加拿大法语", "英语美国". Not two —
    /// "中英文", "英法语", "法语和英语".
    private static func joined(_ s: String) -> String? {
        guard s.count <= 8, s.allSatisfy({ WordAt.isCJK(String($0)) }) else { return nil }
        for (name, language) in names.sorted(by: { $0.key < $1.key }) where name.count >= 2 && WordAt.isCJK(String(name.first!)) {
            let more: Substring
            if s.hasSuffix(name) { more = s.dropLast(name.count) } else if s.hasPrefix(name) { more = s.dropFirst(name.count) } else { continue }
            guard !more.isEmpty else { continue }
            if names.contains(where: { $0.value != language && more.contains($0.key) }) { return nil }
            if more.count == 1, "中英法德日汉漢韩俄意西葡".contains(more) { return nil }
            return language
        }
        return nil
    }

    /// A code: two letters ("en"), or three ("eng", "fre", "ger"), then a region or a script ("en-US", "zh_Hans_CN").
    private static func code(_ s: String) -> String? {
        let parts = s.split(whereSeparator: { $0 == "-" || $0 == "_" }).map(String.init)
        guard let first = parts.first, first.allSatisfy({ $0.isASCII && $0.isLetter }),
              parts.dropFirst().allSatisfy({ (2...8).contains($0.count) && $0.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) } })
        else { return nil }
        if first.count == 2 { return first }
        return first.count == 3 ? threeLetters[first] : nil
    }

    private static let threeLetters: [String: String] = [
        "eng": "en", "fra": "fr", "fre": "fr", "deu": "de", "ger": "de", "spa": "es", "ita": "it", "por": "pt", "nld": "nl",
        "dut": "nl", "rus": "ru", "zho": "zh", "chi": "zh", "jpn": "ja", "kor": "ko", "lat": "la",
    ]

    /// The codes of the languages named here, two letters and three: beside another language, with nothing else, one of
    /// them says a second language ("en, fr", "English / fra"). (Not "ar" nor "la", which Argentina and Latin America
    /// are said by after "es".)
    private static let codes: [String: String] = {
        var m = threeLetters
        for l in Set(names.values).union(threeLetters.values) where l != "ar" && l != "la" { m[l] = l }
        return m
    }()

    /// A region said before its language, as an adjective or a short name.
    private static let regions: Set<String> = [
        "us", "usa", "uk", "gb", "american", "british", "canadian", "australian", "irish", "scottish", "indian", "nz",
        "américain", "americain", "britannique", "canadien", "québécois", "quebecois", "belge", "suisse",
    ]

    /// Languages by their names, in English, French, their own and Chinese.
    private static let names: [String: String] = {
        var m: [String: String] = [:]
        let lists: [(String, [String])] = [
            ("en", ["english", "anglais", "inglés", "ingles", "englisch", "inglese", "英语", "英文", "英語"]),
            ("fr", ["french", "français", "francais", "französisch", "francés", "frances", "francese", "法语", "法文", "法語"]),
            ("de", ["german", "allemand", "deutsch", "德语", "德文"]), ("es", ["spanish", "espagnol", "español", "espanol", "西班牙语"]),
            ("it", ["italian", "italien", "italiano", "意大利语"]), ("zh", ["chinese", "chinois", "中文", "汉语", "漢語"]),
            ("ja", ["japanese", "japonais", "日本語", "日语", "日文"]),
            ("pt", ["portuguese", "portugais", "português", "portugues", "葡萄牙语"]),
            ("nl", ["dutch", "néerlandais", "neerlandais", "nederlands", "荷兰语"]),
            ("ru", ["russian", "russe", "русский", "俄语", "俄文"]), ("ko", ["korean", "coréen", "coreen", "한국어", "韩语", "韩文"]),
            ("la", ["latin", "拉丁语"]), ("ar", ["arabic", "arabe", "阿拉伯语"]),
        ]
        // (As a column of languages says them in Chinese, a character each: "英", "法".)
        for (code, short) in [("en", "英"), ("fr", "法"), ("de", "德"), ("ja", "日"), ("zh", "中"), ("zh", "汉"), ("zh", "漢"), ("ko", "韩"),
                              ("ko", "韓"), ("ru", "俄"), ("it", "意"), ("es", "西"), ("pt", "葡")] { m[short] = code }
        for (code, words) in lists { for w in words { m[w] = code } }
        return m
    }()
}

/// Lists of words to and from files: the starred list imported from Merriam-Webster's "My Words" page (saved
/// from the browser), from a CSV or a text file of one word a line (Eudic's wordbook exports), and exported as CSV.
public enum WordList {
    /// The words a saved web page links to their dictionary entries ("/dictionary/serendipity"): Merriam-Webster's
    /// saved-words page links each of its words so. In the page's order, each once.
    public static func words(fromHTML html: String) -> [String] {
        let pattern = #"href\s*=\s*["'](?:https?://(?:www\.)?merriam-webster\.com)?/dictionary/([^"'?#/]+)/?(?:[?#][^"']*)?["']"#
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        // (The page's own menus and what it recommends beside the list are not the list.)
        var html = html
        for part in ["nav", "header", "footer", "aside"] {
            html = html.replacingOccurrences(of: "<\(part)\\b[^>]*>[\\s\\S]*?</\(part)\\s*>", with: " ", options: [.regularExpression, .caseInsensitive])
        }
        var out: [String] = [], seen = Set<String>()
        for m in re.matches(in: html, range: NSRange(html.startIndex..., in: html)) {
            guard let r = Range(m.range(at: 1), in: html) else { continue }
            let raw = String(html[r]).replacingOccurrences(of: "+", with: " ")
            let w = (raw.removingPercentEncoding ?? raw).trimmingCharacters(in: .whitespaces)
            guard isWord(w), !siteLinks.contains(w.lowercased()), seen.insert(w).inserted else { continue }
            out.append(w)
        }
        return out
    }
    /// Links of the website's own pages that look like words' ("Word of the Day").
    static let siteLinks: Set<String> = ["word-of-the-day"]

    /// One word a line: the first column of a CSV (or of tab- or semicolon-separated text). A first line that
    /// names the columns is not a word: this app's own ("word,added"), or a name ("word", "mot") with a column
    /// after it — alone on its line, "word" is the first word of a list.
    public static func words(fromText text: String) -> [String] { parse(text: text).items.map(\.word) }

    /// A list read from a file: its words in the file's order — with when each was added and its language, where the
    /// file says (this app's own) — and how many of its lines were left out as no word.
    public struct Parsed: Equatable, Sendable {
        public struct Item: Equatable, Sendable {
            /// `language`: as the file says it — "en", "en-US", "English", "法语" (`LanguageTag` reads it).
            public var word: String, time: Date?, language: String?
            public init(word: String, time: Date? = nil, language: String? = nil) { self.word = word; self.time = time; self.language = language }
        }
        public var items: [Item] = []
        public var skipped = 0
        /// Lines whose word an earlier line had: one word in the list for both ("Oui" of "Oui, merci" and "Oui, volontiers"
        /// read for their first column) — said, not lost without a word (B05).
        public var repeated = 0
        /// Words whose column of when they were added says it in a way not read: they are added now, and that is said.
        public var undated = 0
        /// Lines with a quote that never closed: each read as it is written, up to its end — and the lines of the note it
        /// opened left out, no words (`unclosedNotes`). Said: the file is not whole. (E01)
        public var unclosed = 0
        public var unclosedNotes = 0
        /// Columns the first line names that are read as nothing: no word's, time's, language's, nor a column lists have
        /// that is no word's ("meaning", "notes") — "lng", "iso date". Said, not left out unsaid (F07).
        public var unread: [String] = []
        /// The first line names its first column as the list's languages or its dates, which that column holds, and no
        /// column as its words: none is read, and that is said. (Read for its first column, such a list was its
        /// languages saved as words — "Language", "en", "fr". The review of e2174df, H01.)
        public var wordless = false
        public init() {}
    }

    /// - Parameter wholeLines: a text file of one expression a line, each taken as it is written: its commas, semicolons and
    ///   quotes are part of it ("I came, I saw, I conquered.", "\"I agree,\" she replied."); only a tab parts columns.
    /// - Parameter mark: the one mark that parts the file's columns — a TSV's tab, a CSV's comma (`csvMark`), a text file's
    ///   (`columnMark`): a column's other marks are its own ("Yes, please⇥好的" is "Yes, please", not "Yes": B05). Nil: the
    ///   tabs of a text that has one on every line (a TSV however it is read); else a comma, a tab or a semicolon, whichever
    ///   comes first on the line.
    public static func parse(text: String, wholeLines: Bool = false, mark: Character? = nil) -> Parsed {
        parse(text, wholeLines: wholeLines, mark: mark, anki: nil)
    }

    /// - Parameter anki: how the text's notes are written, where it is one of Anki's (`AnkiText`).
    private static func parse(_ text: String, wholeLines: Bool, mark: Character?, anki: AnkiText?) -> Parsed {
        let text = text.replacingOccurrences(of: "\u{FEFF}", with: "")
        var out = Parsed()
        // A line each — read as columns, the lines a CSV has: a field between quotes holds marks and line ends of its own
        // ("apple,\"a fruit,⏎often red\"" is apple, and "often red\"" was a second word: the review of 3785dec, C02).
        // (Parted by the mark the file says, a field between quotes is one after that mark: "apple|\"first⏎second\"" is
        // apple — "second\"" was a word, a quote opened only after a comma, a semicolon or a tab. F09)
        let read = wholeLines ? (lines: physicalLines(of: text), broken: 0, notes: 0) : records(of: text, marks: mark.map { [$0] } ?? defaultMarks)
        // (A line of Anki's that begins with "#" is a remark: a field that does is between quotes.)
        let lines = anki == nil ? read.lines : read.lines.filter { !$0.hasPrefix("#") }
        out.unclosed = read.broken; out.unclosedNotes = read.notes
        let filled = lines.filter { !blank($0) }
        // (No mark said, and a tab on every line: its columns are parted by the tabs — a column's commas and semicolons
        // are its own, as in the TSV the window reads: "Yes, please⇥好的" was "Yes" here. The review of 24f0deb, B05.)
        let marks: Set<Character> = mark.map { [$0] } ?? (!filled.isEmpty && filled.allSatisfy { $0.contains("\t") } ? ["\t"] : [",", "\t", ";"])
        // The first line with something on it may name the columns (as `layout` reads it: a blank line before
        // "word,meaning" made it a word). Named so, a word is read with when it was added and its language — as this app
        // writes them, or another between quotes ("\"word\",\"added\",\"language\""), or after a blank line: "pain" in
        // English and "pain" in French were one "pain" of no language, added the day it was read (C03).
        var columns = Columns(), dataMarks = marks
        var rest = lines[...]
        if let h = lines.firstIndex(where: { !blank($0) }) {
            rest = lines[h...]
            let next = filled.dropFirst().first?.trimmingCharacters(in: .whitespaces)
            if let anki, anki.names != nil || !anki.aside.isEmpty {
                columns = self.columns(of: anki, filled)
            } else if let named = header(lines[h], marks: marks, next: next, below: lines[(h + 1)...].filter { !blank($0) }) {
                rest = lines[(h + 1)...]
                if !wholeLines {
                    guard named.word != nil else { out.wordless = true; return out }
                    columns = named
                    out.unread = named.unread
                    // (Parted by the mark that parts the names: a word this app saved may hold a semicolon — "Merci; à demain".)
                    if mark == nil, named.mapped, let m = named.mark { dataMarks = [m] }
                }
            } else if let anki {
                columns = self.columns(of: anki, filled)
            } else if marks.count == 1, let m = marks.first, let after = unnamed(rows(of: filled, mark: m), mark: m) {
                // (No names: the word is in the first column, unless that holds what no word is.)
                columns = after
            }
        }
        var seen = Set<String>()
        // (Made once for the file: one a row took most of the time a long list was read in.)
        let reader = TimeReader()
        // Days written with strokes — "05/03/2026" —, read once every line has said which of their numbers is the day.
        var unsure: [(item: Int, said: String)] = [], dayFirst = 0, monthFirst = 0
        let wordAt = columns.word ?? 0
        for line in rest where !blank(line) {
            let fields = wholeLines ? [] : Self.fields(of: line, marks: dataMarks)
            func at(_ i: Int?) -> String { i.map { fields.indices.contains($0) ? fields[$0].trimmingCharacters(in: .whitespacesAndNewlines) : "" } ?? "" }
            // (A line taken whole is read as it is written, its quotes and all: "\"I agree,\" she replied." was cut at its
            // closing quote, as a CSV's first column — "I agree,". A04)
            let said = (wholeLines ? wholeLine(line) : wordAt > 0 ? at(wordAt) : firstColumn(of: line, marks: dataMarks))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let w = anki?.shown(said) ?? said
            if w.isEmpty {
                // (What another column holds, with no word: said, not lost without a word.)
                if fields.indices.contains(where: { $0 != wordAt && !blank(fields[$0]) }) { out.skipped += 1 }
                continue
            }
            // (Bytes read as no character — a file in an encoding not told — make no word: "caf\u{FFFD}" is not "café".)
            guard !w.unicodeScalars.contains(where: { $0.value == 0xFFFD || $0.value == 0 }) else { out.skipped += 1; continue }
            // A list of saved words, with when each was added: every word of it, whatever it is made of and however long.
            guard columns.time != nil ? w.count <= longestSaved : isWord(w) else { out.skipped += 1; continue }
            // (Its language as the file says it — "en-US", "English", "法语" — is read alike wherever it is kept: "pain" in
            // "en-US" was shown in English, its page found nowhere, and saved again in "en" by ⌘D. The review of a979dbf, E05.)
            // (Whatever its length: read first, then kept no longer than a label is — `LanguageTag.kept`. G01)
            let language = LanguageTag.kept(at(columns.language))
            let read = LanguageTag.read(language)
            // (As it is written: "US" and "us", "May" and "may" are two words; and "pain" in English and in French.)
            guard seen.insert(w + "\u{1}" + (read.language ?? read.tag ?? "")).inserted else { out.repeated += 1; continue }
            let when = at(columns.time)
            let time = when.isEmpty ? nil : reader.read(when)
            if !when.isEmpty {
                if let first = TimeReader.saysDayFirst(when) { if first { dayFirst += 1 } else { monthFirst += 1 } }
                if time == nil { if TimeReader.isUnsure(when) { unsure.append((out.items.count, when)) } else { out.undated += 1 } }
            }
            out.items.append(Parsed.Item(word: w, time: time, language: language))
        }
        // (The fifth of March or the third of May: as the column's other days say — one of them has a day past the
        // twelfth —, and not read where none does, or where they say both.)
        let order: Bool? = dayFirst > 0 && monthFirst == 0 ? true : monthFirst > 0 && dayFirst == 0 ? false : nil
        for (i, said) in unsure {
            if let order, let t = reader.read(said, dayFirst: order) { out.items[i].time = t } else { out.undated += 1 }
        }
        return out
    }

    /// What a first line that names the columns says: the word is the first; when it was added, its language — in the
    /// columns so named, if any —; and the mark that parts them.
    struct Columns: Equatable {
        /// The word's column: the first — or the one the line names so, where the first is another's ("Language,Word,Notes").
        /// Nil: the first is another's — the list's languages, its dates —, and none is named as the word's.
        var word: Int? = 0
        var time: Int?, language: Int?
        var mark: Character?
        /// Columns named as no list names its columns (`Parsed.unread`), as written.
        var unread: [String] = []
        /// More than the first column's word is read.
        var mapped: Bool { time != nil || language != nil || word != 0 }
    }
    static let wordNames: Set<String> = ["word", "words", "headword", "headwords", "mot", "mots"]
    static let otherWordNames: Set<String> = ["term", "terms", "expression", "expressions", "vocabulary", "vocab", "entry", "entries",
                                              "lemma", "lemmas", "terme", "termes", "词语", "生词", "词汇", "詞語", "生詞", "詞彙"]
    /// The word's column in Chinese: alone on a first line too, above words that are not Chinese (`header`).
    static let chineseWordNames: Set<String> = ["单词", "词条", "單詞", "詞條"]
    static let timeNames: Set<String> = ["added", "date", "time", "date added", "added on", "added at", "date saved", "created", "created at",
                                         "timestamp", "ajouté", "ajoute", "ajouté le", "date d'ajout", "添加时间", "时间", "日期", "收藏时间",
                                         "添加日期", "收藏日期", "创建时间", "添加時間", "時間", "收藏時間"]
    static let languageNames: Set<String> = ["language", "languages", "lang", "langs", "langue", "langues", "语言", "语种", "語言", "語種"]
    /// What a column of the word's language is named with, beside the name itself: "Language code", "Source language",
    /// "ISO 639-1 language", "language of the word" — not "Target language", "First language", "Language level".
    static let languageWords: Set<String> = ["code", "codes", "iso", "639", "1", "2", "3", "source", "src", "original", "origin", "word",
                                             "term", "of", "the", "name", "tag", "id", "key"]
    static let languageWordsChinese: Set<String> = ["", "源", "原", "原文", "来源", "來源", "单词", "單詞", "词", "詞", "代码", "代碼", "编码", "編碼"]

    /// A name's parts, where it is two names of one column with a stroke between them: "Language / 语言", "date/time".
    static func parts(of key: String) -> [String] {
        guard key.contains("/") else { return [key] }
        let p = key.split(separator: "/", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
        return p.contains(where: \.isEmpty) ? [key] : p
    }
    /// The word's column, as any list names it: "word", "mot", "单词".
    static func isStrongWordName(_ key: String) -> Bool { parts(of: key).allSatisfy { wordNames.contains($0) || chineseWordNames.contains($0) } }
    /// The word's column, those names and the ones that are a list's words too: "term", "expression", "词汇".
    static func isWordName(_ key: String) -> Bool {
        parts(of: key).allSatisfy { wordNames.contains($0) || chineseWordNames.contains($0) || otherWordNames.contains($0) }
    }
    static func isTimeName(_ key: String) -> Bool { parts(of: key).allSatisfy(timeNames.contains) }
    static func isLanguageName(_ key: String) -> Bool { parts(of: key).allSatisfy(languageNames.contains) }
    /// A column named as the word's language in more words than a list's own name for it: "Language code", "Source
    /// language", "language_code", "源语言" — one of its words is that name, and the others say nothing but that
    /// (`languageWords`). The lines under it say whether it is (`borneOut`).
    static func saysLanguage(_ key: String) -> Bool {
        let words = key.split(whereSeparator: { $0 == " " || $0 == "/" }).map(String.init)
        var named = false
        for w in words {
            if languageNames.contains(w) { named = true; continue }
            if languageWords.contains(w) { continue }
            // (Chinese, written without spaces: "源语言", "语言代码".)
            guard let name = languageNames.first(where: { w.hasPrefix($0) || w.hasSuffix($0) }),
                  languageWordsChinese.contains(w.hasSuffix(name) ? String(w.dropLast(name.count)) : String(w.dropFirst(name.count)))
            else { return false }
            named = true
        }
        return named
    }
    /// Other columns lists have.
    static let otherNames: Set<String> = [
        "meaning", "meanings", "definition", "definitions", "def", "defn", "translation", "translations", "note", "notes",
        "example", "examples", "sentence", "sense", "senses", "gloss", "comment", "comments", "context", "source", "tags", "tag",
        "pos", "part of speech", "phonetic", "phonetics", "pronunciation", "ipa", "chinese", "english", "french",
        "sens", "définition", "traduction", "exemple", "exemples", "remarque", "remarques", "phrase",
        "释义", "意思", "解释", "定义", "翻译", "例句", "备注", "笔记", "词性", "音标", "中文", "英文", "法文", "来源", "标签",
        "釋義", "解釋", "定義", "翻譯", "備註", "筆記", "詞性", "音標", "來源", "標籤",
    ]

    static func blank(_ line: String) -> Bool { line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// A text file of words as the window imports it: a TSV's columns parted by its tabs only, a CSV's by its one mark
    /// (`csvMark`) — the commas and semicolons in a column are its own ("Yes, please⇥好的" was saved as "Yes", and
    /// "Oui, volontiers" and "Oui, merci" as one "Oui": B05); another text file as its `layout` says, one that could be
    /// either read as `columns` says (nil: each line whole).
    public static func parse(file text: String, extension ext: String, columns: Bool? = nil) -> Parsed {
        // (Anki's says itself how it is written, whatever the file is called.)
        if let anki = AnkiText(text) { return parse(anki.notes, wholeLines: false, mark: anki.mark, anki: anki) }
        switch ext.lowercased() {
        case "tsv": return parse(text: text, mark: "\t")
        case "csv":
            // (A first line "sep=;", as Excel writes it, says the mark — and is no word.)
            if let (mark, rest) = separatorLine(text) { return parse(text: rest, mark: mark) }
            return parse(text: text, mark: csvMark(of: text))
        default:
            let layout = layout(of: text)
            return parse(text: text, wholeLines: layout == .lines || (layout == .unsure && columns != true), mark: columnMark(of: text))
        }
    }

    /// A file to read as a web page (a word list saved from a browser): by its name — ".html" —, or, of another kind than
    /// a list's (".csv", ".tsv" are lists, whatever their columns say), a text that begins as a page does ("<!DOCTYPE
    /// html>", "<html"). (Any "<html" in its first 2,000 characters made one: a CSV that said "The page starts with
    /// <html>." in a note, or "<html5>", read as a page of no words. E04)
    public static func isWebPage(_ text: String, extension ext: String) -> Bool {
        let e = ext.lowercased()
        if ["html", "htm", "xhtml", "shtml", "mhtml"].contains(e) { return true }
        if ["csv", "tsv"].contains(e) { return false }
        var head = Substring(text.prefix(4000).lowercased()).drop { $0 == "\u{FEFF}" || $0.isWhitespace }
        if head.hasPrefix("<?xml"), let end = head.range(of: "?>") { head = head[end.upperBound...].drop(while: \.isWhitespace) }
        while head.hasPrefix("<!--"), let end = head.range(of: "-->") { head = head[end.upperBound...].drop(while: \.isWhitespace) }
        if head.hasPrefix("<!doctype html") { return true }
        guard head.hasPrefix("<html") else { return false }
        let after = head.dropFirst(5).first
        return after == nil || after == ">" || after!.isWhitespace
    }

    /// A CSV's first line "sep=," (or ";", or a tab), as Excel writes it: the mark, and the text after that line.
    static func separatorLine(_ text: String) -> (Character, String)? {
        let t = text.replacingOccurrences(of: "\u{FEFF}", with: "")
        guard let end = t.firstIndex(where: \.isNewline) else { return nil }
        // (Its spaces aside, not a tab, which is the mark it may say: "sep=⇥" was "sep=", a word, and the file read as one
        // of commas. F09)
        let first = t[..<end].trimmingCharacters(in: CharacterSet(charactersIn: " "))
        guard first.count == 5, first.lowercased().hasPrefix("sep="), let mark = first.last, ",;\t|".contains(mark) else { return nil }
        return (mark, String(t[t.index(after: end)...]))
    }

    /// A first line that names the columns: "单词" or "词条" — with a column after it, or alone above words that are not
    /// Chinese ("单词⏎ennui"; above "句子⏎短语" it is one of the Chinese words, and was left out: B05) —; or "word",
    /// "mot"… with a column after it — not a sentence, a space after its comma and a stop at its end ("Word, as they say,
    /// is bond."), nor a word in quotes the sentence goes on from ("\"Word\" is an English noun.", left out as a list's
    /// header: A04). A column named so is not a sentence however it ends: "word,def." (C10). Its names may be between
    /// quotes ("\"word\",\"added\""), and parted by the mark the list's lines are parted by or another ("word,meaning"
    /// above a TSV's lines). Nil: a line of the list.
    ///
    /// And a line the lines under it bear out: the word's column named first — "Term", "Word", "词汇" —, one of the others
    /// named as a list names its languages or its dates, and that column of the lines below holding languages, or dates.
    /// Whatever the other columns are called then, they are columns: "Term,Language,Chinese meaning" above "pain,en,痛苦"
    /// (it was a line of the list — "Term" a saved word, and the English and the French "pain" one word of no language:
    /// the review of 002d542, G02), "Word,Language,Date of last review", "word,language,word".
    /// - Parameter next: the next line with something on it.
    /// - Parameter below: the first lines under it with something on them.
    static func header(_ line: String, marks: Set<Character> = [",", "\t", ";"], next: String? = nil, below: [String] = []) -> Columns? {
        // The list's own mark first; another only on a line that has none of it — "word,meaning" above a TSV's lines. (A
        // TSV's first cell "Words, words, words", tried at its commas, was a header of "Words": its line was lost. E02)
        let tried: [Character] = marks.count == 1 && line.contains(marks.first!) ? Array(marks)
            : (marks.count == 1 ? Array(marks) : []) + [",", "\t", ";"].filter { marks.count != 1 || !marks.contains($0) }
        for m in tried {
            let (field, more) = firstField(of: line, separators: [m])
            // (Every name read as `columnKey` reads it, to tell a header and to bind its columns: "language (ISO)" made a
            // header, and its column, named otherwise than "language", was not read — the English and the French "pain"
            // one word of no language. F07)
            let w = columnKey(field)
            let chinese = chineseWordNames.contains(w)
            if chinese, !more {
                guard !(next?.contains(where: { WordAt.isCJK(String($0)) }) ?? false) else { return nil }
                return Columns(mark: nil)
            }
            // (Another name of a column of words in Chinese, alone above a list with none: "生词", "英语单词".)
            if !more, below.count > 1, wordRank(w) != nil, w.allSatisfy({ WordAt.isCJK(String($0)) }),
               !below.prefix(evidence).contains(where: { $0.contains { WordAt.isCJK(String($0)) } }) { return Columns(mark: nil) }
            guard more else { continue }
            let written = fields(of: line, marks: [m]).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            let names = written.map { $0.lowercased() }, keys = written.map(columnKey)
            let strong = isStrongWordName(w), wordFirst = strong || isWordName(w)
            // The word's column: the first — or, the first not named as a word's, the one that is: "Language,Word,Notes",
            // "Chinese meaning,Term,Language". (Read for its first column, such a list was "Language", "en" and "fr", or
            // the meanings, saved as its words. The review of e2174df, H01.)
            let word = wordFirst ? 0 : keys.firstIndex(where: isWordName) ?? 0
            if isWordName(keys[word]) {
                // (Another cell of it says what the lines under it do: a line of the list, whose word is "word".)
                let under = rows(of: below, mark: m).filter { $0 != written }
                if isLine(written, keys, above: under) { return nil }
                // (Or it is the name of their numbers: "Entry,Word,Meaning" above "1,apple,苹果".)
                if kind(of: cells(word, of: under), TimeReader()) == .figures, let named = told(written, keys, by: below, mark: m) { return named }
            } else {
                // (None named so: named otherwise, where the lines under it say that these are names.)
                if let named = told(written, keys, by: below, mark: m) { return named }
                // (Its first column the list's languages or its dates, by its name and by its lines, and none its words:
                // nothing says where they are.)
                if firstIsNoWords(keys, by: below, mark: m) { return Columns(word: nil, mark: m) }
            }
            func unread(_ time: Int?, _ language: Int?) -> [String] {
                keys.indices.filter { $0 != word && $0 != time && $0 != language && !keys[$0].isEmpty && !isNamed(keys[$0]) }
                    .map { written[$0] }
            }
            if let borne = borneOut(keys, word: word, by: below, mark: m) {
                return Columns(word: word, time: borne.time, language: borne.language, mark: m, unread: unread(borne.time, borne.language))
            }
            if word > 0 {
                // (Named after other columns, and no line bearing it out: a header where every column is named as lists
                // name theirs — "notes,word,language".)
                guard keys.indices.allSatisfy({ $0 == word || isColumnName(written[$0]) }) else {
                    // (Or where the lines say that these are names: "序号,单词,释义" above "1,apple,苹果".)
                    if let named = told(written, keys, by: below, mark: m) { return named }
                    continue
                }
                let time = keys.indices.first { $0 != word && isTimeName(keys[$0]) }
                let language = keys.indices.first { $0 != word && isLanguageName(keys[$0]) }
                return Columns(word: word, time: time, language: language, mark: m)
            }
            // ("term", "expression"…: a list's word too, with every other column named as lists name theirs — "term,added,
            // language,meaning".)
            guard strong || (wordFirst && names.dropFirst().allSatisfy(isColumnName)) else {
                if let named = told(written, keys, by: below, mark: m) { return named }
                continue
            }
            // (Four words or more are no column's name: "word,a single unit of language", "Word, this is a line" are a
            // list's first line.)
            if names.dropFirst().contains(where: { !isColumnName($0) && $0.split(whereSeparator: \.isWhitespace).count >= 4 }) { return nil }
            // (A list names its word's column once: "Words, words, words" is a line of the list — it was its header, and
            // only "To be or not to be" was kept. F10, the review of 9dcfabb) And "word,词" is a word and what it means.
            if keys.dropFirst().contains(where: { isWordName($0) || ["词", "詞", "字", "话", "話"].contains($0) }) { return nil }
            // (No other column named as lists name theirs, and written as a sentence is — a capital, then a space after the
            // mark: "Word, please" is a line of the list, not a header of a column "please" — it was, and "Book, please"
            // was read as "Book". F10. A header written by hand in small letters, "word, synonyms", stays one.)
            if !names.dropFirst().contains(where: isColumnName), written.first?.first?.isUppercase == true,
               let i = markIndex(line, m), line.index(after: i) < line.endIndex, line[line.index(after: i)] == " " { return nil }
            // Columns named so are columns however the names end ("word, def.", "word, 定义。"). Else a line that ends as a
            // sentence is one: "!" or "?" ends no column's name ("Word,please!"); a stop after a comma and a space, as in
            // writing, neither ("Word, as they say, is bond."). (A stop before what closes a quote too. C10, E02)
            if !names.dropFirst().allSatisfy(isColumnName) {
                let end = line.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "\"'»”)"))
                if end.last.map({ "!?…！？".contains($0) }) ?? false { return nil }
                if end.last.map({ ".。".contains($0) }) ?? false, let i = markIndex(line, m), line[line.index(after: i)...].first == " " {
                    return nil
                }
            }
            // (The time and language of a list headed in Chinese too: "单词,language,added" made the English and the French
            // "pain" one word of no language. E03)
            let time = keys.indices.dropFirst().first { isTimeName(keys[$0]) }
            let language = keys.indices.dropFirst().first { isLanguageName(keys[$0]) }
            return Columns(time: time, language: language, mark: m, unread: unread(time, language))
        }
        return nil
    }

    /// How many of a column's lines that say something are looked at to tell whether they bear the first line out.
    static let evidence = 40

    /// What the lines under a first line say in one of its columns: on how many of them something (the first `evidence`
    /// of those, wherever they are), on how many of those a language — however it is said, or said not to be known, or
    /// said with another — or a date; on how many nothing, of how many lines read; and whether one language is said twice.
    static func said(in column: Int, languages: Bool, by below: [String], mark: Character)
        -> (said: Int, good: Int, empty: Int, rows: Int, twice: Bool) {
        var said = 0, good = 0, empty = 0, rows = 0, counts: [String: Int] = [:]
        let reader = TimeReader()
        for line in below {
            rows += 1
            let fields = fields(of: line, marks: [mark])
            guard fields.indices.contains(column) else { continue }
            let v = fields[column].trimmingCharacters(in: .whitespacesAndNewlines)
            if v.isEmpty { empty += 1; continue }
            said += 1
            if languages {
                let read = LanguageTag.read(v).language
                if let read { counts[read, default: 0] += 1 }
                if read != nil || LanguageTag.saysNone(v) || LanguageTag.mentions(v) { good += 1 }
            } else if reader.read(v) != nil || TimeReader.isUnsure(v) {
                good += 1
            }
            if said >= evidence { break }
        }
        return (said, good, empty, rows, counts.values.contains { $0 > 1 })
    }

    /// The columns a first line names as a list names its languages or its dates, where the lines under it bear one of
    /// them out: on most of the lines that say something in it, a language or a date (`said`). Nil: no such column, or
    /// none borne out.
    ///
    /// One is enough. A column so named whose lines say something else is still the column the line names: what it
    /// says is told as not read — dates as "could not be read", languages as "not known" — and the line is no word.
    /// (A column of days — "2026-03-05", not read as times — undid the whole first line, the languages beside it too:
    /// "Term" was saved as a word and the English and the French "pain" as one word of no language. And 40 lines with
    /// nothing in the column of languages, the 41st saying one, bore nothing out. The review of e2174df, H01.)
    ///
    /// The word's column named as one ("Term", "词汇"), a column of languages or dates with nothing in it on any line
    /// bears the line out too: no line of writing has two marks with nothing between them on every line.
    /// Not named as one ("Front", "Original", "原词"), it is the first column where the line names three columns or
    /// more, a column beside it is borne out by what its lines say — its dates, or languages of which one is said
    /// twice, as a list's words share their few languages (a column of what words mean that happen to be languages'
    /// names, "l'anglais,English", says each once) — and the first is itself named as nothing else a list has, in no
    /// more words than a name.
    /// - Parameter word: the word's column.
    static func borneOut(_ keys: [String], word: Int = 0, by below: [String], mark: Character) -> (time: Int?, language: Int?)? {
        let others = keys.indices.filter { $0 != word }
        let time = others.first { isTimeName(keys[$0]) }
        let named = others.first { isLanguageName(keys[$0]) }
        let language = named ?? others.first { saysLanguage(keys[$0]) }
        guard time != nil || language != nil, !below.isEmpty, keys.indices.contains(word) else { return nil }
        let l = language.map { said(in: $0, languages: true, by: below, mark: mark) }
        let t = time.map { said(in: $0, languages: false, by: below, mark: mark) }
        func holds(_ c: (said: Int, good: Int, empty: Int, rows: Int, twice: Bool)?) -> Bool? {
            guard let c, c.said > 0 else { return nil }
            return c.good * 2 > c.said
        }
        let languages = holds(l), times = holds(t)
        guard isWordName(keys[word]) else {
            let k = keys[word]
            guard keys.count >= 3, !k.isEmpty, !isTimeName(k), !isLanguageName(k), !saysLanguage(k), k.split(separator: " ").count < 4,
                  times == true || (languages == true && (l!.said < 3 || l!.twice)) else { return nil }
            return (time, named ?? (languages == true ? language : nil))
        }
        let blank = [l, t].contains { c in c.map { $0.said == 0 && $0.rows > 0 && $0.empty == $0.rows } ?? false }
        guard languages == true || times == true || (blank && languages != false && times != false) else { return nil }
        // (Named in other words — "Source language" —, a column is the languages' where its lines say languages.)
        return (time, named ?? (languages == true ? language : nil))
    }

    /// A first line that names its first column as the list's languages or its dates and no column as its words, three
    /// columns or more, above lines that bear the first out: dates on most of them, or languages of which one is said
    /// twice. ("Language,语言" above "English,英语" and "French,法语" is a list of words, its first "Language".)
    static func firstIsNoWords(_ keys: [String], by below: [String], mark: Character) -> Bool {
        guard keys.count >= 3, let k = keys.first, !keys.contains(where: isWordName) else { return false }
        let languages = isLanguageName(k)
        guard languages || isTimeName(k) else { return false }
        let c = said(in: 0, languages: languages, by: below, mark: mark)
        return c.said >= 2 && c.good * 2 > c.said && (!languages || c.twice)
    }

    /// A column's name, as lists name them — a stop or a colon after it, or what is between brackets, aside: "def.",
    /// "meaning (e.g.)", "释义：".
    static func isColumnName(_ name: String) -> Bool {
        let n = columnKey(name)
        return !n.isEmpty && parts(of: n).allSatisfy {
            wordNames.contains($0) || chineseWordNames.contains($0) || timeNames.contains($0) || languageNames.contains($0) || otherNames.contains($0)
        }
    }

    /// A column's name as names are compared, to tell a header and to bind its columns alike: in lower case, without the
    /// quotes around it, what is between brackets after it, nor a stop or a colon at its end — "Language (ISO)",
    /// "\"added\"", "langue :", "语言（代码）", "date [ISO]" are language, added, langue, 语言, date (F07). Its full-width
    /// letters as the plain ones, its words parted by one space however they are joined, and Chinese written with spaces
    /// between its characters without them: "Ｗｏｒｄ", "language_code", "date-added", "单 词" are word, language code,
    /// date added, 单词 (the review of e2174df, H01).
    static func columnKey(_ name: String) -> String {
        let quotes = CharacterSet(charactersIn: "\"'“”‘’«»「」")
        var n = LanguageTag.plain(name).trimmingCharacters(in: quotes)
        if let open = n.firstIndex(where: { "([（【".contains($0) }), open > n.startIndex { n = String(n[..<open]) }
        n = n.trimmingCharacters(in: CharacterSet(charactersIn: " .:：。*").union(.whitespaces).union(quotes))
        guard n.contains(where: { $0 == " " || $0 == "_" || $0 == "-" || $0 == "\t" || $0 == "\u{A0}" }) else { return n }
        let words = n.split(whereSeparator: { $0 == " " || $0 == "_" || $0 == "-" || $0 == "\t" || $0 == "\u{A0}" }).map(String.init)
        var out = ""
        for w in words {
            if let a = out.last, let b = w.first, !(WordAt.isCJK(String(a)) && WordAt.isCJK(String(b))) { out.append(" ") }
            out += w
        }
        return out
    }

    /// A first line that names the columns (`header`).
    static func isHeader(_ line: String, marks: Set<Character> = [",", "\t", ";"], next: String? = nil) -> Bool {
        header(line, marks: marks, next: next) != nil
    }

    /// A text's lines as they are written.
    static func physicalLines(of text: String) -> [String] { text.components(separatedBy: .newlines) }

    /// A text's lines as a CSV has them (`records`).
    static func logicalLines(of text: String) -> [String] { records(of: text).lines }

    /// The marks a line's columns may be parted by, where the file says none.
    static let defaultMarks: Set<Character> = [",", ";", "\t"]

    /// A text's lines as a CSV has them: a field that begins with a quote — at the line's start, or after a comma, a
    /// semicolon or a tab — holds its line ends until the quote closes ("apple,\"a fruit,⏎often red\"" is one line: C02),
    /// however many (a word saved over 52 lines came back as 53 words: E01). A quote that never closes — or closes, lines
    /// later, with more written right after it, as no field ends: it was not a field's — is that line's alone: the line
    /// as it is written (`broken`). The lines its note held after it, those with no mark of a column, are left out
    /// (`notes`): a note's line is no word. One such line is all that is read otherwise: not the whole file, every field
    /// of several lines cut up (E01).
    static func records(of text: String, marks: Set<Character> = defaultMarks) -> (lines: [String], broken: Int, notes: Int) {
        let c = Array(text)
        var out: [String] = [], broken = 0, notes = 0
        var i = 0
        func lineEnd(_ k: Int) -> Int { var j = k; while j < c.count, !c[j].isNewline { j += 1 }; return j }
        while true {
            var line = "", quoted = false, start = true, breaks = 0, field = 0, quotedField = 0, bad = false
            var j = i
            while j < c.count {
                let ch = c[j]
                if quoted {
                    if ch == "\"" {
                        if j + 1 < c.count, c[j + 1] == "\"" { line.append("\"\""); j += 2; continue }
                        quoted = false
                        line.append(ch)
                        j += 1
                        // (Over several lines, a field ends at its quote: a mark, the line's end or the text's after it.)
                        if breaks > 0 {
                            var k = j
                            while k < c.count, c[k] == " " { k += 1 }
                            if k < c.count, !c[k].isNewline, !marks.contains(c[k]) { bad = true; break }
                        }
                        continue
                    }
                    if ch.isNewline { breaks += 1; line.append("\n") } else { line.append(ch) }
                    j += 1
                    continue
                }
                if ch.isNewline { break }
                if ch == "\"", start { quoted = true; quotedField = field }
                line.append(ch)
                if marks.contains(ch) { start = true; field += 1 } else if ch != " " { start = false }
                j += 1
            }
            if quoted || bad {
                // (Its own line, as written; then, a later column's note, the lines it held that are no row of columns.)
                broken += 1
                let end = lineEnd(i)
                out.append(String(c[i..<end]))
                guard end < c.count else { break }
                i = end + 1
                if quotedField > 0 {
                    while i < c.count {
                        let e = lineEnd(i)
                        let l = c[i..<e]
                        guard !l.contains(where: { ",;\t".contains($0) }) else { break }
                        if l.contains(where: { !$0.isWhitespace }) { notes += 1 }
                        guard e < c.count else { i = c.count + 1; break }
                        i = e + 1
                    }
                    if i > c.count { break }
                }
                continue
            }
            out.append(line)
            guard j < c.count else { break }
            i = j + 1
        }
        return (out, broken, notes)
    }

    /// A line's fields, as a CSV has them: between quotes (a quote in it written twice), or up to the next mark. A field
    /// that goes on after its closing quote ("\"I agree,\" she replied.") is what is written, its quotes and all.
    static func fields(of line: String, marks: Set<Character>) -> [String] {
        let c = Array(line)
        var out: [String] = [], i = 0
        while true {
            var field = "", j = i
            // (A field between quotes after a mark and a space — "\"word\", \"language\", \"added\"", as some lists write
            // them — is that field, as `records` reads it: the names were read with their quotes, and bound no column. F07)
            var s = j
            while s < c.count, c[s] == " " { s += 1 }
            if s < c.count, c[s] == "\"", s > j { j = s }
            if j < c.count, c[j] == "\"" {
                var k = j + 1, inner = "", closed = false
                while k < c.count {
                    if c[k] == "\"" {
                        if k + 1 < c.count, c[k + 1] == "\"" { inner.append("\""); k += 2; continue }
                        closed = true
                        k += 1
                        break
                    }
                    inner.append(c[k])
                    k += 1
                }
                var after = k
                while after < c.count, c[after] == " " { after += 1 }
                if closed, after == c.count || marks.contains(c[after]) {
                    out.append(inner)
                    if after == c.count { return out }
                    i = after + 1
                    continue
                }
                field = String(c[j..<k])
                j = k
            }
            while j < c.count, !marks.contains(c[j]) { field.append(c[j]); j += 1 }
            out.append(field)
            if j == c.count { return out }
            i = j + 1
        }
    }

    /// A line taken whole: up to a tab (the one mark that parts columns then) after what sets the line in; a line that is
    /// one field between quotes, as a CSV writes it ("\"Yes, please.\""), without them. (Of lines set in by a tab each, a
    /// paragraph's or an outline's, nothing was read.)
    public static func wholeLine(_ line: String) -> String {
        let line = line.trimmingCharacters(in: .whitespaces)
        let t = (line.firstIndex(of: "\t").map { String(line[..<$0]) } ?? line).trimmingCharacters(in: .whitespaces)
        return quotedWhole(t) ?? t
    }

    /// A text that is one field between quotes from its first character to its last, a quote in it written twice: the
    /// field. Nil for any other ("\"I agree,\" she replied.": the quote closed before the end).
    static func quotedWhole(_ t: String) -> String? {
        guard t.count >= 2, t.hasPrefix("\""), t.hasSuffix("\"") else { return nil }
        let inner = t.dropFirst().dropLast()
        var out = "", i = inner.startIndex
        while i < inner.endIndex {
            let next = inner.index(after: i)
            if inner[i] == "\"" {
                guard next < inner.endIndex, inner[next] == "\"" else { return nil }
                out.append("\"")
                i = inner.index(after: next)
            } else {
                out.append(inner[i])
                i = next
            }
        }
        return out
    }

    /// How a text file's lines are read.
    public enum Layout: Equatable, Sendable {
        /// One entry a line, its commas and all.
        case lines
        /// Columns, the word the first: a tab on every line; a first line that names them ("word,meaning"); a comma (or
        /// semicolon) on every line with Chinese after it ("apple,苹果").
        case columns
        /// A comma on every line that punctuation cannot tell: "slowly, but surely" and "ennui, boredom" are written
        /// alike, as "ennui,boredom" and "Bonjour,Paul" are; "Yes, please." beside "I came, I saw, I conquered" (a full
        /// stop left out). Whoever imports it says which. (Taken for columns, such a list kept only "Yes", "No", "I came"
        /// — the rest of each line gone, and nothing said so.)
        case unsure
    }

    /// See `Layout`. A list of expressions has lines without the mark; or is sentences, each line's comma followed by a
    /// space as in writing and each line ending as a sentence does ("Oui, merci beaucoup."): one a line.
    public static func layout(of text: String) -> Layout { reading(text).layout }

    /// The mark that parts a text file's columns, as `layout` found it on every line: a tab, else a comma or a semicolon —
    /// that one only (a tab's columns keep their commas: "法国, 巴黎⇥城市"). Nil: none.
    public static func columnMark(of text: String) -> Character? { reading(text).mark }

    private static func reading(_ text: String) -> (layout: Layout, mark: Character?) {
        if let anki = AnkiText(text) { return (.columns, anki.mark) }
        // (A field between quotes over several lines is in one: C02.)
        let written = logicalLines(of: text.replacingOccurrences(of: "\u{FEFF}", with: "")).filter { !blank($0) }
        let all = written.map { $0.trimmingCharacters(in: .whitespaces) }
        guard all.count >= 2 else { return (.lines, nil) }
        // A first line that names the columns — "headword,meaning" — says the file is of columns, parted by its mark: as
        // `header` reads it, the line a list's words are read after. ("Word, what does it mean?" was taken for a list
        // headed "Word": "Word" and "Yes" were all that were kept of two sentences. E02)
        var lines = all
        var named: Character?
        if let h = header(all[0], next: all[1], below: Array(all.dropFirst())) {
            named = h.mark
            lines.removeFirst()
        }
        guard !lines.isEmpty else { return (.lines, nil) }
        // (A tab at a line's end parts a column with nothing in it: "chat⇥", the one word of a list with no language, had the
        // others' lost. Lines that only begin with one are set in, not parted.)
        if written.suffix(lines.count).allSatisfy({ $0.contains("\t") }), lines.filter({ $0.contains("\t") }).count * 2 >= lines.count {
            return (.columns, "\t")
        }
        if let named, lines.allSatisfy({ markIndex($0, named) != nil }) { return (.columns, named) }
        for mark: Character in [",", ";"] {
            // (A mark inside the quote a line begins with is the quoted sentence's: "\"Sophie,attends\" dit-elle" has no
            // column. It was cut to "Sophie,attends": B05.)
            let at = lines.compactMap { line in markIndex(line, mark).map { (line: line, i: $0) } }
            guard at.count == lines.count else { continue }
            // Chinese on both sides of the mark, a space after it or not: Chinese writing, whose commas part nothing —
            // "如果下雨,我们就改天再去" and "如果下雨,记得带伞" are two sentences. (Taken for columns, both were "如果下雨",
            // and the second was dropped as the first again: B05.) Some lines so, some not: whoever imports it says.
            let chinese = at.filter { chineseAround($0.line, $0.i) }.count
            if chinese == at.count { return (.lines, nil) }
            if chinese > 0 { return (.unsure, mark) }
            let rests = at.map { $0.line[$0.line.index(after: $0.i)...] }
            // (A word and what it means in Chinese — not Chinese before the mark too: "如果下雨, 我们就改天再去。" is a
            // sentence, which was cut at its comma. A04)
            let chineseFirst = at.contains { $0.line[..<$0.i].contains(where: { WordAt.isCJK(String($0)) }) }
            if !chineseFirst, rests.allSatisfy({ $0.contains(where: { WordAt.isCJK(String($0)) }) }) { return (.columns, mark) }
            // (A Chinese word and what it is in another language: "苹果,apple" — Chinese before the mark on every line, none
            // after it.)
            if at.allSatisfy({ $0.line[..<$0.i].contains(where: { WordAt.isCJK(String($0)) }) }),
               !rests.contains(where: { $0.contains(where: { WordAt.isCJK(String($0)) }) }) { return (.columns, mark) }
            if lines.allSatisfy({ isSentence($0, parted: mark) }) { return (.lines, nil) }
            // (No space after the mark, no line ending as a sentence: "ennui,boredom" — a word and what it means — is written
            // as "Bonjour,Paul" is, a greeting a space short. Taken for columns, "Bonjour" was all that was kept, and nothing
            // said so: B05. Whoever imports it says, each reading of its first lines shown.)
            return (.unsure, mark)
        }
        return (.lines, nil)
    }

    /// Where a line's column mark is: its first `mark`; in a line that begins with a quote, the one right after the closing
    /// quote (spaces aside) — "\"Yes, please\",好的" is a column between quotes; in "\"I agree,\" she replied." the comma
    /// is the sentence's. Nil: no such mark.
    static func markIndex(_ line: String, _ mark: Character) -> String.Index? {
        guard line.hasPrefix("\"") else { return line.firstIndex(of: mark) }
        guard let end = quoteEnd(line) else { return nil }
        let rest = line[end...].drop { $0 == " " }
        return rest.first == mark ? rest.startIndex : nil
    }

    /// Past the closing quote of the quote a line begins with (a quote written twice is one of its characters). Nil: the
    /// line does not begin with a quote, or it is not closed.
    static func quoteEnd(_ line: String) -> String.Index? {
        guard line.hasPrefix("\"") else { return nil }
        var i = line.index(after: line.startIndex)
        while i < line.endIndex {
            let next = line.index(after: i)
            if line[i] == "\"" {
                guard next < line.endIndex, line[next] == "\"" else { return next }
                i = line.index(after: next)
            } else {
                i = next
            }
        }
        return nil
    }

    /// Chinese before the mark and after it (a space between or not).
    static func chineseAround(_ line: String, _ i: String.Index) -> Bool {
        guard i > line.startIndex, WordAt.isCJK(String(line[line.index(before: i)])) else { return false }
        guard let after = line[line.index(after: i)...].first(where: { $0 != " " }) else { return false }
        return WordAt.isCJK(String(after))
    }

    /// The mark that parts a CSV's columns: a comma — or, the file written so, a semicolon or a tab (a spreadsheet of a
    /// language that writes a decimal comma) —, one only: a column's sentence has commas and semicolons of its own
    /// ("Yes, please;好的", "Alice; Bob,两个人"). The one on every line, after the quotes; of two, the one no space follows,
    /// as a program writes columns; else the one on the most lines.
    public static func csvMark(of text: String) -> Character {
        let lines = logicalLines(of: text.replacingOccurrences(of: "\u{FEFF}", with: ""))
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let marks: [Character] = [",", ";", "\t"]
        let counts = marks.map { mark in lines.filter { markIndex($0, mark) != nil }.count }
        let onEvery = marks.indices.filter { !lines.isEmpty && counts[$0] == lines.count }.map { marks[$0] }
        let tight = onEvery.filter { mark in
            lines.allSatisfy { line in
                guard let i = markIndex(line, mark) else { return false }
                return line[line.index(after: i)...].first != " "
            }
        }
        if let m = tight.first ?? onEvery.first { return m }
        guard let most = counts.max(), most > 0, let k = counts.firstIndex(of: most) else { return "," }
        return marks[k]
    }

    /// Columns for sure (`layout`): a CSV's first column is its word.
    public static func looksLikeColumns(_ text: String) -> Bool { layout(of: text) == .columns }

    static func endsAsSentence(_ line: String) -> Bool { line.last.map { ".!?…。！？\"'»”)".contains($0) } ?? false }

    /// A line of writing with a comma (or semicolon) in it: the mark followed by a space, the line ending as a sentence does.
    /// (Or Chinese on both sides of it, the line ending as a Chinese sentence does: Chinese puts no space after a comma,
    /// a half-width one too — "今天天气很好,我们去公园吧。". The review of 7fa7382, A04)
    static func isSentence(_ line: String, parted mark: Character) -> Bool {
        guard let i = markIndex(line, mark), line.index(after: i) < line.endIndex else { return false }
        let after = line[line.index(after: i)]
        if i > line.startIndex, WordAt.isCJK(String(line[line.index(before: i)])), WordAt.isCJK(String(after)),
           let last = line.last, "。！？…".contains(last) { return true }
        return after == " " && endsAsSentence(line)
    }

    /// When a word was added, as this app writes it ("2026-12-13 20:19:05"; to the minute in its earlier files).
    static func time(_ s: String) -> Date? { TimeReader().read(s) }

    struct TimeReader {
        let formatters: [DateFormatter] = ["yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd HH:mm"].map { format in
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = format
            return f
        }
        let calendar: Calendar
        init() {
            var c = Calendar(identifier: .gregorian)
            c.timeZone = formatters[0].timeZone
            calendar = c
        }

        /// - Parameter dayFirst: how a day written with strokes is read where it does not say itself (`day`).
        func read(_ s: String, dayFirst: Bool? = nil) -> Date? {
            let s = s.trimmingCharacters(in: .whitespaces)
            if let d = quick(s) { return d }
            if let d = zoned(s) { return d }
            for f in formatters { if let d = f.date(from: s) { return d } }
            return day(s, dayFirst: dayFirst)
        }

        /// A day as lists write it, alone or with a clock time after it: its year first — "2026-03-05", "2026/3/5",
        /// "2026.03.05", "2026年3月5日" —; its year last after stops, the day first — "05.03.2026" —; or its year last
        /// after strokes or hyphens — "05/03/2026" —, which is the fifth of March or the third of May: the one it can
        /// only be ("25/03/2026"), else as `dayFirst` says, and not read at all (nil) where nothing says.
        /// With no clock time, the day's first moment. (No day alone was read: under "Added", a column of "2026-03-05"
        /// was three dates "not read" — and, under "Term", undid the whole first line. The review of e2174df, H01.)
        func day(_ s: String, dayFirst: Bool? = nil) -> Date? {
            guard let p = Self.shape(of: s) else { return nil }
            var y = p.a, mo = p.b, d = p.c
            switch p.order {
            case .yearFirst: break
            case .dayFirst: (y, mo, d) = (p.c, p.b, p.a)
            case .unsure:
                guard let first = p.a > 12 ? true : p.b > 12 ? false : dayFirst else { return nil }
                (y, mo, d) = first ? (p.c, p.b, p.a) : (p.c, p.a, p.b)
            }
            guard (1...12).contains(mo), (1...31).contains(d), p.hour < 24, p.minute < 60, p.second < 60 else { return nil }
            if !p.timed {
                // (The first moment the day has: midnight, or what the clocks moved it to.)
                guard let noon = calendar.date(from: DateComponents(year: y, month: mo, day: d, hour: 12)) else { return nil }
                let back = calendar.dateComponents([.year, .month, .day], from: noon)
                return back.year == y && back.month == mo && back.day == d ? calendar.startOfDay(for: noon) : nil
            }
            guard let date = calendar.date(from: DateComponents(year: y, month: mo, day: d, hour: p.hour, minute: p.minute, second: p.second))
            else { return nil }
            let back = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
            return back.year == y && back.month == mo && back.day == d && back.hour == p.hour && back.minute == p.minute
                && back.second == p.second ? date : nil
        }

        enum Order { case yearFirst, dayFirst, unsure }

        /// A day's three numbers as written, which of them comes first, and the clock time after them (`day`). Nil: not
        /// written as a day is.
        static func shape(of s: String) -> (order: Order, a: Int, b: Int, c: Int, hour: Int, minute: Int, second: Int, timed: Bool)? {
            let u = Array(s.trimmingCharacters(in: .whitespaces).unicodeScalars)
            var i = 0
            func number(_ most: Int) -> (value: Int, digits: Int)? {
                var v = 0, n = 0
                while i < u.count, n < most, (48...57).contains(u[i].value) { v = v * 10 + Int(u[i].value - 48); i += 1; n += 1 }
                return n > 0 ? (v, n) : nil
            }
            guard let a = number(4), i < u.count else { return nil }
            let first = u[i]; i += 1
            guard let b = number(2), i < u.count else { return nil }
            let second = u[i]; i += 1
            guard let c = number(4) else { return nil }
            let order: Order
            if first == "年", second == "月" {
                guard a.digits == 4, c.digits <= 2 else { return nil }
                if i < u.count, u[i] == "日" || u[i] == "号" || u[i] == "號" { i += 1 }
                order = .yearFirst
            } else {
                guard first == second, first == "-" || first == "/" || first == "." else { return nil }
                if a.digits == 4, c.digits <= 2 { order = .yearFirst }
                else if c.digits == 4, a.digits <= 2 { order = first == "." ? .dayFirst : .unsure }
                else { return nil }
            }
            guard i < u.count else { return (order, a.value, b.value, c.value, 0, 0, 0, false) }
            guard u[i] == " " || u[i] == "T" || u[i] == "t" else { return nil }
            if u[i] == " " { while i < u.count, u[i] == " " { i += 1 } } else { i += 1 }
            guard let h = number(2), i < u.count, u[i] == ":" else { return nil }
            i += 1
            guard let m = number(2), m.digits == 2 else { return nil }
            var sec = 0
            if i < u.count, u[i] == ":" {
                i += 1
                guard let x = number(2), x.digits == 2 else { return nil }
                sec = x.value
            }
            guard i == u.count else { return nil }
            return (order, a.value, b.value, c.value, h.value, m.value, sec, true)
        }

        /// A day written so that it is the fifth of March or the third of May: "05/03/2026", "5-3-2026 14:10".
        static func isUnsure(_ s: String) -> Bool {
            guard let p = shape(of: s) else { return false }
            return p.order == .unsure && p.a <= 12 && p.b <= 12
        }

        /// What a day written with strokes says of which of its numbers is the day — "25/03/2026" the first, "03/25/2026"
        /// the second —, where it says: nil for one that could be either, and for any other writing.
        static func saysDayFirst(_ s: String) -> Bool? {
            // (Most times begin with their year: told at once.)
            let u = s.utf8
            guard u.count >= 8, !u.prefix(4).allSatisfy({ (48...57).contains($0) }) else { return nil }
            guard let p = shape(of: s), p.order == .unsure, (p.a > 12) != (p.b > 12) else { return nil }
            return p.a > 12
        }

        /// A time that says how far it is from UTC — "2026-10-25 02:30:00+01:00", "2026-10-25T00:30:00Z", "2026-10-25
        /// 02:30 +0100" — is that moment whatever this Mac's clock is set to: what this app writes in the hour the
        /// clocks give twice (`csv`), and what other programs write. With a "T" between the day and the time and no
        /// distance said, the clock's time, as `quick` reads it. Nil for anything else.
        func zoned(_ s: String) -> Date? {
            let u = Array(s.utf8)
            guard u.count >= 16, u[4] == 45, u[7] == 45, u[10] == 32 || u[10] == 84 || u[10] == 116, u[13] == 58 else { return nil }
            func number(_ r: Range<Int>) -> Int? {
                guard r.upperBound <= u.count, !r.isEmpty else { return nil }
                var v = 0
                for k in r { guard (48...57).contains(u[k]) else { return nil }; v = v * 10 + Int(u[k] - 48) }
                return v
            }
            guard let y = number(0..<4), let mo = number(5..<7), let d = number(8..<10), let h = number(11..<13), let mi = number(14..<16) else { return nil }
            var at = 16, sec = 0
            if at < u.count, u[at] == 58 {
                guard let v = number(17..<19) else { return nil }
                sec = v; at = 19
                // (Parts of a second, which no list of words needs.)
                if at < u.count, u[at] == 46 || u[at] == 44 {
                    var k = at + 1
                    while k < u.count, (48...57).contains(u[k]) { k += 1 }
                    guard k > at + 1 else { return nil }
                    at = k
                }
            }
            while at < u.count, u[at] == 32 { at += 1 }
            let zone = String(decoding: u[at...], as: UTF8.self)
            if zone.isEmpty {
                // (The clock's time written with a "T", or with parts of a second.)
                return quick(String(format: "%04d-%02d-%02d %02d:%02d:%02d", y, mo, d, h, mi, sec))
            }
            var away = 0
            if !["Z", "z", "UTC", "GMT"].contains(zone) {
                let z = Array(zone.utf8)
                guard z[0] == 43 || z[0] == 45, [3, 5, 6].contains(z.count), z.count != 6 || z[3] == 58 else { return nil }
                let digits = z.dropFirst().filter { $0 != 58 }
                guard digits.allSatisfy({ (48...57).contains($0) }), digits.count == 2 || digits.count == 4 else { return nil }
                let n = digits.map { Int($0 - 48) }
                let hours = n[0] * 10 + n[1], minutes = n.count == 4 ? n[2] * 10 + n[3] : 0
                guard hours <= 14, minutes < 60 else { return nil }
                away = (hours * 3600 + minutes * 60) * (z[0] == 45 ? -1 : 1)
            }
            var utc = Calendar(identifier: .gregorian)
            utc.timeZone = TimeZone(secondsFromGMT: 0)!
            guard sec < 60, let date = utc.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi, second: sec)) else { return nil }
            let back = utc.dateComponents([.year, .month, .day, .hour, .minute], from: date)
            guard back.year == y, back.month == mo, back.day == d, back.hour == h, back.minute == mi else { return nil }
            return date.addingTimeInterval(-Double(away))
        }

        /// The time as this app writes it, read from its digits (a formatter takes some 50 µs a time: most of the time
        /// a list of 16,000 took to be read). Nil for anything else, and for a time there is no such day or clock time
        /// for (30 February, an hour a change of clocks skips): the formatter says what that is, as it did.
        func quick(_ s: String) -> Date? {
            let u = Array(s.utf8)
            guard u.count == 16 || u.count == 19, u[4] == 45, u[7] == 45, u[10] == 32, u[13] == 58, u.count == 16 || u[16] == 58 else { return nil }
            func number(_ r: Range<Int>) -> Int? {
                var v = 0
                for k in r { guard (48...57).contains(u[k]) else { return nil }; v = v * 10 + Int(u[k] - 48) }
                return v
            }
            guard let y = number(0..<4), let mo = number(5..<7), let d = number(8..<10), let h = number(11..<13), let mi = number(14..<16),
                  let sec = u.count == 19 ? number(17..<19) : 0,
                  let date = calendar.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi, second: sec))
            else { return nil }
            let back = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
            return back.year == y && back.month == mo && back.day == d && back.hour == h && back.minute == mi && back.second == sec ? date : nil
        }
    }

    /// A line's first column, and whether another follows: between quotes (a quote in it written twice, as a CSV
    /// has it), or up to the first separator.
    static func firstField(of line: String, separators: Set<Character>) -> (field: String, more: Bool) {
        guard line.hasPrefix("\"") else {
            guard let cut = line.firstIndex(where: { separators.contains($0) }) else { return (line, false) }
            return (String(line[..<cut]), true)
        }
        var field = ""
        var i = line.index(after: line.startIndex)
        while i < line.endIndex {
            let next = line.index(after: i)
            if line[i] != "\"" {
                field.append(line[i])
                i = next
            } else if next < line.endIndex, line[next] == "\"" {
                field.append("\"")
                i = line.index(after: next)
            } else {
                // (Another column where a separator follows the closing quote — not the rest of a sentence.)
                let rest = line[next...].drop { $0 == " " }
                return (field, rest.first.map { separators.contains($0) } ?? false)
            }
        }
        return (field, false)
    }

    /// A line's first column, as `firstField` reads it — but a line that begins with a quote no mark follows is a sentence
    /// that begins so ("\"Sophie,attends\" dit-elle"), not a column between quotes: the whole line.
    static func firstColumn(of line: String, marks: Set<Character>) -> String {
        let (field, more) = firstField(of: line, separators: marks)
        if !more, let end = quoteEnd(line), !line[end...].trimmingCharacters(in: .whitespaces).isEmpty { return wholeLine(line) }
        return field
    }

    /// A file's text: UTF-8, or UTF-16 where its first bytes say so (a spreadsheet's "Unicode text") — or where they do
    /// not, and its bytes are those of UTF-16: every other one of them nothing, in a text of Latin letters. (Read as
    /// UTF-8, such a file's words were saved with a character of nothing between their letters — "T\0e\0r\0m" —, three
    /// of them "imported". The review of e2174df, H12.)
    /// Else the bytes a spreadsheet of before UTF-8 writes, where they are those: Windows' Western letters ("café", its
    /// "é" one byte), or its Chinese. Bytes that are no text this reads are read as nothing: no word is made of them
    /// (`parse` leaves out a word with a character that was not read).
    ///
    /// A text is what most of it says it is. One in UTF-8 with a byte damaged, or its last letter cut short, is UTF-8
    /// still (`isDamagedUTF8`): the word it is in is left out, and counted, and the others are read. And a byte of nothing
    /// or two strayed into a text — what a disk padded its end with, a letter's place — do not make it none.
    public static func text(of data: Data) -> String {
        let first = [UInt8](data.prefix(3))
        if first.starts(with: [0xFF, 0xFE]) || first.starts(with: [0xFE, 0xFF]), let text = String(data: data, encoding: .utf16) { return text }
        var data = data
        if data.contains(0) {
            if let text = unmarkedUTF16(data) { return text }
            data = data[..<(data.lastIndex { $0 != 0 }.map { data.index(after: $0) } ?? data.startIndex)]
            // (More of them than strayed in: bytes of another kind.)
            guard data.lazy.filter({ $0 == 0 }).count * 8 < data.count else { return "" }
        }
        if let text = String(data: data, encoding: .utf8) { return text }
        let lenient = String(decoding: data, as: UTF8.self)
        if first == [0xEF, 0xBB, 0xBF] || isDamagedUTF8(lenient) { return lenient }
        return legacy(data) ?? lenient
    }

    /// Bytes read as UTF-8 as far as they are that, one that makes no character as U+FFFD: a text in UTF-8, damaged — not
    /// one in other bytes, of which a pair makes such a character by chance. It has more letters of a list's — with an
    /// accent, of a phonetic alphabet, Chinese — than bytes that make none; or, of any alphabet, four times as many. (By
    /// chance two bytes of Chinese as Windows writes it make a letter one time in five, a Greek one or a Hebrew one as
    /// often as one with an accent: of 20,000 such lists of one or two words by chance, 0.2% pass for damaged UTF-8; of
    /// eight, none.)
    static func isDamagedUTF8(_ lenient: String) -> Bool {
        var letters = 0, good = 0, bad = 0
        for u in lenient.unicodeScalars where u.value >= 0x80 {
            if u.value == 0xFFFD { bad += 1; continue }
            good += 1
            if u.value >= 0x800 || (0xC0..<0x300).contains(u.value) { letters += 1 }
        }
        return letters > bad || good >= 4 * bad
    }

    /// UTF-16 with nothing before it to say which of a character's two bytes comes first: the order in which the text's
    /// plain characters — its Latin letters, its marks, its line ends — have nothing as their other byte. A quarter of its
    /// characters at least are such, in a list of words (all of them, in a text of a few characters: a byte of nothing
    /// strayed into six others is no such text), and four times as many as have nothing as their first byte the other
    /// way. Nil: neither order makes a text of it — a character of nothing, one not read, a control.
    static func unmarkedUTF16(_ data: Data) -> String? {
        guard data.count >= 2, data.count % 2 == 0 else { return nil }
        let head = data.prefix(1 << 16)
        var even = 0, odd = 0
        for (i, b) in head.enumerated() where b == 0 { if i % 2 == 0 { even += 1 } else { odd += 1 } }
        // (Little-endian: a plain character's second byte is the one that is nothing.)
        let order: String.Encoding = odd > even ? .utf16LittleEndian : .utf16BigEndian
        let plain = max(even, odd), units = head.count / 2
        guard plain >= 4 * min(even, odd), plain * 4 >= units, units >= 8 || plain == units,
              let text = String(data: data, encoding: order),
              !text.unicodeScalars.contains(where: { u in
                  u.value == 0xFFFD || u.value == 0xFFFE
                      || (u.value < 0x20 && u.value != 9 && u.value != 10 && u.value != 13) || (0x7F...0x9F).contains(u.value)
              }) else { return nil }
        return text
    }

    /// A text in the bytes of before UTF-8, told by how its bytes past ASCII stand. One alone is a Western letter as
    /// Windows writes it (code page 1252: "café"), and so are two between letters ("créée"); three or more together, or
    /// two with no letter on either side (a field of one character), are Chinese as Windows writes it (GB 18030, two
    /// bytes a character). Read as what most of its runs are. Nil: bytes that one has no character for.
    ///
    /// The letters with an accent and the phonetic ones that Chinese Windows writes are its own too, whatever stands
    /// beside them: "é", "è", "ê", "à", "ù" and most of pinyin's are 0xA8 and a byte ("¨¦" in the West, where no accent
    /// stands alone); "â", "ç", "ô", "œ" and most of the phonetic alphabet are four bytes, the second and the fourth of
    /// them a digit's. (Two bytes between two letters, they made a list of French words Western: "¨¦t¨¦" for "été".)
    static func legacy(_ data: Data) -> String? {
        let bytes = [UInt8](data)
        func letter(_ i: Int) -> Bool { bytes.indices.contains(i) && ((65...90).contains(bytes[i]) || (97...122).contains(bytes[i])) }
        var western = 0, chinese = 0, i = 0
        while i < bytes.count {
            guard bytes[i] >= 0x80 else { i += 1; continue }
            func at(_ k: Int, _ r: ClosedRange<UInt8>) -> Bool { i + k < bytes.count && r.contains(bytes[i + k]) }
            if bytes[i] == 0xA8, at(1, 0xA1...0xC0) { chinese += 1; i += 2; continue }
            if at(0, 0x81...0x84), at(1, 0x30...0x39), at(2, 0x81...0xFE), at(3, 0x30...0x39) { chinese += 1; i += 4; continue }
            var j = i
            while j < bytes.count, bytes[j] >= 0x80 { j += 1 }
            if j - i == 1 || (j - i == 2 && (letter(i - 1) || letter(j))) { western += 1 } else { chinese += 1 }
            i = j
        }
        guard western + chinese > 0 else { return nil }
        // (No character of a kind no text has: one not read, a private one, a control of the second hundred.)
        func whole(_ text: String?) -> String? {
            guard let text, !text.unicodeScalars.contains(where: { $0.value == 0xFFFD || (0xE000...0xF8FF).contains($0.value) || (0x80...0x9F).contains($0.value) })
            else { return nil }
            return text
        }
        if chinese > western {
            let gb = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
            return whole(String(data: data, encoding: gb))
        }
        return whole(String(data: data, encoding: .windowsCP1252))
    }

    /// The longest word or expression kept in the history.
    public static let longest = 80
    /// The longest kept in the saved words (a sentence may be saved), and read back from a file this app wrote.
    public static let longestSaved = 2000
    /// The longest taken from another's file as a word or an expression.
    public static let longestRead = 200

    /// A word or an expression of another's file: letters, of no more than that length.
    static func isWord(_ w: String) -> Bool { !w.isEmpty && w.count <= longestRead && w.contains(where: \.isLetter) }

    /// The starred words as a CSV a spreadsheet opens as it is (with the mark that says UTF-8): word, when it was
    /// added, the language it was saved in (where that is known).
    /// The time is the clock's with how far that is from UTC — "2026-10-25 02:30:00+01:00" —: the moment it was, read
    /// back as that moment wherever the file is read. (Written as the clock's time alone, a backup read on a Mac in
    /// another time zone — or on this one after a journey — put every word hours away from when it was saved, and
    /// words saved in the hour the clocks give twice in another order. Only that hour's second time was written with
    /// its distance: the review of 002d542, G11; every time is, since the review of e2174df, H11.) A file written
    /// before, its times the clock's alone, is read as before: at this Mac's clock.
    public static func csv(_ items: [(word: String, time: Date, language: String?)]) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        func clock(_ t: Date) -> String {
            let away = f.timeZone.secondsFromGMT(for: t)
            return f.string(from: t) + String(format: "%@%02d:%02d", away < 0 ? "-" : "+", abs(away) / 3600, abs(away) % 3600 / 60)
        }
        func quoted(_ s: String) -> String {
            s.contains(where: { $0 == "," || $0 == "\"" || $0.isNewline }) || s.hasPrefix(" ") || s.hasSuffix(" ")
                ? "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : s
        }
        // (Every field so: a language kept as a list said it — "English" and "US" on two lines, "Français, Canada" — was
        // written bare, and read back as two words, or as "Français". F08)
        return "\u{FEFF}word,added,language\n" + items.map { quoted($0.word) + "," + clock($0.time) + "," + quoted($0.language ?? "") + "\n" }.joined()
    }
}
