import Foundation

/// The Chinese an entry gives for its word, as terms the entry can be found by: "（正式或礼貌的）要求，请求；
/// 要求的东西" → 要求, 请求, 要求的东西.
public enum ChineseGloss {
    public struct Term: Equatable, Sendable {
        public let text: String
        /// Which of the article's definitions gives it (0 is the first).
        public let sense: Int
        /// Its place among the pieces of Chinese in that definition (0: it comes first), and how many pieces there are.
        /// A word's translations are a few ("学校；校舍"); a sentence about it is many pieces ("…英国、加拿大、法国、德国…"),
        /// and what comes late in one is only spoken of there: the entry is about something else.
        public let place: Int
        public let pieces: Int
        /// What stands before a note inside a phrase ("全球（气候）变暖": 全球): no piece of the definition — it only finds
        /// the word as one near it, and does not count in how much the entry says.
        public let aside: Bool

        public init(text: String, sense: Int, place: Int = 0, pieces: Int = 1, aside: Bool = false) {
            self.text = text; self.sense = sense; self.place = place; self.pieces = pieces; self.aside = aside
        }
    }

    static func isHan(_ s: Unicode.Scalar) -> Bool {
        (0x3400...0x9FFF).contains(s.value) || (0xF900...0xFAFF).contains(s.value) || (0x20000...0x2FFFF).contains(s.value)
    }

    public static func hasHan(_ s: String) -> Bool { s.unicodeScalars.contains(where: isHan) }

    /// The terms of one definition's text. Notes in brackets are about the word, not names for it; a term is a run
    /// of Chinese characters (capitals and digits next to them belong: "X光", "维生素B12") of ten characters at most —
    /// or a list of words that makes one phrase, of 24 at most (`pieces`).
    public static func terms(of text: String) -> [String] {
        let (said, note) = noted(text)
        var out = pieces(of: said).terms.map(\.text)
        if let note { for t in pieces(of: note).terms where !out.contains(t.text) { out.append(t.text) } }
        return out
    }

    /// What a definition says, and its note: the Larousse follows a thing's names with "◇" and a note on the thing, in
    /// French and then in Chinese ("狮子 ◇ Famille des félidés; long. 2 m env. … ◇ 猫科, 体长约2米, …") — an account of
    /// it, not more names for the word. (Counted with the names, lion's definition was an account of five pieces: it
    /// came after léonin, 狮子的; dent, whose 牙齿 was the second of five, was only near 牙齿, under "Related".)
    static func noted(_ text: String) -> (said: String, note: String?) {
        guard let mark = text.firstIndex(of: "◇") else { return (text, nil) }
        return (String(text[..<mark]), String(text[text.index(after: mark)...]))
    }

    /// The same, each term with its place among the definition's pieces of Chinese; `count`: how many pieces there
    /// are, the ones too long for a term among them.
    ///
    /// Words listed with "、" before a longer one are one piece, the phrase they make: "公交车、出租车、急救车专用车道" is a
    /// lane for all three, no bus — 公交车 alone is no name of the word (couloir, lane), only the whole is; typed, it
    /// finds the entry only as one near it, not as its translation (the review of 24f0deb, B07). So when the last is two
    /// characters longer than the others at least and does not begin with one of them ("猫、猫科动物" is two words), in a
    /// definition of fewer pieces than an account has (`ChineseIndex.account`); of several before it, each of four
    /// characters at most — not as long as each other: "公交车、的士、救护车专用车道", "头、蹄子、内脏的总称" (the review of 3785dec,
    /// C07). Two names of one thing are taken for such a phrase too ("教师、教育工作者": teacher is near 教师, not its
    /// translation), as few as they are beside the phrases ("广播、电视节目", "鞋、袜的后跟"): some two in a hundred.
    ///
    /// A note in brackets inside a phrase does not part it: "全球（气候）变暖" is 全球变暖, one piece. What stands before
    /// the note, 全球, is only a `part` of it (place -1): no name of the word (global warming), which it finds as one near
    /// it — 全球 gave "global warming" for the world, 苏格兰 "Erse" (苏格兰（或爱尔兰）盖尔语), 取消 "disbar", 狮子 "Leo"
    /// (狮子（星）座), 西班牙 "chorizo". What stands after it is still a term, as it was, after the phrase (`part`, with
    /// its place): it is often what the word means — "使（食物）脱水": 脱水; "一瓶（或一罐）啤酒": 啤酒. A note before a
    /// phrase or after it parts nothing, as ever: "（正式）要求", "脱下（衣服）", "栗色(的)".
    public static func pieces(of text: String) -> (terms: [(text: String, place: Int, part: Bool)], count: Int) {
        // Each piece as written, and whether a "、" alone parts it from the one before.
        var raw: [(text: String, listed: Bool)] = []
        // The sides of the pieces a note in brackets stands inside, by the piece's place in `raw`.
        var cut: [Int: [String]] = [:]
        var cur = "", lead = "", depth = 0, between = ""
        // A note has closed after the piece being read (it goes on if Chinese follows at once); its sides so far, and
        // the one being read.
        var held = false, sides: [String] = [], side = ""
        func flush() {
            let t = cur.trimmingCharacters(in: CharacterSet(charactersIn: "…·"))
            let noted = held
            let all = sides.isEmpty ? [] : sides + [side]
            cur = ""; lead = ""; held = false; sides = []; side = ""
            guard hasHan(t) else { return }
            if all.count >= 2 { cut[raw.count] = all }
            raw.append((t, !raw.isEmpty && between.trimmingCharacters(in: .whitespaces) == "、"))
            between = noted ? "(" : ""
        }
        for c in text {
            if "（(〈〔【[".contains(c) {
                if depth == 0, !cur.isEmpty { held = true } else if !held { flush(); between += "(" }
                depth += 1
                continue
            }
            if "）)〉〕】]".contains(c) { depth = max(0, depth - 1); continue }
            guard depth == 0, let u = c.unicodeScalars.first else { continue }
            if isHan(u) || ((c == "…" || c == "·") && !cur.isEmpty) {
                // (The phrase goes on after its note.)
                if held { held = false; sides.append(side); side = "" }
                if cur.isEmpty { cur = lead.count <= 2 ? lead : ""; side = cur }
                cur.append(c); side.append(c)
            } else if c == "…" || c == "·" {
                continue
            } else if c.isASCII, c.isNumber || c.isUppercase {
                if held { flush() }
                if cur.isEmpty { lead.append(c) } else { cur.append(c); side.append(c) }
            } else {
                flush()
                between.append(c)
            }
        }
        flush()
        // The pieces, a list that makes one phrase as one.
        var pieces: [(text: String, term: Bool)] = []
        // (The sides of the phrases: the last of each, and those before it.)
        var lasts: [(text: String, place: Int)] = [], parts: [String] = []
        var i = 0
        while i < raw.count {
            var j = i
            while j + 1 < raw.count, raw[j + 1].listed { j += 1 }
            let items = raw[i...j].map(\.text)
            for k in i...j {
                guard let sides = cut[k], let last = sides.last else { continue }
                lasts.append((last, pieces.count)); parts += sides.dropLast()
            }
            if items.count >= 2, raw.count < ChineseIndex.account, let last = items.last, case let before = items.dropLast(),
               before.count == 1 || before.allSatisfy({ $0.count <= 4 }), last.count >= before.map(\.count).max()! + 2,
               !before.contains(where: { last.hasPrefix($0) }) {
                let phrase = items.joined(separator: "、")
                pieces.append((phrase, phrase.count <= 24))
            } else {
                pieces += items.map { ($0, $0.count <= 10) }
            }
            i = j + 1
        }
        var out: [(text: String, place: Int, part: Bool)] = []
        for (place, p) in pieces.enumerated() where p.term && !out.contains(where: { $0.text == p.text }) { out.append((p.text, place, false)) }
        // What follows a phrase's note — no "的特性", which is no word —, and what stands before one: of two characters
        // at least ("打（某人）耳光": no 打).
        for (i, side) in (lasts.map(\.text) + parts).enumerated() {
            let t = side.trimmingCharacters(in: CharacterSet(charactersIn: "…·"))
            guard t.count <= 10, hasHan(t), let first = t.first, !"的地得".contains(first), i < lasts.count || t.count >= 2,
                  !out.contains(where: { $0.text == t }) else { continue }
            out.append((t, i < lasts.count ? lasts[i].place : -1, true))
        }
        return (out, pieces.count)
    }

    /// The terms of an article, each with the definition that gives it; a term given twice counts where it comes first.
    public static func terms(for article: MotDictionary.Article, maxSenses: Int = 60) -> [Term] {
        terms(ofDefinitions: Gist.definitionTexts(for: article, max: maxSenses))
    }

    /// The same, of an article's definitions as `Gist.definitionTexts` gives them.
    static func terms(ofDefinitions texts: [String]) -> [Term] {
        var out: [Term] = []
        var seen = Set<String>()
        for (i, text) in texts.enumerated() {
            let (said, note) = noted(text)
            let found = pieces(of: said)
            for t in found.terms where !t.part && seen.insert(t.text).inserted { out.append(Term(text: t.text, sense: i, place: t.place, pieces: found.count)) }
            // (What follows the note of a phrase, as when its other side was a piece: after the phrase, of one more. What
            // stands before the note, as a word an account speaks of: it finds the word as one near it.)
            for t in found.terms where t.part && seen.insert(t.text).inserted {
                out.append(t.place >= 0 ? Term(text: t.text, sense: i, place: t.place + 1, pieces: found.count + 1)
                                        : Term(text: t.text, sense: i, place: 1, pieces: max(found.count, ChineseIndex.account), aside: true))
            }
            // (Its note's words, as an account's: they find the word as one near them, as they did.)
            guard let note, case let more = pieces(of: note), !more.terms.isEmpty else { continue }
            let all = max(found.count + more.count, ChineseIndex.account)
            for t in more.terms where seen.insert(t.text).inserted {
                out.append(Term(text: t.text, sense: i, place: max(1, found.count + t.place), pieces: all))
            }
        }
        return out
    }
}
