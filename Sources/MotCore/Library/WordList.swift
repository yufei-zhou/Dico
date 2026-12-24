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
        let language = none.contains(lower) ? nil : names[lower] ?? code(lower) ?? qualified(lower) ?? joined(lower)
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

    /// As names are compared: in lower case, its full-width forms — "（", "，", "ＥＮ", the wide space — as the plain ones.
    /// ("英语（美国）" was no language: its bracket parted nothing. G01)
    private static func plain(_ s: String) -> String {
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
        public init() {}
    }

    /// - Parameter wholeLines: a text file of one expression a line, each taken as it is written: its commas, semicolons and
    ///   quotes are part of it ("I came, I saw, I conquered.", "\"I agree,\" she replied."); only a tab parts columns.
    /// - Parameter mark: the one mark that parts the file's columns — a TSV's tab, a CSV's comma (`csvMark`), a text file's
    ///   (`columnMark`): a column's other marks are its own ("Yes, please⇥好的" is "Yes, please", not "Yes": B05). Nil: the
    ///   tabs of a text that has one on every line (a TSV however it is read); else a comma, a tab or a semicolon, whichever
    ///   comes first on the line.
    public static func parse(text: String, wholeLines: Bool = false, mark: Character? = nil) -> Parsed {
        let text = text.replacingOccurrences(of: "\u{FEFF}", with: "")
        var out = Parsed()
        // A line each — read as columns, the lines a CSV has: a field between quotes holds marks and line ends of its own
        // ("apple,\"a fruit,⏎often red\"" is apple, and "often red\"" was a second word: the review of 3785dec, C02).
        // (Parted by the mark the file says, a field between quotes is one after that mark: "apple|\"first⏎second\"" is
        // apple — "second\"" was a word, a quote opened only after a comma, a semicolon or a tab. F09)
        let read = wholeLines ? (lines: physicalLines(of: text), broken: 0, notes: 0) : records(of: text, marks: mark.map { [$0] } ?? defaultMarks)
        let lines = read.lines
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
            if let named = header(lines[h], marks: marks, next: next, below: Array(lines[(h + 1)...].lazy.filter { !blank($0) }.prefix(evidence))) {
                rest = lines[(h + 1)...]
                if !wholeLines {
                    columns = named
                    out.unread = named.unread
                    // (Parted by the mark that parts the names: a word this app saved may hold a semicolon — "Merci; à demain".)
                    if mark == nil, named.mapped, let m = named.mark { dataMarks = [m] }
                }
            }
        }
        var seen = Set<String>()
        // (Made once for the file: one a row took most of the time a long list was read in.)
        let reader = TimeReader()
        for line in rest where !blank(line) {
            let fields = wholeLines ? [] : Self.fields(of: line, marks: dataMarks)
            func at(_ i: Int?) -> String { i.map { fields.indices.contains($0) ? fields[$0].trimmingCharacters(in: .whitespacesAndNewlines) : "" } ?? "" }
            // (A line taken whole is read as it is written, its quotes and all: "\"I agree,\" she replied." was cut at its
            // closing quote, as a CSV's first column — "I agree,". A04)
            let w = (wholeLines ? wholeLine(line) : firstColumn(of: line, marks: dataMarks)).trimmingCharacters(in: .whitespacesAndNewlines)
            if w.isEmpty {
                // (What another column holds, with no word: said, not lost without a word.)
                if fields.dropFirst().contains(where: { !blank($0) }) { out.skipped += 1 }
                continue
            }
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
            if !when.isEmpty, time == nil { out.undated += 1 }
            out.items.append(Parsed.Item(word: w, time: time, language: language))
        }
        return out
    }

    /// What a first line that names the columns says: the word is the first; when it was added, its language — in the
    /// columns so named, if any —; and the mark that parts them.
    struct Columns: Equatable {
        var time: Int?, language: Int?
        var mark: Character?
        /// Columns named as no list names its columns (`Parsed.unread`), as written.
        var unread: [String] = []
        /// More than the word is read.
        var mapped: Bool { time != nil || language != nil }
    }
    static let wordNames: Set<String> = ["word", "words", "headword", "mot", "mots"]
    static let otherWordNames: Set<String> = ["term", "terms", "expression", "expressions", "vocabulary", "vocab", "entry", "lemma",
                                              "terme", "termes", "词语", "生词", "词汇"]
    static let timeNames: Set<String> = ["added", "date", "time", "date added", "ajouté", "ajoute", "添加时间", "时间", "日期", "收藏时间"]
    static let languageNames: Set<String> = ["language", "lang", "langue", "语言", "语种"]
    /// Other columns lists have.
    static let otherNames: Set<String> = [
        "meaning", "meanings", "definition", "definitions", "def", "defn", "translation", "translations", "note", "notes",
        "example", "examples", "sentence", "sense", "senses", "gloss", "comment", "comments", "context", "source", "tags", "tag",
        "pos", "part of speech", "phonetic", "phonetics", "pronunciation", "ipa", "chinese", "english", "french",
        "sens", "définition", "traduction", "exemple", "exemples", "remarque", "remarques", "phrase",
        "释义", "意思", "解释", "定义", "翻译", "例句", "备注", "笔记", "词性", "音标", "中文", "英文", "法文", "来源", "标签",
    ]

    static func blank(_ line: String) -> Bool { line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// A text file of words as the window imports it: a TSV's columns parted by its tabs only, a CSV's by its one mark
    /// (`csvMark`) — the commas and semicolons in a column are its own ("Yes, please⇥好的" was saved as "Yes", and
    /// "Oui, volontiers" and "Oui, merci" as one "Oui": B05); another text file as its `layout` says, one that could be
    /// either read as `columns` says (nil: each line whole).
    public static func parse(file text: String, extension ext: String, columns: Bool? = nil) -> Parsed {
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
            let chinese = ["单词", "词条"].contains(w)
            if chinese, !more {
                guard !(next?.contains(where: { WordAt.isCJK(String($0)) }) ?? false) else { return nil }
                return Columns(mark: nil)
            }
            guard more else { continue }
            let written = fields(of: line, marks: [m]).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            let names = written.map { $0.lowercased() }, keys = written.map(columnKey)
            let wordFirst = chinese || wordNames.contains(w) || otherWordNames.contains(w)
            if wordFirst, let borne = borneOut(keys, by: below, mark: m) {
                let unread = keys.indices.dropFirst().filter { $0 != borne.time && $0 != borne.language && !keys[$0].isEmpty && !isColumnName(written[$0]) }
                return Columns(time: borne.time, language: borne.language, mark: m, unread: unread.map { written[$0] })
            }
            // ("term", "expression"…: a list's word too, with every other column named as lists name theirs — "term,added,
            // language,meaning".)
            guard chinese || wordNames.contains(w)
                    || (otherWordNames.contains(w) && names.dropFirst().allSatisfy(isColumnName)) else { continue }
            // (Four words or more are no column's name: "word,a single unit of language", "Word, this is a line" are a
            // list's first line.)
            if names.dropFirst().contains(where: { !isColumnName($0) && $0.split(whereSeparator: \.isWhitespace).count >= 4 }) { return nil }
            // (A list names its word's column once: "Words, words, words" is a line of the list — it was its header, and
            // only "To be or not to be" was kept. F10, the review of 9dcfabb)
            if keys.dropFirst().contains(where: { wordNames.contains($0) || otherWordNames.contains($0) || ["单词", "词条"].contains($0) }) { return nil }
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
            let time = keys.indices.dropFirst().first { timeNames.contains(keys[$0]) }
            let language = keys.indices.dropFirst().first { languageNames.contains(keys[$0]) }
            let unread = keys.indices.dropFirst().filter { $0 != time && $0 != language && !keys[$0].isEmpty && !isColumnName(written[$0]) }
            return Columns(time: time, language: language, mark: m, unread: unread.map { written[$0] })
        }
        return nil
    }

    /// How many of the lines under a first line are looked at to tell whether they bear its columns out.
    static let evidence = 40

    /// The columns a first line names as a list names its languages or its dates, where the lines under it have such a
    /// column: something in it on one line at least, and on most of those lines a language — however it is said, or
    /// said not to be known — or a date. Nil: no such column, or the lines do not bear it out.
    static func borneOut(_ keys: [String], by below: [String], mark: Character) -> (time: Int?, language: Int?)? {
        let time = keys.indices.dropFirst().first { timeNames.contains(keys[$0]) }
        let language = keys.indices.dropFirst().first { languageNames.contains(keys[$0]) }
        guard time != nil || language != nil, !below.isEmpty else { return nil }
        let rows = below.map { fields(of: $0, marks: [mark]).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) } }
        func holds(_ i: Int?, _ good: (String) -> Bool) -> Bool? {
            guard let i else { return nil }
            let said = rows.compactMap { $0.indices.contains(i) && !$0[i].isEmpty ? $0[i] : nil }
            guard !said.isEmpty else { return nil }
            return said.filter(good).count * 2 > said.count
        }
        let languages = holds(language) { LanguageTag.read($0).language != nil || LanguageTag.saysNone($0) }
        let reader = time == nil ? nil : TimeReader()
        let times = holds(time) { reader?.read($0) != nil }
        // (One of the two borne out, and neither belied: a column of dates under "language" is no list's.)
        guard languages == true || times == true, languages != false, times != false else { return nil }
        return (time, language)
    }

    /// A column's name, as lists name them — a stop or a colon after it, or what is between brackets, aside: "def.",
    /// "meaning (e.g.)", "释义：".
    static func isColumnName(_ name: String) -> Bool {
        let n = columnKey(name)
        return !n.isEmpty && (wordNames.contains(n) || ["单词", "词条"].contains(n) || timeNames.contains(n) || languageNames.contains(n)
            || otherNames.contains(n))
    }

    /// A column's name as names are compared, to tell a header and to bind its columns alike: in lower case, without the
    /// quotes around it, what is between brackets after it, nor a stop or a colon at its end — "Language (ISO)",
    /// "\"added\"", "langue :", "语言（代码）", "date [ISO]" are language, added, langue, 语言, date (F07).
    static func columnKey(_ name: String) -> String {
        let quotes = CharacterSet(charactersIn: "\"'“”‘’«»「」")
        var n = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().trimmingCharacters(in: quotes)
        if let open = n.firstIndex(where: { "([（【".contains($0) }), open > n.startIndex { n = String(n[..<open]) }
        return n.trimmingCharacters(in: CharacterSet(charactersIn: " .:：。").union(.whitespaces).union(quotes))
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

    /// A line taken whole: up to a tab (the one mark that parts columns then); a line that is one field between quotes,
    /// as a CSV writes it ("\"Yes, please.\""), without them.
    public static func wholeLine(_ line: String) -> String {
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
        // (A field between quotes over several lines is in one: C02.)
        let all = logicalLines(of: text.replacingOccurrences(of: "\u{FEFF}", with: ""))
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard all.count >= 2 else { return (.lines, nil) }
        // A first line that names the columns — "headword,meaning" — says the file is of columns, parted by its mark: as
        // `header` reads it, the line a list's words are read after. ("Word, what does it mean?" was taken for a list
        // headed "Word": "Word" and "Yes" were all that were kept of two sentences. E02)
        var lines = all
        var named: Character?
        if let h = header(all[0], next: all[1], below: Array(all.dropFirst().prefix(evidence))) {
            named = h.mark
            lines.removeFirst()
        }
        guard !lines.isEmpty else { return (.lines, nil) }
        if lines.allSatisfy({ $0.contains("\t") }) { return (.columns, "\t") }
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

        func read(_ s: String) -> Date? {
            let s = s.trimmingCharacters(in: .whitespaces)
            if let d = quick(s) { return d }
            if let d = zoned(s) { return d }
            for f in formatters { if let d = f.date(from: s) { return d } }
            return nil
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

    /// A file's text: UTF-8, or UTF-16 where its first bytes say so (a spreadsheet's "Unicode text").
    public static func text(of data: Data) -> String {
        let first = [UInt8](data.prefix(2))
        if first == [0xFF, 0xFE] || first == [0xFE, 0xFF], let text = String(data: data, encoding: .utf16) { return text }
        return String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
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
    /// The time is the clock's, which a spreadsheet reads as a time. In the hour that comes twice the night the clocks
    /// go back, the clock's time names two moments: the one it is not read as is written with how far it is from UTC
    /// — "2026-10-25 02:30:00+01:00" — and read back as the moment it was. (Both read as the first: a word saved in the
    /// second hour came back an hour early. The review of 002d542, G11.)
    public static func csv(_ items: [(word: String, time: Date, language: String?)]) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        let reader = TimeReader()
        func clock(_ t: Date) -> String {
            let said = f.string(from: t)
            if let back = reader.quick(said), abs(back.timeIntervalSince(t)) < 1 { return said }
            let away = f.timeZone.secondsFromGMT(for: t)
            return said + String(format: "%@%02d:%02d", away < 0 ? "-" : "+", abs(away) / 3600, abs(away) % 3600 / 60)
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
