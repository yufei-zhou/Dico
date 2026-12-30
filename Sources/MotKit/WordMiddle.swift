import AppKit
import CoreText

/// Where the eye takes a word's middle to be, over its baseline: what is put in the middle of the box that holds the
/// word — a field's capsule, the band of what is selected in it, a pill.
///
/// No one height is every word's middle. "moon" is its lowercase letters (the x-height); "HIPSTER", "42" and "苹果" are
/// as tall as capitals; "hello" and "Paris" are in between: some of their letters are tall. A word set by its lowercase
/// letters whatever it holds stood 1.2 pt high when it was all capitals (13 pt: in the band of what is selected, 2.2 pt
/// over it and 4.5 under).
///
/// The eye goes by two things, and a word's middle is halfway between them:
/// - its letters. Each is as tall as it looks — a lowercase letter's top or its ascender's, a capital's, a figure's, an
///   accent's; an i's dot weighs nothing —, their top is the mean of theirs, each counting by its width, and their middle is
///   halfway from the baseline to it;
/// - its outline, from its highest point to its lowest: one tall letter makes the word reach higher, whatever the others
///   are. A tail counts for 0.7 of its depth.
/// Never lower than the middle of the font's lowercase letters, never higher than that of its capitals. (By the letters
/// alone, "apple" looked high in the field, for its l, and "Paris" and "hello" higher.)
///
/// Measured: six judges — AI models, each shown real pictures of the app without being told which was which — said which
/// of two to four heights a pixel apart looks in the middle, for 34 words in the popup's field, in the band of what is
/// selected in the window's and in pills. In 40 of the 46 cases this, or the nearest height they were shown, is the one
/// most of them chose, or one of two they split evenly on; elsewhere it is a pixel off. (A capital's middle for every word,
/// close to what the system's own fields have, was too low for all six in every word without a tall letter; so was, at
/// 17 pt, halfway from the letters' to it.)
public enum WordMiddle {
    /// From the foot to the mean top of the letters of `text`, over the baseline. (The foot is the baseline, but a
    /// Chinese character's, whose square reaches under it.)
    public static func extent(of text: String, font: NSFont) -> (foot: CGFloat, top: CGFloat) {
        let size = font.pointSize, capitals = font.capHeight
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
        let units = Array(text.utf16)
        var width: CGFloat = 0, tops: CGFloat = 0, feet: CGFloat = 0
        for run in (CTLineGetGlyphRuns(line) as? [CTRun]) ?? [] {
            let n = CTRunGetGlyphCount(run)
            guard n > 0 else { continue }
            var glyphs = [CGGlyph](repeating: 0, count: n), advances = [CGSize](repeating: .zero, count: n)
            var indices = [CFIndex](repeating: 0, count: n), boxes = [CGRect](repeating: .zero, count: n)
            CTRunGetGlyphs(run, CFRange(location: 0, length: 0), &glyphs)
            CTRunGetAdvances(run, CFRange(location: 0, length: 0), &advances)
            CTRunGetStringIndices(run, CFRange(location: 0, length: 0), &indices)
            // (The run's own font: PingFang's where the system font has no glyph.)
            let attributes = CTRunGetAttributes(run) as NSDictionary
            guard let value = attributes[kCTFontAttributeName as String] else { continue }
            let runFont = value as! CTFont
            CTFontGetBoundingRectsForGlyphs(runFont, .horizontal, glyphs, &boxes, n)
            for i in 0..<n where !boxes[i].isEmpty && indices[i] < units.count {
                let c = Self.scalar(at: indices[i], in: units)
                let chinese = isCJK(c)
                // (Letters and figures: a hyphen or an apostrophe has no height of its own to weigh.)
                guard chinese || CharacterSet.alphanumerics.contains(c) else { continue }
                let w = max(advances[i].width, 1)
                width += w
                // (A Chinese character: its square, not its ink — "一" is a stroke. 0.79 of the size over the baseline to
                // 0.08 under it: its middle 0.355 over, as measured for PingFang.)
                tops += w * (chinese ? 0.79 * size : min(dotless(c, in: runFont) ?? boxes[i].maxY, capitals * 1.07))
                feet += w * (chinese ? -0.08 * size : 0)
            }
        }
        guard width > 0 else { return (0, font.xHeight) }
        return (feet / width, tops / width)
    }

    /// The top of an i or a j without its dot. Nil: another letter, or the font has none without (the glyph's own top is
    /// taken).
    private static func dotless(_ c: Unicode.Scalar, in font: CTFont) -> CGFloat? {
        guard c == "i" || c == "j" else { return nil }
        var unit: UniChar = c == "i" ? 0x131 : 0x237, glyph: CGGlyph = 0
        guard CTFontGetGlyphsForCharacters(font, &unit, &glyph, 1), glyph != 0 else { return nil }
        var box = CGRect.zero
        CTFontGetBoundingRectsForGlyphs(font, .horizontal, &glyph, &box, 1)
        return box.isEmpty ? nil : box.maxY
    }

    /// The highest point of what is drawn of `text`, over the baseline, and the depth of the lowest under it.
    private static func outline(of text: String, font: NSFont) -> (top: CGFloat, depth: CGFloat) {
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
        let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        return ink.isEmpty ? (font.xHeight, 0) : (ink.maxY, max(0, -ink.minY))
    }

    /// How far over its baseline the middle of `text` is.
    public static func height(of text: String, font: NSFont) -> CGFloat {
        let letters = extent(of: text, font: font)
        if containsCJK(text) { return min(max((letters.foot + letters.top) / 2, font.xHeight / 2), chineseHeight(font)) }
        let outline = outline(of: text, font: font)
        return min(max((letters.top / 2 + (outline.top - 0.7 * outline.depth) / 2) / 2, font.xHeight / 2), font.capHeight / 2)
    }

    /// The middle of what is being typed: by its first letter alone, so that it stays where it is as the letters after it
    /// come, and for good (`CentredTextField`: a letter on show never moves). It is within half a point of where nearly
    /// every word that begins so has its own — on the way from a lowercase letter's middle to a capital's, half of it for a
    /// letter as low as the others ("apple", "moon", "school"), 0.65 for a tall one or one with an accent ("hello", "time",
    /// "été"), 0.8 for a capital ("Paris", "NASA"); a figure has a capital's, as figures have. (On 60 000 headwords of two
    /// French dictionaries and an English one: at 13 pt three in five are on it and all but one in three hundred within half
    /// a point; at 17 pt one in thirty is a point off.)
    public static func typedHeight(of text: String, font: NSFont) -> CGFloat {
        if containsCJK(text) { return chineseHeight(font) }
        let low = font.xHeight / 2, high = font.capHeight / 2
        // (No letter yet, a bracket or a dash: a lowercase one follows, more often than not.)
        guard let first = text.unicodeScalars.first(where: { CharacterSet.alphanumerics.contains($0) }) else { return low + 0.5 * (high - low) }
        if CharacterSet.decimalDigits.contains(first) { return high }
        let tall = extent(of: String(first), font: font).top > (font.xHeight + font.capHeight) / 2
        let way: CGFloat = !tall ? 0.5 : CharacterSet.uppercaseLetters.contains(first) ? 0.8 : 0.65
        return low + way * (high - low)
    }

    /// The middle of a Chinese character, its ink's top to bottom: 0.355 of the size over the baseline (PingFang, which
    /// the system font falls back on for it, at 13 and 17 pt) — a little over a capital's.
    public static func chineseHeight(_ font: NSFont) -> CGFloat { max(font.capHeight / 2, 0.355 * font.pointSize) }

    /// Chinese, Japanese or Korean, or a full-width form: as tall as a capital, whatever the font.
    public static func isCJK(_ c: Unicode.Scalar) -> Bool {
        let v = c.value
        return (0x2E80...0x9FFF).contains(v) || (0xAC00...0xD7AF).contains(v) || (0xF900...0xFAFF).contains(v)
            || (0xFF00...0xFFEF).contains(v) || (0x20000...0x3FFFF).contains(v)
    }
    public static func containsCJK(_ s: String) -> Bool { s.unicodeScalars.contains(where: isCJK) }

    private static func scalar(at i: Int, in units: [UInt16]) -> Unicode.Scalar {
        let u = units[i]
        if UTF16.isLeadSurrogate(u), i + 1 < units.count, UTF16.isTrailSurrogate(units[i + 1]) {
            let v = 0x10000 + ((UInt32(u) - 0xD800) << 10) + (UInt32(units[i + 1]) - 0xDC00)
            return Unicode.Scalar(v) ?? " "
        }
        return Unicode.Scalar(UInt32(u)) ?? " "
    }
}
