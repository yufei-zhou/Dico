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

        public init(text: String, sense: Int, place: Int = 0, pieces: Int = 1) {
            self.text = text; self.sense = sense; self.place = place; self.pieces = pieces
        }
    }

    static func isHan(_ s: Unicode.Scalar) -> Bool {
        (0x3400...0x9FFF).contains(s.value) || (0xF900...0xFAFF).contains(s.value) || (0x20000...0x2FFFF).contains(s.value)
    }

    public static func hasHan(_ s: String) -> Bool { s.unicodeScalars.contains(where: isHan) }

    /// The terms of one definition's text. Notes in brackets are about the word, not names for it; a term is a run
    /// of Chinese characters (capitals and digits next to them belong: "X光", "维生素B12") of ten characters at most —
    /// or a list of words that makes one phrase, of 24 at most (`pieces`).
    public static func terms(of text: String) -> [String] { pieces(of: text).terms.map(\.text) }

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
    public static func pieces(of text: String) -> (terms: [(text: String, place: Int)], count: Int) {
        // Each piece as written, and whether a "、" alone parts it from the one before.
        var raw: [(text: String, listed: Bool)] = []
        var cur = "", lead = "", depth = 0, between = ""
        func flush() {
            let t = cur.trimmingCharacters(in: CharacterSet(charactersIn: "…·"))
            cur = ""; lead = ""
            guard hasHan(t) else { return }
            raw.append((t, !raw.isEmpty && between.trimmingCharacters(in: .whitespaces) == "、"))
            between = ""
        }
        for c in text {
            if "（(〈〔【[".contains(c) { flush(); depth += 1; between += "("; continue }
            if "）)〉〕】]".contains(c) { depth = max(0, depth - 1); continue }
            guard depth == 0, let u = c.unicodeScalars.first else { continue }
            if isHan(u) {
                if cur.isEmpty { cur = lead.count <= 2 ? lead : "" }
                cur.append(c)
            } else if c == "…" || c == "·" {
                if !cur.isEmpty { cur.append(c) }
            } else if c.isASCII, c.isNumber || c.isUppercase {
                if cur.isEmpty { lead.append(c) } else { cur.append(c) }
            } else {
                flush()
                between.append(c)
            }
        }
        flush()
        // The pieces, a list that makes one phrase as one.
        var pieces: [(text: String, term: Bool)] = []
        var i = 0
        while i < raw.count {
            var j = i
            while j + 1 < raw.count, raw[j + 1].listed { j += 1 }
            let items = raw[i...j].map(\.text)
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
        var out: [(text: String, place: Int)] = []
        for (place, p) in pieces.enumerated() where p.term && !out.contains(where: { $0.text == p.text }) { out.append((p.text, place)) }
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
            let found = pieces(of: text)
            for t in found.terms where seen.insert(t.text).inserted { out.append(Term(text: t.text, sense: i, place: t.place, pieces: found.count)) }
        }
        return out
    }
}
