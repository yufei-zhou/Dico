import Foundation
import NaturalLanguage

/// Whether a word written with a capital is a name, or an ordinary word that has it from its place or its writer: "Boeing
/// Co", "Je suis Léa" — not "Pure Fe is soft", "Je suis Professeur".
enum ProperNames {
    private static let lock = NSLock()
    nonisolated(unsafe) private static let tagger = NLTagger(tagSchemes: [.nameType])
    static let all: Set<NLTag> = [.personalName, .placeName, .organizationName]

    /// The system's analysis has a name's base form with its capital ("léa": "Léa", "boeing": "Boeing"), an ordinary word's
    /// without it ("Professeur": "professeur"). Where it has both ("Marie", and "marier"), or neither, what it reads the
    /// word as in the text decides.
    /// - Parameter kinds: the names that count there: a person's, a place's, a company's.
    static func isName(_ word: String, at range: NSRange, in text: String, language: String, kinds: Set<NLTag> = all) -> Bool {
        guard word.first?.isUppercase == true, let place = Range(range, in: text) else { return false }
        // (Of words that a hyphen joins, a name's have capitals after it too: "Coca-Cola", not "Water-cooled".)
        let parts = word.split(whereSeparator: { $0 == "-" || Fold.hyphens.contains($0) })
        if parts.count > 1 { return parts.dropFirst().contains { $0.first?.isUppercase == true } }
        switch hasCapital(word, language) {
        case false: return false
        case true where hasCapital(word.lowercased(), language) != false: return true
        default: break
        }
        lock.lock(); defer { lock.unlock() }
        tagger.string = text
        tagger.setLanguage(NLLanguage(language), range: text.startIndex..<text.endIndex)
        return tagger.tag(at: place.lowerBound, unit: .word, scheme: .nameType).0.map(kinds.contains) ?? false
    }
    /// A word by itself is a name and no ordinary word, however it is written: "tom", "england" — not "mark", "will".
    static func isOne(_ word: String, language: String) -> Bool {
        let capital = word.prefix(1).uppercased() + word.dropFirst()
        return hasCapital(capital, language) == true && hasCapital(word.lowercased(), language) != false
    }
    /// The base form the system's analysis has for a word by itself is written with a capital; nil where it has none.
    private static func hasCapital(_ word: String, _ language: String) -> Bool? {
        Morphology.lemma(of: word, in: word, range: word.startIndex..<word.endIndex, language: language)?.first?.isUppercase
    }
}
