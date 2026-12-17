import Foundation

/// A word read off a list of words: what is typed names one of its rows, and the row says what the word means. The
/// popup's list counts it as looked up once it has said so for a moment (`PopupController`), as an entry shown that long
/// is: "chair" typed, "椅子" read under it and the box closed — chair is in Recent, no ↩ needed.
public enum ListRead {
    /// The row that what is typed names, of a list's rows — each a word, and the form typed it is the base of where it
    /// is one ("mangeons → manger"); a title's word is empty:
    /// the word as it is written; else as the list writes it ("Chair": chair; "PO" typed where "po" and "PO" both are: PO);
    /// else the form typed ("mangeons": manger). Spaces as typed do not count ("ice  cream": ice cream).
    /// None for a word only begun ("elepha"), another written with an accent ("the": not thé), Chinese (its rows are the
    /// words it means, none of them what was typed), nothing typed. (A beginning that is a word of its own is that word:
    /// "appl", an abbreviation the dictionaries have.)
    public static func row(named typed: String, in rows: [(word: String, from: String?)]) -> Int? {
        let t = plain(typed)
        guard !t.isEmpty else { return nil }
        func same(_ a: String?, exactly: Bool) -> Bool {
            guard let a else { return false }
            let p = plain(a)
            return !p.isEmpty && (exactly ? p == t : p.compare(t, options: .caseInsensitive) == .orderedSame)
        }
        return rows.firstIndex { same($0.word, exactly: true) }
            ?? rows.firstIndex { same($0.word, exactly: false) }
            ?? rows.firstIndex { same($0.from, exactly: true) }
            ?? rows.firstIndex { same($0.from, exactly: false) }
    }

    private static func plain(_ s: String) -> String {
        s.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }
}
