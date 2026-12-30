import AppKit
import MotKit

/// Where a one-line field's text is in the middle of its box: its line — what the selection's band and the caret
/// fill — in the middle, as the system's own fields have it, and its letters alone drawn higher than their line: so far
/// that the word's middle as the eye takes it (`WordMiddle`: by its letters and by its outline) is in the middle, or its
/// capitals' where it holds a label (a dictionary's name, a placeholder). (A field moved up to put its
/// lowercase letters in the middle moved its line with them: the selection's blue sat 1.5 pt high in the search field's
/// capsule. And a word put by its lowercase letters whatever it held stood 1.2 pt high when it was "HIPSTER" — 2.2 pt
/// under the top of the band of what is selected and 4.5 over its foot.)
enum CentredLine {
    /// The height of the font's line: what the field editor lays out, selects and puts its caret in.
    static func height(_ font: NSFont) -> CGFloat { NSLayoutManager().defaultLineHeight(for: font) }

    /// What a text is: a word looked up — its own middle in the middle (`WordMiddle`) —, or a label that begins with a
    /// capital: its capitals.
    enum Letters { case word, capitals }

    /// How far over its baseline the middle of a text is taken to be.
    static func middle(of text: String, font: NSFont, centring letters: Letters = .word) -> CGFloat {
        switch letters {
        case .word: return WordMiddle.height(of: text, font: font)
        case .capitals: return WordMiddle.containsCJK(text) ? WordMiddle.chineseHeight(font) : font.capHeight / 2
        }
    }

    /// How much higher than its line a text is drawn whose middle is so far over its baseline: to the screen's pixel.
    static func raise(middle: CGFloat, font: NSFont, scale: CGFloat) -> CGFloat {
        let m = NSLayoutManager()
        let height = m.defaultLineHeight(for: font), baseline = m.defaultBaselineOffset(for: font)
        return ((baseline - middle - height / 2) * scale).rounded() / scale
    }

    /// How much higher than its line the text is drawn: to the screen's pixel.
    static func raise(_ text: String, font: NSFont, scale: CGFloat, centring letters: Letters = .word) -> CGFloat {
        raise(middle: middle(of: text, font: font, centring: letters), font: font, scale: scale)
    }
}

/// A one-line field with its text in the middle of it (`CentredLine`): as it is shown, and as it is typed in. Its
/// frame is as tall as the box it is in the middle of, or taller: what is drawn higher than its line must fit in it.
class CentredTextField: NSTextField {
    override class var cellClass: AnyClass? {
        get { CentredTextFieldCell.self }
        set {}
    }

    /// What it holds: words looked up, or a label (a dictionary's name).
    var centring = CentredLine.Letters.word { didSet { if centring != oldValue { held = nil; setPlaceholder(); raiseChanged() } } }
    /// Its placeholder begins with a capital ("Search"): in a box of its own (the popup's capsule) that is in the middle.
    /// Elsewhere it stands where a word typed will: a lowercase letter's place.
    var placeholderCentring = CentredLine.Letters.word { didSet { if placeholderCentring != oldValue { setPlaceholder() } } }
    private var placeholder: String?

    // MARK: What stands in the middle

    /// A letter it shows never moves: it stays at the height it came at, whatever comes after it. A text that comes
    /// whole — set by the app, pasted — is in the middle by all its letters from the start. What is typed stands by its
    /// first letter (`WordMiddle.typedHeight`), and stays there as more is typed, when all of it is selected, looked up,
    /// completed from the list or left: this is the middle it has been given, nil a text's own. (It settled by all its
    /// letters then, half a point up or down for one word in three, a point for "NASA" typed in the window. The system's
    /// own fields have one height for every word, too: a lowercase one stands 1.5 pt low in them.) What was typed comes
    /// to its own middle when it comes anew: with another word, or once the field is shown again (`settle`).
    private var held: CGFloat?
    /// Where each text typed or typed over stood, for as long as ⌘Z can bring it back. (One that stood at two heights in that
    /// time — looked up, and typed again later — comes back at the later one.)
    private var places: [String: CGFloat?] = [:]
    private var measured: (text: String, font: NSFont, letters: CentredLine.Letters, middle: CGFloat)?

    private var textFont: NSFont { font ?? .systemFont(ofSize: 13) }
    private var scale: CGFloat { window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2 }
    /// What it says now: in its editor, while it is typed in.
    private var shown: String { currentEditor()?.string ?? cell?.stringValue ?? "" }

    /// How far over its baseline the middle of its text is taken to be, as it is drawn now.
    var middle: CGFloat {
        if let held { return held }
        let text = shown, font = textFont
        if let m = measured, m.text == text, m.font == font, m.letters == centring { return m.middle }
        let middle = CentredLine.middle(of: text, font: font, centring: centring)
        measured = (text, font, centring, middle)
        return middle
    }
    /// How much higher than its line its text is drawn: to the pixel.
    var raise: CGFloat { shown.isEmpty ? 0 : CentredLine.raise(middle: middle, font: textFont, scale: scale) }

    /// On the screen: what it shows is seen.
    var isShown: Bool { window?.isVisible ?? false }

    /// Out of sight, what was typed in it comes to its own middle, by all its letters: so it stands when the field is
    /// shown again — and so does what ⌘Z brings back then.
    func settle() {
        guard !isShown else { return }
        let before = raise
        places = [:]
        held = nil
        if raise != before { raiseChanged() }
    }

    override var stringValue: String {
        get { super.stringValue }
        set { put(newValue) }
    }

    /// The app has it say `text` — in its editor too, while it is typed in. Another text stands by all its letters; what
    /// was typed, put again (looked up: "aller!" without its mark), stays where it is — and so does the word of the list
    /// chosen for it, where some of its letters are there already (`completing`: "al", then "aller").
    func put(_ text: String, completing: Bool = false) {
        let old = Self.word(shown), new = Self.word(text)
        // (What the app puts in its place cannot be taken back.)
        if text != shown { places = [:] }
        held = isShown && !new.isEmpty && (old == new || completing && Self.stays(old, in: new)) ? middle : nil
        super.stringValue = text
        if let editor = currentEditor(), editor.string != text { editor.string = text }
        raiseChanged()
    }
    /// What is looked up of a text: nothing of what stands round its letters, one space between them.
    private static func word(_ s: String) -> String {
        let bare = s.trimmingCharacters(in: .alphanumerics.inverted)
        return (bare.isEmpty ? s : bare).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
    /// A letter of the one is in its place in the other, whatever its accent ("etre", "être"; "paris", "Paris").
    private static func stays(_ a: String, in b: String) -> Bool {
        zip(a, b).contains { !$0.isWhitespace && String($0).compare(String($1), options: .diacriticInsensitive) == .orderedSame }
    }

    /// Its editor is about to change what it says: typed, pasted, cut, an input method's text (`composing`: letters on
    /// their way to characters, written anew whole at each key). `chosen`: over what is selected, or where the caret is.
    fileprivate func typing(over range: NSRange, of old: String, with new: String, composing: Bool, chosen: Bool) {
        let before = raise
        let rest = (old as NSString).replacingCharacters(in: range, with: ""), text = (old as NSString).replacingCharacters(in: range, with: new)
        let was = Self.word(old), now = Self.word(text)
        places[old] = .some(held)
        defer {
            places[text] = .some(held)
            if raise != before { raiseChanged() }
        }
        // (A label's capitals whatever is typed; nothing left: the next letter begins a text.)
        guard centring == .word, !text.isEmpty else { held = nil; return }
        // (What was typed is written again: whole, by an input method; with an accent, its key held — "e" is made "é". Not what
        // is written over it, selected.)
        let again = held != nil && (!now.isEmpty && now == was || !chosen && (composing || was.count == 1 && now.count == 1) && Self.stays(was, in: now))
        if again || !rest.allSatisfy(\.isWhitespace) {
            // Some of what it shows is still there, or what was typed is written again ("p", "pi", "pin"): it stays.
            if held == nil { held = CentredLine.middle(of: old, font: textFont, centring: centring) }
        } else {
            // A text begins, whatever the one before it was ("aller" typed over "à", looked up, stood where the "à" had): a
            // letter says where it is to stand (or the characters chosen for some); more than a letter at once, a paste, is a
            // text whole.
            held = new.count == 1 || composing ? WordMiddle.typedHeight(of: text, font: textFont) : nil
        }
    }
    /// What was typed is taken back, or made again (⌘Z, ⇧⌘Z): it stands where it did. ("NASA", looked up, came back a point too
    /// high, in the place of the "moon" typed over it.)
    fileprivate func takenBack(to text: String) {
        held = places[text] ?? nil
        raiseChanged()
    }
    /// It begins to be typed in: nothing from before can be taken back.
    fileprivate func typingBegins() { places = [:] }
    /// Its text is taken away and put in again as it was: it stays where it is.
    fileprivate func keepingItsPlace(_ change: () -> Void) {
        let text = shown, place = held
        change()
        guard shown == text, held != place else { return }
        held = place
        places[text] = .some(place)
        raiseChanged()
    }

    private func raiseChanged() {
        needsDisplay = true
        (currentEditor() as? RaisedTextView)?.raiseChanged()
    }
    /// Set as high as it is to be drawn: the field editor draws it too, while nothing is typed.
    override var placeholderString: String? {
        get { placeholder }
        set { placeholder = newValue; setPlaceholder() }
    }
    override var font: NSFont? { didSet { held = nil; setPlaceholder() } }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); setPlaceholder() }

    // (Laid out again while it is typed in — narrower or wider, as the window's sidebar is dragged — the system puts
    // the field editor's view somewhere else: its line, the selection's band and the caret 1–2.5 pt off the middle.)
    override func layout() {
        super.layout()
        (cell as? CentredTextFieldCell)?.recentreEditor(in: self)
    }
    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        (cell as? CentredTextFieldCell)?.recentreEditor(in: self)
    }
    override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); setPlaceholder() }

    private func setPlaceholder() {
        guard let placeholder, !placeholder.isEmpty else { placeholderAttributedString = nil; return }
        let font = self.font ?? .systemFont(ofSize: 13)
        // (In a line of the font's height: a baseline moved does not make it taller.)
        let line = NSMutableParagraphStyle()
        line.minimumLineHeight = CentredLine.height(font)
        line.maximumLineHeight = line.minimumLineHeight
        line.alignment = alignment
        line.lineBreakMode = .byTruncatingTail
        // (Where a word typed will stand: its first letter's place, a lowercase letter's.)
        let middle = placeholderCentring == .capitals ? CentredLine.middle(of: placeholder, font: font, centring: .capitals)
            : WordMiddle.typedHeight(of: WordMiddle.containsCJK(placeholder) ? placeholder : "", font: font)
        placeholderAttributedString = NSAttributedString(string: placeholder, attributes: [
            .font: font, .foregroundColor: NSColor.placeholderTextColor, .paragraphStyle: line,
            .baselineOffset: CentredLine.raise(middle: middle, font: font, scale: scale)])
    }
}

/// A `CentredTextField`'s cell: what the system draws and edits at the top of the frame it is handed (less a bezel's
/// margins) it is handed a frame for that puts the line in the middle; the text is drawn higher in it, by the cell and
/// by a field editor of its own (`RaisedTextView`).
final class CentredTextFieldCell: NSTextFieldCell {
    /// Room the field editor's view has over and under the line: what is drawn higher (an accent over a capital) is
    /// not cut off.
    private static let room: CGFloat = 3
    private lazy var editor = RaisedTextView.make()

    override func fieldEditor(for controlView: NSView) -> NSTextView? { editor }

    private func scale(_ v: NSView) -> CGFloat { v.window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2 }

    /// The frame to hand the system for `rect`: its line in the middle of `rect`, on the pixel grid.
    private func frame(centring rect: NSRect, in v: NSView) -> NSRect {
        let inner = drawingRect(forBounds: rect)
        let over = v.isFlipped ? inner.minY - rect.minY : rect.maxY - inner.maxY
        let under = v.isFlipped ? rect.maxY - inner.maxY : inner.minY - rect.minY
        let h = CentredLine.height(font ?? .systemFont(ofSize: 13)), s = scale(v)
        let y = ((rect.midY - h / 2) * s).rounded() / s
        return NSRect(x: rect.minX, y: y - (v.isFlipped ? over : under), width: rect.width, height: h + over + under)
    }

    /// The frame to hand the system for the field editor in `rect`: its line in the middle, with room over and under it.
    private func editorFrame(centring rect: NSRect, in v: NSView) -> NSRect {
        frame(centring: rect, in: v).insetBy(dx: 0, dy: -Self.room)
    }

    private func begin(in controlView: NSView, with textObj: NSText) {
        let field = controlView as? CentredTextField
        (textObj as? RaisedTextView)?.field = field
        field?.typingBegins()
    }

    override func select(withFrame rect: NSRect, in controlView: NSView, editor textObj: NSText, delegate: Any?, start selStart: Int, length selLength: Int) {
        begin(in: controlView, with: textObj)
        super.select(withFrame: editorFrame(centring: rect, in: controlView), in: controlView,
                     editor: textObj, delegate: delegate, start: selStart, length: selLength)
        makeRoom(in: textObj)
    }

    override func edit(withFrame rect: NSRect, in controlView: NSView, editor textObj: NSText, delegate: Any?, event: NSEvent?) {
        begin(in: controlView, with: textObj)
        super.edit(withFrame: editorFrame(centring: rect, in: controlView), in: controlView,
                   editor: textObj, delegate: delegate, event: event)
        makeRoom(in: textObj)
    }

    /// The field editor put back where `select`/`edit` put it, over and under: in the middle of the field as it is
    /// now, all of it (the room over and under its line) inside the view it is clipped by. (Across, as the system has it.)
    func recentreEditor(in field: NSTextField) {
        guard let editor = field.currentEditor(), let clip = editor.superview as? NSClipView, clip.superview === field else { return }
        let want = drawingRect(forBounds: editorFrame(centring: field.bounds, in: field))
        let now = editor.convert(editor.bounds, to: field)
        let dy = want.minY - now.minY
        var f = clip.frame
        f.origin.y += dy
        // (Its view as tall as it, at least: the system's may have lost what it had over and under it.)
        if field.isFlipped { f.size.height = max(f.height, want.maxY - f.minY) } else { f.size.height = max(f.height, f.maxY - want.minY) }
        if f != clip.frame { clip.frame = f }
    }

    /// (The room over and under the line from the start: a click that begins the editing — a label's, renamed — holds the
    /// editor until the button is let go, and its text stood the room higher meanwhile.)
    override func setUpFieldEditorAttributes(_ textObj: NSText) -> NSText {
        let t = super.setUpFieldEditorAttributes(textObj)
        (t as? NSTextView)?.textContainerInset = NSSize(width: 0, height: Self.room)
        return t
    }

    /// The editor's line where it was handed it, the room over and under it clear: a background (a label's, being
    /// renamed in a table) only behind the line, as the system's editor had it.
    private func makeRoom(in textObj: NSText) {
        (textObj as? NSTextView)?.textContainerInset = NSSize(width: 0, height: Self.room)
        (textObj.superview as? NSClipView)?.drawsBackground = false
    }

    override func drawInterior(withFrame cellFrame: NSRect, in controlView: NSView) {
        // (A placeholder is set as high as it is drawn: `CentredTextField`.)
        let text = stringValue
        let field = controlView as? CentredTextField
        let raise = text.isEmpty ? 0 : field?.raise ?? CentredLine.raise(text, font: font ?? .systemFont(ofSize: 13), scale: scale(controlView))
        super.drawInterior(withFrame: frame(centring: cellFrame, in: controlView).offsetBy(dx: 0, dy: controlView.isFlipped ? -raise : raise),
                           in: controlView)
    }
}

/// The field editor of a `CentredTextFieldCell`: set up as the window's own is, and its text drawn higher than its line
/// by as much as the field says (`CentredTextField.raise`), as the cell draws it (`RaisedTextLayoutFragment`) — its
/// selection and caret where its line is.
final class RaisedTextView: NSTextView, NSTextLayoutManagerDelegate {
    /// The field it edits.
    weak var field: CentredTextField?
    var raise: CGFloat { field?.raise ?? 0 }

    /// The field puts its text higher or lower than it was: laid out and drawn again.
    func raiseChanged() {
        if let m = textLayoutManager { m.invalidateLayout(for: m.documentRange) }
        needsDisplay = true
    }

    /// (Before the text changes: where it will stand is decided by what is typed over what — `CentredTextField`.)
    override func shouldChangeText(in affectedCharRange: NSRange, replacementString: String?) -> Bool {
        guard super.shouldChangeText(in: affectedCharRange, replacementString: replacementString) else { return false }
        if !undoing, let replacementString, affectedCharRange.location != NSNotFound, NSMaxRange(affectedCharRange) <= (string as NSString).length {
            field?.typing(over: affectedCharRange, of: string, with: replacementString, composing: composing || hasMarkedText(),
                          chosen: affectedCharRange == selectedRange())
        }
        return true
    }

    /// An input method puts what was chosen in the place of its letters: they are no longer marked as its own by the time
    /// `shouldChangeText` is asked. ("NASA" typed in a Chinese one and left as it is with ↩ was taken for a paste.)
    private var composing = false
    override func insertText(_ string: Any, replacementRange: NSRange) {
        composing = hasMarkedText()
        defer { composing = false }
        super.insertText(string, replacementRange: replacementRange)
    }

    /// (All of it selected before its letters are chosen — "nihao", ⌘A —: they are no longer its own, and stay. The system
    /// takes them away and puts them in as a paste.)
    override func unmarkText() {
        guard let field, hasMarkedText() else { return super.unmarkText() }
        field.keepingItsPlace { super.unmarkText() }
    }

    /// ⌘Z and ⇧⌘Z change the text, and the system's newer editor says nothing of it (macOS 27): the field hears of it from
    /// here, as of what is typed. (The list and the page stayed those of the word that was taken back.)
    private var undone: (from: String, said: Bool)?
    private var undoing: Bool { undoManager.map { $0.isUndoing || $0.isRedoing } ?? false }
    override func didChangeText() {
        undone?.said = true
        super.didChangeText()
    }
    private func hearOfUndo() {
        let center = NotificationCenter.default
        for name in [NSNotification.Name.NSUndoManagerWillUndoChange, .NSUndoManagerWillRedoChange] {
            center.addObserver(self, selector: #selector(willUndo), name: name, object: nil)
        }
        for name in [NSNotification.Name.NSUndoManagerDidUndoChange, .NSUndoManagerDidRedoChange] {
            center.addObserver(self, selector: #selector(didUndo), name: name, object: nil)
        }
    }
    @objc private func willUndo(_ n: Notification) {
        undone = n.object as? UndoManager === undoManager && field?.currentEditor() === self ? (string, false) : nil
    }
    @objc private func didUndo(_ n: Notification) {
        guard let undone else { return }
        self.undone = nil
        guard undone.from != string else { return }
        field?.takenBack(to: string)
        if !undone.said { didChangeText() }
    }

    static func make() -> RaisedTextView {
        let v = RaisedTextView(usingTextLayoutManager: true)
        v.textLayoutManager?.delegate = v
        v.hearOfUndo()
        v.isFieldEditor = true
        v.isRichText = false
        v.importsGraphics = false
        // (`allowsUndo` is the cell's to set: it then gives each editing an undo manager of its own, gone with it — what was
        // typed is not taken back once the field is left, as in the system's own. Set here, the steps were the window's, and
        // stayed: a ⌘Z took "moon" out of the "lunar" the app had the field say since, and left an "r"; out of a shorter word
        // it threw, and ⌘Z did nothing in that window ever after.)
        v.usesFontPanel = false
        v.usesFindBar = false
        v.isContinuousSpellCheckingEnabled = false
        v.isAutomaticSpellingCorrectionEnabled = false
        v.isAutomaticQuoteSubstitutionEnabled = false
        v.isAutomaticDashSubstitutionEnabled = false
        v.isAutomaticLinkDetectionEnabled = false
        v.writingToolsBehavior = .limited
        v.textContainer?.lineFragmentPadding = 2
        return v
    }

    override func drawBackground(in rect: NSRect) {
        guard drawsBackground else { return }
        backgroundColor.setFill()
        bounds.insetBy(dx: 0, dy: textContainerInset.height).intersection(rect).fill()
    }

    func textLayoutManager(_ m: NSTextLayoutManager, textLayoutFragmentFor location: NSTextLocation, in element: NSTextElement) -> NSTextLayoutFragment {
        RaisedTextLayoutFragment(textElement: element, range: element.elementRange)
    }
}

/// The line of a `RaisedTextView`: drawn higher by as much as its field says (`CentredTextField.raise`), with room made
/// over it for that.
final class RaisedTextLayoutFragment: NSTextLayoutFragment {
    private var raise: CGFloat { (textLayoutManager?.textContainer?.textView as? RaisedTextView)?.raise ?? 0 }
    override var renderingSurfaceBounds: CGRect {
        // (Where it is drawn, and where it would have been: drawn lower — a negative raise —, its foot was cut off.)
        let b = super.renderingSurfaceBounds
        return b.union(b.offsetBy(dx: 0, dy: -raise))
    }
    override func draw(at point: CGPoint, in context: CGContext) {
        super.draw(at: CGPoint(x: point.x, y: point.y - raise), in: context)
    }
}
