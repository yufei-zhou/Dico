import Foundation
import NaturalLanguage

/// What the columns of a list are where its first line does not name them as every list does ("word,meaning"): a first
/// line told by the lines under it — "Front,Back", "英文,中文", "No.,Word,Meaning" —, and a list with no such line whose
/// first columns hold no words, as the translations Google Translate saves.
extension WordList {
    // MARK: Names

    /// Names of the column of words that may be a list's words too: read so only where the lines under them say that they
    /// are names (`told`). A language's name is another: "English", "法语" (`wordRank`).
    static let frontNames: Set<String> = [
        "front", "recto", "question", "questions", "text", "texte", "phrase", "phrases", "sentence", "sentences", "item", "items", "original",
        "name", "title", "vocable", "vocabulaire",
        "词", "詞", "字词", "字詞", "单字", "單字", "生字", "词组", "詞組", "短语", "短語", "句子", "表达", "表達", "原文", "原词", "原詞", "正面",
        "问题", "問題", "名称", "名稱", "标题", "標題", "内容", "內容", "条目", "條目",
    ]
    /// Names of other columns lists have, beside `otherNames`: no word's, and nothing read of them.
    static let moreNames: Set<String> = [
        "back", "verso", "answer", "answers", "explanation", "explanations", "description", "synonym", "synonyms", "antonym", "antonyms", "usage",
        "etymology", "hint", "extra", "category", "categories", "type", "level", "class", "cefr", "gender", "plural", "book", "lesson", "unit",
        "chapter", "section", "deck", "topic", "theme", "group", "status", "score", "audio", "image", "picture", "link", "url",
        "no", "nr", "n°", "nº", "№", "#", "num", "number", "id", "index", "rank", "order", "count", "freq", "frequency",
        "réponse", "réponses", "explication", "synonyme", "synonymes", "antonyme", "antonymes", "catégorie", "niveau", "genre", "pluriel", "leçon",
        "chapitre", "unité", "thème", "statut", "prononciation", "phonétique", "numéro", "rang", "fréquence",
        "背面", "答案", "说明", "說明", "注释", "註釋", "读音", "讀音", "发音", "發音", "同义词", "同義詞", "反义词", "反義詞", "近义词", "近義詞",
        "用法", "分类", "分類", "类别", "類別", "类型", "類型", "等级", "等級", "级别", "級別", "难度", "難度", "课", "課", "课次", "課次", "单元",
        "單元", "章节", "章節", "分组", "分組", "状态", "狀態", "图片", "圖片", "链接", "鏈接", "序号", "序號", "编号", "編號", "排名", "次数", "次數",
        "频率", "頻率", "词频", "詞頻",
    ]
    /// Names of the column of what the words mean, which no word of a list is said to mean: "Name,Meaning", "Front,释义".
    static let meaningNames: Set<String> = ["meaning", "meanings", "definition", "definitions", "释义", "釋義", "解释", "解釋", "意思", "含义", "含義",
                                            "定义", "定義", "翻译", "翻譯", "译文", "譯文", "词义", "詞義"]
    /// What stands between a name and what says more of it: "word or phrase", "words to learn", "meaning in Chinese", "sens du mot".
    private static let joints: Set<String> = ["/", "&", "+", "or", "and", "in", "of", "to", "for", "with", "from", "ou", "et", "en", "du", "de", "des",
                                              "à", "pour"]
    /// Names that French puts before what says more of them: "mot nouveau", "définition anglaise".
    private static let firstNames: Set<String> = ["mot", "mots", "terme", "termes", "sens", "définition", "definition", "traduction", "exemple", "exemples"]

    /// A name that lists give a column, whichever: the word's, another's, a language's own ("English").
    static func isNamed(_ key: String) -> Bool {
        guard !key.isEmpty, key.utf8.count <= longestName else { return false }
        return isWordName(key) || isColumnName(key) || frontNames.contains(key) || moreNames.contains(key) || meaningNames.contains(key)
            || LanguageTag.named(key) != nil
    }

    /// The name that a column's name of several words comes down to: "new word", "word or phrase", "mot français", "英语单词"
    /// to the word's; "Chinese meaning", "meaning of the word", "example sentence", "例句翻译" to another's. Itself where it
    /// comes down to none.
    static func head(_ key: String) -> String {
        guard key.utf8.count <= longestName, !isNamed(key) else { return key }
        if let last = key.last, WordAt.isCJK(String(last)) {
            // (Chinese puts it last, with nothing between: the longest name this one ends with, of two characters or more.)
            return (1..<max(1, key.count - 1)).lazy.map { String(key.dropFirst($0)) }.first(where: isNamed) ?? key
        }
        var words: [String] = []
        for w in key.replacingOccurrences(of: "/", with: " / ").split(separator: " ").map(String.init) {
            if joints.contains(w) { break }
            if LanguageTag.named(w) == nil, !w.allSatisfy(\.isNumber) { words.append(w) }
        }
        guard let first = words.first, let last = words.last, words.count <= 3 else { return key }
        if isNamed(last), !frontNames.contains(last) { return last }
        // ("Example sentence" is an example; "source text" is the text.)
        if let other = words.first(where: { $0 != "source" && isNamed($0) && !isWordName($0) && !frontNames.contains($0) }) { return other }
        return isNamed(last) ? last : firstNames.contains(first) ? first : key
    }

    /// How surely a column's name says that it is the words': 0, as every list names them ("word", "mot", "单词", "term"); 1, in
    /// more words than that ("new word", "word/phrase", "英语单词"); 2, by a name that may as well be one of the words
    /// ("Front", "Text"; "English" — not "Chinese", which is what they mean). Nil: another column's name, or none.
    static func wordRank(_ key: String) -> Int? {
        guard key.utf8.count <= longestName else { return nil }
        if isWordName(key) { return 0 }
        if parts(of: key).contains(where: isWordName) { return 1 }
        if let language = LanguageTag.named(key) { return language == "zh" ? nil : 2 }
        if frontNames.contains(key) { return 2 }
        let name = head(key)
        // ("Chinese word", "中文单词": what the words mean, once more.)
        guard name != key, !["chinese", "chinois", "中文", "汉语", "漢語"].contains(where: key.contains) else { return nil }
        return isWordName(name) ? 1 : frontNames.contains(name) ? 2 : nil
    }

    /// The longest name of a column. (A cell of a million characters is asked nothing.)
    private static let longestName = 80

    // MARK: What the lines hold

    /// What a cell holds, by the look of it: nothing; no letter — a number, a mark —; a day; a sound written out
    /// ("[ˈæpl]"); Chinese; or other writing.
    enum Kind { case nothing, figures, day, sound, chinese, writing }

    static func kind(of cell: String, _ reader: TimeReader) -> Kind {
        guard !cell.isEmpty else { return .nothing }
        if cell.contains(where: \.isNumber), reader.read(cell) != nil || TimeReader.isUnsure(cell) || saysDay(cell) { return .day }
        guard cell.contains(where: \.isLetter) else { return .figures }
        if (cell.hasPrefix("[") && cell.hasSuffix("]")) || (cell.hasPrefix("/") && cell.hasSuffix("/")) { return .sound }
        return isChinese(cell) ? .chinese : .writing
    }

    private static func isChinese(_ s: String) -> Bool { s.contains { WordAt.isCJK(String($0)) } }

    /// A day as `TimeReader` does not read it: its month in letters, "Mar 5, 2026", "1er mars 2026", "March 5, 2026 2:10 PM" —
    /// one word, a year, and a number beside it —; or with the hours of half a day, "3/5/26 2:10 PM".
    private static func saysDay(_ cell: String) -> Bool {
        let parts = cell.split(whereSeparator: { !$0.isLetter && !$0.isNumber }), numbers = parts.filter { $0.first?.isNumber ?? false }
        switch parts.filter({ !$0.contains(where: \.isNumber) && !["am", "pm"].contains($0.lowercased()) }).count {
        case 0: return numbers.count > 2
        case 1: return numbers.count > 1 && numbers.contains { $0.count == 4 && ($0.hasPrefix("19") || $0.hasPrefix("20")) }
        default: return false
        }
    }

    /// What a column holds: what nine in ten of its cells that say something do; Chinese, where three in four of them have
    /// some, or writing, where no more than one in four has. Nil: some of each.
    static func kind(of cells: [String], _ reader: TimeReader) -> Kind? {
        let kinds = cells.map { kind(of: $0, reader) }.filter { $0 != .nothing }
        guard !kinds.isEmpty else { return .nothing }
        func count(_ k: Kind) -> Int { kinds.lazy.filter { $0 == k }.count }
        if let k = [Kind.figures, .day, .sound].first(where: { count($0) * 10 >= kinds.count * 9 }) { return k }
        let chinese = count(.chinese)
        return chinese * 4 >= kinds.count * 3 ? .chinese : chinese * 4 <= kinds.count ? .writing : nil
    }

    /// The first lines of a list, as many as tell what its columns hold, as rows of cells. (Of a line of a million characters,
    /// as much as a line has.)
    static func rows(of lines: some Sequence<String>, mark: Character) -> [[String]] {
        lines.prefix(evidence).map { line in
            fields(of: String(line.prefix(4000)), marks: [mark]).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        }
    }

    /// What the rows say in one column, where they say something.
    static func cells(_ column: Int, of rows: [[String]]) -> [String] {
        rows.compactMap { $0.indices.contains(column) && !$0[column].isEmpty ? $0[column] : nil }
    }

    /// Languages, on three of its lines in four that say something: by their names — or, `codes`, by their codes too.
    private static func areLanguages(_ cells: [String], codes: Bool = true) -> Bool {
        !cells.isEmpty && cells.filter { LanguageTag.named($0, codes: codes) != nil }.count * 4 >= cells.count * 3
    }

    // MARK: A first line of names

    /// A first line that names its columns in other words than every list does — "Front,Back", "English,Chinese",
    /// "生词,读音,释义", "No.,Word,Meaning" —, told from a line of the list by what stands under it. Most of its names are ones
    /// that lists give a column (`isNamed`), one of them the word's (`wordRank`), another not — fewer where little else can
    /// be meant: "Word" beside numbers or, with capitals, above small letters; "单词" above words that are not Chinese —;
    /// and one of its columns at least says that it is a name:
    ///  - the lines hold there what the name is not: numbers under "No." (two or more under a name not known, or under
    ///    nothing: a spreadsheet's own), languages under "From", Chinese under "Back", none under "英文";
    ///  - or its names begin with a capital each, and hardly a line does under one of them ("Front,Back" above "chat,cat");
    ///  - or they are languages', and the columns are in those ("French,English");
    ///  - or one is the name of what the words mean, which is no meaning of the name beside it ("Name,释义");
    ///  - or what stands before "Word" says the same on line after line: what the words are filed under ("Lektion,Word").
    /// And where the first column counts the lines, and not this one, it is none of them, whatever its names are.
    ///
    /// A line of which that is not so is one of the list, whatever it looks like: a word lost is worse than a name saved
    /// for one. "front,back" may be above "hot,cold", "English,Chinese" above "apple,banana", two words a line, "phrase,
    /// sentence" above "chat,猫", and "句子,sentence" above "书,book" is a word and what it means.
    ///
    /// (Such first lines were saved as a word of the list — "Front", "英文", "生词" —, and where the words' column is not the
    /// first, that was read for them: a numbered list gave its "序号" and no word. The review of 5114d87, C6 and C11.)
    static func told(_ written: [String], _ keys: [String], by below: [String], mark: Character) -> Columns? {
        guard written.allSatisfy({ $0.utf8.count <= longestName }) else { return nil }
        // (The first line said again further on is none of its lines.)
        let rows = rows(of: below, mark: mark).filter { $0 != written }
        guard rows.filter({ $0.count > 1 }).count * 2 > rows.count, !isLine(written, keys, above: rows) else { return nil }
        let reader = TimeReader(), under = keys.indices.map { cells($0, of: rows) }, holds = under.map { kind(of: $0, reader) }
        let numbers = holds.map { $0 == .figures || $0 == .day || $0 == .sound }
        // (The words are words: "Item" above numbers is no name of theirs.)
        let ranks = keys.indices.map { numbers[$0] || holds[$0] == .nothing ? nil : wordRank(keys[$0]) }
        let best = ranks.compactMap { $0 }.min() ?? 3
        // (Its own cell a name, or none beside the name of words: a number left out, or "?", says less.)
        let counted = under[0].count > 1 && holds[0] == .figures && !written[0].contains(where: \.isNumber)
            && (best < 2 || written[0].contains(where: \.isLetter) || isNamed(keys[0]))
        guard let word = ranks.firstIndex(of: best) ?? (counted ? holds.indices.first { !numbers[$0] && holds[$0] != .nothing } : nil)
        else { return nil }
        // (Under which the words are filed: "Lesson", "Level".)
        let strong = isStrongWordName(keys[word]), filed = strong && Set(under[0]).count * 3 <= under[0].count * 2
            && Set(under[word]).count > Set(under[0]).count
        let tongues = keys.map { LanguageTag.named($0) }, said = tongues.compactMap { $0 }
        var known = 0, unknown = 0, numbered = false, borne = false, languages: Int?
        for i in keys.indices {
            // (What is named "Chinese" is in it, what is named "French" is not.)
            if let t = tongues[i], holds[i] == (["zh", "ja", "ko"].contains(t) ? .writing : .chinese) { return nil }
            // (No name: a spreadsheet's own numbers, or a column nobody named.)
            guard !written[i].isEmpty else { continue }
            let own = kind(of: written[i], reader), named = i == word || isNamed(head(keys[i]))
            // (What names a column is no day, no "x" — "序" is a name — and no "n/a", and is not said under it.)
            guard named || !(own == .day || own == .sound || (own != .chinese && written[i].filter(\.isLetter).count < 2) || saysNothing(keys[i])),
                  i == word || !under[i].contains(written[i]) else { return nil }
            let speaks = i != word && areLanguages(under[i])
            if named { known += 1 } else if !numbers[i], !speaks { unknown += 1 }
            if numbers[i], named || under[i].count > 1 { numbered = true }
            if speaks || (holds[i] == .chinese && own != .chinese) || (holds[i] == .writing && own == .chinese) || tongues[i] == "zh"
                || meaningNames.contains(head(keys[i])) { borne = true }
            if speaks, languages == nil, isLanguageName(keys[i]) || saysLanguage(keys[i]) { languages = i }
        }
        let titled = capitals(written, tongues, above: under)
        let sure = (best == 0 && numbered) || (isChinese(written[word]) ? holds[word] == .writing : strong && titled)
        // (A name that may be a word is not enough, alone: "text,misc" above "apple,5".)
        let told = (known > unknown || sure) && (known > 1 || best < 2) && Set(said).count == said.count
            // (Names that are all the words' may be the words, "phrase,sentence" — but languages', each of its column.)
            && (ranks.contains(nil) || said.count == keys.count)
            && (borne || numbered || titled || spoken(tongues, in: under))
        guard counted || filed || told else { return nil }
        let beside = keys.indices.filter { $0 != word && !keys[$0].isEmpty }
        let time = beside.first { isTimeName(keys[$0]) }, language = beside.first { isLanguageName(keys[$0]) } ?? languages
        return Columns(word: word, time: time, language: language, mark: mark,
                       unread: beside.filter { $0 != time && $0 != language && !isNamed(keys[$0]) }.map { written[$0] })
    }

    /// Said where there is nothing to say: "n/a", "unknown" (`LanguageTag.saysNone`) — not "Other", which columns are called.
    private static func saysNothing(_ key: String) -> Bool { key != "other" && LanguageTag.saysNone(key) }

    /// A line of the list, though a name of the words' column is among its cells: another says what the lines under it do —
    /// a number above numbers, a day above days, a sound above sounds, a language above languages, the same "n." —:
    /// "word,2026-03-05,en", in a list whose first word is "word". (It was read as the names of the columns, and that word
    /// lost.)
    static func isLine(_ written: [String], _ keys: [String], above rows: [[String]]) -> Bool {
        let reader = TimeReader()
        return written.indices.contains { i in
            guard written[i].utf8.count <= longestName else { return false }
            let under = cells(i, of: rows), own = kind(of: written[i], reader)
            if own == .day || own == .sound || (own == .figures && written[i].contains(where: \.isNumber)) { return kind(of: under, reader) == own }
            if LanguageTag.named(written[i]) != nil { return areLanguages(under, codes: false) }
            if LanguageTag.named(written[i], codes: true) != nil { return areLanguages(under) }
            return !isNamed(head(keys[i])) && under.contains(written[i])
        }
    }

    /// Names that begin with a capital, each of them, above a column where none of three lines or more does, or one in four
    /// ("US", "May"). (A language's name always does, and says nothing.)
    private static func capitals(_ written: [String], _ tongues: [String?], above under: [[String]]) -> Bool {
        func capital(_ s: String) -> Bool? { s.first(where: \.isLetter).flatMap { $0.isUppercase ? true : $0.isLowercase ? false : nil } }
        let latin = written.indices.filter { tongues[$0] == nil && capital(written[$0]) != nil }
        return latin.allSatisfy { capital(written[$0]) == true } && latin.contains { i in
            let lines = under[i].compactMap(capital)
            return lines.count >= 3 && lines.filter { $0 }.count * 4 <= lines.count
        }
    }

    /// Languages' names, two of them or more, each above a column of two lines or more that is in that language rather than in
    /// another of them, in English or in French. (Above pairs of English words, "ship,sheep", by chance: 2 lists in 100 of two
    /// lines pass for "French,English", 1 in 1,000 of six; asked which of the two named only, 1 in 4 passed for
    /// "German,French".)
    private static func spoken(_ tongues: [String?], in under: [[String]]) -> Bool {
        let named = tongues.indices.filter { tongues[$0] != nil }
        return named.count > 1 && named.allSatisfy { i in
            guard under[i].count > 1, let language = tongues[i] else { return false }
            let r = NLLanguageRecognizer()
            r.languageConstraints = Set(tongues.compactMap { $0 } + ["en", "fr"]).map { NLLanguage(rawValue: $0) }
            r.processString(under[i].joined(separator: "\n"))
            return r.languageHypotheses(withMaximum: 1)[NLLanguage(rawValue: language), default: 0] >= 0.6
        }
    }

    // MARK: No line of names

    /// The columns of a list that names none, where its first hold no words: numbers ("1,apple,苹果"), days, sounds written
    /// out, or nothing on any line; languages, the same few said again and again; or two of them a line, never the same —
    /// the translations Google Translate saves, "English,Chinese (Simplified),apple,苹果", the first the word's. The word is
    /// in the column after them. Nil: no column of words is after them. (Of a list of translations "English" and "French"
    /// were saved, and none of its words; of a numbered one, nothing. The review of 5114d87, C6 and C11.) A first line that
    /// has no number where all the others do is a title, or names not known: it does not undo the numbers.
    /// - Parameter aside: columns said not to be words'.
    static func unnamed(_ rows: [[String]], mark: Character, aside: Set<Int> = []) -> Columns? {
        let width = rows.map(\.count).max() ?? 0, reader = TimeReader()
        var i = 0, language: Int?
        while i < width {
            let holds = kind(of: cells(i, of: rows), reader), after = rows.count > 2 ? kind(of: cells(i, of: Array(rows.dropFirst())), reader) : nil
            if aside.contains(i) || [.nothing, .figures, .day, .sound].contains(holds) || [.figures, .day, .sound].contains(after) { i += 1; continue }
            guard language == nil, let n = languages(at: i, of: rows) else { break }
            language = i
            i += n
        }
        // (Three languages a line or more: what the words are called in each.)
        guard i < width, language == nil || !areLanguages(cells(i, of: rows), codes: false) else { return nil }
        return Columns(word: i, language: language, mark: mark)
    }

    /// The columns of Anki's notes: as their names say, where the text names them; else the word is in the first that is a
    /// field and holds words (`unnamed`).
    static func columns(of anki: AnkiText, _ lines: [String]) -> Columns {
        let keys = anki.names?.map(columnKey) ?? []
        let ranked = keys.indices.compactMap { i in anki.aside.contains(i) ? nil : wordRank(keys[i]).map { (column: i, rank: $0) } }
        if let word = ranked.min(by: { $0.rank < $1.rank })?.column {
            return Columns(word: word, time: keys.firstIndex(where: isTimeName), language: keys.firstIndex(where: isLanguageName), mark: anki.mark)
        }
        return unnamed(rows(of: lines, mark: anki.mark).map { $0.map(anki.shown) }, mark: anki.mark, aside: anki.aside) ?? Columns(mark: anki.mark)
    }

    /// How many columns of languages begin at this one: two side by side, a language each on three lines in four and never
    /// the same twice on one ("English,英语" is a word and what it means); or one, each language said on two lines or more
    /// ("en" on three: a word may be, twice). Nil: none.
    private static func languages(at i: Int, of rows: [[String]]) -> Int? {
        func said(_ i: Int) -> [String?] { rows.map { $0.indices.contains(i) ? LanguageTag.named($0[i], codes: true) : nil } }
        let first = said(i), second = said(i + 1), most = rows.count * 3
        let pairs = zip(first, second).filter { $0 != nil && $1 != nil }
        if pairs.count * 4 >= most, !pairs.contains(where: { $0 == $1 }) { return 2 }
        let one = cells(i, of: rows)
        guard first.filter({ $0 != nil }).count * 4 >= most, Set(one).count * 2 <= one.count, one.count > (areLanguages(one, codes: false) ? 1 : 2)
        else { return nil }
        return 1
    }
}
