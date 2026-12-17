import AppKit

/// Where a one-line field's text is in the middle of its box: its line — what the selection's band and the caret
/// fill — in the middle, as the system's own fields have it, and its letters alone drawn higher than their line: so far
/// that its lowercase letters are in the middle (`RowText`), or its capitals where it holds a label (a dictionary's
/// name, a placeholder), or, where it holds Chinese, its characters. (A field moved
/// up to put its lowercase letters in the middle moved its line with them: the selection's blue sat 1.5 pt high in the
/// search field's capsule. And Chinese typed there sat 1–1.5 pt high: its characters are as tall as capitals.)
enum CentredLine {
    /// The height of the font's line: what the field editor lays out, selects and puts its caret in.
    static func height(_ font: NSFont) -> CGFloat { NSLayoutManager().defaultLineHeight(for: font) }

    /// What of a text is in the middle: the lowercase letters of a word, or the capitals of a label that begins with one.
    enum Letters { case lowercase, capitals }

    /// How much higher than its line the text is drawn: to the screen's pixel.
    static func raise(_ text: String, font: NSFont, scale: CGFloat, centring letters: Letters = .lowercase) -> CGFloat {
        let m = NSLayoutManager()
        let height = m.defaultLineHeight(for: font), baseline = m.defaultBaselineOffset(for: font)
        // (A Chinese character's middle, its ink's top to bottom, is 0.355 of the size over the baseline: PingFang,
        // which the system font falls back on for it, at 13 and 17 pt.)
        let middle = containsCJK(text) ? 0.355 * font.pointSize : (letters == .capitals ? font.capHeight : font.xHeight) / 2
        return ((baseline - middle - height / 2) * scale).rounded() / scale
    }

    static func containsCJK(_ s: String) -> Bool {
        s.unicodeScalars.contains { c in
            let v = c.value
            return (0x2E80...0x9FFF).contains(v) || (0xAC00...0xD7AF).contains(v) || (0xF900...0xFAFF).contains(v)
                || (0xFF00...0xFFEF).contains(v) || (0x20000...0x3FFFF).contains(v)
        }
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
    var centring = CentredLine.Letters.lowercase { didSet { if centring != oldValue { setPlaceholder(); needsDisplay = true } } }
    /// Its placeholder begins with a capital ("Search"): in a box of its own (the popup's capsule) that is in the middle.
    /// Elsewhere it stands where a word typed will.
    var placeholderCentring = CentredLine.Letters.lowercase { didSet { if placeholderCentring != oldValue { setPlaceholder() } } }
    private var placeholder: String?
    /// Set as high as it is to be drawn: the field editor draws it too, while nothing is typed.
    override var placeholderString: String? {
        get { placeholder }
        set { placeholder = newValue; setPlaceholder() }
    }
    override var font: NSFont? { didSet { setPlaceholder() } }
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
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        placeholderAttributedString = NSAttributedString(string: placeholder, attributes: [
            .font: font, .foregroundColor: NSColor.placeholderTextColor, .paragraphStyle: line,
            .baselineOffset: CentredLine.raise(placeholder, font: font, scale: scale, centring: placeholderCentring)])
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
    private func letters(_ v: NSView) -> CentredLine.Letters { (v as? CentredTextField)?.centring ?? .lowercase }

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

    override func select(withFrame rect: NSRect, in controlView: NSView, editor textObj: NSText, delegate: Any?, start selStart: Int, length selLength: Int) {
        (textObj as? RaisedTextView)?.base = (font, scale(controlView), letters(controlView))
        super.select(withFrame: editorFrame(centring: rect, in: controlView), in: controlView,
                     editor: textObj, delegate: delegate, start: selStart, length: selLength)
        makeRoom(in: textObj)
    }

    override func edit(withFrame rect: NSRect, in controlView: NSView, editor textObj: NSText, delegate: Any?, event: NSEvent?) {
        (textObj as? RaisedTextView)?.base = (font, scale(controlView), letters(controlView))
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
        let raise = text.isEmpty ? 0 : CentredLine.raise(text, font: font ?? .systemFont(ofSize: 13), scale: scale(controlView), centring: letters(controlView))
        super.drawInterior(withFrame: frame(centring: cellFrame, in: controlView).offsetBy(dx: 0, dy: controlView.isFlipped ? -raise : raise),
                           in: controlView)
    }
}

/// The field editor of a `CentredTextFieldCell`: set up as the window's own is, and its text drawn higher than its line
/// by what it holds, as the cell draws it (`RaisedTextLayoutFragment`) — its selection and caret where its line is.
final class RaisedTextView: NSTextView, NSTextLayoutManagerDelegate {
    /// The field's font, the screen's scale and what of its text is in the middle, while it edits a field. (Its text's own
    /// font is another where the system font has no glyph: PingFang's for Chinese.)
    var base: (font: NSFont?, scale: CGFloat, centring: CentredLine.Letters) = (nil, 2, .lowercase)

    static func make() -> RaisedTextView {
        let v = RaisedTextView(usingTextLayoutManager: true)
        v.textLayoutManager?.delegate = v
        v.isFieldEditor = true
        v.isRichText = false
        v.importsGraphics = false
        v.allowsUndo = true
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

/// The line of a `RaisedTextView`: drawn higher by what it says (`CentredLine`), with room made over it for that.
final class RaisedTextLayoutFragment: NSTextLayoutFragment {
    private var raise: CGFloat {
        guard let view = textLayoutManager?.textContainer?.textView as? RaisedTextView,
              let text = (textElement as? NSTextParagraph)?.attributedString.string else { return 0 }
        return CentredLine.raise(text, font: view.base.font ?? view.font ?? .systemFont(ofSize: 13), scale: view.base.scale, centring: view.base.centring)
    }
    override var renderingSurfaceBounds: CGRect {
        // (Where it is drawn, and where it would have been: drawn lower — a negative raise —, its foot was cut off.)
        let b = super.renderingSurfaceBounds
        return b.union(b.offsetBy(dx: 0, dy: -raise))
    }
    override func draw(at point: CGPoint, in context: CGContext) {
        super.draw(at: CGPoint(x: point.x, y: point.y - raise), in: context)
    }
}
