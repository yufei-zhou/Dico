import AppKit
import MotCore

/// Words that begin with what is typed, the commonest first, as the Mac's own spelling completes them (nothing leaves
/// the Mac): each language's list taken in turns. On the main thread.
@MainActor public enum Completions {
    public static func likely(_ text: String, languages: [String]) -> [String] {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !t.contains(" ") else { return [] }
        let sc = NSSpellChecker.shared
        let range = NSRange(location: 0, length: (t as NSString).length)
        let lists = languages.map { sc.completions(forPartialWordRange: range, in: t, language: $0, inSpellDocumentWithTag: 0) ?? [] }
        var out: [String] = []
        for i in 0..<(lists.map(\.count).max() ?? 0) { for l in lists where i < l.count { out.append(l[i]) } }
        return out
    }

    /// The languages of the dictionaries' words (not of their translations) the spelling knows: `first` first.
    public static func languages(of dicts: [MotDictionary], first: String?) -> [String] {
        let known = NSSpellChecker.shared.availableLanguages
        var out: [String] = []
        for l in [first].compactMap({ $0 }) + dicts.flatMap({ ArticleView.wordLanguages(of: $0) }) {
            let code = String(l.prefix(2)).lowercased()
            if !out.contains(code), known.contains(where: { $0 == code || $0.hasPrefix(code + "_") }) { out.append(code) }
        }
        return out
    }
}
