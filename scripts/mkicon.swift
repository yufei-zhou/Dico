import AppKit
// mkicon <out.iconset>: draws Dico's icon at every size of an icon set.
func draw(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: 1024, height: 1024)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    ctx.interpolationQuality = .high
    // The plate: macOS's rounded square (824 pt on a 1024 canvas), paper white with a faint cool tint.
    let plate = NSRect(x: 100, y: 100, width: 824, height: 824)
    let path = NSBezierPath(roundedRect: plate, xRadius: 186, yRadius: 186)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: NSColor.black.withAlphaComponent(0.22).cgColor)
    NSColor.white.setFill(); path.fill()
    ctx.restoreGState()
    NSGradient(colors: [NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1), NSColor(srgbRed: 0.93, green: 0.95, blue: 0.97, alpha: 1)])!
        .draw(in: path, angle: -90)
    // The word, as on a page; the mark under it is where the pointer rests.
    let font = NSFont(descriptor: NSFont.systemFont(ofSize: 318, weight: .medium).fontDescriptor.withDesign(.serif)!, size: 318)!
    let ink = NSColor(srgbRed: 0.11, green: 0.12, blue: 0.14, alpha: 1)
    let text = NSAttributedString(string: "dico", attributes: [.font: font, .foregroundColor: ink, .kern: -6])
    let size = text.size()
    let origin = NSPoint(x: 512 - size.width / 2, y: 512 - size.height / 2 + 30)
    text.draw(at: origin)
    let accent = NSColor(srgbRed: 0.93, green: 0.36, blue: 0.22, alpha: 1)
    accent.setFill()
    let baseline = origin.y - font.descender
    NSBezierPath(roundedRect: NSRect(x: origin.x + 6, y: baseline - 78, width: size.width - 12, height: 28), xRadius: 14, yRadius: 14).fill()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}
let out = URL(fileURLWithPath: CommandLine.arguments[1])
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
for (name, px) in [("16x16", 16), ("16x16@2x", 32), ("32x32", 32), ("32x32@2x", 64), ("128x128", 128), ("128x128@2x", 256),
                   ("256x256", 256), ("256x256@2x", 512), ("512x512", 512), ("512x512@2x", 1024)] {
    try! draw(px).write(to: out.appendingPathComponent("icon_\(name).png"))
}
