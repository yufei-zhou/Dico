import AppKit
import CoreText

/// Where the eye takes a word's middle to be, over its baseline: what is put in the middle of the box that holds the
/// word — a field's capsule, the band of what is selected in it, a list's lit row.
///
/// No one height is every word's middle. "moon" is its lowercase letters (the x-height); "HIPSTER", "42" and "苹果" are
/// as tall as capitals; "hello" and "Paris" are in between: some of their letters are tall. A word set by its lowercase
/// letters whatever it holds stood 1.2 pt high when it was all capitals (13 pt: in the band of what is selected, 2.2 pt
/// over it and 4.5 under); set by its capitals, a lowercase word stood as much too low.
///
/// So: each letter is as tall as its body — a lowercase letter's top or its ascender's, a capital's, a figure's — and the
/// word's top is the mean of its letters' tops, each letter counting by its width; the middle is halfway from the
/// baseline to it. What hangs under the baseline or floats over a letter is not of its height: a tail ("yoga" stays
/// where "moon" is, "Hipster" where "Paris" is — with its p's tail counted, its capital stood 1.1 pt high in the band
/// of what is selected), the dot of an i, an accent ("définition" is no taller than "definition"). Never lower than the
/// middle of the font's lowercase letters, never higher than that of its capitals.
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
                tops += w * (chinese ? 0.79 * size : min(bodyTop(of: c, in: runFont) ?? boxes[i].maxY, capitals * 1.07))
                feet += w * (chinese ? -0.08 * size : 0)
            }
        }
        guard width > 0 else { return (0, font.xHeight) }
        return (feet / width, tops / width)
    }

    /// The top of a letter's body: of the letter without its accent, of an i or a j without its dot. Nil: the font has
    /// no such letter (the glyph's own top is taken).
    private static func bodyTop(of c: Unicode.Scalar, in font: CTFont) -> CGFloat? {
        var base = String(c).decomposedStringWithCanonicalMapping.unicodeScalars.first ?? c
        if base == "i" { base = "\u{131}" } else if base == "j" { base = "\u{237}" }
        guard base != c else { return nil }
        var units = Array(String(base).utf16), glyphs = [CGGlyph](repeating: 0, count: 2)
        guard units.count <= 2, CTFontGetGlyphsForCharacters(font, &units, &glyphs, units.count), glyphs[0] != 0 else { return nil }
        var box = CGRect.zero
        CTFontGetBoundingRectsForGlyphs(font, .horizontal, glyphs, &box, 1)
        return box.isEmpty ? nil : box.maxY
    }

    /// How far over its baseline the top of `text` is taken to be — of a block of lines that begins with it: its letters'
    /// mean top, never under the font's lowercase letters' nor over its capitals' (Chinese: its square's).
    public static func top(of text: String, font: NSFont) -> CGFloat {
        let e = extent(of: text, font: font)
        return min(max(e.top, font.xHeight), containsCJK(text) ? max(font.capHeight, 0.79 * font.pointSize) : font.capHeight)
    }

    /// How far over its baseline the middle of `text` is.
    public static func height(of text: String, font: NSFont) -> CGFloat {
        let e = extent(of: text, font: font)
        return min(max((e.foot + e.top) / 2, font.xHeight / 2), containsCJK(text) ? chineseHeight(font) : font.capHeight / 2)
    }

    /// The middle of what is being typed: by its first letter alone, so that it stays where it is as the letters after it
    /// come, and for good (`CentredTextField`: a letter on show never moves). It is halfway between the lowest and the
    /// highest of the words that begin so — on the way from a lowercase letter's middle to a capital's, 0.22 for a letter
    /// as low as the others ("moon", "aller"), a third for a tall one ("hammer", "hill"), a half for a capital
    /// ("Common", "Hill"); a figure has a capital's, as figures have. (Measured on the headwords of an English and of a
    /// French dictionary, 126 000: 2 % of the words that begin so are lower and 2 % higher than what it is the middle of.)
    /// So one word in a hundred stands more than half a point off its own middle, at 13 pt and at 17; a word typed in
    /// capitals, which its first letter does not tell, 0.6 and 1 pt high. (By a lowercase word's middle where the first
    /// letter is low, one word in twelve did at 17 pt: "school", "all" and "under" half a point high and more.)
    public static func typedHeight(of text: String, font: NSFont) -> CGFloat {
        if containsCJK(text) { return chineseHeight(font) }
        let low = font.xHeight / 2, high = font.capHeight / 2
        // (None yet, a bracket or a dash: a lowercase letter follows, more often than not.)
        guard let first = text.unicodeScalars.first(where: { CharacterSet.alphanumerics.contains($0) }) else { return low + 0.22 * (high - low) }
        if CharacterSet.decimalDigits.contains(first) { return high }
        let tall = extent(of: String(first), font: font).top > (font.xHeight + font.capHeight) / 2
        let way: CGFloat = !tall ? 0.22 : CharacterSet.uppercaseLetters.contains(first) ? 0.5 : 1.0 / 3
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
