import AppKit
import MotCore
import MotKit

/// Capture tests in other apps (debug channel only). Everything here reads one window, named by
/// a part of its title: the test document the test itself opened. Other windows are never read.
@MainActor
extension DebugChannel {
    /// (`pid:<n>` names one instance of an app that is running twice.)
    private func pid(ofBundle id: String) -> pid_t? {
        if id.hasPrefix("pid:") { return pid_t(id.dropFirst(4)) }
        return NSRunningApplication.runningApplications(withBundleIdentifier: id).first?.processIdentifier
    }

    /// `<bundle id> <rest>` → (pid, rest)
    private func target(_ argument: String) -> (pid: pid_t, bundle: String, rest: String)? {
        let parts = argument.split(separator: " ", maxSplits: 1).map(String.init)
        guard parts.count == 2, let pid = pid(ofBundle: parts[0]) else { return nil }
        return (pid, parts[0], parts[1])
    }

    /// The part of the window a test reads: everything outside (title bar, tabs, toolbars) is never read.
    private nonisolated func area(of frame: CGRect, top: CGFloat, left: CGFloat, height: CGFloat) -> CGRect {
        let full = frame.height - top - 16
        return CGRect(x: frame.minX + left, y: frame.minY + top, width: frame.width - left - 16, height: height > 0 ? min(height, full) : full)
    }

    /// scanwindow <bundle id> <cols> <rows> <top> <left> <height> <title part> → scan.json: what a capture reads at
    /// each point of a grid over the window (without `top` points of its top and `left` of its left side; `height`
    /// points high, 0 for all the rest).
    func scanWindow(_ argument: String) {
        guard let app, let t = target(argument) else { write("scan.json", ["found": false, "reason": "app not running", "time": Date().timeIntervalSince1970]); return }
        let a = t.rest.split(separator: " ", maxSplits: 5).map(String.init)
        guard a.count == 6, let cols = Int(a[0]), let rows = Int(a[1]), let top = Double(a[2]), let left = Double(a[3]), let height = Double(a[4]) else { return }
        let title = a[5]
        let ax = AccessibilityCapture(), ocr = OCRCapture()
        let engine = app.engine!, dicts = app.library.popupDictionaries
        let langs = OCRCapture.languages(of: dicts)
        let canOCR = OCRCapture.hasPermission
        // (MOT_SCAN_WIDER: also the lines around each word, as a question to GPT would have them read.)
        let wider = ProcessInfo.processInfo.environment["MOT_SCAN_WIDER"] != nil
        Task.detached { [weak self] in
            guard let self, let frame = ax.windowFrame(pid: t.pid, titleContaining: title) else {
                await self?.write("scan.json", ["found": false, "reason": "no window titled like that", "bundle": t.bundle, "time": Date().timeIntervalSince1970])
                return
            }
            if canOCR, let helper = RecognitionHelper.shared {
                let asked = Date()
                while !helper.isReady, Date().timeIntervalSince(asked) < 900 { try? await Task.sleep(nanoseconds: 100_000_000) }
            }
            var points: [[String: Any]] = []
            let area = self.area(of: frame, top: top, left: left, height: height)
            for r in 0..<rows {
                for c in 0..<cols {
                    // Rows are staggered so the grid doesn't run along the gaps between words.
                    let p = CGPoint(x: area.minX + area.width * (CGFloat(c) + (r % 2 == 0 ? 0.3 : 0.7)) / CGFloat(cols),
                                    y: area.minY + area.height * (CGFloat(r) + 0.5) / CGFloat(rows))
                    let t0 = Date()
                    var entry: [String: Any] = ["x": p.x, "y": p.y, "at": t0.timeIntervalSince1970]
                    var captured: CapturedText?
                    switch ax.capture(at: p, pid: t.pid, windowTitle: title) {
                    case .text(let c): captured = c
                    case .secure: entry["result"] = "secure"
                    case .none:
                        entry["axMs"] = Date().timeIntervalSince(t0) * 1000
                        if canOCR { captured = await ocr.capture(at: p, languages: langs, onlyWindow: (t.pid, title)) }
                    }
                    entry["ms"] = Date().timeIntervalSince(t0) * 1000
                    if let c = captured, let word = c.word {
                        entry["result"] = "text"
                        entry["source"] = c.source.rawValue
                        entry["word"] = word.text
                        entry["context"] = String(c.text.prefix(200))
                        entry["text"] = String(c.text.prefix(4000))
                        entry["offset"] = c.offset
                        entry["sentence"] = Sentence.around(c.text, offset: c.offset)
                        if let rect = c.wordRect { entry["rect"] = [rect.minX, rect.minY, rect.width, rect.height] }
                        if wider, c.source == .ocr {
                            let t2 = Date()
                            let w = await ocr.fuller(for: c)
                            entry["wideMs"] = Date().timeIntervalSince(t2) * 1000
                            if let w { entry["wide"] = ["text": String(w.text.prefix(4000)), "offset": w.offset, "sentence": Sentence.around(w.text, offset: w.offset)] }
                        }
                        let t1 = Date()
                        if let result = engine.lookup(text: c.text, offset: c.offset, in: dicts) { entry["headword"] = result.headword }
                        entry["lookupMs"] = Date().timeIntervalSince(t1) * 1000
                    } else if entry["result"] == nil {
                        entry["result"] = "none"
                    }
                    points.append(entry)
                }
            }
            // What the helper process was asked since this instance started, and how often it had to be replaced.
            let helper: Any = RecognitionHelper.shared.map { h -> [String: Any] in
                let c = h.counts
                return ["requests": c.requests, "restarts": c.restarts, "failures": c.failures, "slowestMs": c.slowest * 1000]
            } ?? NSNull()
            await self.write("scan.json", ["found": true, "bundle": t.bundle, "pid": Int(t.pid), "ocr": canOCR,
                                          "frame": [frame.minX, frame.minY, frame.width, frame.height],
                                          "area": [area.minX, area.minY, area.width, area.height],
                                          "stalled": OCRCapture.stalled, "recovered": OCRCapture.recovered, "wedged": OCRCapture.isWedged,
                                          "helper": helper,
                                          "points": points, "time": Date().timeIntervalSince1970])
        }
    }

    /// shotwindow <bundle id> <top> <left> <height> <title part> → window.png + shot.json (the same area of the window, by itself)
    func shotWindow(_ argument: String) {
        guard let t = target(argument) else { return }
        let a = t.rest.split(separator: " ", maxSplits: 3).map(String.init)
        guard a.count == 4, let top = Double(a[0]), let left = Double(a[1]), let height = Double(a[2]) else { return }
        let dir = self.dir
        Task.detached { [weak self] in
            guard let self, let frame = AccessibilityCapture().windowFrame(pid: t.pid, titleContaining: a[3]),
                  let shot = await OCRCapture().snapshot(pid: t.pid, titleContaining: a[3], area: self.area(of: frame, top: top, left: left, height: height)) else {
                await self?.write("shot.json", ["found": false, "time": Date().timeIntervalSince1970]); return
            }
            try? shot.png.write(to: dir.appendingPathComponent("window.png"))
            await self.write("shot.json", ["found": true, "area": [shot.frame.minX, shot.frame.minY, shot.frame.width, shot.frame.height],
                                          "scale": shot.scale, "time": Date().timeIntervalSince1970])
        }
    }

    /// selectword <bundle id> <x> <y> <title part> → selection.json: selects the word at a point through
    /// Accessibility, then reads the selection back the way a key press on it would.
    func selectWord(_ argument: String) {
        guard let app, let t = target(argument) else { return }
        let a = t.rest.split(separator: " ", maxSplits: 2).map(String.init)
        guard a.count == 3, let x = Double(a[0]), let y = Double(a[1]) else { return }
        let ax = AccessibilityCapture()
        let engine = app.engine!, dicts = app.library.popupDictionaries
        Task.detached { [weak self] in
            let point = CGPoint(x: x, y: y)
            let set = ax.selectWord(at: point, pid: t.pid, windowTitle: a[2])
            try? await Task.sleep(nanoseconds: 150_000_000)
            var out: [String: Any] = ["set": set, "time": Date().timeIntervalSince1970]
            let t0 = Date()
            // (Read back even when nothing could be set: the test page selects a word by itself.)
            if let s = ax.selection(pid: t.pid, windowTitle: a[2]) {
                out["ms"] = Date().timeIntervalSince(t0) * 1000
                out["text"] = String(s.text.prefix(200))
                if let b = s.bounds { out["bounds"] = [b.minX, b.minY, b.width, b.height]; out["containsPoint"] = b.insetBy(dx: -24, dy: -24).contains(point) }
                if let r = engine.lookup(selection: s.text, in: dicts) { out["headword"] = r.headword }
            }
            await self?.write("selection.json", out)
        }
    }

    /// presswindow <bundle id | pid:<n>> <x> <y> <title part> — the trigger key pressed with the pointer at a point of the
    /// test's own window (Accessibility coordinates). Only that window is read, whatever covers it on screen.
    func pressWindow(_ argument: String) {
        guard let app, let t = target(argument) else { return }
        let a = t.rest.split(separator: " ", maxSplits: 2).map(String.init)
        guard a.count == 3, let x = Double(a[0]), let y = Double(a[1]) else { return }
        let cocoa = CGPoint(x: x, y: ScreenGeometry.primaryHeight - y)
        pinPointer(at: cocoa)
        app.hover.testWindow = (t.pid, a[2])
        app.hover.requestCapture(at: cocoa, force: true, fresh: true)
        app.hover.testWindow = nil
    }

    /// screenfirst <bundle id | pid:<n>> → screenfirst.json: whether Mot reads that app off the screen without asking it
    /// for its text (only the app's own folder is looked at, nothing it shows).
    func screenFirst(_ id: String) {
        let running = pid(ofBundle: id).flatMap { NSRunningApplication(processIdentifier: $0) }
        write("screenfirst.json", ["running": running != nil, "screenFirst": running.map { ScreenFirst.contains($0) } ?? false,
                                   "time": Date().timeIntervalSince1970])
    }

    /// closewindow <bundle id> <title part> — closes the test document's window.
    func closeWindow(_ argument: String) {
        guard let t = target(argument) else { return }
        let ok = AccessibilityCapture().closeWindow(pid: t.pid, titleContaining: t.rest)
        write("close.json", ["closed": ok, "bundle": t.bundle, "time": Date().timeIntervalSince1970])
    }

    /// activate <bundle id | pid:<n>> <title> — a test's own window comes to the front (reading the screen needs it on top).
    func activateApp(_ argument: String) {
        guard let t = target(argument) else { return }
        let app = AXUIElementCreateApplication(t.pid)
        AXUIElementSetMessagingTimeout(app, 1)
        func value(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
            var v: CFTypeRef?
            return AXUIElementCopyAttributeValue(element, name as CFString, &v) == .success ? v : nil
        }
        let windows = (value(app, kAXWindowsAttribute) as? [AXUIElement]) ?? []
        guard let window = windows.first(where: { ((value($0, kAXTitleAttribute) as? String) ?? "").contains(t.rest) }) else {
            write("activate.json", ["ok": false, "time": Date().timeIntervalSince1970]); return
        }
        AXUIElementPerformAction(window, kAXRaiseAction as CFString)
        let ok = AXUIElementSetAttributeValue(app, kAXFrontmostAttribute as CFString, kCFBooleanTrue) == .success
        write("activate.json", ["ok": ok, "time": Date().timeIntervalSince1970])
    }

    /// terminate <bundle id> — quits an app the test launched (the way its Quit command does).
    func terminateApp(_ bundle: String) {
        let apps = NSRunningApplication.runningApplications(withBundleIdentifier: bundle)
        write("terminate.json", ["asked": apps.map { $0.terminate() }, "time": Date().timeIntervalSince1970])
    }
}
