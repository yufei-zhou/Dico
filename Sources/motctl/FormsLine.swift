import MotCore

/// What the line under the title is made of: the form the word read is, and the words offered with "Also".
func printFormsLine(_ r: LookupResult) {
    if !r.formTags.isEmpty { print("form: " + r.formTags.joined(separator: " | ")) }
    if !r.standardForms.isEmpty { print("instead: " + r.standardForms.joined(separator: ", ") + " (" + r.standardTags.joined(separator: " | ") + ")") }
    guard !r.otherForms.isEmpty else { return }
    print("also: " + r.otherForms.map { f -> String in
        switch r.otherFormNotes[f] {
        case .itself(let gloss)?: return "\(f) (its own entry: \(gloss))"
        case .base(let tags)?: return "\(f) (\(tags.isEmpty ? "a form of it" : tags.joined(separator: " | ")))"
        case nil: return f
        }
    }.joined(separator: " · "))
}
