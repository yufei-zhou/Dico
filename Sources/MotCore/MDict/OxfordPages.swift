import Foundation

/// Dictionaries made from the apps of Oxford University Press (China) — the Oxford Advanced
/// Learner's English-Chinese Dictionary, 10th edition — do not file an entry under its headword.
/// A word leads to a page that lists what it may mean ("house" noun, "house" verb, "house music"),
/// each entry sits under a key of the dictionary's own ("HKOUPLINK-oalecd10-sc-21418"), and an
/// entry holds its text twice, with the Chinese in simplified and in traditional characters, for
/// a script of the dictionary's to pick from once the page is shown.
///
/// A lookup wants the entries themselves, under their headwords, with one of the two texts.
enum OxfordPages {
    /// Which of an entry's two texts is shown: the simplified one, whatever the Mac's languages
    /// are (the other is kept reachable for tests of the pages' second half).
    nonisolated(unsafe) static var traditional = false

    // MARK: Bytes

    // Entries run to hundreds of kilobytes: they are searched as bytes, not as characters.

    static func find(_ needle: String, in bytes: [UInt8], from: Int = 0, to: Int? = nil) -> Int? {
        find(bytes: Array(needle.utf8), in: bytes, from: from, to: to)
    }

    /// The same for bytes as they are: a piece cut out of a text need not begin at a character.
    static func find(bytes n: [UInt8], in bytes: [UInt8], from: Int = 0, to: Int? = nil) -> Int? {
        let end = min(to ?? bytes.count, bytes.count)
        guard from >= 0, !n.isEmpty, end - from >= n.count else { return nil }
        return bytes.withUnsafeBytes { raw -> Int? in
            guard let base = raw.baseAddress, let hit = memmem(base + from, end - from, n, n.count) else { return nil }
            return base.distance(to: UnsafeRawPointer(hit))
        }
    }

    private static func text(_ bytes: ArraySlice<UInt8>) -> String { String(decoding: bytes, as: UTF8.self) }

    /// The start of a record, where its kind is told.
    private static func head(_ html: String) -> [UInt8] { Array(html.utf8.prefix(1500)) }

    // MARK: Kinds of page

    /// A record of such a dictionary.
    static func marks(_ html: String) -> Bool {
        find("class=\"hkoup-", in: head(html)) != nil
    }

    /// A page that lists entries instead of being one.
    static func isList(_ html: String) -> Bool {
        find("class=\"hkoup-search\"", in: head(html)) != nil
    }

    /// The entries a list page names for a word, in its order: the key each is filed under, and
    /// its headword. (For an expression, the entries that explain it.)
    static func listed(in html: String) -> [(key: String, headword: String)] {
        guard let start = html.range(of: "data-hkoup-index=\"word\"") else { return [] }
        let end = html.range(of: "data-hkoup-index=\"", range: start.upperBound..<html.endIndex)?.lowerBound ?? html.endIndex
        let part = String(html[start.upperBound..<end])
        guard let link = try? NSRegularExpression(pattern: "<a href=\"entry://([^\"#]+)[^\"]*\"[^>]*>(.*?)</a>", options: [.dotMatchesLineSeparators]) else { return [] }
        let ns = part as NSString
        var out: [(key: String, headword: String)] = []
        for m in link.matches(in: part, range: NSRange(location: 0, length: ns.length)) {
            let key = ns.substring(with: m.range(at: 1))
            var label = ns.substring(with: m.range(at: 2))
            // The part of speech stands next to the headword: "house <small …>noun</small>".
            if let small = label.range(of: "<small") { label = String(label[..<small.lowerBound]) }
            let headword = Gist.plain(label)
            if !key.isEmpty, !headword.isEmpty { out.append((key.removingPercentEncoding ?? key, headword)) }
        }
        return out
    }

    /// The headword an entry is for (the dictionary notes it on the entry: `data-hkoup-example-query="house"`).
    static func headword(of html: String) -> String? {
        let h = head(html)
        guard let record = find("class=\"hkoup-script-record\"", in: h),
              let close = h[record...].firstIndex(of: 0x3E),
              let attribute = find("data-hkoup-example-query=\"", in: h, from: record, to: close) else { return nil }
        let from = attribute + "data-hkoup-example-query=\"".utf8.count
        guard let quote = h[from..<close].firstIndex(of: 0x22) else { return nil }
        let word = MDictFile.decodeHTMLEntities(text(h[from..<quote])).trimmingCharacters(in: .whitespaces)
        return word.isEmpty ? nil : word
    }

    /// The entry's pronunciation for the header, "/haʊs/". An entry gives the word's British and
    /// its American one side by side: the American one is taken (what the system's dictionary
    /// showed there), else the first. Those of the word's other forms (its plural) are not it.
    static func pronunciation(of html: String) -> String? {
        let b = Array(html.utf8.prefix(9000))
        guard let group = find("class=\"t-pron-gs\"", in: b), group < 4000,
              find("class=\"t-if-g", in: b, to: group) == nil else { return nil }
        // The group ends where the next one, or the word's other forms, begin.
        var end = min(b.count, group + 4500)
        for mark in ["class=\"t-pron-gs\"", "class=\"t-if-g"] {
            if let next = find(mark, in: b, from: group + 10, to: end) { end = next }
        }
        let open = Array("class=\"t-phon\">".utf8)
        var first: String?
        var at = group
        while let hit = find(bytes: open, in: b, from: at, to: end) {
            let from = hit + open.count
            guard let close = b[from..<end].firstIndex(of: 0x3C) else { break }
            at = close
            let said = MDictFile.decodeHTMLEntities(text(b[from..<close])).trimmingCharacters(in: .whitespaces)
            guard !said.isEmpty, said.count <= 40 else { continue }
            // The recording beside it says whose it is.
            let next = find(bytes: open, in: b, from: close, to: end) ?? end
            if find("class=\"t-audio-us\"", in: b, from: close, to: next) != nil { return "/" + said + "/" }
            if first == nil { first = said }
        }
        return first.map { "/" + $0 + "/" }
    }

    // MARK: One text of the two

    /// An entry with one of its two texts: the other is taken out, so that what is searched,
    /// summed up and read in the entry is what is shown — and nothing changes once it is.
    static func single(_ html: String, traditional: Bool) -> String {
        let b = Array(html.utf8)
        guard let sc = find("<div data-hkoup-script-source=\"sc\"", in: b),
              let tc = find("<div data-hkoup-script-source=\"tc\"", in: b, from: sc + 1) else { return html }
        if traditional {
            // The traditional text comes second, and hidden.
            guard let tagEnd = b[tc...].firstIndex(of: 0x3E) else { return html }
            var tag = text(b[tc...tagEnd])
            if let hidden = tag.range(of: " hidden") { tag.removeSubrange(hidden) }
            return text(b[..<sc]) + tag + text(b[(tagEnd + 1)...])
        }
        guard let end = endOfDiv(in: b, from: tc) else { return html }
        return text(b[..<tc]) + text(b[end...])
    }

    /// Where the `<div>` that opens at `start` is closed (the index after its `</div>`).
    static func endOfDiv(in b: [UInt8], from start: Int) -> Int? {
        var depth = 0
        var i = start
        let n = b.count
        while i < n {
            guard b[i] == 0x3C else { i += 1; continue }                                   // <
            if i + 4 < n, b[i + 1] == 0x64, b[i + 2] == 0x69, b[i + 3] == 0x76 {            // <div
                // "<div" must not count "<divider": the next character ends the tag name.
                let next = b[i + 4]
                if next == 0x3E || next == 0x20 || next == 0x0A || next == 0x09 || next == 0x2F { depth += 1 }
                i += 4
            } else if i + 5 < n, b[i + 1] == 0x2F, b[i + 2] == 0x64, b[i + 3] == 0x69, b[i + 4] == 0x76 {   // </div
                depth -= 1
                guard let close = b[(i + 5)...].firstIndex(of: 0x3E) else { return nil }
                if depth <= 0 { return depth == 0 ? close + 1 : nil }
                i = close + 1
            } else {
                i += 1
            }
        }
        return nil
    }

    /// The id of a place in an entry, for the text that is shown ("…-sc-ref-…" ⇄ "…-tc-ref-…").
    static func fragment(_ id: String, traditional: Bool) -> String {
        traditional ? id.replacingOccurrences(of: "-sc-", with: "-tc-") : id.replacingOccurrences(of: "-tc-", with: "-sc-")
    }

    // MARK: An expression inside an entry

    private static let heads = try! NSRegularExpression(pattern: "<span class=\"t-(?:pv|idm)\" id=\"([^\"]+)\">")
    /// What stands for any person or thing in the way the dictionary writes an expression: "give sb/sth up".
    private static let placeholders: Set<String> = ["sb", "sth", "sb's", "sth's"]

    private struct HeadWord {
        var forms: [String]
        var optional: Bool
    }

    /// The words of an expression as the dictionary heads it: "ˌgive sth↔ˈup", "in ˈspite of sth",
    /// "give yourself/sb ˈup (to sb)".
    private static func words(ofHead html: String) -> [HeadWord] {
        var plain = Gist.plain(html)
        plain.unicodeScalars.removeAll { $0 == "\u{02C8}" || $0 == "\u{02CC}" }
        // (Words between "/" are one word's forms, wherever the page's own tags left a space beside it: "brought</a>/<a>
        // dragged" is "brought/dragged", not two words the expression must both have.)
        plain = plain.replacingOccurrences(of: "↔", with: " ").replacingOccurrences(of: " ?/ ?", with: "/", options: .regularExpression)
        var out: [HeadWord] = []
        var depth = 0
        var word = ""
        func flush() {
            let forms = word.split(separator: "/").map { Fold.key(String($0)).trimmingCharacters(in: CharacterSet(charactersIn: ",;:.!?…")) }
                .filter { !$0.isEmpty }
            word = ""
            guard !forms.isEmpty else { return }
            out.append(HeadWord(forms: forms, optional: depth > 0 || forms.contains(where: placeholders.contains)))
        }
        for c in plain {
            if c == "(" { flush(); depth += 1 }
            else if c == ")" { flush(); depth = max(0, depth - 1) }
            else if c.isWhitespace { flush() }
            else { word.append(c) }
        }
        flush()
        return out
    }

    /// An expression's heading as plain words: without the marks of stress, and with a space
    /// where the dictionary notes that a word may move ("give sth↔up").
    static func plain(_ caption: String) -> String {
        var s = Gist.plain(caption)
        s.unicodeScalars.removeAll { $0 == "\u{02C8}" || $0 == "\u{02CC}" }
        // (No space beside "/" or inside a bracket, where the page's tags left one: "rely on / upon sb /sth".)
        return s.replacingOccurrences(of: "↔", with: " ").split(whereSeparator: \.isWhitespace).joined(separator: " ")
            .replacingOccurrences(of: " ?/ ?", with: "/", options: .regularExpression)
            .replacingOccurrences(of: "( ", with: "(").replacingOccurrences(of: " )", with: ")")
    }

    private static func matches(_ head: ArraySlice<HeadWord>, _ phrase: ArraySlice<String>) -> Bool {
        guard let h = head.first else { return phrase.isEmpty }
        if h.optional, matches(head.dropFirst(), phrase) { return true }
        guard let p = phrase.first, h.forms.contains(p) else { return false }
        return matches(head.dropFirst(), phrase.dropFirst())
    }

    /// Whether the dictionary's way of writing an expression ("give sth↔up", "look forward to sth")
    /// is this expression as a text has it ("give up", "look forward to") — or as the dictionary itself writes it, the
    /// key it files it under: "a bad/rotten apple", "take sth↔off", "stick out (of sth)", "I don't believe it!". (Such a
    /// key led nowhere, or to the whole entry of one of its words: its words between "/", in brackets or before "!" are
    /// none a text has.)
    static func heading(_ caption: String, is phrase: String) -> Bool {
        let wanted = Fold.key(phrase).split(separator: " ").map(String.init)
        let head = words(ofHead: caption)
        guard wanted.count >= 2, head.contains(where: { !$0.optional }) else { return false }
        if matches(head[...], wanted[...]) { return true }
        guard phrase.contains(where: { "/↔()!?…,.;:".contains($0) }) else { return false }
        let written = words(ofHead: phrase)
        return written.count == head.count && zip(written, head).allSatisfy { $0.forms == $1.forms && $0.optional == $1.optional }
    }

    /// The id of the place in an entry where it explains an expression: the phrasal verb or idiom
    /// headed that way ("give up" in "give", "in spite of" in "spite"). For a dictionary without
    /// an index of its own that says so.
    static func anchor(for phrase: String, in html: String) -> String? {
        guard phrase.contains(" ") else { return nil }
        let ns = html as NSString
        for m in heads.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
            // (The heading whole: it may hold other spans — its words that may be exchanged, each in one.)
            let from = m.range.location + m.range.length
            var depth = 1, at = from, end = NSNotFound
            while depth > 0 {
                let close = ns.range(of: "</span>", options: .literal, range: NSRange(location: at, length: ns.length - at))
                guard close.location != NSNotFound else { break }
                let open = ns.range(of: "<span", options: .literal, range: NSRange(location: at, length: close.location - at))
                if open.location != NSNotFound { depth += 1; at = open.location + open.length; continue }
                depth -= 1
                if depth == 0 { end = close.location }
                at = close.location + close.length
            }
            guard end != NSNotFound else { continue }
            if heading(ns.substring(with: NSRange(location: from, length: end - from)), is: phrase) { return ns.substring(with: m.range(at: 1)) }
        }
        return nil
    }

    // MARK: The dictionary's own index of expressions

    /// The page of that index a list page shows (by script, in the dictionary's own reader).
    static func phrasePage(of html: String) -> Int? {
        let h = head(html)
        let name = "data-hkoup-phrase-page=\""
        guard let at = find(name, in: h) else { return nil }
        let from = at + name.utf8.count
        guard let quote = h[from...].firstIndex(of: 0x22) else { return nil }
        return Int(text(h[from..<quote]))
    }

    /// One file of the index: data handed to the dictionary's script, `hkoupSearchIndex.put(<JSON>)`.
    /// Read as data.
    static func indexData(_ file: Data) -> Any? {
        guard let open = file.firstIndex(of: 0x28), let close = file.lastIndex(of: 0x29), open < close else { return nil }
        return try? JSONSerialization.jsonObject(with: Data(file[(open + 1)..<close]))
    }
}
