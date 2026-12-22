import AppKit

/// What the system's own controls say stands a little high in them: the line is in the control's middle, and a
/// line's capitals are not in the middle of it — at 13 pt, 0.6 pt over the middle of a segmented control or a push
/// button. Everywhere else in the app a label's capitals are in the middle of what holds it: here too, to the pixel.
/// (macOS 27, where it was measured on the screen's own picture of the window; before it, the controls as they are.)
enum CapitalCentre {
    static var applies: Bool { if #available(macOS 27.0, *) { return true } else { return false } }

    /// How far under a box's middle a text's baseline is, its capitals in the middle of the box: to the pixel.
    static func baseline(_ font: NSFont, scale: CGFloat = 2) -> CGFloat { (font.capHeight / 2 * scale).rounded() / scale }

    /// How much lower than the system puts it a push button's title is drawn: its capitals are in the middle then — and so
    /// are the keys' symbols, which are as tall. Symbols that are not ("⌃" alone, at a capital's top: 2.2 pt high in its
    /// field) are put there by their ink.
    static func buttonDrop(_ text: String, font: NSFont, scale: CGFloat = 2) -> CGFloat {
        let drop: CGFloat = 0.5
        guard !text.isEmpty, !text.unicodeScalars.contains(where: CharacterSet.alphanumerics.contains) else { return drop }
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
        let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        guard !ink.isEmpty, !ink.isInfinite, !ink.isNull else { return drop }
        return drop + ((ink.midY - font.capHeight / 2) * scale).rounded() / scale
    }

    /// A label as a picture, its capitals in the middle of the picture: a segmented control puts a picture in its
    /// middle, and a label not. A template — drawn in the control's own colours, as its labels are.
    /// - Parameter pad: room left on either side of the label, inside the picture.
    static func picture(_ text: String, font: NSFont, pad: CGFloat = 0) -> NSImage {
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
        let wide = CTLineGetTypographicBounds(line, nil, nil, nil), width = ceil(wide) + 2 * pad
        let height = ceil(NSLayoutManager().defaultLineHeight(for: font))
        let rise = height / 2 - baseline(font)
        // (In the middle of the picture's width too, to the pixel: where the label was.)
        let left = ((width - wide) / 2 * 2).rounded() / 2
        let image = NSImage(size: NSSize(width: width, height: height), flipped: false) { _ in
            guard let c = NSGraphicsContext.current?.cgContext else { return false }
            c.setFillColor(.black)
            c.textPosition = CGPoint(x: left, y: rise)
            CTLineDraw(line, c)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = text
        return image
    }
}

extension NSSegmentedControl {
    /// What a segment says: its label, or the label its picture stands for (`setName`).
    func name(ofSegment i: Int) -> String {
        let label = label(forSegment: i) ?? ""
        return label.isEmpty ? image(forSegment: i)?.accessibilityDescription ?? "" : label
    }

    /// A segment's label, its capitals in the control's middle (`CapitalCentre`).
    /// - Parameter pad: room added on either side of the label: how a control of such segments is made wider. (One
    ///   stretched to a width puts its pictures half a point high: measured.)
    func setName(_ name: String, forSegment i: Int, pad: CGFloat = 0) {
        guard CapitalCentre.applies else { setLabel(name, forSegment: i); return }
        setLabel("", forSegment: i)
        setImage(CapitalCentre.picture(name, font: font ?? .systemFont(ofSize: NSFont.systemFontSize(for: controlSize)), pad: pad),
                 forSegment: i)
        setImageScaling(.scaleNone, forSegment: i)
    }
}

extension NSButton {
    /// The button says `text`, its capitals in the middle of the bezel (`CapitalCentre`). A dash alone is in the middle
    /// as the system draws it.
    func setCentredTitle(_ text: String) {
        guard CapitalCentre.applies, text != "—" else { title = text; return }
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.lineBreakMode = .byTruncatingTail
        attributedTitle = NSAttributedString(string: text, attributes: [
            .font: font ?? .systemFont(ofSize: 13), .foregroundColor: NSColor.controlTextColor, .paragraphStyle: style,
            .baselineOffset: -CapitalCentre.buttonDrop(text, font: font ?? .systemFont(ofSize: 13))])
    }
}
