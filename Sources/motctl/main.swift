import Foundation
import MotCore
import MotKit
import AppKit

// Test harness for Mot. Subcommands are added as the prototype grows.
let args = Array(CommandLine.arguments.dropFirst())
func fail(_ s: String) -> Never { FileHandle.standardError.write((s + "\n").data(using: .utf8)!); exit(1) }
guard let cmd = args.first else { fail("usage: motctl <info|keys|scan> …") }

func libraryRoot() -> URL {
    if let r = ProcessInfo.processInfo.environment["MOT_ROOT"] { return URL(fileURLWithPath: r) }
    return Library.defaultRoot
}

/// The language to presume for a word nothing tells the language of (what the app remembers from the last text looked at).
let hintLanguage = ProcessInfo.processInfo.environment["MOT_HINT"].flatMap { $0.isEmpty ? nil : $0 }

func time<T>(_ label: String, _ body: () throws -> T) rethrows -> T {
    let t0 = Date()
    let r = try body()
    FileHandle.standardError.write(String(format: "[%@] %.3fs\n", label, Date().timeIntervalSince(t0)).data(using: .utf8)!)
    return r
}

switch cmd {
case "recognizer":
    // What the app starts itself as with --recognizer: reads pictures from standard input (tests start this one).
    RecognitionHelper.serve()
case "info":
    for path in args.dropFirst() {
        do {
            let f = try time("open") { try MDictFile(url: URL(fileURLWithPath: path)) }
            print("\(f.url.lastPathComponent): v\(f.version) enc=\(f.encryption) \(f.encoding) entries=\(f.entryCount) blocks=\(f.recordBlocks.count) records=\(f.totalRecordSize) title=\(f.title)")
        } catch { print("\(path): ERROR \(error)") }
    }
case "keys":
    let f = try MDictFile(url: URL(fileURLWithPath: args[1]))
    let limit = args.count > 2 ? Int(args[2])! : 20
    var n = 0
    var all = 0
    try time("enumerate") {
        try f.enumerateKeys { key, off in
            if n < limit { print("\(off)\t\(key)"); n += 1 }
            all += 1
        }
    }
    print("total keys: \(all)")
case "scan":
    // Brute-force: find a key and print its record (before the index exists).
    let f = try MDictFile(url: URL(fileURLWithPath: args[1]))
    let word = args[2]
    var pairs: [(String, Int)] = []
    try time("enumerate") { try f.enumerateKeys { k, o in pairs.append((k, o)) } }
    let offsets = Array(Set(pairs.map { $0.1 })).sorted()
    for (k, o) in pairs where k == word {
        let idx = offsets.firstIndex(of: o)!
        let end = idx + 1 < offsets.count ? offsets[idx + 1] : f.totalRecordSize
        if f.isResource {
            let d = try f.recordData(offset: o, length: end - o)
            print("\(k): \(d.count) bytes, head=\(d.prefix(16).map { String(format: "%02x", $0) }.joined())")
        } else {
            print("=== \(k) @\(o) len \(end - o)")
            print(try f.recordText(offset: o, length: end - o))
        }
    }
case "grep":
    // grep <mdx> <substring> [max]: brute-force search of record text (debugging dictionaries).
    let f = try MDictFile(url: URL(fileURLWithPath: args[1]))
    let needle = args[2]
    let maxHits = args.count > 3 ? Int(args[3])! : 5
    var pairs: [(String, Int)] = []
    try f.enumerateKeys { k, o in pairs.append((k, o)) }
    let offsets = Array(Set(pairs.map { $0.1 })).sorted()
    var keyAt: [Int: String] = [:]
    for (k, o) in pairs where keyAt[o] == nil { keyAt[o] = k }
    var hits = 0
    for (i, o) in offsets.enumerated() where hits < maxHits {
        let end = i + 1 < offsets.count ? offsets[i + 1] : f.totalRecordSize
        let t = try f.recordText(offset: o, length: end - o)
        if let r = t.range(of: needle) {
            hits += 1
            let a = t.index(r.lowerBound, offsetBy: -60, limitedBy: t.startIndex) ?? t.startIndex
            let b = t.index(r.upperBound, offsetBy: 60, limitedBy: t.endIndex) ?? t.endIndex
            print("[\(keyAt[o] ?? "?")] …\(t[a..<b].replacingOccurrences(of: "\n", with: " "))…")
        }
    }
    print("hits: \(hits)")
case "axgrid":
    // axgrid <bundle-id> [step]: capture words on a grid over the app's first window.
    guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: args[1]).first else { fail("not running") }
    let step = args.count > 2 ? Double(args[2])! : 40
    let appEl = AXUIElementCreateApplication(app.processIdentifier)
    var winsRef: CFTypeRef?
    AXUIElementCopyAttributeValue(appEl, kAXWindowsAttribute as CFString, &winsRef)
    guard let win = (winsRef as? [AXUIElement])?.first else { fail("no window (trusted: \(AccessibilityCapture.isTrusted))") }
    var posRef: CFTypeRef?, sizeRef: CFTypeRef?
    AXUIElementCopyAttributeValue(win, kAXPositionAttribute as CFString, &posRef)
    AXUIElementCopyAttributeValue(win, kAXSizeAttribute as CFString, &sizeRef)
    var pos = CGPoint.zero, size = CGSize.zero
    AXValueGetValue(posRef as! AXValue, .cgPoint, &pos)
    AXValueGetValue(sizeRef as! AXValue, .cgSize, &size)
    print("window \(pos) \(size)")
    let cap = AccessibilityCapture()
    var seen = Set<String>()
    var times: [Double] = []
    var y = pos.y + 30
    while y < pos.y + size.height - 5 {
        var x = pos.x + 8
        while x < pos.x + size.width - 5 {
            let t0 = Date()
            let r = cap.capture(at: CGPoint(x: x, y: y), pid: app.processIdentifier)
            times.append(Date().timeIntervalSince(t0) * 1000)
            switch r {
            case .text(let c):
                if let w = c.word, seen.insert("\(w.text)@\(Int(c.wordRect?.minY ?? 0))").inserted {
                    let ctx = (c.text as NSString).substring(with: NSRange(location: max(0, w.range.location - 12), length: min(c.text.utf16.count - max(0, w.range.location - 12), w.range.length + 24)))
                    print(String(format: "(%4.0f,%4.0f) %@ %-14@ rect=%@ ctx=…%@…", x, y, c.source.rawValue, w.text, c.wordRect.map { "\(Int($0.minX)),\(Int($0.minY)),\(Int($0.width))x\(Int($0.height))" } ?? "-", ctx.replacingOccurrences(of: "\n", with: "⏎")))
                }
            case .secure: print("(\(x),\(y)) secure")
            case .none: break
            }
            x += step
        }
        y += step / 2
    }
    times.sort()
    print(String(format: "captures=%d median=%.1fms p95=%.1fms max=%.1fms", times.count, times[times.count / 2], times[Int(Double(times.count) * 0.95)], times.last ?? 0))
case "axat":
    // axat <pid> <x> <y>: step-by-step Accessibility probe with timings (web text markers).
    let pid = pid_t(args[1])!, pt = CGPoint(x: Double(args[2])!, y: Double(args[3])!)
    func timed<T>(_ label: String, _ f: () -> T) -> T {
        let t0 = Date(); let v = f()
        print(String(format: "%7.1f ms  %@", Date().timeIntervalSince(t0) * 1000, label)); return v
    }
    if args.count > 4, args[4] == "capture-first" {
        // What Mot does on the very first query to an app.
        let first = timed("AccessibilityCapture.capture (first)") { AccessibilityCapture().capture(at: pt, pid: pid) }
        if case .text(let c) = first { print("first capture:", c.source.rawValue, c.word?.text ?? "-") } else { print("first capture: none") }
    }
    let appEl = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(appEl, 1)
    var hit: AXUIElement?
    let err = timed("ElementAtPosition") { AXUIElementCopyElementAtPosition(appEl, Float(pt.x), Float(pt.y), &hit) }
    guard err == .success, let el = hit else { fail("hit-test failed: \(err.rawValue)") }
    AXUIElementSetMessagingTimeout(el, 1)
    func attr(_ e: AXUIElement, _ n: String) -> CFTypeRef? { var v: CFTypeRef?; return AXUIElementCopyAttributeValue(e, n as CFString, &v) == .success ? v : nil }
    func param(_ e: AXUIElement, _ n: String, _ p: CFTypeRef) -> (AXError, CFTypeRef?) { var v: CFTypeRef?; let r = AXUIElementCopyParameterizedAttributeValue(e, n as CFString, p, &v); return (r, v) }
    print("role:", timed("Role") { attr(el, kAXRoleAttribute) } ?? "nil" as CFString)
    var names: CFArray?
    _ = timed("ParameterizedAttributeNames") { AXUIElementCopyParameterizedAttributeNames(el, &names) }
    print("params:", (names as? [String])?.filter { $0.contains("TextMarker") }.prefix(6) ?? [])
    var p = pt
    let pv = AXValueCreate(.cgPoint, &p)!
    let (e1, marker) = timed("AXTextMarkerForPosition") { param(el, "AXTextMarkerForPosition", pv) }
    print("marker err \(e1.rawValue)", marker != nil)
    if let marker {
        let (e2, wr) = timed("RightWordRange") { param(el, "AXRightWordTextMarkerRangeForTextMarker", marker) }
        print("word range err \(e2.rawValue)")
        if let wr {
            let (_, s) = timed("StringForRange") { param(el, "AXStringForTextMarkerRange", wr) }
            let (_, b) = timed("BoundsForRange") { param(el, "AXBoundsForTextMarkerRange", wr) }
            print("word:", s ?? "nil" as CFString, b.flatMap { axRectPublic($0) } ?? .zero)
        }
        let (_, para) = timed("ParagraphRange") { param(el, "AXParagraphTextMarkerRangeForTextMarker", marker) }
        if let para { let (_, s) = timed("ParagraphString") { param(el, "AXStringForTextMarkerRange", para) }; print("para:", s ?? "nil" as CFString) }
    }
    let cap = AccessibilityCapture()
    let r = timed("AccessibilityCapture.capture") { cap.capture(at: pt, pid: pid) }
    switch r {
    case .text(let c): print("capture:", c.source.rawValue, c.word?.text ?? "-", c.wordRect.map { "\($0)" } ?? "-")
    case .secure: print("capture: secure")
    case .none: print("capture: none")
    }
case "post":
    // post <command…>: send a debug command to a running Mot (MOT_DEBUG_DIR set).
    DistributedNotificationCenter.default().postNotificationName(Notification.Name("local.dico.debug"),
        object: args.dropFirst().joined(separator: " "), userInfo: nil, deliverImmediately: true)
case "extract":
    // extract <file> <key> <out>
    let f = try MDictFile(url: URL(fileURLWithPath: args[1]))
    var pairs: [(String, Int)] = []
    try f.enumerateKeys { k, o in pairs.append((k, o)) }
    let offsets = Array(Set(pairs.map { $0.1 })).sorted()
    guard let hit = pairs.first(where: { $0.0 == args[2] }) else { fail("not found") }
    let idx = offsets.firstIndex(of: hit.1)!
    let end = idx + 1 < offsets.count ? offsets[idx + 1] : f.totalRecordSize
    try Data(f.recordData(offset: hit.1, length: end - hit.1)).write(to: URL(fileURLWithPath: args[3]))
    print("wrote \(end - hit.1) bytes")
case "import":
    let lib = Library(root: libraryRoot())
    for path in args.dropFirst() {
        let t0 = Date()
        do {
            let r = try lib.importMDX(URL(fileURLWithPath: path))
            print(String(format: "imported %@: %d entries, langs=%@, mdd=%d, %.1fs", r.title, r.entries, r.languages.joined(separator: ","), r.mddPaths.count, Date().timeIntervalSince(t0)))
        } catch { print("FAILED \(path): \(error)") }
    }
case "zhbuild":
    // zhbuild — the indexes of the dictionaries' Chinese, where missing or out of date
    let lib = Library(root: libraryRoot())
    for m in lib.buildChineseIndexes() {
        print(String(format: "%@: %d terms for %d headwords, %.1fs", m.title, m.stats.terms, m.stats.keys, m.stats.seconds))
    }
case "zhterms":
    // zhterms <dict-substring> <key> … — what each key's entries give (headword, record, place, terms)
    let lib = Library(root: libraryRoot())
    guard let d = lib.records.compactMap({ lib.dictionary($0.id) }).first(where: { ($0.title + " " + $0.shortTitle + " " + $0.id).lowercased().contains(args[1].lowercased()) }) else { fail("no dict") }
    for key in args.dropFirst(2) {
        for e in d.entries(for: key, accents: .exact) {
            guard let a = d.article(for: e) else { print("\(key): entry \(e.key) @\(e.offset) — no article"); continue }
            print("\(key): entry \(e.key) @\(e.offset) → headword \(a.headword) @\(a.entry.offset) #\(a.anchor ?? "-") html \(a.html.utf8.count): "
                  + ChineseGloss.terms(for: a).prefix(10).map { "\($0.text)/\($0.sense).\($0.place)of\($0.pieces)" }.joined(separator: " "))
        }
    }
case "zhfind":
    // zhfind <chinese> … — the headwords found by each
    let lib = Library(root: libraryRoot())
    let engine = LookupEngine(library: lib)
    for q in args.dropFirst() {
        let t0 = Date()
        let found = engine.headwords(forChinese: q, in: lib.panelDictionaries)
        print(String(format: "%@ (%.0f ms, %d): ", q, Date().timeIntervalSince(t0) * 1000, found.count)
              + found.prefix(Int(ProcessInfo.processInfo.environment["MOT_N"] ?? "") ?? 14).map { "\($0.word)[\($0.language ?? "?")\($0.exact ? "" : "~")]" }.joined(separator: " "))
        if ProcessInfo.processInfo.environment["MOT_GLOSS"] != nil {
            for m in found.prefix(4) { print("   \(m.word): \(engine.gloss(of: m, in: lib.panelDictionaries) ?? "-")") }
        }
    }
case "list":
    let lib = Library(root: libraryRoot())
    for r in lib.records {
        let state = lib.dictionary(r.id) == nil ? "  !! \(lib.problems[r.id] ?? "?")" : ""
        print("\(r.id)  \(r.kind.rawValue) panel=\(r.inPanel) popup=\(r.inPopup)  \(r.entries)  [\(r.languages.joined(separator: ","))]  \(r.label) — \(r.title)\(state)")
    }
case "syncsys":
    let lib = Library(root: libraryRoot())
    print("changed:", time("sync") { lib.syncSystemDictionaries() })
case "importnative":
    let lib = Library(root: libraryRoot())
    for path in args.dropFirst() {
        let t0 = Date()
        do {
            let r = try lib.importNative(URL(fileURLWithPath: path))
            print(String(format: "imported %@ (%@): %d entries, langs=%@, %.1fs", r.title, r.id, r.entries, r.languages.joined(separator: ","), Date().timeIntervalSince(t0)))
        } catch { print("FAILED \(path): \(error)") }
    }
case "set":
    // set <id> <panel|popup|both> <on|off>   ·   set <id> index <n>   ·   set <id> short <label>
    let lib = Library(root: libraryRoot())
    guard args.count >= 4, lib.records.contains(where: { $0.id == args[1] }) else { fail("usage: set <id> panel|popup|both|index|short <value>") }
    switch args[2] {
    case "index": lib.move(args[1], to: Int(args[3])!)
    case "short": lib.update(args[1]) { $0.shortTitle = args[3] }
    default:
        let on = args[3] == "on"
        lib.update(args[1]) { r in
            if args[2] != "popup" { r.inPanel = on }
            if args[2] != "panel" { r.inPopup = on }
        }
    }
    // Library saves and notifies asynchronously on the main queue.
    RunLoop.main.run(until: Date().addingTimeInterval(0.05))
case "remove":
    let lib = Library(root: libraryRoot())
    for id in args.dropFirst() { lib.remove(id) }
case "lookup":
    // lookup <word> [context]
    let lib = Library(root: libraryRoot())
    let engine = LookupEngine(library: lib)
    let dicts = time("open") { lib.panelDictionaries }
    let word = args[1]
    let ctx = args.count > 2 ? args[2] : nil
    let r = time("lookup") { engine.lookup(word, in: dicts, context: ctx, contextRange: ctx.flatMap { c in (c as NSString).range(of: word).location == NSNotFound ? nil : (c as NSString).range(of: word) }, hint: hintLanguage) }
    guard let r else { print("no result"); exit(0) }
    print("query=\(r.query) headword=\(r.headword) lang=\(r.language ?? "-") chinese=\(r.hasChinese)")
    print("language \(r.languageIsKnown ? "known" : "presumed")")
    printFormsLine(r)
    for s in r.sections {
        print("  [\(s.dictionary.shortTitle.prefix(28))|\(s.language ?? "-")] " + s.articles.map { "\($0.headword) (\($0.html.count) chars\($0.anchor.map { ", #" + $0 } ?? "")\($0.ipa.map { ", " + $0 } ?? ""))" }.joined(separator: ", "))
    }
case "gist":
    // gist <word> — each dictionary's articles for a word, and the line shown for each when it is collapsed
    let lib = Library(root: libraryRoot())
    for d in lib.panelDictionaries {
        for a in d.articles(for: args[1]) { print("[\(d.shortTitle.prefix(12))] \(a.headword): \(Gist.text(for: a))") }
    }
case "candidates":
    // candidates <word> [context] — base forms tried for a word, in order (* = shown next to the word itself)
    let ctx = args.count > 2 ? args[2] : nil
    let range = ctx.flatMap { c -> NSRange? in let r = (c as NSString).range(of: args[1]); return r.location == NSNotFound ? nil : r }
    for c in Morphology.candidates(for: args[1], context: ctx, contextRange: range, languages: ["fr", "en"]) {
        print("\(c.primary ? "*" : " ") \(c.form) [\(c.language ?? "-")]\(c.verb ? " verb" : "")")
    }
case "spx":
    // spx <in.spx> <out.wav> — decode a Speex recording
    guard args.count == 3, let data = FileManager.default.contents(atPath: args[1]) else { fail("usage: motctl spx <in.spx> <out.wav>") }
    guard let wav = AudioPlayer.wav(fromSpeex: data) else { fail("not a Speex recording, or damaged") }
    try wav.write(to: URL(fileURLWithPath: args[2]))
    print("decoded \(data.count) bytes → \(wav.count) bytes of WAV")
case "ocr":
    // ocr <x> <y>: OCR the strip around a point (Accessibility coordinates) and print the word.
    let pt = CGPoint(x: Double(args[1])!, y: Double(args[2])!)
    let sem = DispatchSemaphore(value: 0)
    nonisolated(unsafe) var found: CapturedText?
    let t0 = Date()
    Task.detached {
        found = await OCRCapture().capture(at: pt, languages: ["fr", "en"])
        sem.signal()
    }
    sem.wait()
    print(String(format: "%.0f ms, permission=%@", Date().timeIntervalSince(t0) * 1000, OCRCapture.hasPermission ? "yes" : "no"))
    if let c = found { print("word:", c.word?.text ?? "-", "line:", c.text, "rect:", c.wordRect.map { "\($0)" } ?? "-") } else { print("no word") }
case "replay":
    // replay <window.png> <area x> <area y> <scale> <x> <y> [more x y …] — the two looks of a key press at a screen point,
    // taken from a saved picture of that area of a window, with what the recognizer read in each and what became of it.
    guard args.count >= 7, let ax = Double(args[2]), let ay = Double(args[3]), let scale = Double(args[4]),
          let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: args[1]) as CFURL, nil), let whole = CGImageSourceCreateImageAtIndex(source, 0, nil)
    else { fail("usage: motctl replay <window.png> <area x> <area y> <scale> <x> <y> …") }
    let bounds = CGRect(x: ax, y: ay, width: Double(whole.width) / scale, height: Double(whole.height) / scale)
    let codes = OCRCapture.recognitionLanguages(for: ["fr", "en"])
    var rest = args.dropFirst(5).compactMap { Double($0) }
    // (MOT_STRIP=<width>x<height>: another size for the first look, to see what it costs.)
    var looks = OCRCapture.looks
    if let strip = ProcessInfo.processInfo.environment["MOT_STRIP"]?.split(separator: "x").compactMap({ Double($0) }), strip.count == 2 {
        looks[0].size = CGSize(width: strip[0], height: strip[1])
    }
    while rest.count >= 2 {
        let p = CGPoint(x: rest[0], y: rest[1]); rest.removeFirst(2)
        print(String(format: "point %.0f %.0f", p.x, p.y))
        var read: OCRCapture.Rows?
        looks: for (size, detail, tallest) in looks {
            var region = OCRCapture.lookRegion(size, around: p, in: bounds)
            guard !region.isEmpty, let crop = whole.cropping(to: CGRect(x: (region.minX - ax) * scale, y: (region.minY - ay) * scale, width: region.width * scale, height: region.height * scale)) else { continue }
            let (w, h) = (Int(region.width * scale * detail), Int(region.height * scale * detail))
            guard let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { continue }
            context.interpolationQuality = .high
            context.draw(crop, in: CGRect(x: 0, y: 0, width: w, height: h))
            guard var image = context.makeImage() else { continue }
            let cut = OCRCapture.trim(&image, of: &region, around: p, in: bounds)
            print(String(format: "  look %.0f×%.0f: rows %.0f…%.0f, cut top %@ bottom %@ left %@ right %@, tallest %.0f", size.width, size.height, region.minY, region.maxY,
                         "\(cut.ends.top)", "\(cut.ends.bottom)", "\(cut.sides.left)", "\(cut.sides.right)", tallest))
            for line in OCRCapture.debugLines(in: image, size: region.size, languages: ["fr", "en"]) ?? [] {
                let (top, bottom) = (region.minY + line.box.minY, region.minY + line.box.maxY)
                let shown = read?.read(line.box.offsetBy(dx: region.minX, dy: region.minY)) ?? false
                print(String(format: "    %.0f…%.0f (%.0f pt)%@%@  %@", top, bottom, line.box.height, line.box.height > tallest ? " TOO TALL" : "", shown ? " ALREADY READ" : "", String(line.text.prefix(50))))
            }
            let asked = Date()
            let (c, lines) = OCRCapture.reading(in: image, covering: region, at: p, languages: codes, cut: cut.ends, sides: cut.sides, alreadyRead: read, tallest: tallest)
            print(String(format: "    → %@  (%d×%d px, %.0f ms)", c?.word?.text ?? "nothing", image.width, image.height, Date().timeIntervalSince(asked) * 1000))
            if let c { print("    text: \(c.text.prefix(400))") }
            if c != nil { break looks }
            read = OCRCapture.Rows(of: region, cut: cut.ends, tallest: tallest, lines: lines)
        }
    }
case "replaygrid":
    // replaygrid <window.png> <area x> <area y> <scale> <points.json> <screen width> [first index] — what a key press reads at
    // each point of a list ([[x, y] | null, …]), taken from a saved picture of that area of a window as it would stand on an
    // otherwise white screen that wide. One line of JSON per point: {"i", "text", "offset", "ms"}, or {"i", "ms"} for nothing —
    // and, where the lines around the word were read again from more of the picture, {"wide": {"text", "offset"}, "wideMs"}.
    // For measuring what is read against a page's own text without the screen. (MOT_STRIP=<width>x<height>: another first look;
    // MOT_LOOK_WIDTH=<width>: every look that wide. MOT_HELPER=<the app's executable>: the pictures are read by its recognizer
    // process, as in the app — the system keeps a recognizer model for each program, and they do not all read alike.)
    guard args.count >= 7, let ax = Double(args[2]), let ay = Double(args[3]), let scale = Double(args[4]), let screenWidth = Double(args[6]),
          let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: args[1]) as CFURL, nil), let picture = CGImageSourceCreateImageAtIndex(source, 0, nil),
          let listData = FileManager.default.contents(atPath: args[5]), let list = try? JSONSerialization.jsonObject(with: listData) as? [Any]
    else { fail("usage: motctl replaygrid <window.png> <area x> <area y> <scale> <points.json> <screen width> [first index]") }
    let width = max(screenWidth, ax + Double(picture.width) / scale)
    guard let canvas = CGContext(data: nil, width: Int(width * scale), height: picture.height, bitsPerComponent: 8, bytesPerRow: 0,
                                 space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { fail("no canvas") }
    canvas.setFillColor(CGColor(gray: 1, alpha: 1))
    canvas.fill(CGRect(x: 0, y: 0, width: canvas.width, height: canvas.height))
    canvas.draw(picture, in: CGRect(x: ax * scale, y: 0, width: Double(picture.width), height: Double(picture.height)))
    guard let whole = canvas.makeImage() else { fail("no canvas") }
    let bounds = CGRect(x: 0, y: ay, width: width, height: Double(picture.height) / scale)
    let codes = OCRCapture.recognitionLanguages(for: ["fr", "en"])
    var looks = OCRCapture.looks
    if let strip = ProcessInfo.processInfo.environment["MOT_STRIP"]?.split(separator: "x").compactMap({ Double($0) }), strip.count == 2 {
        looks[0].size = CGSize(width: strip[0], height: strip[1])
    }
    if let wide = ProcessInfo.processInfo.environment["MOT_LOOK_WIDTH"].flatMap({ Double($0) }) {
        for k in looks.indices { looks[k].size.width = wide }
    }
    if ProcessInfo.processInfo.environment["MOT_PIECES"] != nil {
        // The pieces each picture was read in (to stderr): left, top, width, height in points of the screen, and the text.
        OCRCapture.debugPieces = { pieces, index, region in
            for (k, piece) in pieces.enumerated().sorted(by: { $0.element.box.maxY > $1.element.box.maxY }) {
                let b = piece.box
                FileHandle.standardError.write(Data(String(format: "  %@ %6.0f %6.0f %5.0f %4.1f  %@\n", k == index ? "→" : " ", region.minX + b.minX * region.width,
                                                           region.minY + (1 - b.maxY) * region.height, b.width * region.width, b.height * region.height, piece.text).utf8))
            }
        }
    }
    let screen = OCRCapture.Picture(image: whole, region: bounds)
    var helper: RecognitionHelper?
    if let path = ProcessInfo.processInfo.environment["MOT_HELPER"] {
        let h = RecognitionHelper(executable: URL(fileURLWithPath: path), arguments: ["--recognizer"])
        h.warm(languages: ["fr", "en"], scale: CGFloat(scale))
        let asked = Date()
        while !h.isReady {
            if Date().timeIntervalSince(asked) > 900 { fail("the helper's warm-up did not end") }
            Thread.sleep(forTimeInterval: 0.1)
        }
        FileHandle.standardError.write(String(format: "helper ready after %.1f s\n", Date().timeIntervalSince(asked)).data(using: .utf8)!)
        helper = h
    }
    func reading(_ image: CGImage, _ region: CGRect, _ p: CGPoint, cut: (top: Bool, bottom: Bool), sides: (left: Bool, right: Bool),
                 alreadyRead: OCRCapture.Rows? = nil, tallest: CGFloat = .infinity) -> (word: CapturedText?, lines: [CGRect]?) {
        guard let helper else {
            return OCRCapture.reading(in: image, covering: region, at: p, languages: codes, cut: cut, sides: sides, alreadyRead: alreadyRead, tallest: tallest)
        }
        let done = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var out: (word: CapturedText?, lines: [CGRect]?) = (nil, nil)
        nonisolated(unsafe) let input = image
        nonisolated(unsafe) let rows = alreadyRead
        nonisolated(unsafe) let asked = helper
        Task.detached {
            let r = await asked.reading(in: input, covering: region, at: p, languages: codes, cut: cut, sides: sides, alreadyRead: rows, tallest: tallest)
            if case .word(let c) = r.outcome { out = (c, nil) } else { out = (nil, r.lines) }
            done.signal()
        }
        done.wait()
        return out
    }
    for (i, item) in list.enumerated() where i >= (args.count > 7 ? Int(args[7]) ?? 0 : 0) {
        guard let xy = item as? [Double], xy.count == 2 else { continue }
        let p = CGPoint(x: xy[0], y: xy[1])
        let began = Date()
        // As a key press does: one picture, the looks out of it, and the lines around the word from more of it.
        let taken = OCRCapture.pictureRegion(around: p, in: bounds)
        guard !taken.isEmpty, let image = screen.part(taken) else { continue }
        let picture = OCRCapture.Picture(image: image, region: taken)
        var found: CapturedText?
        var read: OCRCapture.Rows?
        var kept = false, look = 0
        looks: for (k, (size, detail, tallest)) in looks.enumerated() {
            var region = OCRCapture.lookRegion(size, around: p, in: bounds)
            let untrimmed = region
            guard !region.isEmpty, var image = (region.width > taken.width || size.height > taken.height ? screen : picture).part(region, detail: detail) else { continue }
            let cut = OCRCapture.trim(&image, of: &region, around: p, in: bounds)
            let (c, lines) = reading(image, region, p, cut: cut.ends, sides: cut.sides, alreadyRead: read, tallest: tallest)
            if let c {
                found = c
                look = k
                kept = OCRCapture.keepsPicture(look: k, found: c, trimmed: untrimmed, to: region)
                break looks
            }
            if OCRCapture.isWedged { print("{\"i\": \(i), \"wedged\": true}"); fflush(stdout); exit(3) }
            read = OCRCapture.Rows(of: region, cut: cut.ends, tallest: tallest, lines: lines)
        }
        var line: [String: Any] = ["i": i, "ms": Date().timeIntervalSince(began) * 1000]
        if let found {
            line["text"] = found.text; line["offset"] = found.offset
            if let l = found.line { line["line"] = [l.minX, l.maxX, l.cutLeft ? 1 : 0, l.cutRight ? 1 : 0, l.height]; line["column"] = l.column; line["cutAround"] = l.cutAround }
            line["look"] = look
            if kept, ProcessInfo.processInfo.environment["MOT_NO_WIDER"] == nil,
               let part = OCRCapture.sentencePicture(for: found, at: p, in: picture, bounds: bounds) {
                let again = Date()
                if let wider = reading(part.image, part.region, p, cut: part.cut.ends, sides: part.cut.sides).word,
                   var merged = OCRCapture.merged(found, with: wider) {
                    if let all = OCRCapture.widerPicture(after: merged, at: p, in: picture, bounds: bounds, part: part.region) {
                        let third = reading(all.image, all.region, p, cut: all.cut.ends, sides: all.cut.sides).word
                        let better = OCRCapture.whole(merged, or: third.flatMap { OCRCapture.merged(found, with: $0) })
                        line["sideToSide"] = better.text != merged.text || better.line != merged.line ? "taken" : "not taken"
                        merged = better
                    }
                    line["wide"] = ["text": merged.text, "offset": merged.offset]
                } else if OCRCapture.isWedged { print("{\"i\": \(i), \"wedged\": true}"); fflush(stdout); exit(3) }
                line["wideMs"] = Date().timeIntervalSince(again) * 1000
                line["wideRegion"] = [part.region.minX, part.region.minY, part.region.width, part.region.height]
            }
        }
        if let data = try? JSONSerialization.data(withJSONObject: line), let s = String(data: data, encoding: .utf8) { print(s); fflush(stdout) }
    }
case "modelcheck":
    // The record the system keeps of the recognizer's models for this program (RecognizerModel) — the program being this
    // tool under whatever name it is run by.
    //   modelcheck                  what the record's files say, and what a helper of this program reads of the pictures made
    //                               to tell a broken record. Changes nothing.
    //   modelcheck repair [n]       what the app does at launch: a warm-up with a look at the record; a broken one is removed
    //                               (n times at most, 3 if not given) and the models are prepared again.
    //   modelcheck rebuild          the record is removed whatever it says, then as the first.
    //   modelcheck files <folder>…  what the records in those folders say.
    // One line of JSON each. Nothing here ends a helper for being slow: the system may be preparing its models.
    func show(_ object: [String: Any]) {
        if let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]), let line = String(data: data, encoding: .utf8) { print(line); fflush(stdout) }
    }
    let mode = args.count > 1 ? args[1] : ""
    if mode == "files" {
        for path in args.dropFirst(2) {
            let found = RecognizerModel.inspect(URL(fileURLWithPath: path))
            show(["folder": path, "record": found.verdict.rawValue, "detail": found.detail])
        }
        break
    }
    let own = Bundle.main.executableURL ?? URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL
    guard let folder = RecognizerModel.folder(for: own) else { fail("no place for this program's record") }
    let before = RecognizerModel.inspect(folder)
    if mode == "rebuild" { RecognizerModel.remove(folder) }
    let helper = RecognitionHelper(executable: own, arguments: ["recognizer"])
    let began = Date()
    var out: [String: Any] = ["program": folder.deletingLastPathComponent().lastPathComponent, "before": before.verdict.rawValue, "beforeDetail": before.detail]
    if mode == "repair" {
        helper.model = RecognizerModel.Record(folder: folder, removable: true)
        helper.repairsAllowed = args.count > 2 ? Int(args[2]) ?? 3 : 3
        helper.warm(languages: ["fr", "en"])
        while !helper.modelStatus.checked {
            if Date().timeIntervalSince(began) > 3600 { fail("the warm-up did not end") }
            Thread.sleep(forTimeInterval: 0.1)
        }
        let status = helper.modelStatus
        out["verdict"] = status.verdict?.rawValue ?? NSNull()
        out["detail"] = status.detail
        out["repairs"] = status.repairs
        out["ready"] = helper.isReady
    } else {
        helper.warm(languages: ["fr", "en"])
        while !helper.isReady {
            if Date().timeIntervalSince(began) > 3600 { fail("the warm-up did not end") }
            Thread.sleep(forTimeInterval: 0.1)
        }
        out["warm"] = (Date().timeIntervalSince(began) * 10).rounded() / 10
        let asked = Date()
        let readings = helper.readProbes()
        out["read"] = RecognizerModel.verdict(of: readings).rawValue
        out["pictures"] = readings.map { "\($0.form):\($0.reading.rawValue)" }.joined(separator: " ")
        out["readMs"] = (Date().timeIntervalSince(asked) * 1000).rounded()
    }
    let after = RecognizerModel.inspect(folder)
    out["after"] = after.verdict.rawValue
    out["afterDetail"] = after.detail
    out["seconds"] = (Date().timeIntervalSince(began) * 10).rounded() / 10
    out["restarts"] = helper.counts.restarts
    show(out)
    helper.shutdown()
case "modelprobe":
    // modelprobe <spec.json> … — lines of text drawn as on a screen, the picture made smaller, and what this program's recognizer
    // reads in it: one line of JSON per spec, {"pixels": [w, h], "lines": [text…]}. Spec: {"width", "height" (points), "scale",
    // "detail", "png" (a file to keep the picture in), "lines": [{"text", "font", "size", "x", "y" (baseline, from the top), "gray"}]}.
    guard args.count >= 2 else { fail("usage: motctl modelprobe <spec.json> …") }
    for path in args.dropFirst() {
        guard let data = FileManager.default.contents(atPath: path), let spec = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let width = spec["width"] as? Double, let height = spec["height"] as? Double, let lines = spec["lines"] as? [[String: Any]]
        else { fail("no spec at " + path) }
        let scale = spec["scale"] as? Double ?? 2, detail = spec["detail"] as? Double ?? 1
        guard let full = CGContext(data: nil, width: Int(width * scale), height: Int(height * scale), bitsPerComponent: 8, bytesPerRow: 0,
                                   space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { fail("no picture") }
        full.scaleBy(x: scale, y: scale)
        full.setFillColor(CGColor(gray: spec["paper"] as? Double ?? 1, alpha: 1))
        full.fill(CGRect(x: 0, y: 0, width: width, height: height))
        for l in lines {
            guard let text = l["text"] as? String, let x = l["x"] as? Double, let y = l["y"] as? Double else { continue }
            let font = CTFontCreateWithName((l["font"] as? String ?? "Georgia") as CFString, l["size"] as? Double ?? 17, nil)
            let attributes: [NSAttributedString.Key: Any] = [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: l["gray"] as? Double ?? 0.1, alpha: 1),
            ]
            full.textPosition = CGPoint(x: x, y: height - y)
            CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes)), full)
        }
        guard let drawn = full.makeImage() else { fail("no picture") }
        var image = drawn
        if detail != 1 {
            let (w, h) = (Int((width * scale * detail).rounded()), Int((height * scale * detail).rounded()))
            guard let small = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { fail("no picture") }
            small.interpolationQuality = .high
            small.draw(drawn, in: CGRect(x: 0, y: 0, width: w, height: h))
            guard let made = small.makeImage() else { fail("no picture") }
            image = made
        }
        if let out = spec["png"] as? String, let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: out) as CFURL, "public.png" as CFString, 1, nil) {
            CGImageDestinationAddImage(dest, image, nil)
            CGImageDestinationFinalize(dest)
        }
        let began = Date()
        let read = OCRCapture.debugLines(in: image, size: CGSize(width: width, height: height), languages: ["fr", "en"])
        let line: [String: Any] = ["pixels": [image.width, image.height], "ms": Date().timeIntervalSince(began) * 1000,
                                   "lines": read.map { $0.sorted { $0.box.minY < $1.box.minY }.map(\.text) } as Any]
        if let data = try? JSONSerialization.data(withJSONObject: line), let s = String(data: data, encoding: .utf8) { print(s); fflush(stdout) }
    }
case "stress":
    // stress <mode> <seconds> [pause ms] — a fresh process doing what a scan of a page does, without the screen:
    //   scan   recognitions and lookups, as Mot does them
    //   ocr    recognitions only
    //   plain  recognitions without language correction, and lookups
    //   warm   Mot's launch warm-up first, eight seconds of quiet, then as scan
    //   scan-async  as scan, the recognition running where a capture's runs (its own queue, from a task)
    //   screen[-nolookup][-plain][-noax][-copy][-fake] … <bundle id> <title part> <top> <left>
    //          the same over a window on the screen: what the app's scan does (Accessibility, then a
    //          picture of that window alone and its recognition, then the lookup), without the app.
    //          -copy: the picture is copied into plain memory before it is read;
    //          -fake: the picture is taken, and a drawn one of the same size is read in its place.
    // One line is printed, and the exit code is 0 when the time is up, 3 when a recognition stayed out
    // (for twenty seconds more than its limit; a thread snapshot goes to $MOT_STRESS_SAMPLES then).
    guard args.count >= 3, let seconds = Double(args[2]) else { fail("usage: motctl stress scan|ocr|plain|warm|screen… <seconds> [pause ms] [bundle id, title part, top, left]") }
    let mode = args[1], pause = args.count > 3 ? (Double(args[3]) ?? 0) / 1000 : 0
    let onScreen = mode.hasPrefix("screen")
    if onScreen, args.count < 8 { fail("stress screen… <seconds> <pause ms> <bundle id> <title part> <top> <left>") }
    let lib = Library(root: libraryRoot())
    let engine = LookupEngine(library: lib)
    let dicts = lib.popupDictionaries
    // -en / -fr: one language for the recognizer in place of the dictionaries' two.
    let langs = mode.contains("-en") ? ["en"] : mode.contains("-fr") ? ["fr"] : OCRCapture.languages(of: dicts)
    OCRCapture.correctsLanguage = !mode.contains("plain")
    // -helper: the pictures of a window are read by a helper process, as in the app.
    if mode.contains("helper") {
        let helper = RecognitionHelper(executable: URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL, arguments: ["recognizer"])
        RecognitionHelper.shared = helper
        helper.warm(languages: langs, scale: NSScreen.main?.backingScaleFactor ?? 2)
        let asked = Date()
        while !helper.isReady {
            if Date().timeIntervalSince(asked) > 900 { fail("the helper's warm-up did not end") }
            Thread.sleep(forTimeInterval: 0.1)
        }
        FileHandle.standardError.write(String(format: "helper ready after %.1f s\n", Date().timeIntervalSince(asked)).data(using: .utf8)!)
    }
    if mode.contains("load") {
        // -load: every core kept busy by a thread of this process, as other work on the machine would.
        for _ in 0..<ProcessInfo.processInfo.activeProcessorCount {
            let busy = Thread { var x: UInt64 = 1; while true { x = x &* 6364136223846793005 &+ 1442695040888963407 } }
            busy.qualityOfService = mode.contains("loadlow") ? .utility : .userInitiated
            busy.start()
        }
    }
    // A page like the test document: five French sentences, five English ones, a blank line between.
    let sentences = ["Les enfants mangeaient des pommes de terre dans la cuisine.", "Elle s'est souvenue de son enfance au bord de la mer.",
                     "Il faut tenir compte des circonstances avant de juger quelqu'un.", "Nous avons rendez-vous aujourd'hui, peut-être vers midi.",
                     "Les chevaux couraient à travers les champs tout à coup.", "The committee gave up the plan in spite of strong support.",
                     "She looked forward to meeting her old friends again.", "They carried out the experiment under difficult conditions.",
                     "He couldn't figure out why the well-known engine had stopped.", "Children were running quickly through the elevated gardens."]
    let page = CGSize(width: 1000, height: 900), scale: CGFloat = 2
    let context = CGContext(data: nil, width: Int(page.width * scale), height: Int(page.height * scale), bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    context.scaleBy(x: scale, y: scale)
    context.setFillColor(CGColor(gray: 1, alpha: 1)); context.fill(CGRect(origin: .zero, size: page))
    let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 16), .foregroundColor: NSColor.black]
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
    for (i, text) in sentences.enumerated() { (text as NSString).draw(at: NSPoint(x: 90, y: page.height - 150 - CGFloat(i) * 45), withAttributes: attributes) }
    NSGraphicsContext.restoreGraphicsState()
    let picture = context.makeImage()!
    let bounds = CGRect(origin: .zero, size: page)

    /// The part of the page a look shows (points, top-left origin), at `detail` of the page's resolution.
    func shot(_ region: CGRect, detail: CGFloat) -> CGImage? {
        guard let part = picture.cropping(to: CGRect(x: region.minX * scale, y: region.minY * scale, width: region.width * scale, height: region.height * scale)) else { return nil }
        guard detail < 1 else { return part }
        let (w, h) = (Int(region.width * scale * detail), Int(region.height * scale * detail))
        guard let small = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        small.interpolationQuality = .high
        small.draw(part, in: CGRect(x: 0, y: 0, width: w, height: h))
        return small.makeImage()
    }

    if mode.contains("copy") {
        OCRCapture.debugPicture = { image in
            guard let c = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
            c.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            return c.makeImage()
        }
    } else if mode.contains("fake") {
        OCRCapture.debugPicture = { image in picture.cropping(to: CGRect(x: 60, y: 200, width: image.width, height: image.height)) }
    }

    let counts = NSLock()
    nonisolated(unsafe) var recognitions = 0, lookups = 0, found = 0, last = "", started = Date()
    let launched = Date()
    /// A recognition is out past its limit: wait here until it is back (the watcher below ends the process when it stays out).
    func waitOut() { while OCRCapture.isWedged { Thread.sleep(forTimeInterval: 0.05) } }
    func linesOf(_ image: CGImage, _ size: CGSize) -> [(text: String, box: CGRect)]? {
        guard mode.contains("async") else { return OCRCapture.debugLines(in: image, size: size, languages: langs) }
        let done = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var out: [(text: String, box: CGRect)]?
        nonisolated(unsafe) let input = image
        Task.detached {
            out = await OCRCapture.debugLinesAsync(in: input, size: size, languages: langs)
            done.signal()
        }
        done.wait()
        return out
    }
    /// The scan of a window on the screen, as the app's debug channel does it.
    func scanScreen() {
        let ax = AccessibilityCapture(), ocr = OCRCapture()
        let title = args[5], top = CGFloat(Double(args[6]) ?? 0), left = CGFloat(Double(args[7]) ?? 0)
        guard let pid = NSRunningApplication.runningApplications(withBundleIdentifier: args[4]).first?.processIdentifier,
              let frame = ax.windowFrame(pid: pid, titleContaining: title) else { print("no such window"); fflush(stdout); _exit(2) }
        let area = CGRect(x: frame.minX + left, y: frame.minY + top, width: frame.width - left - 16, height: frame.height - top - 16)
        counts.lock(); started = Date(); counts.unlock()
        let cols = 14, rows = 26
        while true {
            for r in 0..<rows {
                for c in 0..<cols {
                    let p = CGPoint(x: area.minX + area.width * (CGFloat(c) + (r % 2 == 0 ? 0.3 : 0.7)) / CGFloat(cols),
                                    y: area.minY + area.height * (CGFloat(r) + 0.5) / CGFloat(rows))
                    var captured: CapturedText?
                    var viaAX = false
                    if !mode.contains("noax"), case .text(let t) = ax.capture(at: p, pid: pid, windowTitle: title) { captured = t; viaAX = true }
                    if !viaAX {
                        let done = DispatchSemaphore(value: 0)
                        nonisolated(unsafe) var read: CapturedText?
                        Task.detached {
                            read = await ocr.capture(at: p, languages: langs, onlyWindow: (pid, title))
                            done.signal()
                        }
                        done.wait()
                        captured = read
                    }
                    counts.lock(); recognitions += 1; counts.unlock()
                    waitOut()
                    if let t = captured, t.word != nil {
                        counts.lock(); found += 1; last = String(t.text.prefix(60)); counts.unlock()
                        if !mode.contains("nolookup") {
                            _ = engine.lookup(text: t.text, offset: t.offset, in: dicts)
                            counts.lock(); lookups += 1; counts.unlock()
                        }
                    }
                    if pause > 0 { Thread.sleep(forTimeInterval: pause) }
                }
            }
        }
    }
    func scan() {
        if onScreen { scanScreen(); return }
        if mode == "warm" {
            OCRCapture.prewarm(languages: langs, scale: scale)
            for (text, word) in [("Les enfants jouaient dans le jardin.", "jouaient"), ("The children were playing in the garden.", "playing")] {
                _ = engine.lookup(text: text, offset: (text as NSString).range(of: word).location, in: dicts)
            }
            Thread.sleep(forTimeInterval: 8)
        }
        counts.lock(); started = Date(); counts.unlock()
        let cols = 14, rows = 26
        while true {
            for r in 0..<rows {
                for c in 0..<cols {
                    let p = CGPoint(x: page.width * (CGFloat(c) + (r % 2 == 0 ? 0.3 : 0.7)) / CGFloat(cols), y: page.height * (CGFloat(r) + 0.5) / CGFloat(rows))
                    for look in OCRCapture.looks.map({ ($0.size, $0.detail) }) {
                        let region = OCRCapture.captureRegion(around: p, size: look.0, in: bounds)
                        guard !region.isEmpty, let image = shot(region, detail: look.1) else { continue }
                        let lines = linesOf(image, region.size)
                        counts.lock(); recognitions += 1; counts.unlock()
                        guard let lines else { waitOut(); continue }       // cancelled, or one is staying out: the watcher below reports it
                        let here = CGPoint(x: p.x - region.minX, y: p.y - region.minY)
                        guard let line = lines.first(where: { $0.box.insetBy(dx: 0, dy: -2).contains(here) }) else { continue }
                        // The word at that part of the line (near enough: what is looked up is what matters here).
                        let ns = line.text as NSString
                        var at = min(ns.length - 1, max(0, Int(CGFloat(ns.length) * (here.x - line.box.minX) / max(1, line.box.width))))
                        let isLetter = { (i: Int) -> Bool in i >= 0 && i < ns.length && (Unicode.Scalar(ns.character(at: i)).map { CharacterSet.letters.contains($0) } ?? false) }
                        while at > 0, isLetter(at - 1) { at -= 1 }
                        counts.lock(); found += 1; last = line.text; counts.unlock()
                        if mode != "ocr", isLetter(at) {
                            _ = engine.lookup(text: line.text, offset: at, in: dicts)
                            counts.lock(); lookups += 1; counts.unlock()
                        }
                        break
                    }
                    if pause > 0 { Thread.sleep(forTimeInterval: pause) }
                }
            }
        }
    }
    // -qosU / -qosD / -qosB: the importance the scanning thread asks for (it is what the recognizer's own work then runs with).
    let scanner = Thread { scan() }
    if mode.contains("qosU") { scanner.qualityOfService = .userInitiated } else if mode.contains("qosD") { scanner.qualityOfService = .default } else if mode.contains("qosB") { scanner.qualityOfService = .utility }
    scanner.start()
    var out: (since: Date, scanned: Double, n: Int)?        // a recognition is out past its limit and its second of grace
    var slow: [Double] = []                                 // how long the ones that came back after all were out
    while true {
        Thread.sleep(forTimeInterval: 0.1)
        counts.lock(); let (n, l, f, text, t0) = (recognitions, lookups, found, last, started); counts.unlock()
        let since = Date().timeIntervalSince(t0)
        if OCRCapture.isWedged {
            if out == nil { out = (Date(), since - 3, n) }
            if let o = out, Date().timeIntervalSince(o.since) > 20 {
                if let dir = ProcessInfo.processInfo.environment["MOT_STRESS_SAMPLES"] {
                    let stamp = DateFormatter(); stamp.dateFormat = "HHmmss"
                    let sample = Process()
                    sample.executableURL = URL(fileURLWithPath: "/usr/bin/sample")
                    sample.arguments = ["\(ProcessInfo.processInfo.processIdentifier)", "1", "-file", "\(dir)/\(mode)-\(stamp.string(from: Date())).txt"]
                    sample.standardOutput = FileHandle.nullDevice; sample.standardError = FileHandle.nullDevice
                    try? sample.run(); sample.waitUntilExit()
                }
                print(String(format: "STALL mode=%@ after %.1fs of scanning (%.1fs after launch), %d %@, %d words, %d lookups, slow before %@, last line read: %@", mode, o.scanned, o.since.timeIntervalSince(launched) - 3, o.n, onScreen ? "points" : "recognitions", f, l, "\(slow)", text))
                fflush(stdout); _exit(3)
            }
            continue
        }
        if let o = out { slow.append((Date().timeIntervalSince(o.since) + 3).rounded()); out = nil }
        if since > seconds + (mode == "warm" && n == 0 ? 60 : 0) {
            let helped = RecognitionHelper.shared.map { h -> String in
                let c = h.counts
                return String(format: ", helper: %d pictures, %d restarts, %d failures, slowest %.0f ms", c.requests, c.restarts, c.failures, c.slowest * 1000)
            } ?? ""
            print(String(format: "ok    mode=%@ %.0fs of scanning, %d %@, %d words, %d lookups, stalled %d, slow %@", mode, since, n, onScreen ? "points" : "recognitions", f, l, OCRCapture.stalled, "\(slow)") + helped)
            fflush(stdout); _exit(0)
        }
    }
case "hover":
    // hover <text> <utf16 offset>
    let lib = Library(root: libraryRoot())
    let engine = LookupEngine(library: lib)
    let dicts = lib.popupDictionaries
    let r = time("hover") { engine.lookup(text: args[1], offset: Int(args[2])!, in: dicts, hint: hintLanguage) }
    guard let r else { print("no result"); exit(0) }
    print("language \(r.languageIsKnown ? "known" : "presumed")")
    print("query=\(r.query) headword=\(r.headword) lang=\(r.language ?? "-") sections=\(r.sections.count): " + r.sections.map { "\($0.dictionary.shortTitle.prefix(16))|\($0.language ?? "-"):" + $0.articles.map { $0.headword + ($0.anchor == nil ? "" : "#") }.joined(separator: "|") }.joined(separator: "; "))
    if !r.expressions.isEmpty { print("expressions: " + r.expressions.joined(separator: " · ")) }
    printFormsLine(r)
    if let alt = r.alternatives.first { print("word: \(alt.headword)") }
    if let f = r.focus { print("opens at: \(r.sections.first { $0.dictionary.id == f }?.dictionary.shortTitle ?? f)") }
    print("chinese=\(r.hasChinese)")
case "select":
    // select <text>
    let lib = Library(root: libraryRoot())
    let engine = LookupEngine(library: lib)
    let r = time("select") { engine.lookup(selection: args[1], in: lib.popupDictionaries) }
    guard let r else { print("no result"); exit(0) }
    print("query=\(r.query) headword=\(r.headword) sections: " + r.sections.map { "\($0.dictionary.shortTitle.prefix(16)):" + $0.articles.map(\.headword).joined(separator: "|") }.joined(separator: "; "))
case "suggest":
    let lib = Library(root: libraryRoot())
    let engine = LookupEngine(library: lib)
    let dicts = lib.panelDictionaries
    let s = time("suggest") { engine.suggestions(for: args[1], in: dicts, limit: Int(args.count > 2 ? args[2] : "15")!) }
    print(s.map { sg in sg.from.map { f in "\(sg.word)←\(f)" } ?? sg.word }.joined(separator: "  "))
case "gloss":
    // gloss <word> [language] — what a list's row says beside the word: from the index of Chinese, else read further
    let lib = Library(root: libraryRoot())
    let engine = LookupEngine(library: lib)
    let scope = engine.glossScope(of: args[1], in: lib.panelDictionaries, language: args.count > 2 ? args[2] : nil)
    let quick = scope.language == nil ? nil : time("indexed") { engine.indexedGloss(of: args[1], in: scope.dicts) }
    let read = time("read") { engine.readGloss(of: args[1], in: scope.dicts, hint: scope.language) }
    print("language: \(scope.language ?? "-")\nindexed: \(quick ?? "-")\nread: \(read.isEmpty ? "-" : read)")
case "leadscan":
    // leadscan [words] [from] — of the words of the first dictionary with an index of Chinese (some thousands, evenly):
    // those whose page begins with another word's entry than their own, what their row says now and what that entry's
    // word says
    let lib = Library(root: libraryRoot())
    let engine = LookupEngine(library: lib)
    let dicts = lib.panelDictionaries
    guard let m = dicts.compactMap({ $0 as? MDictDictionary }).first(where: { $0.chineseLine(of: "water") != nil }) else { fail("no dictionary with Chinese") }
    let words = m.index.visibleKeys()
    let most = args.count > 1 ? Int(args[1]) ?? 3000 : 3000
    let step = max(1, words.count / max(1, most)), from = args.count > 2 ? Int(args[2]) ?? 0 : 0
    var seen = 0, other = 0, changed = 0
    for i in stride(from: from, to: words.count, by: step) {
        autoreleasepool {
            let w = words[i]
            let scope = engine.glossScope(of: w, in: dicts, language: nil)
            guard let r = engine.lookup(w, in: scope.dicts, hint: scope.language) else { return }
            seen += 1
            let code = r.language?.split(separator: "-").first.map(String.init)
            let mine = code.map { c in scope.dicts.filter { $0.languages.contains { $0.hasPrefix(c) } } } ?? scope.dicts
            guard let lead = engine.leadingWord(of: r, for: w, in: mine.isEmpty ? scope.dicts : mine) else { return }
            other += 1
            let now = engine.indexedGloss(of: w, in: mine) ?? "-"
            let then = engine.indexedGloss(of: lead, in: mine) ?? "-"
            if now != then { changed += 1 }
            print("\(w)\t→ \(lead)\t[\(r.sections.first?.dictionary.shortTitle ?? "")]\t\(now)\t⇒ \(then)")
        }
    }
    print("\(seen) words looked up, \(other) open on another word's entry, \(changed) of them would say something else")
case "poslabels":
    // poslabels <dict> [entries] — the parts of speech a dictionary's entries say, as written and as a list's row labels
    // them, how often and in which word first (some thousands of its words, evenly; a system dictionary's: the words of
    // a dictionary of its language)
    let lib = Library(root: libraryRoot())
    guard let d = lib.records.compactMap({ lib.dictionary($0.id) }).first(where: { ($0.title + " " + $0.shortTitle + " " + $0.id).lowercased().contains(args[1].lowercased()) }) else { fail("no dict") }
    let most = args.count > 2 ? Int(args[2]) ?? 20_000 : 20_000
    var words: [String] = []
    if let m = d as? MDictDictionary { words = m.index.visibleKeys() } else {
        for o in lib.panelDictionaries { if let m = o as? MDictDictionary, let l = m.languages.first, d.languages.contains(l) { words = m.index.visibleKeys(); break } }
    }
    let step = max(1, words.count / max(1, most))
    var count: [String: Int] = [:], first: [String: String] = [:], read = 0
    for i in stride(from: 0, to: words.count, by: step) {
        autoreleasepool {
            for a in d.articles(for: words[i]) {
                read += 1
                for mk in PartOfSpeech.marks(in: a.html) {
                    // (WordReference's by its label: its words are each entry's own.)
                    let raw = mk.raw.trimmingCharacters(in: .whitespaces)
                    let k = (mk.style == .wordReference ? "" : raw + " → ") + (PartOfSpeech.label(mk) ?? "-")
                    count[k, default: 0] += 1
                    if first[k] == nil { first[k] = mk.style == .wordReference ? raw : words[i] }
                }
            }
        }
    }
    print("\(read) entries of \(words.count / step) words")
    for (k, n) in count.sorted(by: { $0.value > $1.value }) { print(String(format: "%6d  ", n) + k + "   (" + first[k]! + ")") }
case "glossbench":
    // glossbench [-v] <prefix> … — for each prefix, the window's list (80 words): what asking each row's gloss at once
    // costs (its language, the index), and how many are left to read in the background (-v: each word, its language
    // and its gloss)
    let lib = Library(root: libraryRoot())
    let engine = LookupEngine(library: lib)
    let dicts = lib.panelDictionaries
    let each = args.contains("-v")
    for prefix in args.dropFirst() where prefix != "-v" {
        let words = engine.suggestions(for: prefix, in: dicts).map(\.word)
        var both = 0, none = 0
        let t0 = Date()
        for w in words {
            let scope = engine.glossScope(of: w, in: dicts, language: nil)
            if scope.language == nil { both += 1 } else if engine.indexedGloss(of: w, in: scope.dicts) == nil { none += 1 }

        }
        let ms = Date().timeIntervalSince(t0) * 1000
        print(String(format: "%@: %d words, %.1f ms at once (%.2f ms a word); to read: %d of no one language, %d not in the index",
                     prefix, words.count, ms, ms / Double(max(1, words.count)), both, none))
        for w in words where each {
            let scope = engine.glossScope(of: w, in: dicts, language: nil)
            let at = scope.language.flatMap { _ in engine.indexedGloss(of: w, in: scope.dicts) }
            print("   \(w) [\(scope.language ?? "-")\(at == nil ? ", read" : "")] \(at ?? engine.readGloss(of: w, in: scope.dicts, hint: scope.language))")
        }
    }
case "entryword":
    // entryword <word> — in each popup dictionary, the entry the word leads to (its key lengths)
    let lib = Library(root: libraryRoot())
    for d in lib.popupDictionaries {
        let e = d.entries(for: args[1], accents: .exact)
        print(d.shortTitle.padding(toLength: 12, withPad: " ", startingAt: 0), d.entryWords(for: args[1]).joined(separator: ","),
              e.prefix(4).map { "\($0.key):\($0.length)" }.joined(separator: " "))
    }
case "likely":
    // likely <text> [first-language] — the popup's list of words under its search field
    let lib = Library(root: libraryRoot())
    let engine = LookupEngine(library: lib)
    let dicts = lib.popupDictionaries
    let first = args.count > 2 ? args[2] : nil, typed = args[1]
    let likely = MainActor.assumeIsolated { () -> [String] in
        let langs = Completions.languages(of: dicts, first: first)
        return time("completions") { Completions.likely(typed, languages: langs) }
    }
    let s = time("likely") { engine.likelySuggestions(for: args[1], in: dicts, likely: likely, limit: 8) }
    print(s.map { sg in sg.from.map { f in "\(sg.word)←\(f)" } ?? sg.word }.joined(separator: "  "))
    // (Typed letter by letter, as in the popup: each step's time.)
    if args.count > 3, args[3] == "typed" {
        let langs = MainActor.assumeIsolated { Completions.languages(of: dicts, first: first) }
        for n in 1...typed.count {
            let part = String(typed.prefix(n))
            let t0 = Date()
            let l = MainActor.assumeIsolated { Completions.likely(part, languages: langs) }
            let r = engine.likelySuggestions(for: part, in: dicts, likely: l, limit: 8)
            print(String(format: "%@ %.0f ms: %@", part, Date().timeIntervalSince(t0) * 1000, r.map(\.word).joined(separator: " ")))
        }
    }
case "link":
    // link <dict-title-substring> <key> [fragment] — what a link in an entry of that dictionary leads to
    let lib = Library(root: libraryRoot())
    let engine = LookupEngine(library: lib)
    let dicts = lib.panelDictionaries
    guard let d = dicts.first(where: { ($0.title + " " + $0.shortTitle + " " + $0.id).lowercased().contains(args[1].lowercased()) }) else { fail("no dict") }
    guard let found = time("link", { engine.lookup(link: args[2], fragment: args.count > 3 ? args[3] : nil, from: d.id, in: dicts) }) else { print("no result"); exit(0) }
    print("headword=\(found.result.headword) ownPage=\(found.ownPage)")
    for s in found.result.sections {
        print("  [\(s.dictionary.shortTitle.prefix(28))] " + s.articles.map { "\($0.headword) (\($0.html.count) chars\($0.anchor.map { ", #" + $0 + ($0.isEmpty ? "" : "") } ?? "")\($0.marksAnchor ? "" : ", place"))" }.joined(separator: ", "))
    }
case "reference":
    // reference <word> — what each dictionary's own entries for a word say of it, and how long reading that takes
    let lib = Library(root: libraryRoot())
    for d in lib.panelDictionaries {
        let t0 = Date()
        let arts = d.articles(for: args[1], accents: .exact)
        let t1 = Date()
        for a in arts {
            let t2 = Date()
            let r = a.reference
            print(String(format: "[%@] %@ (%d bytes) formOnly=%@ brief=%@ bases=%@ offered=%@  %.1f ms", String(d.shortTitle.prefix(12)), a.headword,
                         a.html.utf8.count, "\(r.formOnly)", "\(r.brief)", r.bases.prefix(6).joined(separator: ","), r.offered.joined(separator: ","),
                         Date().timeIntervalSince(t2) * 1000))
        }
        print(String(format: "[%@] articles %.1f ms", String(d.shortTitle.prefix(12)), t1.timeIntervalSince(t0) * 1000))
    }
case "html":
    // html <word> <dict-title-substring>
    let lib = Library(root: libraryRoot())
    guard let d = lib.records.compactMap({ lib.dictionary($0.id) }).first(where: { ($0.title + " " + $0.shortTitle + " " + $0.id).lowercased().contains(args[2].lowercased()) }) else { fail("no dict") }
    for a in d.articles(for: args[1]) { print("=== \(a.headword)\(a.anchor.map { " #" + $0 } ?? "")\n\(a.html)") }
case "res":
    // res <dict-title-substring> <path>
    let lib = Library(root: libraryRoot())
    guard let d = lib.panelDictionaries.first(where: { $0.title.lowercased().contains(args[1].lowercased()) }) else { fail("no dict") }
    if let data = d.resource(args[2]) {
        print("\(data.count) bytes head=\(data.prefix(8).map { String(format: "%02x", $0) }.joined())")
        // res <dict> <path> <out file>: the bytes, for a look at them
        if args.count > 3 { try? data.write(to: URL(fileURLWithPath: args[3])) }
    } else { print("missing") }
case "evaltext":
    // evaltext <in.json> <out.json> — what Mot makes of a text and a place in it (the word there, the entry it finds, the
    // sentence around it): for comparing what was read off the screen with a page's own text.
    // in: [{"text": …, "offset": utf16} | null]   out: [{"word", "headword", "sentence", "whole"} | null]
    // ("sentence" is what GPT would be given, a long one cut to its length; "whole" is the sentence uncut.)
    guard args.count == 3, let data = FileManager.default.contents(atPath: args[1]),
          let items = try? JSONSerialization.jsonObject(with: data) as? [Any] else { fail("usage: motctl evaltext <in.json> <out.json>") }
    let lib = Library(root: libraryRoot())
    let engine = LookupEngine(library: lib)
    let dicts = lib.popupDictionaries
    var out: [Any] = []
    for item in items {
        guard let entry = item as? [String: Any], let text = entry["text"] as? String, let offset = entry["offset"] as? Int else { out.append(NSNull()); continue }
        let tokens = WordAt.tokens(in: text)
        var made: [String: Any] = ["sentence": Sentence.around(text, offset: offset), "whole": Sentence.around(text, offset: offset, limit: .max)]
        if let k = WordAt.tokenIndex(in: tokens, at: offset) { made["word"] = tokens[k].text }
        if let r = engine.lookup(text: text, offset: offset, in: dicts, hint: hintLanguage) {
            made["headword"] = r.headword
            made["language"] = r.language ?? ""
            made["known"] = r.languageIsKnown
            made["first"] = r.sections.first?.dictionary.shortTitle ?? ""
        }
        out.append(made)
    }
    try JSONSerialization.data(withJSONObject: out, options: []).write(to: URL(fileURLWithPath: args[2]))
    print("\(out.count) places")
case "coverage":
    // coverage <in.json> <out.json> [context] — each dictionary on its own: does it list the word as written, and what
    // does a lookup in it alone give (typed; or in a sentence when "context" is given and items are {"text", "offset"}).
    // in: ["word", …]   out: {"dictionaries": [{id, label, languages}], "words": {word: {id: {"lists": bool, "headword": String?}}}}
    guard args.count >= 3, let data = FileManager.default.contents(atPath: args[1]),
          let words = try? JSONSerialization.jsonObject(with: data) as? [String] else { fail("usage: motctl coverage <in.json> <out.json>") }
    let lib = Library(root: libraryRoot())
    let engine = LookupEngine(library: lib)
    // MOT_ONLY=<id>,<id>… — only these dictionaries; MOT_LISTS=1 — only whether each lists the word (no lookup).
    let only = ProcessInfo.processInfo.environment["MOT_ONLY"].map { Set($0.split(separator: ",").map(String.init)) }
    let listsOnly = ProcessInfo.processInfo.environment["MOT_LISTS"] == "1"
    let all = lib.records.filter { only?.contains($0.id) ?? true }.compactMap { r in lib.dictionary(r.id).map { (r, $0) } }
    var table: [String: Any] = [:]
    for w in words {
        var row: [String: Any] = [:]
        for (r, d) in all {
            var cell: [String: Any] = ["lists": d.lists(w)]
            if !listsOnly, let found = engine.lookup(w, in: [d]) { cell["headword"] = found.headword }
            row[r.id] = cell
        }
        table[w] = row
    }
    let out: [String: Any] = ["dictionaries": all.map { ["id": $0.0.id, "label": $0.0.label, "languages": $0.0.languages, "panel": $0.0.inPanel] },
                              "words": table]
    try JSONSerialization.data(withJSONObject: out, options: []).write(to: URL(fileURLWithPath: args[2]))
    print("\(words.count) words × \(all.count) dictionaries")
case "sample":
    // sample <dictionary id> <prefixes.json> <limit> <out.json> — the headwords a dictionary has under each prefix
    // in: ["abc", …]   out: {prefix: [headword, …]}
    guard args.count == 5, let data = FileManager.default.contents(atPath: args[2]), let limit = Int(args[3]),
          let prefixes = try? JSONSerialization.jsonObject(with: data) as? [String] else { fail("usage: motctl sample <id> <prefixes.json> <limit> <out.json>") }
    let lib = Library(root: libraryRoot())
    guard let d = lib.dictionary(args[1]) else { fail("no dictionary \(args[1])") }
    var out: [String: [String]] = [:]
    for p in prefixes {
        let keys = d.keys(withPrefix: p, limit: limit)
        if !keys.isEmpty { out[p] = keys }
    }
    try JSONSerialization.data(withJSONObject: out, options: []).write(to: URL(fileURLWithPath: args[4]))
    print("\(prefixes.count) prefixes, \(out.count) with headwords, \(out.values.reduce(0) { $0 + $1.count }) headwords")
default:
    fail("unknown command \(cmd)")
}
