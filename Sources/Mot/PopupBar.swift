import AppKit
import MotKit
import MotCore

/// A small light-grey pill on the popup's bar ("✦ Ask AI", "Webster ↗"): darker under the pointer, darker still while
/// pressed and for a moment after a click, with a hand for a pointer. (A bezel would look switched off in a popup that
/// is not the key window.)
final class PillButton: NSButton {
    /// The bar's height for all three: the search field's capsule and the pills (and the page's tabs below).
    static let height: CGFloat = 24
    private var hovering = false { didSet { if hovering != oldValue { refresh() } } }
    /// What it would do is not done here (the AI is not asked about a letter, a number, punctuation): fainter, and a
    /// press only sounds.
    var dimmed = false { didSet { if dimmed != oldValue { refresh() } } }
    private var flashing = false
    private var area: NSTrackingArea?

    init(_ label: String) {
        super.init(frame: .zero)
        title = label
        setButtonType(.momentaryPushIn)
        isBordered = false
        (cell as? NSButtonCell)?.highlightsBy = []
        refusesFirstResponder = true
        focusRingType = .none
        refresh()
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var intrinsicContentSize: NSSize {
        NSSize(width: (attributedTitle.size().width + 2 * SearchCapsule.textInset).rounded(.up), height: Self.height)
    }

    func setLabel(_ label: String) {
        guard label != title else { return }
        title = label
        refresh()
        invalidateIntrinsicContentSize()
    }

    override var isHighlighted: Bool { didSet { refresh() } }

    private func refresh() {
        attributedTitle = NSAttributedString(string: title, attributes: [
            .font: NSFont.systemFont(ofSize: 12, weight: .medium),
            .foregroundColor: dimmed ? NSColor(white: 0.71, alpha: 1) : NSColor(white: hovering || isHighlighted ? 0.1 : 0.3, alpha: 1)])
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor(white: 0, alpha: dimmed ? 0.035 : isHighlighted || flashing ? 0.16 : hovering ? 0.1 : 0.055).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2).fill()
        // Its label's capitals in the middle of the pill, and its sign with them (`RowText.capitals`).
        let t = attributedTitle
        guard t.length > 0 else { return }
        let font = t.attribute(.font, at: 0, effectiveRange: nil) as? NSFont ?? .systemFont(ofSize: 12, weight: .medium)
        let scale = window?.backingScaleFactor ?? 2
        let w = ceil(t.size().width)
        let x = ((bounds.width - w) / 2 * scale).rounded() / scale
        let y = isFlipped ? RowText.capitals(middle: bounds.midY, font: font, scale: scale)
            : ((bounds.midY - font.capHeight / 2) * scale).rounded() / scale
        t.draw(with: NSRect(x: x, y: y, width: w + 1, height: 0), options: [])
    }

    /// A click shows: the pill stays dark for a moment.
    func flash() {
        flashing = true
        refresh()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            MainActor.assumeIsolated { self?.flashing = false; self?.refresh() }
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area { removeTrackingArea(area) }
        // (Always: the popup is seldom the key window, nor Dico the active app.)
        let a = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .cursorUpdate, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(a)
        area = a
    }
    override func mouseEntered(with event: NSEvent) { hovering = true; NSCursor.pointingHand.set() }
    override func mouseExited(with event: NSEvent) { hovering = false; NSCursor.arrow.set() }
    override func cursorUpdate(with event: NSEvent) { NSCursor.pointingHand.set() }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }

    /// The popup went away with the pointer on it (no "exited" comes then): the next one shows it plain.
    func endHover() { hovering = false }

    /// Tests: as if the pointer were on it.
    func debugHover(_ on: Bool) { hovering = on }
    var debugHovering: Bool { hovering }
}

/// The popup's search field as the pills beside it are drawn: a light-grey capsule of their height, the field inside
/// without a bezel, its text as far from the round end as theirs. A click anywhere in it types in the field. The field
/// is as tall as the capsule: its line (the selection's band, the caret) in the middle of it, and so what is typed, by its
/// first letter (`WordMiddle.typedHeight`), and its placeholder, by its capital — `CentredTextField`.
final class SearchCapsule: NSView {
    /// From the capsule's edge to its text (the pills' too).
    static let textInset: CGFloat = 12
    /// … with the magnifying glass before it.
    static let iconTextInset: CGFloat = 30
    /// From the capsule's edge to the magnifying glass.
    static let iconInset: CGFloat = 10
    /// Where the words of the rows under the quick lookup's field begin, from the field's edge: a little inside the
    /// magnifying glass, at its middle — not on its edge.
    static let rowsInset: CGFloat = iconInset + 6.5
    let field: PopupSearchField
    private var area: NSTrackingArea?
    private var leading: NSLayoutConstraint?
    /// A magnifying glass before the text: the quick lookup's field — at first all there is in its box to say what
    /// the box is for.
    var showsIcon = false {
        didSet {
            guard showsIcon != oldValue else { return }
            leading?.constant = showsIcon ? Self.iconTextInset : Self.textInset
            needsDisplay = true
        }
    }
    /// The magnifying glass: a little bigger than the text, as dark as a search field's own (black at half, the
    /// secondary label's colour) — drawn at that alpha. (A palette colour's alpha comes out squared: 0.42 drew as 0.18.)
    private static let glass: NSImage? = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)?
        .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 13, weight: .medium))
    private static let glassAlpha: CGFloat = 0.5
    /// Where its picture begins, from the capsule's top: half a point under the middle, on the screen's pixel grid. (In the
    /// middle by all of its ink, handle and all, its ring stood a point over it, and over the letters beside it.)
    static func glassTop(_ height: CGFloat, in capsule: CGFloat, scale: CGFloat) -> CGFloat {
        (((capsule - height) / 2 + 0.5) * scale).rounded() / scale
    }

    init(field: PopupSearchField) {
        self.field = field
        super.init(frame: .zero)
        field.isBezeled = false
        field.isBordered = false
        field.drawsBackground = false
        field.placeholderCentring = .capitals
        field.translatesAutoresizingMaskIntoConstraints = false
        addSubview(field)
        let leading = field.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.textInset)
        self.leading = leading
        NSLayoutConstraint.activate([
            leading,
            field.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Self.textInset),
            field.topAnchor.constraint(equalTo: topAnchor),
            field.bottomAnchor.constraint(equalTo: bottomAnchor),
            heightAnchor.constraint(equalToConstant: PillButton.height),
        ])
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func draw(_ dirtyRect: NSRect) {
        NSColor(white: 0, alpha: 0.055).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2).fill()
        if showsIcon, let glass = Self.glass {
            let s = glass.size, top = Self.glassTop(s.height, in: bounds.height, scale: window?.backingScaleFactor ?? 2)
            glass.draw(in: NSRect(x: Self.iconInset, y: bounds.height - s.height - top, width: s.width, height: s.height),
                       from: .zero, operation: .sourceOver, fraction: Self.glassAlpha)
        }
    }

    override var needsPanelToBecomeKey: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        if field.currentEditor() == nil { window?.makeFirstResponder(field) }
    }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area { removeTrackingArea(area) }
        let a = NSTrackingArea(rect: bounds, options: [.cursorUpdate, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(a)
        area = a
    }
    override func cursorUpdate(with event: NSEvent) { NSCursor.iBeam.set() }
}

/// One line of a list's row, set on a baseline, on the screen's pixel grid: of a word, most words' middle in the middle of
/// the row; of a label, its capitals'. (Text set in the middle of its line's height, ascender to descender, sat 1–1.5 pt
/// low beside its row's middle.) Cut at the end with "…" where it is wider than its room — not after a part of speech,
/// without what it says.
enum RowText {
    /// The baseline of a word alone in its row, whatever the word: halfway between where a lowercase word and one in
    /// capitals would have it, half a point at most from nearly every word's own middle. (By each word's own, one's line
    /// stood a point higher in its row than the next one's; by the lowercase letters, a word in capitals stood 1.3 pt high.)
    static func word(middle: CGFloat, font: NSFont, scale: CGFloat) -> CGFloat {
        ((middle + (font.xHeight + font.capHeight) / 4) * scale).rounded() / scale
    }

    /// The baseline that puts the font's capitals in the middle at `middle`: of a label that begins with one — a pill's, a
    /// row of the box's own, a dictionary's name —, as the system's own buttons and menus have theirs. (With its lowercase
    /// letters there such a label stood 1–1.3 pt high: its capital is what is seen against its box's edges.)
    static func capitals(middle: CGFloat, font: NSFont, scale: CGFloat) -> CGFloat {
        ((middle + font.capHeight / 2) * scale).rounded() / scale
    }

    /// Draws the line on the baseline from `x`, `width` wide at most; how wide it is drawn.
    @discardableResult
    static func draw(_ s: NSAttributedString, x: CGFloat, baseline: CGFloat, width: CGFloat) -> CGFloat {
        guard width > 0, s.length > 0 else { return 0 }
        let line = fit(s, width: width)
        line.draw(with: NSRect(x: x, y: baseline, width: width, height: 0), options: [])
        return min(ceil(line.size().width), width)
    }

    /// The line as wide as `width` at most: cut where it must be, with "…".
    static func fit(_ s: NSAttributedString, width: CGFloat) -> NSAttributedString {
        guard s.size().width > width else { return s }
        let labels = PartOfSpeech.labelRanges(in: s.string)
        var lo = 0, hi = s.length - 1
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if cut(s, mid, labels).size().width <= width { lo = mid } else { hi = mid - 1 }
        }
        return cut(s, lo, labels)
    }

    private static func cut(_ s: NSAttributedString, _ n: Int, _ labels: [NSRange]) -> NSAttributedString {
        var keep = n == 0 ? NSRange(location: 0, length: 0) : (s.string as NSString).rangeOfComposedCharacterSequences(for: NSRange(location: 0, length: n))
        // (Nor after a part of speech: "烟抽得很多；adj.…" is "烟抽得很多…".)
        if let l = labels.first(where: { keep.length > $0.location && keep.length <= NSMaxRange($0) + 1 }) { keep.length = l.location }
        let m = NSMutableAttributedString(attributedString: s.attributedSubstring(from: NSRange(location: 0, length: min(keep.length, s.length))))
        // (Not after a space or a separator: "银行；…" is "银行…".)
        while let last = m.string.unicodeScalars.last, " ；，、,;".unicodeScalars.contains(last) { m.deleteCharacters(in: NSRange(location: m.length - 1, length: 1)) }
        m.append(NSAttributedString(string: "…", attributes: s.attributes(at: max(0, min(m.length, s.length) - 1), effectiveRange: nil)))
        return m
    }
}

/// Words that begin with what is typed in the popup's search field, over the top of the entry: ↑↓ choose one, ↩ looks
/// it up (or a click), Esc closes the list. In the quick lookup's box with nothing looked up yet it is the box's own
/// rows, as a menu's are (`flat`): those words, or — nothing typed — what the box offers besides (`PopupController.
/// QuickCommand`). A word's row is two lines, as Frhelper's quick lookup has them: the word, and under it in grey what
/// it means (`gloss`).
final class SuggestionList: NSView {
    struct Item: Equatable {
        let word: String; let from: String?
        /// The word's language, where the list knows it (a word found by Chinese): a click on it opens it in that language.
        var language: String? = nil
        /// A group's title, as the window's lists have one ("Related"): no word, not to be chosen.
        var header = false
        /// Found by a Chinese word: where (`Suggestion.match`) — what its row says is that definition.
        var match: LookupEngine.ChineseMatch? = nil
        /// The language beside the word, as the window's lists have it: of a word not English ("pain  FR").
        var mark: String? { language.flatMap { $0.hasPrefix("en") || $0.isEmpty ? nil : $0.prefix(2).uppercased() } }
    }
    /// A row of one line: the box's own rows (`ownRows`), a group's title.
    static let rowHeight: CGFloat = 24
    /// A word's row: the word, and what it means under it.
    static let wordRowHeight: CGFloat = 40
    /// The word, and what it means: a size under the word's, as Frhelper's quick lookup has them (14 and 11 pt there).
    static let wordFont = NSFont.systemFont(ofSize: 14)
    static let glossFont = NSFont.systemFont(ofSize: 11)
    /// The box's own rows, as a menu's.
    private static let menuFont = NSFont.systemFont(ofSize: 13)
    private(set) var items: [Item] = []
    /// The rows are the box's own (what it offers besides looking a word up): a line each, as a menu's.
    private(set) var ownRows = false
    private(set) var selected: Int? { didSet { needsDisplay = true } }
    private var hovered: Int? { didSet { if hovered != oldValue { needsDisplay = true } } }
    private var area: NSTrackingArea?
    var onPick: ((Item) -> Void)?
    /// What a row says after its word, small and grey (`Glosses`): "" for nothing; nil where that is not known yet (the
    /// list is drawn again when it is).
    var gloss: ((Item) -> String?)?
    /// The rows drawn while it was not known yet what their words mean, the word at its place over it: should there be
    /// nothing to say after all, it stays there as long as the list has it. (It dropped 9 pt, to the middle of its row.)
    private var waited: Set<String> = []
    private static func name(_ item: Item) -> String { item.word + "\u{1}" + (item.language ?? "") }
    /// A menu's rows: no card of its own, a hairline above them across the box; each as wide as the field over them.
    var flat = false {
        didSet {
            guard flat != oldValue else { return }
            layer?.shadowOpacity = flat ? 0 : 0.16
            needsDisplay = true
        }
    }
    /// Where a row's text begins. A flat list's: inside the field's end, under the middle of its magnifying glass
    /// (`SearchCapsule.rowsInset`) — the words and the box's own rows in one column.
    var margin: CGFloat = 20 { didSet { if margin != oldValue { needsDisplay = true } } }
    /// A flat row is marked from where the field begins to where it ends: so far inside the list's edges.
    var ends: CGFloat = 8 { didSet { if ends != oldValue { needsDisplay = true } } }
    /// What marks the row chosen with the keys; the row under the pointer has it fainter in a flat list (in grey, a
    /// row as wide as the field would be taken for a second field).
    private static let chosen = NSColor(srgbRed: 0.17, green: 0.39, blue: 0.78, alpha: 0.13)
    /// The language mark's grey: the page's `--ink3`, as the window's lists have it.
    private static let markColor = NSColor(srgbRed: 0x8e / 255.0, green: 0x8e / 255.0, blue: 0x93 / 255.0, alpha: 1)
    /// Where a row is marked from (as far from the list's other edge too), where its text begins, how far before
    /// the mark's end the text ends, and how round the mark is. A card's rows keep to the card, their text where the
    /// field's is.
    private var columns: (side: CGFloat, text: CGFloat, trail: CGFloat, radius: CGFloat) {
        flat ? (ends, margin, SearchCapsule.textInset, 6) : (4, 4 + 8, 8, 5)
    }
    /// Above the first row and under the last: a flat list's hairline and, from it to the row, what there is over it to the
    /// field (`PopupController.quickInset`); as much under the last row.
    private var above: CGFloat { flat ? hairline + PopupController.quickInset : 4 }
    private var below: CGFloat { flat ? PopupController.quickInset : 4 }
    /// One device pixel, whatever the screen's scale.
    private var hairline: CGFloat { 1 / (window?.backingScaleFactor ?? 2) }
    private func height(of item: Item, menu: Bool) -> CGFloat { item.header || menu ? Self.rowHeight : Self.wordRowHeight }
    /// How tall it is with those rows.
    func height(of items: [Item], menu: Bool = false) -> CGFloat {
        above + items.reduce(0) { $0 + height(of: $1, menu: menu) } + below
    }
    /// The first of the rows, as many as there is room for (rows only, not what is above and under them); a group's
    /// title never the last.
    func fitting(_ items: [Item], room: CGFloat) -> [Item] {
        var out: [Item] = [], used: CGFloat = 0
        for item in items {
            used += height(of: item, menu: false)
            guard used <= room else { break }
            out.append(item)
        }
        if out.last?.header == true { out.removeLast() }
        return out
    }
    /// Where each row begins, and where the last ends.
    private var tops: [CGFloat] {
        var out = [above]
        for item in items { out.append(out[out.count - 1] + height(of: item, menu: ownRows)) }
        return out
    }

    override var isFlipped: Bool { true }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.shadowColor = NSColor.black.cgColor
        layer?.shadowOpacity = 0.16
        layer?.shadowRadius = 8
        layer?.shadowOffset = CGSize(width: 0, height: -3)
        layer?.masksToBounds = false
        isHidden = true
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func set(_ items: [Item], menu: Bool = false) {
        self.items = items
        self.ownRows = menu
        waited.formIntersection(items.map(Self.name))
        selected = nil
        hovered = nil
        isHidden = items.isEmpty
        needsDisplay = true
    }

    /// ↓ / ↑: the next or the previous word (from the field, ↓ is the first). A menu's rows: ↑ on the first is the
    /// field again.
    func move(_ by: Int) {
        let words = items.indices.filter { !items[$0].header }
        guard let first = words.first, let last = words.last else { return }
        if flat, by < 0, selected == first { selected = nil; return }
        guard let s = selected else { selected = by > 0 ? first : last; return }
        // (Over a group's title.)
        let step = by > 0 ? 1 : -1
        var i = s, left = abs(by)
        while left > 0, let next = stride(from: i + step, to: step > 0 ? items.count : -1, by: step).first(where: { !items[$0].header }) {
            i = next; left -= 1
        }
        selected = i
    }
    var selectedWord: String? { selected.map { items[$0].word } }
    var selectedItem: Item? { selected.map { items[$0] } }

    private func row(at p: NSPoint) -> Int? {
        let t = tops
        guard let i = items.indices.first(where: { p.y >= t[$0] && p.y < t[$0 + 1] }) else { return nil }
        return items[i].header ? nil : i
    }

    override func draw(_ dirtyRect: NSRect) {
        if flat {
            NSColor(white: 0, alpha: 0.1).setFill()
            NSRect(x: 0, y: 0, width: bounds.width, height: hairline).fill()
        } else {
            let card = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.25, dy: 0.25), xRadius: 8, yRadius: 8)
            NSColor.white.setFill()
            card.fill()
            NSColor(white: 0, alpha: 0.14).setStroke()
            card.lineWidth = 0.5
            card.stroke()
        }
        let scale = window?.backingScaleFactor ?? 2
        let c = columns
        let t = tops
        for (i, item) in items.enumerated() {
            let r = NSRect(x: c.side, y: t[i], width: bounds.width - 2 * c.side, height: t[i + 1] - t[i])
            if i == selected || (selected == nil && i == hovered) {
                (i == selected ? Self.chosen : flat ? Self.chosen.withAlphaComponent(0.07) : NSColor(white: 0, alpha: 0.05)).setFill()
                NSBezierPath(roundedRect: r, xRadius: c.radius, yRadius: c.radius).fill()
            }
            let room = r.maxX - c.trail - c.text
            // (A group's title: small and grey, as the window's lists have it.)
            if item.header {
                let f = NSFont.systemFont(ofSize: 11, weight: .medium)
                RowText.draw(NSAttributedString(string: item.word, attributes: [.font: f, .foregroundColor: NSColor.tertiaryLabelColor]),
                             x: c.text, baseline: RowText.capitals(middle: r.midY, font: f, scale: scale), width: room)
                continue
            }
            // (The box's own rows: a line each, as a menu's.)
            if ownRows {
                RowText.draw(NSAttributedString(string: item.word, attributes: [.font: Self.menuFont, .foregroundColor: NSColor.labelColor]),
                             x: c.text, baseline: RowText.capitals(middle: r.midY, font: Self.menuFont, scale: scale), width: room)
                continue
            }
            let font = Self.wordFont
            let s = NSMutableAttributedString()
            // A base form for what was typed ("mangeons → manger").
            if let from = item.from {
                s.append(NSAttributedString(string: from + " → ", attributes: [.font: font, .foregroundColor: NSColor.secondaryLabelColor]))
            }
            s.append(NSAttributedString(string: item.word, attributes: [.font: font, .foregroundColor: NSColor.labelColor]))
            // (Its language, small and grey on the word's baseline, as in the window's lists.)
            if let mark = item.mark {
                s.append(NSAttributedString(string: "  ", attributes: [.font: font]))
                s.append(NSAttributedString(string: mark, attributes: [.font: NSFont.monospacedSystemFont(ofSize: 10, weight: .semibold), .kern: 0.8,
                                                                       .foregroundColor: Self.markColor]))
            }
            let line = Self.baselines(in: r, scale: scale)
            let meaning = gloss?(item)
            // (A word known from the start to have nothing under it stands alone, in the row's middle.)
            if meaning == nil { waited.insert(Self.name(item)) }
            let alone = meaning?.isEmpty == true && !waited.contains(Self.name(item))
            RowText.draw(s, x: c.text, baseline: alone ? RowText.word(middle: r.midY, font: font, scale: scale) : line.word, width: room)
            // What it means, under it from where it begins.
            if let g = meaning, !g.isEmpty {
                RowText.draw(NSAttributedString(string: g, attributes: [.font: Self.glossFont, .foregroundColor: NSColor.secondaryLabelColor]),
                             x: c.text, baseline: line.gloss, width: room)
            }
        }
    }

    /// A word's row: its two lines as one block in the row's middle, on the screen's pixel grid — from the top of a
    /// capital, which a tall letter reaches too, to the foot of the gloss's Chinese, a tenth of its size under its baseline
    /// (measured: a point at 11) — the gloss a line of the word's font under the word. The same in every row, whatever its
    /// word: the lines of a list are evenly apart, and a gloss read late does not move its word. (From the mean top of the
    /// word's own letters, "apple" had 4.5 pt over its l and 7.7 under its gloss.)
    static func baselines(in r: NSRect, scale: CGFloat) -> (word: CGFloat, gloss: CGFloat) {
        let drop = ((wordFont.ascender - wordFont.descender + wordFont.leading) * scale).rounded() / scale
        let block = wordFont.capHeight + drop + glossFont.pointSize * 0.09
        let word = ((r.midY - block / 2 + wordFont.capHeight) * scale).rounded() / scale
        return (word, word + drop)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area { removeTrackingArea(area) }
        let a = NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(a)
        area = a
    }
    override func mouseMoved(with event: NSEvent) { hovered = row(at: convert(event.locationInWindow, from: nil)) }
    /// Between a word (or its language) and what it means, in the window's lists.
    static let glossGap: CGFloat = 10

    /// Tests: what each row says after its word, as far as it is known.
    var debugGlosses: [String] { items.map { $0.header ? "" : (gloss?($0) ?? "") } }
    /// Tests: the middle of a row, in the list's own coordinates.
    func debugMiddle(ofRow i: Int) -> NSPoint { let t = tops; return NSPoint(x: bounds.midX, y: (t[i] + t[i + 1]) / 2) }
    /// Tests: where each row begins and ends, in the list's own coordinates (from its top).
    var debugRows: [[CGFloat]] { let t = tops; return items.indices.map { [t[$0], t[$0 + 1]] } }
    /// Tests: where a row's mark begins and ends and where its text begins, in the list's own coordinates.
    var debugColumns: [CGFloat] { [columns.side, bounds.width - columns.side, columns.text] }
    /// Tests: the pointer over a row (or none), with no pointer moved.
    func debugHover(_ i: Int?) { hovered = i.flatMap { items.indices.contains($0) && !items[$0].header ? $0 : nil } }
    override func mouseExited(with event: NSEvent) { hovered = nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        if let i = row(at: convert(event.locationInWindow, from: nil)) { onPick?(items[i]) }
    }
}
