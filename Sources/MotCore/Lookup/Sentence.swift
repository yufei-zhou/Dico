import Foundation

public enum Sentence {
    /// The sentence around a UTF-16 offset of `text`, on one line and at most `limit` characters
    /// (a longer one is cut at word boundaries around the offset). This is all the context GPT gets.
    public static func around(_ text: String, offset: Int, limit: Int = 300) -> String {
        let ns = text as NSString
        guard ns.length > 0 else { return "" }
        let at = min(max(0, offset), ns.length - 1)
        var range = self.range(in: text, offset: offset)
        if range.length > limit {
            var start = max(range.location, at - limit / 2)
            var end = min(range.location + range.length, start + limit)
            start = max(range.location, end - limit)
            let space = CharacterSet.whitespacesAndNewlines
            while start > range.location, start < at, let u = Unicode.Scalar(ns.character(at: start - 1)), !space.contains(u) { start += 1 }
            while end < range.location + range.length, end > at + 1, let u = Unicode.Scalar(ns.character(at: end)), !space.contains(u) { end -= 1 }
            range = NSRange(location: start, length: max(1, end - start))
        }
        return ns.substring(with: range).split(whereSeparator: { $0.isNewline || $0 == "\t" }).joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
    }

    /// UTF-16 range of the sentence around an offset (the whole text when it has no sentences).
    public static func range(in text: String, offset: Int) -> NSRange {
        let ns = text as NSString
        var range = NSRange(location: 0, length: ns.length)
        guard ns.length > 0 else { return range }
        let at = min(max(0, offset), ns.length - 1)
        ns.enumerateSubstrings(in: range, options: [.bySentences, .substringNotRequired]) { _, r, _, stop in
            if at >= r.location, at < r.location + r.length { range = r; stop.pointee = true }
        }
        return range
    }

    /// Number of words in a text.
    public static func wordCount(_ text: String) -> Int { WordAt.tokens(in: text).count }

    /// Whether a selection is where a word was read, for a selection whose place on screen the app
    /// does not give: the word at `offset` of `text` is in the selection next to one of its
    /// neighbours there, or is all of it. Case, accents and the kind of apostrophe are not compared
    /// (the text may have been read off a picture of the screen).
    public static func selection(_ selection: String, holds text: String, offset: Int) -> Bool {
        func fold(_ s: String) -> String {
            Fold.punctuation(s).folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        }
        let own = WordAt.tokens(in: selection).map { fold($0.text) }
        let read = WordAt.tokens(in: text)
        guard !own.isEmpty, let k = WordAt.tokenIndex(in: read, at: offset) else { return false }
        let word = fold(read[k].text)
        if WordAt.isCJK(word) {
            // Writing without spaces: the character under the pointer with the one before or after it.
            let units = Array(read[k].text.utf16), at = offset - read[k].range.location
            let whole = selection.filter { !$0.isWhitespace }
            guard at >= 0, at < units.count else { return false }
            if whole.utf16.count == 1 { return whole == String(decoding: units[at...at], as: UTF16.self) }
            for start in [at - 1, at] where start >= 0 && start + 1 < units.count {
                if whole.contains(String(decoding: units[start...(start + 1)], as: UTF16.self)) { return true }
            }
            return false
        }
        if own.count == 1 { return own[0] == word }
        for i in own.indices where own[i] == word {
            if i > 0, k > 0, own[i - 1] == fold(read[k - 1].text) { return true }
            if i + 1 < own.count, k + 1 < read.count, own[i + 1] == fold(read[k + 1].text) { return true }
        }
        return false
    }
}
