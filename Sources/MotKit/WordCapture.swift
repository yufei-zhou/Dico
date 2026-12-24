import AppKit
import ApplicationServices
import MotCore

/// Text around a screen point, read from another app.
public struct CapturedText: Sendable, Equatable {
    public enum Source: String, Sendable { case accessibility, web, ocr }

    /// A stretch of text (paragraph or line) containing the point.
    public let text: String
    /// UTF-16 offset of the character under the point.
    public let offset: Int
    /// The word under the point (as the source app sees it), for placing the popup.
    /// Screen coordinates with a top-left origin (as Accessibility reports them).
    public let wordRect: CGRect?
    public let source: Source
    public let bundleID: String?
    /// Text read off the screen: the line of print the word is on — where on screen it starts
    /// and ends (x), how tall its print is, and whether the picture it was read from cut it off
    /// at a side.
    public struct Line: Sendable, Equatable {
        public var minX: CGFloat, maxX: CGFloat
        public var height: CGFloat
        public var cutLeft: Bool, cutRight: Bool
        /// A line right over or under it begins where it begins: these are lines of a column of
        /// text. (A subtitle's two lines, or a title's, are centred on one another instead.)
        public var column: Bool
        /// The lines over or under it were read as far as one that a cut side of the picture runs
        /// through: the paragraph goes on beyond the picture.
        public var cutAround: Bool
        public init(minX: CGFloat, maxX: CGFloat, height: CGFloat = 0, cutLeft: Bool, cutRight: Bool, column: Bool = false, cutAround: Bool = false) {
            self.minX = minX; self.maxX = maxX; self.height = height; self.cutLeft = cutLeft; self.cutRight = cutRight; self.column = column
            self.cutAround = cutAround
        }
    }
    public var line: Line?

    public init(text: String, offset: Int, wordRect: CGRect?, source: Source, bundleID: String?) {
        self.text = text; self.offset = offset; self.wordRect = wordRect; self.source = source; self.bundleID = bundleID
    }

    /// The token under the point, if any.
    public var word: TextSpan? {
        let tokens = WordAt.tokens(in: text)
        return WordAt.tokenIndex(in: tokens, at: offset).map { tokens[$0] }
    }
}

extension CapturedText {
    /// The sides at which the sentence around the word is known not to be all of the sentence.
    public struct OpenSides: Equatable, Sendable {
        public var start = false, end = false
        public var any: Bool { start || end }
        public init(start: Bool = false, end: Bool = false) { self.start = start; self.end = end }
    }

    /// Text read off the screen is what the strip under the pointer showed of the lines: where the sentence around the
    /// word begins with the text, at a side the reading itself says was cut, its beginning was not read; where it ends
    /// with the text, with no full stop, at a cut side, its end was not. ("Il faut tenir compte des circonstances avant
    /// de partir.", read from "compte" on: asked about so, the question was about another expression — the review of
    /// 002d542, G14.)
    ///
    /// Only what the reading says of itself counts (`Line.cutLeft`, `cutRight`, `cutAround`) — and a small letter at
    /// the head of lines of a column, whose sentence began on a line above the strip. A title, a label, a line of a
    /// list end without a full stop and are whole. Text an app handed over is whole as it is.
    public var sentenceOpen: OpenSides {
        guard source == .ocr, let line else { return OpenSides() }
        let ns = text as NSString
        let range = Sentence.range(in: text, offset: offset)
        guard range.length > 0 else { return OpenSides() }
        let sentence = ns.substring(with: range).trimmingCharacters(in: .whitespacesAndNewlines)
        var open = OpenSides()
        if ns.substring(to: range.location).allSatisfy(\.isWhitespace) {
            let small = sentence.first.map { $0.isLetter && $0.isLowercase } ?? false
            open.start = line.cutLeft || line.cutAround || (line.column && small)
        }
        if ns.substring(from: range.location + range.length).allSatisfy(\.isWhitespace) {
            // (What closes a quotation or a bracket may follow the full stop.)
            let last = sentence.last { !"»”’\"')]".contains($0) }
            let ended = last.map { ".!?…。！？:;".contains($0) } ?? false
            open.end = !ended && (line.cutRight || line.cutAround)
        }
        return open
    }

    /// The sentence around the word, as a question about it carries it: with "…" at a side where it is known not to be
    /// all of the sentence — who answers is told it is a piece, and so is who reads the answer.
    public var sentenceAsked: String {
        let sentence = Sentence.around(text, offset: offset)
        let open = sentenceOpen
        guard open.any, !sentence.isEmpty else { return sentence }
        return (open.start ? "… " : "") + sentence + (open.end ? " …" : "")
    }

    /// How long a question may wait for the lines around the word to be read again from more of the picture
    /// (`OCRCapture.fuller`): a second — and up to six where the sentence as first read is known for a piece. (A
    /// column from side to side of a large window is read three times over: 1.3–5.2 s, the review measured; after a
    /// second the question went with what the strip had shown.)
    public var linesPatience: TimeInterval { sentenceOpen.any ? 6 : 1 }
}

public enum CaptureResult: Sendable {
    case text(CapturedText)
    /// The point is over a password field: never read it.
    case secure
    /// Nothing readable via Accessibility (try OCR).
    case none
}

/// Reads the word under a screen point through the Accessibility API: Cocoa text views
/// (TextEdit, Notes, Mail compose…) and WebKit (Safari, Mail, any WKWebView) via text markers.
/// Some apps are not asked: their text is read off the screen (`ScreenFirst`).
public final class AccessibilityCapture: @unchecked Sendable {
    private let systemWide = AXUIElementCreateSystemWide()

    public init() {
        AXUIElementSetMessagingTimeout(systemWide, 0.25)
    }

    public static var isTrusted: Bool { AXIsProcessTrusted() }

    public struct Selection: Sendable {
        public let text: String
        /// Top-left-origin screen coordinates; nil when the app doesn't say where the selection is
        /// (a Chromium page gives the selected text and an empty rectangle).
        public let bounds: CGRect?
        public let bundleID: String?
    }

    /// Text selected in the focused element of the frontmost app, read through Accessibility
    /// (the clipboard is never involved). nil in password fields, in password managers and in Mot itself.
    /// - Parameter pid: tests read the selection of an app that is not frontmost.
    ///   `windowTitle` (tests): nothing is read unless the focused element is in a window whose title contains it.
    public func selection(pid: pid_t? = nil, windowTitle: String? = nil) -> Selection? {
        guard let app = pid.flatMap({ NSRunningApplication(processIdentifier: $0) }) ?? NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != getpid() else { return nil }
        // (What is selected in a password manager may be a password it shows: never read, as under the pointer.)
        if let id = app.bundleIdentifier, Self.keepsSecrets(id) { return nil }
        let appElement = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(appElement, 0.2)
        guard let focused = appElement.attribute(kAXFocusedUIElementAttribute), CFGetTypeID(focused) == AXUIElementGetTypeID() else { return nil }
        var element = focused as! AXUIElement
        if let windowTitle, !(Self.windowTitle(of: element) ?? "").contains(windowTitle) { return nil }
        // The selection may belong to an ancestor (a web area around the focused node).
        for _ in 0..<6 {
            AXUIElementSetMessagingTimeout(element, 0.2)
            if isSecure(element) { return nil }
            var text: String?
            var rect: CGRect?
            /// Chromium answers with an empty rectangle at the page's corner where it has no answer.
            func real(_ r: CGRect?) -> CGRect? { r.flatMap { $0.width > 1 && $0.height > 1 ? $0 : nil } }
            if let s = element.attribute(kAXSelectedTextAttribute) as? String, !s.isEmpty {
                text = s
                if let r = element.attribute(kAXSelectedTextRangeAttribute) { rect = real(axRect(element.parameterized(kAXBoundsForRangeParameterizedAttribute, r))) }
            }
            if let range = element.attribute("AXSelectedTextMarkerRange"), CFGetTypeID(range) == AXTextMarkerRangeGetTypeID() {
                if text == nil, let s = element.parameterized("AXStringForTextMarkerRange", range) as? String, !s.isEmpty { text = s }
                if text != nil, rect == nil {
                    rect = real(axRect(element.parameterized("AXBoundsForTextMarkerRange", range)))
                        ?? markerRangeBounds(element, range as! AXTextMarkerRange)
                }
            }
            if let text { return Selection(text: text, bounds: rect, bundleID: app.bundleIdentifier) }
            guard let parent = element.attribute(kAXParentAttribute), CFGetTypeID(parent) == AXUIElementGetTypeID() else { break }
            element = parent as! AXUIElement
        }
        return nil
    }

    /// Where a selection is when the page can't say so for the selection as a whole (Chromium): from the
    /// pieces of text it starts and ends in, which can say where a range of their own text is.
    private func markerRangeBounds(_ element: AXUIElement, _ range: AXTextMarkerRange) -> CGRect? {
        func place(_ marker: AXTextMarker) -> (AXUIElement, Int)? {
            guard let e = element.parameterized("AXUIElementForTextMarker", marker), CFGetTypeID(e) == AXUIElementGetTypeID(),
                  let index = element.parameterized("AXIndexForTextMarker", marker) as? Int else { return nil }
            return (e as! AXUIElement, index)
        }
        guard let start = place(AXTextMarkerRangeCopyStartMarker(range)), let end = place(AXTextMarkerRangeCopyEndMarker(range)) else { return nil }
        var rects: [CGRect] = []
        if CFEqual(start.0, end.0) {
            if end.1 > start.1, let r = bounds(start.0, CFRange(location: start.1, length: end.1 - start.1)) { rects.append(r) }
        } else {
            let length = (start.0.attribute(kAXValueAttribute) as? String)?.utf16.count ?? start.1
            if length > start.1, let r = bounds(start.0, CFRange(location: start.1, length: length - start.1)) { rects.append(r) }
            if end.1 > 0, let r = bounds(end.0, CFRange(location: 0, length: end.1)) { rects.append(r) }
        }
        rects = rects.filter { $0.width > 1 && $0.height > 1 }
        guard var union = rects.first else { return nil }
        for r in rects.dropFirst() { union = union.union(r) }
        return union
    }

    /// Point in screen coordinates with a top-left origin (CGEvent / Accessibility convention).
    /// `pid` hit-tests inside one app only (tests: works even when its window is covered).
    /// `windowTitle` (tests): nothing is read unless the element under the point belongs to a
    /// window whose title contains it.
    public func capture(at point: CGPoint, pid targetPID: pid_t? = nil, windowTitle: String? = nil) -> CaptureResult {
        let root = targetPID.map { AXUIElementCreateApplication($0) } ?? systemWide
        if targetPID != nil { AXUIElementSetMessagingTimeout(root, 0.25) }
        var hit: AXUIElement?
        var status = AXUIElementCopyElementAtPosition(root, Float(point.x), Float(point.y), &hit)
        if status == .notImplemented || status == .cannotComplete {
            // An app (or a fresh WebKit process) that nobody asked before builds its tree on demand.
            Thread.sleep(forTimeInterval: 0.04)
            status = AXUIElementCopyElementAtPosition(root, Float(point.x), Float(point.y), &hit)
        }
        guard status == .success, let element = hit else { return .none }
        AXUIElementSetMessagingTimeout(element, 0.25)
        var pid: pid_t = 0
        AXUIElementGetPid(element, &pid)
        let running = NSRunningApplication(processIdentifier: pid)
        let bundleID = running?.bundleIdentifier
        if pid == getpid() { return .none }
        if let windowTitle, !(Self.windowTitle(of: element) ?? "").contains(windowTitle) { return .none }

        if isSecure(element) { return .secure }
        // A password manager's window is never read, off the screen either (what it shows there, a revealed
        // password or a passphrase, is no secure field to Accessibility).
        if let bundleID, Self.keepsSecrets(bundleID) { return .secure }
        // Apps that are not asked for their text: the screen is read instead.
        if let running, ScreenFirst.contains(running) { return .none }
        if let t = webText(element, at: point, bundleID: bundleID) ?? cocoaText(element, at: point, bundleID: bundleID) { return .text(t) }
        return .none
    }

    // MARK: Cocoa text (NSTextView, NSTextField…)

    private func cocoaText(_ element: AXUIElement, at point: CGPoint, bundleID: String?) -> CapturedText? {
        var p = point
        guard let pointValue = AXValueCreate(.cgPoint, &p),
              let hitRange = axRange(element.parameterized(kAXRangeForPositionParameterizedAttribute, pointValue)),
              hitRange.location >= 0 else { return nil }
        let total = (element.attribute(kAXNumberOfCharactersAttribute) as? NSNumber)?.intValue
            ?? (element.attribute(kAXValueAttribute) as? String)?.utf16.count ?? 0
        guard total > 0, hitRange.location < total else { return nil }

        // The character must really be under the point (not the nearest one at a line end).
        if let charRect = bounds(element, CFRange(location: hitRange.location, length: 1)),
           !charRect.insetBy(dx: -2, dy: -2).contains(point) { return nil }

        // A window of text around the point: enough for phrases and language detection.
        let start = max(0, hitRange.location - 300)
        let end = min(total, hitRange.location + 300)
        var window = CFRange(location: start, length: end - start)
        guard let windowValue = AXValueCreate(.cfRange, &window),
              let text = element.parameterized(kAXStringForRangeParameterizedAttribute, windowValue) as? String,
              !text.isEmpty else { return nil }
        let offset = hitRange.location - start
        let captured = CapturedText(text: text, offset: offset, wordRect: nil, source: .accessibility, bundleID: bundleID)
        guard let word = captured.word else { return nil }
        let rect = bounds(element, CFRange(location: start + word.range.location, length: word.range.length))
        return CapturedText(text: text, offset: offset, wordRect: rect, source: .accessibility, bundleID: bundleID)
    }

    private func bounds(_ element: AXUIElement, _ range: CFRange) -> CGRect? {
        var r = range
        guard let v = AXValueCreate(.cfRange, &r) else { return nil }
        return axRect(element.parameterized(kAXBoundsForRangeParameterizedAttribute, v))
    }

    // MARK: Web content (WebKit text markers)

    private func webText(_ element: AXUIElement, at point: CGPoint, bundleID: String?) -> CapturedText? {
        var p = point
        guard let pointValue = AXValueCreate(.cgPoint, &p),
              let marker = element.parameterized("AXTextMarkerForPosition", pointValue) else { return nil }

        // Word under the point: whichever of the left/right word ranges contains it.
        var wordRect: CGRect?
        for attr in ["AXRightWordTextMarkerRangeForTextMarker", "AXLeftWordTextMarkerRangeForTextMarker"] {
            if let wr = element.parameterized(attr, marker),
               let r = axRect(element.parameterized("AXBoundsForTextMarkerRange", wr)),
               r.height > 2, r.insetBy(dx: -2, dy: -3).contains(point) {
                wordRect = r
                break
            }
        }
        // WebKit's word ranges can stop at an element's edge: "L’<span>hôpital</span>" gives "L" on both sides of a
        // point over "hôpital" (the review of d647276, R11: 24 of 36 such points read nothing, the same text in one
        // piece 36 of 36). A letter under the point says it is over a word all the same; the word is the text's own.
        // (The marker is at the nearest edge between two characters: the letter is the one after it or the one before.)
        var letterRect: CGRect?
        if wordRect == nil {
            let after = element.parameterized("AXNextTextMarkerForTextMarker", marker).map { [marker, $0] }
            let before = element.parameterized("AXPreviousTextMarkerForTextMarker", marker).map { [$0, marker] }
            for pair in [after, before].compactMap({ $0 }) {
                guard let one = element.parameterized("AXTextMarkerRangeForUnorderedTextMarkers", pair as CFArray),
                      let letter = element.parameterized("AXStringForTextMarkerRange", one) as? String, letter.contains(where: \.isLetter),
                      let r = axRect(element.parameterized("AXBoundsForTextMarkerRange", one)),
                      r.height > 2, r.insetBy(dx: -2, dy: -3).contains(point) else { continue }
                letterRect = r
                break
            }
            guard letterRect != nil else { return nil }   // not over text
        }

        guard let paragraph = element.parameterized("AXParagraphTextMarkerRangeForTextMarker", marker)
                ?? element.parameterized("AXLineTextMarkerRangeForTextMarker", marker),
              CFGetTypeID(paragraph) == AXTextMarkerRangeGetTypeID(),
              var text = element.parameterized("AXStringForTextMarkerRange", paragraph) as? String,
              !text.isEmpty else { return nil }
        // Offset of the point in the paragraph: the length of the text from its start to the marker.
        let paraStart = AXTextMarkerRangeCopyStartMarker(paragraph as! AXTextMarkerRange)
        guard let prefixRange = element.parameterized("AXTextMarkerRangeForUnorderedTextMarkers", [paraStart, marker] as CFArray)
                ?? element.parameterized("AXTextMarkerRangeForTextMarkers", [paraStart, marker] as CFArray) else { return nil }
        let prefix = element.parameterized("AXStringForTextMarkerRange", prefixRange) as? String ?? ""
        var offset = prefix.utf16.count
        // A page without paragraph breaks: keep a window around the point.
        let units = Array(text.utf16)
        if units.count > 800 {
            let start = max(0, offset - 300), end = min(units.count, offset + 300)
            text = String(decoding: units[start..<end], as: UTF16.self)
            offset -= start
        }
        let at = offset
        // The marker sits before the character under the point; stay inside the text.
        offset = min(offset, max(0, text.utf16.count - 1))
        var captured = CapturedText(text: text, offset: offset, wordRect: wordRect, source: .web, bundleID: bundleID)
        if captured.word == nil, offset > 0 {
            // Point at the trailing edge of a word.
            captured = CapturedText(text: text, offset: offset - 1, wordRect: wordRect, source: .web, bundleID: bundleID)
        }
        guard let word = captured.word else { return nil }
        if wordRect == nil {
            // Where the word is: from its first character to its last, counted from the marker.
            var rect = letterRect
            if let a = self.marker(element, marker, moved: word.range.location - at),
               let b = self.marker(element, marker, moved: word.range.location + word.range.length - at),
               let range = element.parameterized("AXTextMarkerRangeForUnorderedTextMarkers", [a, b] as CFArray),
               let r = axRect(element.parameterized("AXBoundsForTextMarkerRange", range)), r.height > 2, r.width > 0 {
                rect = r
            }
            captured = CapturedText(text: captured.text, offset: captured.offset, wordRect: rect, source: .web, bundleID: bundleID)
        }
        return captured
    }

    /// The text marker `n` characters after another (before it, where `n` is less than nothing).
    private func marker(_ element: AXUIElement, _ from: CFTypeRef, moved n: Int) -> CFTypeRef? {
        guard abs(n) <= 64 else { return nil }
        var m = from
        for _ in 0..<abs(n) {
            guard let next = element.parameterized(n < 0 ? "AXPreviousTextMarkerForTextMarker" : "AXNextTextMarkerForTextMarker", m) else { return nil }
            m = next
        }
        return m
    }

    // MARK: Windows (tests)

    /// Title of the window an element is in.
    static func windowTitle(of element: AXUIElement) -> String? {
        if let w = element.attribute(kAXWindowAttribute), CFGetTypeID(w) == AXUIElementGetTypeID() {
            return (w as! AXUIElement).attribute(kAXTitleAttribute) as? String
        }
        var e = element
        for _ in 0..<80 {
            if (e.attribute(kAXRoleAttribute) as? String) == kAXWindowRole { return e.attribute(kAXTitleAttribute) as? String }
            guard let parent = e.attribute(kAXParentAttribute), CFGetTypeID(parent) == AXUIElementGetTypeID() else { return nil }
            e = parent as! AXUIElement
        }
        return nil
    }

    /// The window of an app whose title contains `title`: its frame (top-left-origin screen coordinates).
    public func windowFrame(pid: pid_t, titleContaining title: String) -> CGRect? {
        window(pid: pid, titleContaining: title).flatMap { w in
            guard let p = w.attribute(kAXPositionAttribute), let s = w.attribute(kAXSizeAttribute) else { return nil }
            var origin = CGPoint.zero, size = CGSize.zero
            guard AXValueGetValue(p as! AXValue, .cgPoint, &origin), AXValueGetValue(s as! AXValue, .cgSize, &size) else { return nil }
            return CGRect(origin: origin, size: size)
        }
    }

    private func window(pid: pid_t, titleContaining title: String) -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 1)
        guard let windows = app.attribute(kAXWindowsAttribute) as? [AXUIElement] else { return nil }
        return windows.first { (($0.attribute(kAXTitleAttribute) as? String) ?? "").contains(title) }
    }

    /// Presses the close button of the window whose title contains `title` (tests close the documents they
    /// opened). A document the app made by importing the test file asks whether to keep it: the answer is no.
    @discardableResult
    public func closeWindow(pid: pid_t, titleContaining title: String) -> Bool {
        guard let w = window(pid: pid, titleContaining: title),
              let button = w.attribute(kAXCloseButtonAttribute), CFGetTypeID(button) == AXUIElementGetTypeID() else { return false }
        // (The press may report failure because the button went away with its window: look at the window instead.)
        AXUIElementPerformAction(button as! AXUIElement, kAXPressAction as CFString)
        let discard: Set<String> = ["Delete", "Don't Save", "Don\u{2019}t Save", "删除", "不存储", "不保存"]
        for _ in 0..<8 {
            Thread.sleep(forTimeInterval: 0.25)
            guard let still = window(pid: pid, titleContaining: title) else { return true }
            guard let children = still.attribute(kAXChildrenAttribute) as? [AXUIElement],
                  let sheet = children.first(where: { ($0.attribute(kAXRoleAttribute) as? String) == kAXSheetRole }) else { continue }
            var queue = [sheet], steps = 0
            while !queue.isEmpty, steps < 200 {
                let e = queue.removeFirst(); steps += 1
                if (e.attribute(kAXRoleAttribute) as? String) == kAXButtonRole, let t = e.attribute(kAXTitleAttribute) as? String, discard.contains(t) {
                    AXUIElementPerformAction(e, kAXPressAction as CFString)
                    queue = []
                    break
                }
                queue += (e.attribute(kAXChildrenAttribute) as? [AXUIElement]) ?? []
            }
        }
        return window(pid: pid, titleContaining: title) == nil
    }

    /// Tests: selects the word under a point of a window through Accessibility (as a double-click would).
    public func selectWord(at point: CGPoint, pid: pid_t, windowTitle: String) -> Bool {
        let root = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(root, 0.5)
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(root, Float(point.x), Float(point.y), &hit) == .success, let element = hit,
              (Self.windowTitle(of: element) ?? "").contains(windowTitle), !isSecure(element) else { return false }
        var p = point
        guard let pointValue = AXValueCreate(.cgPoint, &p) else { return false }
        if let marker = element.parameterized("AXTextMarkerForPosition", pointValue),
           let range = element.parameterized("AXRightWordTextMarkerRangeForTextMarker", marker) {
            // The selection belongs to the web area: set it on the nearest ancestor that accepts it.
            var e = element
            for _ in 0..<12 {
                if AXUIElementSetAttributeValue(e, "AXSelectedTextMarkerRange" as CFString, range) == .success { return true }
                guard let parent = e.attribute(kAXParentAttribute), CFGetTypeID(parent) == AXUIElementGetTypeID() else { break }
                e = parent as! AXUIElement
            }
            return false
        }
        guard let hitRange = axRange(element.parameterized(kAXRangeForPositionParameterizedAttribute, pointValue)), hitRange.location >= 0,
              let text = element.attribute(kAXValueAttribute) as? String else { return false }
        let tokens = WordAt.tokens(in: text)
        guard let k = WordAt.tokenIndex(in: tokens, at: hitRange.location) else { return false }
        var r = CFRange(location: tokens[k].range.location, length: tokens[k].range.length)
        guard let value = AXValueCreate(.cfRange, &r) else { return false }
        return AXUIElementSetAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, value) == .success
    }

    // MARK: Helpers

    /// Password managers (and the system's own): nothing in their windows is ever read.
    static let secretKeepers: [String] = [
        "com.1password.1password", "com.agilebits.onepassword7", "com.apple.Passwords", "com.apple.keychainaccess",
        "com.bitwarden.desktop", "com.lastpass.LastPass", "com.dashlane.dashlanephonefinal", "org.keepassxc.keepassxc",
        "in.sinew.Enpass-Desktop", "com.markmcguill.strongbox.mac", "me.proton.pass.electron",
    ]

    static func keepsSecrets(_ bundleID: String) -> Bool {
        secretKeepers.contains { bundleID == $0 || bundleID.hasPrefix($0 + ".") }
    }

    /// The window at a point (top-left-origin screen coordinates) is a password manager's: the screen is not read
    /// there either, when Accessibility had nothing to say about it. Windows of this app, and those listed, don't count.
    public static func secretsWindow(at point: CGPoint, excluding windowIDs: [CGWindowID] = []) -> Bool {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
        else { return false }
        // (Front to back: the first window the point is in is the one seen there.)
        for w in list {
            guard let pid = w[kCGWindowOwnerPID as String] as? pid_t, pid != getpid(),
                  let number = w[kCGWindowNumber as String] as? CGWindowID, !windowIDs.contains(number),
                  (w[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let b = w[kCGWindowBounds as String] as? NSDictionary, let rect = CGRect(dictionaryRepresentation: b),
                  rect.contains(point) else { continue }
            return NSRunningApplication(processIdentifier: pid)?.bundleIdentifier.map(keepsSecrets) ?? false
        }
        return false
    }

    private func isSecure(_ element: AXUIElement) -> Bool {
        if (element.attribute(kAXSubroleAttribute) as? String) == kAXSecureTextFieldSubrole { return true }
        if (element.attribute(kAXRoleAttribute) as? String) == "AXSecureTextField" { return true }
        return false
    }
}

extension AXUIElement {
    func attribute(_ name: String) -> CFTypeRef? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(self, name as CFString, &v) == .success ? v : nil
    }

    func parameterized(_ name: String, _ param: CFTypeRef) -> CFTypeRef? {
        var v: CFTypeRef?
        return AXUIElementCopyParameterizedAttributeValue(self, name as CFString, param, &v) == .success ? v : nil
    }
}

func axRange(_ v: CFTypeRef?) -> CFRange? {
    guard let v, CFGetTypeID(v) == AXValueGetTypeID() else { return nil }
    var r = CFRange()
    return AXValueGetValue(v as! AXValue, .cfRange, &r) ? r : nil
}

public func axRectPublic(_ v: CFTypeRef?) -> CGRect? { axRect(v) }

func axRect(_ v: CFTypeRef?) -> CGRect? {
    guard let v, CFGetTypeID(v) == AXValueGetTypeID() else { return nil }
    var r = CGRect.zero
    return AXValueGetValue(v as! AXValue, .cgRect, &r) ? r : nil
}
