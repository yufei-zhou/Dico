import Foundation

/// The pronunciation an entry gives under its headword, for the page's header ("[pɔm]"), in the dictionaries that
/// mark it: Larousse's French–Chinese (`<div class="pronunciation"><span class="phonetic">[pɔm]</span>`) and the
/// New Century French–Chinese (`<div class="fh-word">pomme<sup>1</sup></div><span class="fh-pron">[pɔm]</span>`,
/// one for each word of a page: the headword's is taken). Oxford's pages: `OxfordPages.pronunciation`.
enum PagePronunciation {
    static func of(_ html: String, headword: String) -> String? {
        let head = html.prefix(12000)
        if let p = head.range(of: "class=\"pronunciation\""), head.distance(from: head.startIndex, to: p.lowerBound) < 3000,
           let ph = head.range(of: "class=\"phonetic\">", range: p.upperBound..<head.endIndex),
           head.distance(from: p.upperBound, to: ph.lowerBound) < 200 {
            return text(head, from: ph.upperBound)
        }
        let key = Fold.key(headword)
        var from = head.startIndex
        while let w = head.range(of: "class=\"fh-word\">", range: from..<head.endIndex) {
            from = w.upperBound
            guard let end = head.range(of: "</div>", range: w.upperBound..<head.endIndex) else { break }
            // The word without its homograph number ("pomme<sup>1</sup>").
            let word = String(head[w.upperBound..<end.lowerBound])
                .replacingOccurrences(of: #"<sup>[^<]*</sup>"#, with: "", options: .regularExpression)
                .replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
            guard Fold.key(MDictFile.decodeHTMLEntities(word)) == key,
                  let pr = head.range(of: "class=\"fh-pron\">", range: end.upperBound..<head.endIndex),
                  head.distance(from: end.upperBound, to: pr.lowerBound) < 200 else { continue }
            return text(head, from: pr.upperBound)
        }
        return nil
    }

    private static func text(_ s: Substring, from: String.Index) -> String? {
        guard let close = s[from...].firstIndex(of: "<") else { return nil }
        let t = MDictFile.decodeHTMLEntities(String(s[from..<close])).trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty || t.count > 40 ? nil : t
    }
}
