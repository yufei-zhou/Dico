import AppKit
import CoreText

/// The menu bar's icon: a serif d in a rounded square drawn as a line — 16 points, the line 1.5, the corners 4, and the
/// d in Bodoni 72 Bold (the Dock icon's word is in a serif of that kind), its ink 9.8 points tall. Lines of about that
/// weight are what the well-made icons beside it are drawn with; a solid square stood out heavy there. A template:
/// the menu bar gives it its colour, and dims it while capture is paused.
enum MenuBarIcon {
    static func make() -> NSImage {
        let side: CGFloat = 16, line: CGFloat = 1.5, radius: CGFloat = 4
        let d = outline(of: "d")
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            context.setFillColor(NSColor.black.cgColor)
            context.setStrokeColor(NSColor.black.cgColor)
            context.setLineWidth(line)
            context.addPath(CGPath(roundedRect: CGRect(x: line / 2, y: line / 2, width: side - line, height: side - line),
                                   cornerWidth: radius - line / 2, cornerHeight: radius - line / 2, transform: nil))
            context.strokePath()
            if let d {
                // Its ink in the middle, 0.15 to the right.
                let box = d.boundingBoxOfPath, k = 9.8 / box.height
                var t = CGAffineTransform(translationX: side / 2 + 0.15, y: side / 2).scaledBy(x: k, y: k)
                    .translatedBy(x: -box.midX, y: -box.midY)
                if let placed = d.copy(using: &t) { context.addPath(placed); context.fillPath() }
            }
            context.endTransparencyLayer()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Dico"
        return image
    }

    /// The letter's outline in Bodoni 72 Bold — or, where that font is missing, in the system's own serif.
    private static func outline(of letter: Character) -> CGPath? {
        var font = CTFontCreateWithName("BodoniSvtyTwoITCTT-Bold" as CFString, 100, nil)
        if CTFontCopyPostScriptName(font) as String != "BodoniSvtyTwoITCTT-Bold",
           let serif = NSFont.systemFont(ofSize: 100, weight: .bold).fontDescriptor.withDesign(.serif),
           let system = NSFont(descriptor: serif, size: 100) {
            font = system as CTFont
        }
        var units = Array(String(letter).utf16), glyph = CGGlyph(0)
        guard CTFontGetGlyphsForCharacters(font, &units, &glyph, 1) else { return nil }
        return CTFontCreatePathForGlyph(font, glyph, nil)
    }
}
