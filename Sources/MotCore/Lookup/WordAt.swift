import Foundation

/// Finds the word (and neighbouring words for phrase matching) at a character offset in a line of text.
public struct TextSpan: Equatable, Sendable {
    public let text: String
    /// UTF-16 range in the source string.
    public let range: NSRange

    public init(text: String, range: NSRange) { self.text = text; self.range = range }
}

public enum WordAt {
    static let elisions: Set<String> = ["l", "d", "j", "m", "t", "s", "c", "n", "qu", "jusqu", "lorsqu", "puisqu", "quoiqu", "presqu"]

    @inline(__always) static func isWordScalar(_ u: Unicode.Scalar) -> Bool {
        let p = u.properties
        return p.isAlphabetic || p.numericType != nil || p.generalCategory == .nonspacingMark
            || p.generalCategory == .spacingMark || p.generalCategory == .enclosingMark
    }

    @inline(__always) static func isJoiner(_ u: Unicode.Scalar) -> Bool {
        // Apostrophes and hyphens join words only when surrounded by word characters.
        switch u.value {
        case 0x27, 0x2019, 0x2018, 0x02BC, 0x2D, 0x2010, 0x2011, 0x00AD: return true
        default: return false
        }
    }

    /// A character of a writing without spaces between words (Chinese, Japanese, Korean).
    @inline(__always) public static func isIdeograph(_ u: Unicode.Scalar) -> Bool {
        switch u.value {
        case 0x3040...0x30FF, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xAC00...0xD7AF, 0xF900...0xFAFF: return true
        default: return false
        }
    }

    /// Tokenize into word spans (letters/digits/marks, with inner apostrophes and hyphens). A word of an
    /// alphabet that stands right against Chinese characters is a token of its own ("使用Python编写": three).
    public static func tokens(in s: String) -> [TextSpan] {
        let u = Array(s.utf16)
        var spans: [TextSpan] = []
        var i = 0
        func scalar(at k: Int) -> (Unicode.Scalar, Int)? {
            guard k < u.count else { return nil }
            let c = u[k]
            if UTF16.isLeadSurrogate(c), k + 1 < u.count, UTF16.isTrailSurrogate(u[k + 1]) {
                return (Unicode.Scalar(UInt32(0x10000 + ((UInt32(c) - 0xD800) << 10) + (UInt32(u[k + 1]) - 0xDC00)))!, 2)
            }
            guard let sc = Unicode.Scalar(c) else { return nil }
            return (sc, 1)
        }
        while i < u.count {
            guard let (sc, w) = scalar(at: i) else { i += 1; continue }
            if !isWordScalar(sc) { i += w; continue }
            let start = i
            var end = i + w
            let ideographs = isIdeograph(sc)
            while end < u.count, let (sc2, w2) = scalar(at: end) {
                if isWordScalar(sc2) {
                    if isIdeograph(sc2) != ideographs { break }
                    end += w2; continue
                }
                if isJoiner(sc2), let (sc3, _) = scalar(at: end + w2), isWordScalar(sc3), isIdeograph(sc3) == ideographs { end += w2; continue }
                break
            }
            let r = NSRange(location: start, length: end - start)
            spans.append(TextSpan(text: (s as NSString).substring(with: r), range: r))
            i = end
        }
        return spans
    }

    /// The words a token's hyphens join ("nineteenth-century": "nineteenth", "century"), each where
    /// it stands in the text; nil for a token without one. (A soft hyphen divides nothing that shows.)
    public static func hyphenated(_ token: TextSpan) -> [TextSpan]? {
        let u = Array(token.text.utf16)
        var parts: [TextSpan] = []
        var start = 0
        func close(_ end: Int) {
            guard end > start else { return }
            let r = NSRange(location: start, length: end - start)
            parts.append(TextSpan(text: (token.text as NSString).substring(with: r),
                                  range: NSRange(location: token.range.location + start, length: end - start)))
        }
        for (i, c) in u.enumerated() where c == 0x2D || c == 0x2010 || c == 0x2011 {
            close(i)
            start = i + 1
        }
        close(u.count)
        return parts.count > 1 ? parts : nil
    }

    /// Index of the token containing (or nearest within one character of) the UTF-16 offset.
    public static func tokenIndex(in tokens: [TextSpan], at offset: Int) -> Int? {
        for (k, t) in tokens.enumerated() where offset >= t.range.location && offset < t.range.location + t.range.length {
            return k
        }
        return nil
    }

    /// Splits French elision: "l'école" → ("l'", "école"), "qu'ils" → ("qu'", "ils").
    /// An English contraction: "can't", "it's", "we've", "John's" — not "ne'er", "o'er", whose apostrophe only drops a
    /// letter.
    public static func isContraction(_ w: String) -> Bool {
        let t = Fold.punctuation(w).lowercased()
        guard t.count > 2, splitElision(t) == nil else { return false }
        return ["'s", "'d", "'re", "'ve", "'ll", "'m", "n't"].contains { t.hasSuffix($0) && t.count > $0.count }
    }

    public static func splitElision(_ w: String) -> String? {
        let t = Fold.punctuation(w)
        guard let apos = t.firstIndex(of: "'") else { return nil }
        let head = t[..<apos].lowercased()
        let tail = String(t[t.index(after: apos)...])
        guard elisions.contains(head), !tail.isEmpty else { return nil }
        return tail
    }

    /// The word an elided form is when it is one in its own right and is what is pointed at:
    /// "lorsqu'il" on its first part is "lorsque". (One letter — "l'", "d'", "s'" — is too small
    /// to point at, and may be more than one word.)
    public static func elidedHead(of token: TextSpan, at offset: Int) -> (word: String, tail: String)? {
        let t = Fold.punctuation(token.text)
        guard let apos = t.firstIndex(of: "'") else { return nil }
        let head = String(t[..<apos]), tail = String(t[t.index(after: apos)...])
        guard head.count >= 2, elisions.contains(head.lowercased()), !tail.isEmpty,
              offset < token.range.location + head.utf16.count else { return nil }
        return (head.lowercased() + "e", tail)
    }

    /// True when the text holds a Chinese character: "受[不受]欢迎".
    public static func containsCJK(_ s: String) -> Bool {
        s.unicodeScalars.contains { (0x3400...0x4DBF).contains($0.value) || (0x4E00...0x9FFF).contains($0.value) }
    }

    /// True when the text is mostly CJK ideographs/kana/hangul.
    public static func isCJK(_ s: String) -> Bool {
        var cjk = 0, other = 0
        for u in s.unicodeScalars {
            switch u.value {
            case 0x3040...0x30FF, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xAC00...0xD7AF, 0xF900...0xFAFF: cjk += 1
            default: if u.properties.isAlphabetic { other += 1 }
            }
        }
        return cjk > 0 && cjk >= other
    }
}
