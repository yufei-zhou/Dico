import AppKit
import WebKit
import MotCore
import MotKit

/// Test hooks, active only when MOT_DEBUG_DIR is set: commands arrive as distributed
/// notifications ("local.dico.debug", object = command line); state is written to files
/// in that directory, so tests never need to move the pointer or activate the app.
@MainActor
final class DebugChannel {
    let dir: URL
    weak var app: AppDelegate?
    private var traces: [[String: Any]] = []
    private var simPoint = CGPoint.zero
    private var simFlags: NSEvent.ModifierFlags = []

    init(dir: URL, app: AppDelegate) {
        self.dir = dir
        self.app = app
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        DistributedNotificationCenter.default().addObserver(forName: Notification.Name("local.dico.debug"), object: nil, queue: .main) { [weak self] n in
            let command = n.object as? String ?? ""
            MainActor.assumeIsolated { self?.schedule(command) }
        }
        write("state.json", ["launched": Date().timeIntervalSince1970, "pid": getpid()])
        // A test never opens the user's browser: what would have been opened is noted instead.
        ArticleView.openExternal = { [weak self] url in self?.trace(["open": url.absoluteString]) }
        // …and makes no sound: a key refused by a shortcut field is counted.
        TriggerField.refuse = { [weak self] in self?.refusals += 1 }
        if ProcessInfo.processInfo.environment["MOT_GHOST"] == "1" {
            setGhost(true)
            // …and the real mouse and keyboard are not followed from the start.
            DispatchQueue.main.async { [weak self] in MainActor.assumeIsolated { self?.simulate(["on", "1"]) } }
        }
    }

    private var refusals = 0
    /// A shortcut the test holds itself (`shortcuts hold`): not to be had a second time.
    private var heldKey: HotKey?

    /// Mot's windows are laid out and drawn as usual but are not seen and let the mouse through:
    /// tests of what they show don't cover what the user is doing.
    private var ghost = false
    private var debugSessionEnds = 0
    private var ghostTimer: Timer?
    private func setGhost(_ on: Bool) {
        ghost = on
        ghostTimer?.invalidate()
        ghostTimer = on ? Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.applyGhost() }
        } : nil
        applyGhost()
    }
    private func applyGhost() {
        // (Not quite nothing: a window that cannot be seen at all is no longer painted, and so cannot be pictured.)
        let alpha: CGFloat = ghost ? 0.004 : 1
        for w in NSApp.windows where underDesktop[w.windowNumber] == nil && (w.alphaValue != alpha || w.ignoresMouseEvents != ghost) {
            w.alphaValue = alpha
            w.ignoresMouseEvents = ghost
        }
    }

    /// Windows pictured as the screen draws them (`realshot`): the level each was at.
    private var underDesktop: [Int: NSWindow.Level] = [:]
    /// A window as the screen really draws it — its materials, the system's own controls —, where nobody sees it: under
    /// the desktop's picture, and only there opaque. (`snapshot` has the views draw themselves, which is not always
    /// what the screen shows.) Its number is written for `screencapture -l`; off: unseen again, then back at its level.
    private func realShot(_ w: NSWindow, on: Bool) {
        if on {
            if underDesktop[w.windowNumber] == nil { underDesktop[w.windowNumber] = w.level }
            w.ignoresMouseEvents = true
            w.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 1)
            w.alphaValue = 1
            w.displayIfNeeded()
        } else if let level = underDesktop[w.windowNumber] {
            w.alphaValue = ghost ? 0.004 : 1
            w.level = level
            underDesktop[w.windowNumber] = nil
        }
        let f = w.frame
        write("realshot.json", ["number": w.windowNumber, "on": on, "level": w.level.rawValue, "alpha": w.alphaValue,
                                "frame": [f.minX, f.minY, f.width, f.height], "scale": w.backingScaleFactor, "time": Date().timeIntervalSince1970])
    }

    /// A click at a point of one of Mot's pages (points from its top-left), sent to the window as
    /// the system would: the real pointer stays where it is.
    private func click(_ web: WKWebView, x: Double, y: Double) {
        guard let window = web.window else { return }
        let inView = NSPoint(x: x, y: web.isFlipped ? y : Double(web.bounds.height) - y)
        let p = web.convert(inView, to: nil)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            if let e = NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                          windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
                                          pressure: type == .leftMouseDown ? 1 : 0) {
                // (Handed to the view itself: a window that is not in front would take the click
                // for a wish to come forward, and a test leaves the user's windows in front.)
                if type == .leftMouseDown { web.mouseDown(with: e) } else { web.mouseUp(with: e) }
            }
        }
    }

    func trace(_ t: [String: Any]) {
        var t = t
        t["time"] = Date().timeIntervalSince1970
        traces.append(t)
        if traces.count > 50 { traces.removeFirst() }
        write("trace.json", traces)
    }

    func panelState(_ p: PanelController) {
        var state = p.debugState
        state["frame"] = [p.panel.frame.minX, p.panel.frame.minY, p.panel.frame.width, p.panel.frame.height]
        state["visible"] = p.isVisible
        state["key"] = p.panel.isKeyWindow
        state["number"] = p.panel.windowNumber
        state["windowButtons"] = [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].map { p.panel.standardWindowButton($0)?.isHidden == false }
        state["titled"] = p.panel.styleMask.contains(.titled)
        state["active"] = NSApp.isActive
        state["settingsVisible"] = NSApp.windows.contains { $0 is SettingsPanel && $0.isVisible }
        if state["settingsVisible"] as? Bool == true { state["dictionaries"] = p.settings.dictionaries.debugState }
        if let s = NSApp.windows.first(where: { $0 is SettingsPanel }) {
            // (Accessibility coordinates: top-left origin, as `capture` takes them.)
            state["settingsFrame"] = [s.frame.minX, ScreenGeometry.primaryHeight - s.frame.maxY, s.frame.width, s.frame.height]
        }
        state["time"] = Date().timeIntervalSince1970
        write("panel.json", state)
    }

    /// Where every view of a window is, from the top left of what is in it, with its text and the text's baseline: what a
    /// picture of the window is measured against (scripts/e2e/centring).
    private func boxes(_ window: NSWindow) {
        guard let content = window.contentView else { return }
        content.layoutSubtreeIfNeeded()
        var out: [[String: Any]] = []
        func walk(_ v: NSView, _ depth: Int) {
            guard !v.isHidden else { return }
            let r = v.convert(v.bounds, to: content), top = content.isFlipped ? r.minY : content.bounds.height - r.maxY
            var d: [String: Any] = ["class": String(describing: type(of: v)), "x": r.minX, "y": top, "w": r.width, "h": r.height, "depth": depth]
            if let g = v as? NSSegmentedControl {
                d["text"] = (0..<g.segmentCount).map { g.name(ofSegment: $0) }.joined(separator: "|")
                d["size"] = g.font?.pointSize ?? 0
            } else if v is NSTextField || v is NSButton, let c = v as? NSControl {
                d["text"] = (v as? NSButton)?.title ?? c.stringValue
                d["size"] = c.font?.pointSize ?? 0
                d["baseline"] = top + c.firstBaselineOffsetFromTop
            }
            if let l = v as? SuggestionList { d["rows"] = l.debugRows; d["words"] = l.items.map { $0.word } }
            out.append(d)
            for c in v.subviews { walk(c, depth + 1) }
        }
        walk(content, 0)
        write("boxes.json", ["boxes": out, "width": content.bounds.width, "height": content.bounds.height, "time": Date().timeIntervalSince1970])
    }

    /// Renders a window into a PNG without screen recording: native views through cacheDisplay,
    /// web views through takeSnapshot, over a light backdrop standing in for the desktop.
    private func snapshot(_ window: NSWindow, name: String) {
        guard let content = window.contentView, window.isVisible else { return }
        let bounds = content.bounds
        guard let rep = content.bitmapImageRepForCachingDisplay(in: bounds) else { return }
        content.cacheDisplay(in: bounds, to: rep)
        var webViews: [WKWebView] = []
        func collect(_ v: NSView) { if let w = v as? WKWebView, !w.isHidden { webViews.append(w) } else { v.subviews.forEach(collect) } }
        collect(content)
        var shots: [(NSImage, NSRect)] = []
        // What lies over a page (the popup's list of words) is drawn over its picture.
        var overlays: [(NSBitmapImageRep, NSRect)] = []
        for wv in webViews {
            guard let sup = wv.superview, let i = sup.subviews.firstIndex(of: wv) else { continue }
            for v in sup.subviews[(i + 1)...] where !v.isHidden && v.frame.intersects(wv.frame) {
                if let r = v.bitmapImageRepForCachingDisplay(in: v.bounds) { v.cacheDisplay(in: v.bounds, to: r); overlays.append((r, v.convert(v.bounds, to: content))) }
            }
        }
        let finish = { [weak self] in
            let image = NSImage(size: bounds.size)
            image.lockFocus()
            if name == "settings" {
                // (Its background is a visual-effect view, which draws nothing here: the colour it shows on screen.)
                let dark = window.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                (dark ? NSColor(srgbRed: 0.118, green: 0.118, blue: 0.118, alpha: 1) : NSColor(srgbRed: 0.969, green: 0.969, blue: 0.969, alpha: 1)).setFill()
                bounds.fill()
            } else {
                NSColor(white: 0.93, alpha: 1).setFill(); bounds.fill()
                NSColor.white.withAlphaComponent(0.7).setFill()
                NSBezierPath(roundedRect: bounds, xRadius: 12, yRadius: 12).fill()
            }
            rep.draw(in: bounds)
            for (img, rect) in shots { img.draw(in: rect) }
            for (rep, rect) in overlays { rep.draw(in: rect) }
            image.unlockFocus()
            guard let tiff = image.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return }
            try? png.write(to: self?.dir.appendingPathComponent("snap-\(name).png") ?? URL(fileURLWithPath: "/dev/null"))
            self?.write("snapshot.json", ["name": name, "time": Date().timeIntervalSince1970])
        }
        guard !webViews.isEmpty else { finish(); return }
        var remaining = webViews.count
        for wv in webViews {
            let rect = wv.convert(wv.bounds, to: content)
            wv.takeSnapshot(with: nil) { img, _ in
                MainActor.assumeIsolated {
                    if let img { shots.append((img, rect)) }
                    remaining -= 1
                    if remaining == 0 { finish() }
                }
            }
        }
    }

    func popupShown(_ r: LookupResult, frame: NSRect, windowID: Int) {
        write("popup.json", ["query": r.query, "headword": r.headword, "language": r.language ?? "",
                             "sections": r.sections.map { ["title": $0.dictionary.title, "language": $0.language ?? "",
                                                           "articles": $0.articles.map(\.headword)] },
                             "frame": [frame.minX, frame.minY, frame.width, frame.height],
                             "windowID": windowID, "time": Date().timeIntervalSince1970])
    }

    /// The pointer as the app sees it rests at a point (Cocoa coordinates) and real input is
    /// ignored: a popup opened by a test stays although the real pointer is elsewhere.
    func pinPointer(at p: CGPoint) {
        guard let hover = app?.hover else { return }
        simPoint = p
        hover.ignoresRealInput = true
        hover.pointer = { [unowned self] in self.simPoint }
        hover.modifiers = { [unowned self] in self.simFlags }
    }

    /// "a; wait 40; b": commands run in order, `wait <ms>` delays the rest (timing tests).
    private func schedule(_ script: String) {
        if script.hasPrefix("js ") { run(script); return }   // JavaScript keeps its semicolons
        var delay = 0.0
        for part in script.split(separator: ";").map({ $0.trimmingCharacters(in: .whitespaces) }) where !part.isEmpty {
            if part.hasPrefix("wait "), let ms = Double(part.dropFirst(5)) { delay += ms / 1000; continue }
            if delay == 0 { run(part) } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in MainActor.assumeIsolated { self?.run(part) } }
            }
        }
    }

    private func run(_ command: String) {
        execute(command)
        // (A window the command opened is hidden before it is ever drawn.)
        if ghost { applyGhost() }
    }

    private func execute(_ command: String) {
        guard let app else { return }
        let parts = command.split(separator: " ", maxSplits: 1).map(String.init)
        switch parts.first ?? "" {
        case "ghost":     // ghost [off]
            setGhost(!(parts.count > 1 && parts[1] == "off"))
        case "click":     // click popup|panel <x> <y> — a click in the page, in points from its top-left
            let v = (parts.count > 1 ? parts[1] : "").split(separator: " ").map(String.init)
            guard v.count == 3, let x = Double(v[1]), let y = Double(v[2]),
                  let web = v[0] == "panel" ? app.panel?.article.webView : app.popup.article.webView else { return }
            click(web, x: x, y: y)
        case "capture":   // capture <x> <y> — Accessibility coordinates (top-left origin)
            let xy = (parts.count > 1 ? parts[1] : "").split(separator: " ").compactMap { Double($0) }
            guard xy.count == 2 else { return }
            let cocoa = CGPoint(x: xy[0], y: ScreenGeometry.primaryHeight - xy[1])
            app.hover.requestCapture(at: cocoa, force: true)
        case "press":     // press <x> <y> — the trigger key pressed with the pointer there (Accessibility coordinates): a selection under it counts
            let xy = (parts.count > 1 ? parts[1] : "").split(separator: " ").compactMap { Double($0) }
            guard xy.count == 2 else { return }
            let cocoa = CGPoint(x: xy[0], y: ScreenGeometry.primaryHeight - xy[1])
            pinPointer(at: cocoa)
            app.hover.requestCapture(at: cocoa, force: true, fresh: true)
        case "capturepid":   // capturepid <pid> <x> <y> — hit-test inside one app (its window may be covered)
            let v = (parts.count > 1 ? parts[1] : "").split(separator: " ").compactMap { Double($0) }
            guard v.count == 3 else { return }
            app.hover.requestCapture(at: CGPoint(x: v[1], y: ScreenGeometry.primaryHeight - v[2]), force: true, pid: pid_t(v[0]))
        case "lookup":    // lookup <word> — popup at the centre of the main screen
            guard parts.count > 1, let r = app.engine.lookup(parts[1], in: app.library.popupDictionaries) else {
                write("popup.json", ["query": parts.count > 1 ? parts[1] : "", "result": "not found"]); return
            }
            let f = NSScreen.main?.visibleFrame ?? .zero
            app.popup.show(r, anchor: CGRect(x: f.midX - 200, y: f.midY + 150, width: 60, height: 16))
        case "lookuplow": // lookuplow <word> — as `lookup`, for a word near the foot of the main screen (the popup opens above it)
            guard parts.count > 1, let r = app.engine.lookup(parts[1], in: app.library.popupDictionaries) else {
                write("popup.json", ["query": parts.count > 1 ? parts[1] : "", "result": "not found"]); return
            }
            let f = NSScreen.main?.visibleFrame ?? .zero
            app.popup.show(r, anchor: CGRect(x: f.midX - 200, y: f.minY + 60, width: 60, height: 16))
        case "lookupthen": // lookupthen key|click|hotkey <word> — as `lookup`, and a key, a click or the window's shortcut before its page is laid out
            let a = parts.count > 1 ? parts[1].split(separator: " ", maxSplits: 1).map(String.init) : []
            guard a.count == 2, let r = app.engine.lookup(a[1], in: app.library.popupDictionaries) else { return }
            let f = NSScreen.main?.visibleFrame ?? .zero
            app.popup.show(r, anchor: CGRect(x: f.midX - 200, y: f.midY + 150, width: 60, height: 16))
            let pending = app.popup.isPending
            if a[0] == "key" { app.hover.keyDown() } else if a[0] == "hotkey" { app.panel?.hotKeyPressed() } else { app.hover.mouseDown() }
            write("lookupthen.json", ["pending": pending, "after": app.popup.isPending, "time": Date().timeIntervalSince1970])
        case "zhstate":   // zhstate → zh.json: which dictionaries have their index of Chinese (terms; -1: not made yet), and
                          // which of the window's are dictionaries of Chinese words, asked for their own entries ("own")
            let lib = app.library!
            write("zh.json", ["time": Date().timeIntervalSince1970,
                              "own": lib.panelDictionaries.filter { d in d.kind == .system && d.languages.contains { $0.hasPrefix("zh") } }.map(\.title),
                              "ready": lib.records.filter { $0.kind == .mdict && ($0.inPanel || $0.inPopup) }.map { r -> [String: Any] in
                                  ["title": r.label, "terms": (lib.dictionary(r.id) as? MDictDictionary)?.chineseTerms ?? -1] }])
        case "paneltype": // paneltype [text] — typed into the dictionary window's search field (nothing: emptied; "…": as quoted, spaces too)
            var text = parts.count > 1 ? parts[1] : ""
            if text.count >= 2, text.hasPrefix("\""), text.hasSuffix("\"") { text = String(text.dropFirst().dropLast()) }
            app.panel?.debugType(text)
        case "panelreturn": // panelreturn — Return in the search field
            app.panel?.debugReturn()
        case "panelmove": // panelmove <n> — the selection in the list moved as ↓ (or ↑: negative) moves it
            app.panel?.debugMove(parts.count > 1 ? Int(parts[1]) ?? 0 : 0)
        case "panelsize": // panelsize <width> <height> — the dictionary window made this size (its top-left corner stays)
            let a = (parts.count > 1 ? parts[1] : "").split(separator: " ").compactMap { Double($0) }
            if a.count == 2 { app.panel?.debugResize(width: a[0], height: a[1]) }
        case "paneldrag": // paneldrag <x> <x> — the line between the window's panes dragged between two points (window points from the left)
            let a = (parts.count > 1 ? parts[1] : "").split(separator: " ").compactMap { Double($0) }
            if a.count == 2 { app.panel?.debugDrag(from: a[0], to: a[1]) }
        case "panelorder": // panelorder — the order of the window's saved words (By Date, A–Z) clicked
            app.panel?.debugClickOrder()
        case "panellistscroll": // panellistscroll <y> — the window's list scrolled to a point from its top
            app.panel?.debugScrollList(to: CGFloat(Double(parts.count > 1 ? parts[1] : "0") ?? 0))
        case "panelweb": // panelweb — what ⌘E in the window would open (nothing is opened)
            write("panelweb.json", ["url": app.panel?.shownWebLink()?.url.absoluteString ?? "", "time": Date().timeIntervalSince1970])
        case "listclick": // listclick — the word selected in the window's list, clicked (again)
            app.panel?.debugClickSelectedRow()
        case "hovertext", "hovermoved", "hoverread":
            // hovertext <utf16 offset> <text> — popup for the word at an offset of a sentence (the key pressed on it);
            // hovermoved: the pointer moved onto it with the key held; hoverread: the text read off a picture of the screen
            let rest = parts.count > 1 ? parts[1] : ""
            guard let sp = rest.firstIndex(of: " "), let off = Int(rest[..<sp]) else { return }
            let text = String(rest[rest.index(after: sp)...])
            let f = NSScreen.main?.visibleFrame ?? .zero
            let anchor = CGRect(x: f.midX - 200, y: f.midY + 150, width: 60, height: 16)
            pinPointer(at: CGPoint(x: anchor.midX, y: anchor.midY))
            app.hover.debugCapture(text: text, offset: off, anchorAX: CGRect(x: anchor.minX, y: ScreenGeometry.primaryHeight - anchor.maxY, width: 60, height: 16),
                                   moved: parts[0] == "hovermoved", read: parts[0] == "hoverread")
        case "hoverlines":
            // hoverlines <left,right,around,column|none> <seconds> [<utf16 offset> <text>] | off — the line of the text
            // that `hoverread` "reads off the screen" from now on: the sides it was cut at; and what the lines around
            // its word give when they are read again, <seconds> later (no text: nothing — they are never read).
            let a = (parts.count > 1 ? parts[1] : "").split(separator: " ", maxSplits: 3).map(String.init)
            guard a.count >= 2, a[0] != "off", let after = Double(a[1]) else { app.hover.debugLines = nil; return }
            let sides = Set(a[0].split(separator: ",").map(String.init))
            let line = CapturedText.Line(minX: 0, maxX: 600, height: 15, cutLeft: sides.contains("left"), cutRight: sides.contains("right"),
                                         column: sides.contains("column"), cutAround: sides.contains("around"))
            var wider: CapturedText?
            if a.count == 4, let offset = Int(a[2]) {
                // (Read again from side to side: nothing cut.)
                var w = CapturedText(text: a[3], offset: offset, wordRect: nil, source: .ocr, bundleID: "test")
                w.line = CapturedText.Line(minX: 0, maxX: 1400, height: 15, cutLeft: false, cutRight: false, column: true)
                wider = w
            }
            app.hover.debugLines = (line, after, wider)
        case "selecttext": // selecttext <text> — the trigger pressed on a selection
            let f = NSScreen.main?.visibleFrame ?? .zero
            pinPointer(at: CGPoint(x: f.midX - 100, y: f.midY + 158))
            app.hover.debugSelection(parts.count > 1 ? parts[1] : "",
                                     boundsAX: CGRect(x: f.midX - 200, y: ScreenGeometry.primaryHeight - f.midY - 166, width: 200, height: 16))
        case "ownword":   // ownword popup|panel <x> <y> — the trigger pressed at a point of Mot's own view (points from its top-left)
            let a = (parts.count > 1 ? parts[1] : "").split(separator: " ").map(String.init)
            guard a.count == 3, let x = Double(a[1]), let y = Double(a[2]),
                  let view = a[0] == "panel" ? app.panel?.article : app.popup.article, let frame = view.screenFrame else { return }
            let point = CGPoint(x: frame.minX + x, y: frame.maxY - y)
            pinPointer(at: point)
            app.hover.requestCapture(at: point, force: true, fresh: true, own: view)
        case "pageclick": // pageclick popup|panel <x> <y> — a click at a point of the page (CSS pixels from its top-left), handed to its window as the system would
            let a = (parts.count > 1 ? parts[1] : "").split(separator: " ").map(String.init)
            guard a.count == 3, let x = Double(a[1]), let y = Double(a[2]),
                  let view = a[0] == "panel" ? app.panel?.article : app.popup.article, let window = view.webView.window else { return }
            let web = view.webView, s = view.textScale
            let p = web.convert(NSPoint(x: x * s, y: web.isFlipped ? y * s : web.bounds.height - y * s), to: nil)
            let key = window.isKeyWindow
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                guard let e = NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                 windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
                                                 pressure: type == .leftMouseDown ? 1 : 0) else { continue }
                window.sendEvent(e)
            }
            write("pageclick.json", ["wasKey": key, "time": Date().timeIntervalSince1970])
        case "scale":     // scale popup|window <step>
            let a = (parts.count > 1 ? parts[1] : "").split(separator: " ").map(String.init)
            guard a.count == 2, let step = Int(a[1]) else { return }
            NotificationCenter.default.post(name: ArticleView.textScaleRequest, object: nil, userInfo: ["mode": a[0], "step": step])
        case "close":
            app.popup.close()
        case "escape":    // escape — Esc as the system hands it over while the popup is up without the keyboard; escape take|leave — whether the key is really taken; escape free → escape.json
            if parts.count > 1, parts[1] == "free" {
                write("escape.json", ["free": HotKey.escapeIsFree, "holds": app.popup.holdsEscape, "stalls": HotKey.stalls, "time": Date().timeIntervalSince1970])
            } else if parts.count > 1 { app.popup.takesEscape = parts[1] == "take" } else { app.popup.escapePressed() }
        case "hang":      // hang <seconds> — the main thread answers nothing for that long → hang.json: what it finds when it is back, before anything else runs
            Thread.sleep(forTimeInterval: parts.count > 1 ? Double(parts[1]) ?? 0 : 0)
            write("hang.json", ["free": HotKey.escapeIsFree, "holds": app.popup.holdsEscape, "stalls": HotKey.stalls, "time": Date().timeIntervalSince1970])
        case "audiostall": // audiostall <seconds> [plays] | off — the system's player answers that late, with no (or that it plays): a sound device that does not start
            let a = parts.count > 1 ? parts[1].split(separator: " ").map(String.init) : []
            let seconds = a.first.flatMap { Double($0) } ?? 0, plays = a.contains("plays")
            if seconds <= 0 {
                AudioPlayer.start = AudioPlayer.systemStart
            } else {
                let late: @Sendable (Data, String?) -> AudioPlayer.Start = { _, _ in
                    Thread.sleep(forTimeInterval: seconds)
                    return plays ? AudioPlayer.Start.playing(AudioPlayer.Sound(duration: 0.5) {}) : AudioPlayer.Start.refused
                }
                AudioPlayer.start = late
            }
        case "wedge":     // wedge [off] — as if a recognition were staying out (the app then starts afresh once none of its windows is open)
            OCRCapture.pretendWedged(parts.count < 2 || parts[1] != "off")
        case "stall":     // stall <seconds> — as if a capture had been out for that long without coming back
            app.hover.debugStall(for: parts.count > 1 ? Double(parts[1]) ?? 0 : 0)
        case "trigger":   // trigger option|hold:ctrl+opt|double:opt|key:ctrl+opt+d|off [french's] — one key (it then says no
                          // language), or English's and French's: "trigger option control"
            if parts.count > 1 {
                let specs = parts[1].split(separator: " ").map(String.init)
                CaptureTrigger.store(CaptureTrigger(spec: specs[0]), for: "en")
                CaptureTrigger.store(specs.count > 1 ? CaptureTrigger(spec: specs[1], otherwise: CaptureTrigger(.off)) : CaptureTrigger(.off), for: "fr")
                NotificationCenter.default.post(name: .motHotKeyChanged, object: nil)
            }
        case "hoverkey":  // hoverkey en|fr|auto — the key that `hovertext` and `selecttext` are taken to have been pressed with
            app.hover.debugLanguage = parts.count > 1 && CaptureTrigger.languages.contains(parts[1]) ? parts[1] : nil
        case "rectrig":   // rectrig begin | flags [ctrl opt shift cmd] | key <keycode> [mods] | leave | state → rectrig.json
            var state = app.panel?.settings.debugTrigger(parts.count > 1 ? parts[1].split(separator: " ").map(String.init) : []) ?? [:]
            state["refused"] = refusals
            state["suspended"] = app.hover.suspended
            state["command"] = command
            state["time"] = Date().timeIntervalSince1970
            write("rectrig.json", state)
        case "importwords":  // importwords <path>[|<path>…] — files into the wordbook, without the dialog → words.json
            let r = app.panel?.importWords((parts.count > 1 ? String(parts[1]) : "").split(separator: "|").map { URL(fileURLWithPath: String($0)) }, quiet: true)
            write("words.json", ["found": r?.found ?? -1, "added": r?.added ?? -1, "skipped": r?.skipped ?? -1,
                                 "asked": app.panel?.debugImportAsked ?? [], "keptOnce": app.panel?.debugKeptOnce ?? [],
                                 "unknown": app.panel?.debugUnknown ?? [],
                                 "unread": app.panel?.debugUnread ?? [],
                                 "wordless": app.panel?.debugWordless ?? 0,
                                 "time": Date().timeIntervalSince1970])
        case "importlayout": // importlayout lines|columns[,lines|columns…]|ask — how the next imports read a text file that
                             // could be either (each file asked about takes the next answer; the last stays)
            app.panel?.debugImportLayout = parts.count > 1 && parts[1] != "ask" ? String(parts[1]) : nil
        case "exportwords":  // exportwords <path>
            write("words.json", ["exported": app.panel?.exportWords(to: URL(fileURLWithPath: parts.count > 1 ? String(parts[1]) : "")) ?? false,
                                 "time": Date().timeIntervalSince1970])
        case "dictlist":     // dictlist use <id> panel|popup on|off | rename <id> <label…> | move <id> <index> | hover <row> on|off | labelwidth <w> | state
            let a = parts.count > 1 ? parts[1].split(separator: " ", maxSplits: 3).map(String.init) : []
            guard let list = app.panel?.settings.dictionaries, a.count >= 2 else { break }
            switch a[0] {
            case "use" where a.count >= 4: list.setUsed(a[1], popup: a[2] == "popup", on: a[3] == "on")
            case "rename": list.rename(a[1], to: a.dropFirst(2).joined(separator: " "))
            case "move" where a.count >= 3: list.move(a[1], to: Int(a[2]) ?? 0)
            case "hover" where a.count >= 3: list.debugHover(row: Int(a[1]) ?? -1, a[2] == "on")   // dictlist hover <row> on|off
            case "labelwidth": list.debugLabelWidth(CGFloat(Double(a[1]) ?? 120))                  // dictlist labelwidth <points>
            case "edit": list.debugEdit(row: Int(a[1]) ?? -1)                                        // dictlist edit <row>: its label being typed
            case "select": list.debugSelect(row: Int(a[1]) ?? -1)                                    // dictlist select <row>
            default: break
            }
            // Then → dictnames.json: each name's line and the columns' widths.
            write("dictnames.json", ["names": list.debugNames, "columns": list.debugColumns, "editing": list.debugEditingRow, "listed": list.debugRows, "scroll": list.debugScroll, "import": list.debugImport,
                                     "labels": list.debugState.map { $0["label"] ?? "" }, "time": Date().timeIntervalSince1970])
        case "menus":        // menus → menus.json: the app's form, its menus and their keys
            let menus = (NSApp.mainMenu?.items ?? []).map { top -> [String: Any] in
                ["title": top.title, "items": (top.submenu?.items ?? []).filter { !$0.isSeparatorItem }.map {
                    $0.title + ($0.keyEquivalent.isEmpty ? "" : " ⌘" + ($0.keyEquivalentModifierMask.contains(.option) ? "⌥" : "")
                        + ($0.keyEquivalentModifierMask.contains(.shift) ? "⇧" : "") + ($0.keyEquivalent == "\r" ? "↩" : $0.keyEquivalent))
                }]
            }
            app.prepareStatusMenu()
            write("menus.json", ["policy": NSApp.activationPolicy().rawValue, "built": app.menusBuilt, "menus": menus,
                                 "status": app.statusMenu?.items.filter { !$0.isHidden }.map { $0.isSeparatorItem ? "—" : $0.title } ?? [],
                                 "active": NSApp.isActive, "time": Date().timeIntervalSince1970])
        case "menu":         // menu <title> — the item of that title in the app's menus, chosen (as a click would)
            let title = parts.count > 1 ? String(parts[1]) : ""
            func find(_ m: NSMenu?) -> NSMenuItem? {
                for i in m?.items ?? [] { if i.title == title { return i }; if let f = find(i.submenu) { return f } }
                return nil
            }
            if let i = find(NSApp.mainMenu) ?? find(app.statusMenu), let action = i.action {
                NSApp.sendAction(action, to: i.target, from: i)
            }
        case "wordcmd":      // wordcmd <command> — a command of the dictionary window, as its menu sends it (1, 2, delete, d…)
            app.panel?.command(parts.count > 1 ? String(parts[1]) : "")
        case "panel":     // panel [query]
            app.panel?.show(query: parts.count > 1 ? parts[1] : nil, takeFocus: false)
        case "js":        // js popup|panel <script> → js.json
            let rest = parts.count > 1 ? parts[1] : ""
            let target = rest.hasPrefix("panel ") ? app.panel?.article.webView : app.popup.article.webView
            let script = String(rest.drop(while: { $0 != " " }).dropFirst())
            target?.evaluateJavaScript(script) { [weak self] value, error in
                MainActor.assumeIsolated {
                    self?.write("js.json", ["script": script, "value": value.map { "\($0)" } ?? "", "error": error.map { "\($0)" } ?? ""])
                }
            }
        case "wheel":     // wheel popup|panel <dy,phase,momentum,ms>/… — a trackpad gesture for the page (phase: 1 began, 2 changed, 4 ended; momentum: 1 begin, 2 continue, 3 end; ms: wait before it)
            let rest = parts.count > 1 ? parts[1] : ""
            guard let view = rest.hasPrefix("panel ") ? app.panel?.article.webView : app.popup.article.webView, let win = view.window else { return }
            let steps = rest.drop(while: { $0 != " " }).dropFirst().split(separator: "/").map { $0.split(separator: ",").compactMap { Double($0) } }.filter { $0.count == 4 }
            let mid = view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil)
            var at = 0.0
            for step in steps {
                at += step[3] / 1000
                DispatchQueue.main.asyncAfter(deadline: .now() + at) {
                    guard win.isVisible, let e = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: Int32(step[0].rounded()), wheel2: 0, wheel3: 0) else { return }
                    e.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
                    e.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: Int64(step[0].rounded()))
                    e.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: step[0])
                    e.setIntegerValueField(.scrollWheelEventScrollPhase, value: Int64(step[1]))
                    e.setIntegerValueField(.scrollWheelEventMomentumPhase, value: Int64(step[2]))
                    e.timestamp = UInt64(ProcessInfo.processInfo.systemUptime * 1_000_000_000)
                    // An event with no window gives its place in screen points: put it where the page's middle is in its window.
                    e.location = CGPoint(x: mid.x, y: ScreenGeometry.primaryHeight - mid.y)
                    if let n = NSEvent(cgEvent: e) { view.scrollWheel(with: n) }
                }
            }
        case "sim":       // simulated input: sim on <pid> | off | move x y | flags option… | key | click x y | scroll
            simulate(parts.count > 1 ? parts[1].split(separator: " ").map(String.init) : [])
        case "slow":      // slow <suffix> <ms> | slow off — a dictionary's files whose path ends so are answered late
            let a = (parts.count > 1 ? parts[1] : "").split(separator: " ").map(String.init)
            DictionarySchemeHandler.debugSlow = a.count == 2 ? (a[0].lowercased(), (Double(a[1]) ?? 0) / 1000) : nil
        case "stretchlog": // stretchlog popup|panel → stretch.json: every change of how far the page is drawn past its edge since the last call
            guard let view = (parts.count > 1 && parts[1] == "panel") ? app.panel?.article.webView : app.popup.article.webView else { return }
            write("stretch.json", ["log": view.takeStretchLog(), "stretch": Double(view.stretch), "now": CACurrentMediaTime(), "time": Date().timeIntervalSince1970])
        case "popupstate":
            let f = app.popup.panel.frame
            write("popupstate.json", ["visible": app.popup.isVisible, "key": app.popup.panel.isKeyWindow, "scale": app.popup.article.scaleStep,
                                      "frame": [f.minX, f.minY, f.width, f.height],
                                      "axFrame": [f.minX, ScreenGeometry.primaryHeight - f.maxY, f.width, f.height],
                                      "headword": app.popup.result?.headword ?? "", "search": app.popup.searchField.stringValue,
                                      "editing": app.popup.searchField.currentEditor() != nil, "endEditings": app.popup.debugEndEditings,
                                      "raise": app.popup.searchField.raise, "middle": app.popup.searchField.middle,
                                      "responder": app.popup.panel.firstResponder.map { String(describing: type(of: $0)) } ?? "",
                                      "forms": app.popup.result?.otherForms ?? [], "query": app.popup.result?.query ?? "",
                                      "language": app.popup.result?.language ?? "", "litLanguage": app.popup.article.litLanguage ?? "",
                                      "quick": app.popup.isQuick, "quickEmpty": app.popup.isQuickEmpty, "pageHidden": app.popup.article.webView.isHidden,
                                      "commands": app.popup.showingCommands, "icon": app.popup.debugIcon,
                                      "pageFrame": { () -> [CGFloat] in let r = app.popup.article.webView.frame; return [r.minX, r.minY, r.width, r.height] }(),
                                      "pills": !app.popup.aiButton.isHidden && !app.popup.webButton.isHidden,
                                      "fieldFrame": { () -> [CGFloat] in let c = app.popup.searchField.superview ?? app.popup.searchField
                                                      let r = c.convert(c.bounds, to: nil); return [r.minX, r.minY, r.width, r.height] }(),
                                      "fading": app.popup.isFading, "web": app.popup.webButton.title, "aiTip": app.popup.aiButton.toolTip ?? "",
                                      "ahead": app.popup.typedAhead ?? "", "webURL": app.popup.webLink()?.url.absoluteString ?? "",
                                      "pillsHovered": [app.popup.aiButton.debugHovering, app.popup.webButton.debugHovering],
                                      "aiDimmed": app.popup.aiButton.dimmed, "wantsEscape": app.popup.wantsEscape,
                                      "holdsEscape": app.popup.holdsEscape, "time": Date().timeIntervalSince1970])
        case "quick":        // quick [x y w h] — the quick lookup opened (or closed), under the icon or the place given (Cocoa coordinates)
            let n = (parts.count > 1 ? parts[1] : "").split(separator: " ").compactMap { Double($0) }
            app.toggleQuick(at: n.count == 4 ? CGRect(x: n[0], y: n[1], width: n[2], height: n[3]) : nil)
        case "iconsession":  // iconsession begin [right]|end — the icon's session, as macOS 27 hands it over → status.json's "session"
            if parts.count > 1, parts[1].hasPrefix("begin") {
                debugSessionEnds = 0
                app.iconSessionBegan(buttons: parts[1].hasSuffix("right") ? 2 : 1, control: false) { [weak self] in self?.debugSessionEnds += 1 }
            } else { app.iconSessionEnded() }
        case "nomenu":       // nomenu — the icon's menu is not opened from here on
            app.debugNoMenu = true
        case "quickkey":     // quickkey — the quick lookup's shortcut, as the system hands it over
            app.panel?.onQuickHotKey?()
        case "slowcapture":  // slowcapture <ms> — every reading of the screen comes back that much later
            app.hover.debugCaptureDelay = (Double(parts.count > 1 ? parts[1] : "") ?? 0) / 1000
        case "popupsearch":  // popupsearch <text> — typed into the popup's search field, then ↩
            app.popup.searchField.stringValue = parts.count > 1 ? String(parts[1]) : ""
            app.popup.searchEntered()
        case "popuptype":    // popuptype <text> — typed into the popup's search field (without ↩): the list of words follows
            app.popup.debugType(parts.count > 1 ? String(parts[1]) : "")
            writeSuggestions()
        case "popupinsert":  // popupinsert <text> — typed through the popup's search field's own editor, a letter at a time
            app.popup.debugInsert(parts.count > 1 ? String(parts[1]) : "")
            writeSuggestions()
        case "panelinsert":  // panelinsert <text> — the same in the dictionary window's search field
            app.panel?.debugInsert(parts.count > 1 ? String(parts[1]) : "")
        case "popupfieldkey": // popupfieldkey down|up|enter|esc|focus|refocus — a key in the popup's search field (focus: the
                              // field given the keyboard as the quick box does when it opens; refocus: as it once did)
            app.popup.debugKey(parts.count > 1 ? String(parts[1]) : "")
            writeSuggestions()
        case "popuphover":   // popuphover <i> — the pointer over the i-th row of the popup's list (no number: over none)
            app.popup.suggestions.debugHover(parts.count > 1 ? Int(parts[1]) : nil)
            writeSuggestions()
        case "popuprow":     // popuprow <i> — a click on the i-th row of the popup's list (a word, or one of the quick lookup's own rows)
            let l = app.popup.suggestions
            guard let i = parts.count > 1 ? Int(parts[1]) : nil, let w = l.window, !l.isHidden else { return }
            let at = l.convert(l.debugMiddle(ofRow: i), to: nil)
            if let e = NSEvent.mouseEvent(with: .leftMouseDown, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                          windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { l.mouseDown(with: e) }
            writeSuggestions()
        case "starchoice":   // starchoice en|fr|all|none — the answer the next "which saved word goes" menu gets, in place of the menu
            app.panel?.debugStarChoice = parts.count > 1 ? String(parts[1]) : nil
        case "popupask":     // popupask — the popup's ✦ Ask AI pressed (⌘↩ there)
            app.popup.onAsk?()
        case "popuppill":    // popuppill ai|web on|off — as if the pointer were on one of the popup's buttons
            let a = (parts.count > 1 ? parts[1] : "").split(separator: " ")
            (a.first == "web" ? app.popup.webButton : app.popup.aiButton).debugHover(a.count > 1 && a[1] == "on")
        case "popupweb":     // popupweb — the popup's website button
            app.popup.openWeb()
        case "panelstate":
            if let p = app.panel { panelState(p) }
        case "suggestions":  // suggestions — the popup's list of words → suggestions.json
            writeSuggestions()
        case "settings":
            app.panel?.settings.show(takeFocus: false)
        case "record":    // record <keycode> [ctrl opt shift cmd] → shortcut recorder
            let a = parts.count > 1 ? parts[1].split(separator: " ").map(String.init) : []
            guard let code = a.first.flatMap({ UInt16($0) }) else { return }
            var m: NSEvent.ModifierFlags = []
            if a.contains("ctrl") { m.insert(.control) }
            if a.contains("opt") { m.insert(.option) }
            if a.contains("shift") { m.insert(.shift) }
            if a.contains("cmd") { m.insert(.command) }
            let shown = app.panel?.settings.debugRecord(keyCode: code, modifiers: m) ?? ""
            write("record.json", ["shown": shown, "stored": UserDefaults.standard.string(forKey: "panelHotKey") ?? "",
                                  "time": Date().timeIntervalSince1970])
        case "shortcuts":    // shortcuts [clear <0-3> | press <2|3> <keycode> [mods] | hold <spec> | free <spec>] → shortcuts.json
            // (clear: the × of that field. press: keys recorded in the window's field (2) or the quick lookup's (3).
            // hold: the test itself has that shortcut from the system from now on, as another app would. free: asked only.)
            let a = parts.count > 1 ? parts[1].split(separator: " ").map(String.init) : []
            var state: [String: Any] = [:]
            var cleared: Int?
            switch a.first {
            case "clear": cleared = a.count > 1 ? Int(a[1]) : nil
            case "press":
                if a.count > 2, let which = Int(a[1]), let code = UInt16(a[2]) {
                    var m: NSEvent.ModifierFlags = []
                    if a.contains("ctrl") { m.insert(.control) }
                    if a.contains("opt") { m.insert(.option) }
                    if a.contains("shift") { m.insert(.shift) }
                    if a.contains("cmd") { m.insert(.command) }
                    state["shown"] = app.panel?.settings.debugRecord(keyCode: code, modifiers: m, quick: which == 3, rest: true) ?? ""
                }
            case "hold": if a.count > 1 { heldKey?.unregister(); heldKey = HotKey(a[1]) {}; state["held"] = heldKey != nil }
            case "free": if a.count > 1 { state["free"] = HotKey.isFree(a[1]) }
            default: break
            }
            state["fields"] = app.panel?.settings.debugShortcuts(clear: cleared) ?? []
            state["refused"] = refusals
            state["window"] = UserDefaults.standard.string(forKey: "panelHotKey") ?? ""
            state["quick"] = UserDefaults.standard.string(forKey: PanelController.quickHotKeyPref) ?? ""
            state["triggers"] = CaptureTrigger.all.map(\.spec)
            state["time"] = Date().timeIntervalSince1970
            write("shortcuts.json", state)
        case "status":       // status [click] — the menu bar's icon (MOT_STATUS), clicked first if asked → status.json
            if parts.count > 1, parts[1] == "click" { app.statusItem?.button?.performClick(nil) }
            let w = app.statusItem?.button?.window
            write("status.json", ["item": app.statusItem != nil, "frame": w.map { [$0.frame.minX, $0.frame.minY, $0.frame.width, $0.frame.height] } ?? [],
                                  "visible": w?.isVisible ?? false, "menu": app.statusItem?.menu != nil,
                                  "front": NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "",
                                  "menuBar": NSWorkspace.shared.menuBarOwningApplication?.bundleIdentifier ?? "",
                                  "active": NSApp.isActive, "runningActive": NSRunningApplication.current.isActive,
                                  "popupKey": app.popup.panel.isKeyWindow, "lit": app.iconLit, "session": app.debugIconSession, "givenBack": debugSessionEnds,
                                  "highlighted": app.statusItem?.button?.isHighlighted ?? false, "time": Date().timeIntervalSince1970])
        case "panelkey", "settingskey", "popupkey":  // panelkey <keycode> <char> [cmd opt shift caps repeat …] — a key pressed in that window
            // …as macOS hands it over: through the app's event queue (the window is not focused for it).
            let a = parts.count > 1 ? parts[1].split(separator: " ").map(String.init) : []
            let w: NSWindow? = parts[0] == "panelkey" ? app.panel?.panel
                : parts[0] == "popupkey" ? app.popup.panel : NSApp.windows.first { $0 is SettingsPanel }
            guard a.count >= 2, let code = UInt16(a[0]), let w else { return }
            var m: NSEvent.ModifierFlags = []
            if a.contains("cmd") { m.insert(.command) }
            if a.contains("opt") { m.insert(.option) }
            if a.contains("shift") { m.insert(.shift) }
            if a.contains("caps") { m.insert(.capsLock) }
            guard let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: m, timestamp: ProcessInfo.processInfo.systemUptime,
                                           windowNumber: w.windowNumber, context: nil, characters: a[1],
                                           charactersIgnoringModifiers: a[1], isARepeat: a.contains("repeat"), keyCode: code) else { return }
            NSApp.postEvent(e, atStart: false)
        case "panelselect": // panelselect <location> <length> — a selection in the search field
            let n = (parts.count > 1 ? parts[1] : "").split(separator: " ").compactMap { Int($0) }
            if n.count == 2 { app.panel?.debugSelect(NSRange(location: n[0], length: n[1])) }
        case "hidesettings":
            app.panel?.settings.hide()
        case "settingskeytext":  // settingskeytext <n> — n characters put into the settings' key field as a paste would (0: none) → settingskey.json
            let a = (parts.count > 1 ? parts[1] : "0").split(separator: " ")
            let n = a.first.flatMap { Int($0) } ?? 0
            if let s = app.panel?.settings { write("settingskey.json", s.debugKeyText(n, typed: a.contains("typed"), entered: a.contains("return"), claude: a.contains("claude"))) }
        case "settingsoutside":  // a click in another app, let go at once (test instances watch no real clicks)
            app.panel?.settings.pressedOutside()
        case "panelgear":  // the gear at the foot of the dictionary window's list, clicked
            app.panel?.debugClickSettings()
        case "permissions":  // what the system allows this app → permissions.json
            write("permissions.json", ["accessibility": AccessibilityCapture.isTrusted, "screenCapture": OCRCapture.hasPermission,
                                       "inputMonitoring": CGPreflightListenEventAccess(), "pid": getpid(),
                                       "time": Date().timeIntervalSince1970])
        case "appearance": // appearance dark|light|system — this instance's own (the system's is left alone)
            let a = parts.count > 1 ? parts[1] : "system"
            NSApp.appearance = a == "dark" ? NSAppearance(named: .darkAqua) : a == "light" ? NSAppearance(named: .aqua) : nil
        case "import":    // import <path to .mdx or folder>
            if parts.count > 1 { app.panel?.importDictionaries([URL(fileURLWithPath: parts[1])]) }
        case "snapshot":  // snapshot popup|panel|settings → snap-<name>.png (no screen capture)
            let name = parts.count > 1 ? parts[1] : "popup"
            let w: NSWindow? = name == "panel" ? app.panel?.panel : name == "settings" ? app.panel?.settings.window : app.popup.panel
            if let w { snapshot(w, name: name) }
        case "realshot":  // realshot popup|panel|settings [off] → realshot.json (the window's number, for `screencapture -l`)
            let a = (parts.count > 1 ? parts[1] : "popup").split(separator: " ").map(String.init)
            let w: NSWindow? = a.first == "panel" ? app.panel?.panel : a.first == "settings" ? app.panel?.settings.window : app.popup.panel
            if let w { realShot(w, on: a.last != "off") }
        case "boxes":     // boxes popup|panel|settings → boxes.json (where every view of that window is, and what it says)
            let name = parts.count > 1 ? parts[1] : "popup"
            let w: NSWindow? = name == "panel" ? app.panel?.panel : name == "settings" ? app.panel?.settings.window : app.popup.panel
            if let w { boxes(w) }
        case "scanwindow": scanWindow(parts.count > 1 ? parts[1] : "")
        case "shotwindow": shotWindow(parts.count > 1 ? parts[1] : "")
        case "selectword": selectWord(parts.count > 1 ? parts[1] : "")
        case "presswindow": pressWindow(parts.count > 1 ? parts[1] : "")
        case "screenfirst": screenFirst(parts.count > 1 ? parts[1] : "")
        case "closewindow": closeWindow(parts.count > 1 ? parts[1] : "")
        case "terminate": terminateApp(parts.count > 1 ? parts[1] : "")
        case "activate": activateApp(parts.count > 1 ? parts[1] : "")
        case "hidepanel":
            app.panel?.hide()
        case "hotpanel":  // hotpanel [old] — the dictionary window's shortcut, as if pressed: this one takes the keys
            app.panel?.debugHotKey(old: parts.count > 1 && parts[1] == "old")
        case "model":
            // What the helper made of the record of the recognizer's models (`RecognizerModel`).
            let helper = RecognitionHelper.shared, status = helper?.modelStatus
            let detail: String = status?.detail ?? "", repairs: Int = status?.repairs ?? 0, checked: Bool = status?.checked ?? false
            let ready: Bool = helper?.isReady ?? false, removable: Bool = helper?.model?.removable ?? false
            write("model.json", ["verdict": (status?.verdict?.rawValue as Any?) ?? NSNull(), "detail": detail, "repairs": repairs,
                                 "checked": checked, "ready": ready,
                                 "folder": (helper?.model?.folder.path as Any?) ?? NSNull(), "removable": removable,
                                 "time": Date().timeIntervalSince1970])
        case "quit":
            NSApp.terminate(nil)
        default:
            break
        }
        write("state.json", ["command": command, "pid": getpid(), "popupVisible": app.popup.isVisible,
                             "panelVisible": app.panel?.isVisible ?? false, "trigger": CaptureTrigger.current.spec,
                             "triggers": CaptureTrigger.all.map(\.spec), "key": app.hover.keyLanguage ?? "",
                             "time": Date().timeIntervalSince1970])
    }

    /// Drives HoverController with simulated pointer and modifiers (Accessibility coordinates);
    /// the real mouse and keyboard are ignored meanwhile and text is read from `pid` only.
    private func simulate(_ args: [String]) {
        guard let hover = app?.hover, let cmd = args.first else { return }
        let numbers = args.dropFirst().compactMap { Double($0) }
        func setPoint() {
            if numbers.count == 2 { simPoint = CGPoint(x: numbers[0], y: ScreenGeometry.primaryHeight - numbers[1]) }
        }
        switch cmd {
        case "on":
            guard let pid = numbers.first else { return }
            hover.simulatedPID = pid_t(pid)
            hover.pointer = { [unowned self] in self.simPoint }
            hover.modifiers = { [unowned self] in self.simFlags }
        case "off":
            hover.simulatedPID = nil
            hover.pointer = { NSEvent.mouseLocation }
            hover.modifiers = { NSEvent.modifierFlags }
        case "move":
            setPoint(); hover.mouseMoved()
        case "flags":
            var f: NSEvent.ModifierFlags = []
            for name in args.dropFirst() {
                switch name {
                case "option": f.insert(.option)
                case "control": f.insert(.control)
                case "command": f.insert(.command)
                case "shift": f.insert(.shift)
                default: break
                }
            }
            simFlags = f
            hover.flagsChanged(f)
        case "key":
            hover.keyDown()
        case "hotkey":    // the capture shortcut, as the system would hand it over (hotkey 1: French's)
            hover.hotKeyPressed(numbers.first.map { Int($0) })
        case "click":
            setPoint(); hover.mouseDown()
        case "scroll":
            hover.scrolled()
        default:
            break
        }
    }

    private func writeSuggestions() {
        guard let app else { return }
        let l = app.popup.suggestions
        // (The language each row opens in: its own, else its gloss's — F06.)
        let glossLanguages: [String] = l.items.map { (item: SuggestionList.Item) -> String in
            if item.header || item.match != nil { return item.language ?? "" }
            return item.language ?? app.popup.glossLanguage?(item.word) ?? ""
        }
        write("suggestions.json", ["shown": !l.isHidden, "words": l.items.map { $0.header ? "# " + $0.word : ($0.from.map { $0 + " → " } ?? "") + $0.word + ($0.mark.map { "  " + $0 } ?? "") },
                                   "languages": l.items.map { $0.language ?? "" }, "glosses": l.debugGlosses, "rows": l.debugRows,
                                   "glossLanguages": glossLanguages,
                                   "selected": l.selectedWord ?? "", "search": app.popup.searchField.stringValue,
                                   "flat": l.flat, "commands": app.popup.showingCommands,
                                   "headword": app.popup.result?.headword ?? "", "visible": app.popup.isVisible,
                                   "frame": [l.frame.minX, l.frame.minY, l.frame.width, l.frame.height],
                                   "columns": app.popup.debugColumns, "time": Date().timeIntervalSince1970])
    }

    func write(_ name: String, _ object: Any) {
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]) else { return }
        try? data.write(to: dir.appendingPathComponent(name), options: .atomic)
    }
}
