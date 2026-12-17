import Foundation

/// Says in Chinese what an inflected form is: "first-person plural present indicative" →
/// "直陈式现在时 第一人称复数". Input tags use Wiktionary's (wiktextract) vocabulary.
public enum GrammarNote {
    private static let moods: [(String, String)] = [("indicative", "直陈式"), ("subjunctive", "虚拟式"),
                                                   ("conditional", "条件式"), ("imperative", "命令式")]
    private static let persons: [(String, String)] = [("first-person", "第一人称"), ("second-person", "第二人称"),
                                                     ("third-person", "第三人称")]

    /// One analysis ("first-person plural present indicative").
    public static func chinese(_ tags: String, language: String? = nil) -> String? {
        let t = Set(tags.lowercased().split(whereSeparator: { $0 == " " || $0 == "," || $0 == ";" }).map(String.init))
        guard !t.isEmpty else { return nil }
        let number = t.contains("plural") ? "复数" : t.contains("singular") ? "单数" : ""
        let gender = t.contains("feminine") ? "阴性" : t.contains("masculine") ? "阳性" : ""
        let person = persons.first { t.contains($0.0) }?.1 ?? ""

        // English: one form for the simple past and the past participle ("walked"), or the simple past alone.
        if language == "en", t.contains("historic") { return t.contains("participle") ? "过去式和过去分词" : "过去式" }
        if t.contains("participle") {
            let kind = t.contains("present") ? "现在分词" : "过去分词"
            let agreement = gender + number
            return agreement.isEmpty ? kind : kind + " " + agreement
        }
        if t.contains("gerund") { return "副动词" }
        if t.contains("infinitive") { return "不定式" }
        if t.contains("comparative") { return "比较级" }
        if t.contains("superlative") { return "最高级" }

        let mood = moods.first { t.contains($0.0) }?.1
        var tense = ""
        if t.contains("historic") { tense = "简单过去时" }
        else if t.contains("imperfect") { tense = "未完成过去时" }
        else if t.contains("pluperfect") { tense = "愈过去时" }
        else if t.contains("future") { tense = "将来时" }
        else if t.contains("present") { tense = "现在时" }
        else if t.contains("past") || t.contains("preterite") { tense = language == "en" ? "过去式" : "过去时" }

        if mood != nil || !tense.isEmpty || !person.isEmpty {
            // English: "第三人称单数", "过去式".
            if language == "en" {
                if tense == "过去式" { return "过去式" }
                if !person.isEmpty { return person + number }
            }
            var head = (mood ?? "") + (mood == "命令式" || mood == "条件式" ? (tense == "现在时" ? "" : tense) : tense)
            if head.isEmpty { head = tense }
            let who = person + number
            return [head, who].filter { !$0.isEmpty }.joined(separator: " ")
        }
        // Nouns and adjectives: "阴性复数", "复数".
        let agreement = gender + number
        return agreement.isEmpty ? nil : agreement
    }

    /// In English, for the interface: "first-person plural present indicative" → "present indicative, 1st person plural".
    public static func english(_ tags: String, language: String? = nil) -> String? {
        let t = Set(tags.lowercased().split(whereSeparator: { $0 == " " || $0 == "," || $0 == ";" }).map(String.init))
        guard !t.isEmpty else { return nil }
        func words(_ parts: String...) -> String { parts.filter { !$0.isEmpty }.joined(separator: " ") }
        let number = t.contains("plural") ? "plural" : t.contains("singular") ? "singular" : ""
        let gender = t.contains("feminine") ? "feminine" : t.contains("masculine") ? "masculine" : ""
        let person = [("first-person", "1st person"), ("second-person", "2nd person"), ("third-person", "3rd person")]
            .first { t.contains($0.0) }?.1 ?? ""

        if language == "en", t.contains("historic") { return t.contains("participle") ? "past tense and past participle" : "past tense" }
        if t.contains("participle") {
            let kind = t.contains("present") ? "present participle" : "past participle"
            let agreement = words(gender, number)
            return agreement.isEmpty ? kind : kind + ", " + agreement
        }
        for form in ["gerund", "infinitive", "comparative", "superlative"] where t.contains(form) { return form }

        let mood = ["indicative", "subjunctive", "conditional", "imperative"].first { t.contains($0) }
        var tense = ""
        if t.contains("historic") { tense = "past historic" }
        else if t.contains("imperfect") { tense = "imperfect" }
        else if t.contains("pluperfect") { tense = "pluperfect" }
        else if t.contains("future") { tense = "future" }
        else if t.contains("present") { tense = "present" }
        else if t.contains("past") || t.contains("preterite") { tense = language == "en" ? "past tense" : "past" }

        if mood != nil || !tense.isEmpty || !person.isEmpty {
            // English: "3rd person singular", "past tense".
            if language == "en" {
                if tense == "past tense" { return tense }
                if !person.isEmpty { return words(person, number) }
                if tense == "present" { return "present tense" }
            }
            // The imperative and the conditional go without "present".
            let alone = (mood == "imperative" || mood == "conditional") && tense == "present"
            let head = alone ? mood ?? "" : words(tense, mood ?? "")
            return [head, words(person, number)].filter { !$0.isEmpty }.joined(separator: ", ")
        }
        let agreement = words(gender, number)
        return agreement.isEmpty ? nil : agreement
    }

    /// The line under a headword for the form read: its likeliest analyses, the persons of one tense together
    /// ("present indicative, 1st/3rd person singular"), two at most, "or" between ("plural or 3rd person singular").
    public static func note(_ analyses: [String], language: String? = nil) -> String? {
        func words(_ s: String) -> [String] { s.lowercased().split(whereSeparator: { $0 == " " || $0 == "," || $0 == ";" }).map(String.init) }
        // (What a page of French most often has: the present, the participles; the moods other than the indicative least.)
        func rank(_ t: Set<String>) -> Int {
            if t.contains("imperative") { return 4 }
            if t.contains("subjunctive") { return 3 }
            if t.contains("conditional") || (language != "en" && t.contains("historic")) { return 2 }
            if t.contains("imperfect") || t.contains("future") || t.contains("pluperfect") { return 1 }
            return 0
        }
        let persons = ["first-person", "second-person", "third-person"]
        var groups: [(rest: [String], persons: [Int], rank: Int)] = []
        for a in analyses {
            let w = words(a)
            let person = persons.firstIndex { w.contains($0) }
            let rest = w.filter { !persons.contains($0) }
            if let i = groups.firstIndex(where: { $0.rest == rest }) {
                if let person, !groups[i].persons.contains(person) { groups[i].persons.append(person) }
            } else {
                groups.append((rest, person.map { [$0] } ?? [], rank(Set(w))))
            }
        }
        guard let best = groups.map(\.rank).min() else { return nil }
        let labels = ["1st", "2nd", "3rd"]
        var seen = Set<String>()
        let notes: [String] = groups.filter { $0.rank == best }.compactMap { g -> String? in
            let ps = g.persons.sorted()
            guard var s = english(((ps.first.map { [persons[$0]] } ?? []) + g.rest).joined(separator: " "), language: language) else { return nil }
            if ps.count > 1 {
                s = s.replacingOccurrences(of: labels[ps[0]] + " person", with: ps.map { labels[$0] }.joined(separator: "/") + " person")
            }
            return s
        }.filter { seen.insert($0).inserted }
        return notes.isEmpty ? nil : notes.prefix(2).joined(separator: " or ")
    }

    public static func english(all analyses: [String], language: String? = nil) -> String? {
        combined(analyses, separator: "; ", more: " …") { english($0, language: language) }
    }

    /// Several analyses of one form ("mange" is five verb forms): the most common first, at most two.
    public static func chinese(all analyses: [String], language: String? = nil) -> String? {
        combined(analyses, separator: "；", more: " 等") { chinese($0, language: language) }
    }

    private static func combined(_ analyses: [String], separator: String, more: String, note: (String) -> String?) -> String? {
        func rank(_ s: String) -> Int {
            var r = 0
            if !s.contains("indicative") { r += 2 }
            if !s.contains("present") { r += 1 }
            if s.contains("subjunctive") || s.contains("imperative") { r += 2 }
            return r
        }
        var seen = Set<String>()
        let notes = analyses.enumerated().sorted { a, b in rank(a.element) != rank(b.element) ? rank(a.element) < rank(b.element) : a.offset < b.offset }
            .compactMap { note($0.element) }.filter { seen.insert($0).inserted }
        guard !notes.isEmpty else { return nil }
        return notes.prefix(2).joined(separator: separator) + (notes.count > 2 ? more : "")
    }
}
