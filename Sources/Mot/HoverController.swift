import AppKit
import MotCore
import MotKit

/// How a lookup under the pointer is triggered: what the preferences say.
extension CaptureTrigger {
    static var current: CaptureTrigger {
        get { CaptureTrigger(spec: UserDefaults.standard.string(forKey: "trigger") ?? "") }
        set { UserDefaults.standard.set(newValue.spec, forKey: "trigger") }
    }

    /// The keys in use, one for each of `languages`.
    static var all: [CaptureTrigger] { languages.map { stored(for: $0) } }

    /// "hover" (a word looked up when the pointer rested on it) was a trigger once. It
    /// becomes the keys used before it, which were kept for it, or ⌥.
    static func forgetHover() {
        let d = UserDefaults.standard
        defer { d.removeObject(forKey: "triggerKeys") }
        guard d.string(forKey: "trigger")?.lowercased() == "hover" else { return }
        let kept = CaptureTrigger(spec: d.string(forKey: "triggerKeys") ?? "")
        current = kept.usesKeys ? kept : .standard
    }
}

extension CaptureTrigger.Modifiers {
    init(_ flags: NSEvent.ModifierFlags) {
        self = []
        if flags.contains(.control) { insert(.control) }
        if flags.contains(.option) { insert(.option) }
        if flags.contains(.shift) { insert(.shift) }
        if flags.contains(.command) { insert(.command) }
    }

    var flags: NSEvent.ModifierFlags {
        var f: NSEvent.ModifierFlags = []
        if contains(.control) { f.insert(.control) }
        if contains(.option) { f.insert(.option) }
        if contains(.shift) { f.insert(.shift) }
        if contains(.command) { f.insert(.command) }
        return f
    }
}

/// Coordinates: Cocoa uses a bottom-left origin, Accessibility/CoreGraphics a top-left one.
enum ScreenGeometry {
    static var primaryHeight: CGFloat { NSScreen.screens.first?.frame.height ?? 0 }
    static func toAX(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x, y: primaryHeight - p.y) }
    static func toCocoa(_ r: CGRect) -> CGRect { CGRect(x: r.minX, y: primaryHeight - r.maxY, width: r.width, height: r.height) }
}

/// Watches the trigger key and the pointer, reads the word under it and shows the popup.
///
/// Pressing the trigger key looks up the word under the pointer; while it is held the popup
/// follows the pointer from word to word; after release it stays until the pointer leaves it,
/// or a click, key or scroll happens elsewhere. A key typed, a click or another modifier during
/// the press means the key was part of a shortcut (⌥e, ⌥←, ⌥-click, ⌘⌥…): nothing shows.
///
/// The trigger may also be several modifiers held together, one modifier tapped twice (held after
/// the second tap, it is a press like the above) or a key shortcut (one lookup for each press).
///
/// There are two triggers, one for each language (`CaptureTrigger.languages`): the one pressed says
/// what language the word is to be read as. With one of them switched off, the other says nothing
/// and the text is looked at to tell.
@MainActor
final class HoverController {
    static let modifierMask: NSEvent.ModifierFlags = [.option, .control, .command, .shift]
    static let showDelay: TimeInterval = 0.08     // filters the trigger key used in shortcuts
    /// ⌘ is in most shortcuts, and some of them never reach the app (⌘Tab, ⌘Space): a press of ⌘ alone looks
    /// anything up only once it has been held this long with no other key, or let go before that with none (a
    /// tap), and shows it a little later.
    static let commandArmDelay: TimeInterval = 0.16
    static let commandShowDelay: TimeInterval = 0.3
    static let askDelay: TimeInterval = 0.25      // before a question goes to GPT
    static let restDelay: TimeInterval = 0.4      // a word the pointer moved onto with the key held: shown this long before it is asked about

    let library: Library
    let engine: LookupEngine
    let popup: PopupController
    private let axCapture = AccessibilityCapture()
    private let ocr = OCRCapture()
    private var queue = DispatchQueue(label: "mot.capture", qos: .userInteractive)

    /// Pointer (Cocoa screen coordinates) and modifier keys. Tests replace them with simulated
    /// values, so they never move the real mouse or press real keys.
    var pointer: () -> CGPoint = { NSEvent.mouseLocation }
    var modifiers: () -> NSEvent.ModifierFlags = { NSEvent.modifierFlags }
    /// Tests: real input is ignored and text is read from this app only.
    var simulatedPID: pid_t?
    /// Tests: real input is ignored (the pointer and the keys are the simulated ones).
    var ignoresRealInput = false
    /// Tests: the one window a key press reads, whatever covers it on screen (the test's own window
    /// may be behind the windows the user is working in; theirs are then never read).
    var testWindow: (pid: pid_t, title: String)?
    /// Debug hook: every capture/lookup with timings.
    var onTrace: (([String: Any]) -> Void)?

    private var monitors: [Any] = []
    private var press = 0                     // counts trigger-key presses
    private var heldSince: Date?              // set while the trigger key is down
    private var interrupted = false           // a key, click or other modifier during this press
    private var lastFlags: NSEvent.ModifierFlags = []
    private var commandArmed = false          // this press of ⌘ has looked up (held long enough, or tapped)
    /// Which trigger the press under way, or the last one, is of (its place in `CaptureTrigger.languages`).
    private var active = 0
    private var taps = CaptureTrigger.languages.map { _ in CaptureTrigger.DoubleTap() }
    private var captureKeys: [HotKey] = []
    /// Tests: the language of the key a text handed over is taken to have been read with (nil: a key that says none).
    var debugLanguage: String?
    /// A shortcut is being pressed into a field of the settings: nothing is looked up meanwhile.
    private(set) var suspended = false
    private var busy = false
    private var busySince = Date.distantPast
    /// How long a capture may stay out before the next request stops waiting for it.
    static let patience: TimeInterval = 6
    private var queuedPoint: CGPoint?
    /// The point waiting is a key press (not the pointer moving on with the key held).
    private var queuedFresh = false
    private var currentKey: String?
    /// The word under the pointer last looked up (`currentKey` is what the popup shows: a word no dictionary has is
    /// shown only once the pointer has stayed on it).
    private var wordKey: String?
    /// The text the popup's word was read from (its sentence is what GPT is asked about).
    private var currentCapture: CapturedText?
    /// What the popup was opened about (its headword, the word read, their other forms), as keys: the sentence it
    /// was read in is about what the popup shows only while it shows one of these — not once a link led elsewhere.
    private var presentedSubject: Set<String> = []
    /// The language of the text last looked at that said for itself (a sentence, or a word only one
    /// language has): what a line too short to tell is read as. Kept while the app runs.
    private var recentLanguage: String?
    /// The dictionary window's article view while it is on screen.
    var windowArticle: (() -> ArticleView?)?
    var assistant: Assistant?
    private var closeTimer: Timer?
    private var watchdog: Timer?
    private var lastPoint = CGPoint(x: -1, y: -1)

    init(library: Library, engine: LookupEngine, popup: PopupController) {
        self.library = library
        self.engine = engine
        self.popup = popup
        // The popup closed, or the quick lookup's entry gone (its field typed in): no word is shown, nothing asked about it.
        let forget: () -> Void = { [weak self] in
            guard let self else { return }
            self.currentKey = nil
            self.currentCapture = nil
            self.presentedSubject = []
            self.assistant?.cancel(in: self.popup.article)
            self.stopWatchdog()
        }
        popup.onClose = forget
        popup.onEntryGone = forget
        // (Esc over the popup of a word: a key typed elsewhere as far as a press under way goes — it is no lookup's.)
        popup.onEscape = { [weak self] in
            guard let self else { return }
            for i in self.taps.indices { self.taps[i].disturbed() }
            if self.heldSince != nil { self.interrupted = true }
            self.popup.close()
        }
        NotificationCenter.default.addObserver(forName: Library.chineseIndexesChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.chineseIndexesChanged() }
        }
    }

    func start() {
        watchInput()
        let center = NotificationCenter.default
        center.addObserver(forName: .motHotKeySuspend, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.suspend(true) }
        }
        center.addObserver(forName: .motHotKeyChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.suspend(false) }
        }
        updateHotKey()
        let ws = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification] {
            ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                // (Not a test's popup: whoever is at the Mac meanwhile switches apps as they please.)
                MainActor.assumeIsolated { if self?.ignoresRealInput != true { self?.popup.close() } }
            }
        }
    }

    /// Listens to the keyboard and the pointer. Called again once Accessibility access has been
    /// granted: monitors registered before that may never be sent the keyboard's events.
    func watchInput() {
        monitors.forEach { NSEvent.removeMonitor($0) }
        monitors = []
        let global: NSEvent.EventTypeMask = [.flagsChanged, .mouseMoved, .leftMouseDragged, .keyDown,
                                             .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel]
        if let m = NSEvent.addGlobalMonitorForEvents(matching: global, handler: { [weak self] e in
            MainActor.assumeIsolated { self?.handle(e) }
        }) { monitors.append(m) }
        // The same events while one of our own windows is key or under the pointer.
        if let m = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged, .mouseMoved, .leftMouseDown, .rightMouseDown,
                                                               .otherMouseDown, .scrollWheel],
                                                    handler: { [weak self] e in
            MainActor.assumeIsolated { self?.handle(e) }
            return e
        }) { monitors.append(m) }
        if let m = NSEvent.addMainMonitor(matching: .keyDown, handler: { [weak self] e in
            guard let self else { return e }
            guard e.window === self.popup.panel else {
                // Typed in the dictionary window or the settings: a key like one typed in any other app
                // (⌥← or ⌥⌫ in the search field is no lookup of the word under the pointer).
                if self.simulatedPID == nil, !self.ignoresRealInput, !self.isCaptureKey(e) { self.keyDown() }
                return e
            }
            let cmd = e.shortcutModifiers == .command
            // (Pinyin on its way to characters: its keys are the input method's — Esc gives the pinyin up, the arrows
            // go through the characters offered —, not the popup's. Esc closed the box, the pinyin kept in it.)
            if !e.modifierFlags.contains(.command), let editor = self.popup.panel.firstResponder as? NSTextView, editor.hasMarkedText() { return e }
            // ⌥↑ / ⌥↓: the dictionary before or after the one being read, as in the window (before the search field
            // turns them into caret moves). The ⌥ was a shortcut's, not a press that looks up the word under the pointer.
            if e.modifierFlags.intersection([.option, .command, .control, .shift]) == .option, e.keyCode == 126 || e.keyCode == 125,
               self.popup.result != nil {
                for i in self.taps.indices { self.taps[i].disturbed() }
                if self.heldSince != nil { self.interrupted = true }
                self.popup.jumpSection(e.keyCode == 125 ? 1 : -1)
                return nil
            }
            // (Esc closes the list of words under the search field first, when it is open.)
            if e.keyCode == 53, self.popup.dismissSuggestions() { return nil }
            if e.keyCode == 53 || (cmd && e.shortcutKey == "w") { self.popup.close(); return nil }
            // Its other ⌘ keys here too (text size, copying): as shortcuts it would never see them (`performEditShortcut`).
            guard e.shortcutModifiers.contains(.command) else { return e }
            return self.popup.handleKey(e) || self.popup.panel.performEditShortcut(e) ? nil : e
        }) { monitors.append(m) }
    }

    private func handle(_ e: NSEvent) {
        guard simulatedPID == nil, !ignoresRealInput else { return }
        switch e.type {
        case .flagsChanged: flagsChanged(e.modifierFlags)
        case .mouseMoved, .leftMouseDragged: mouseMoved()
        case .keyDown: if !isCaptureKey(e) { keyDown() }
        case .leftMouseDown, .rightMouseDown, .otherMouseDown: mouseDown()
        case .scrollWheel: scrolled()
        default: break
        }
    }

    private var triggers: [CaptureTrigger] { CaptureTrigger.all }
    private var trigger: CaptureTrigger { triggers[active] }
    /// The language the key of this press says.
    private var pressLanguage: String? { CaptureTrigger.language(ofKey: active, among: triggers) }
    /// Tests: the language the last key pressed said.
    var keyLanguage: String? { pressLanguage }

    private var modifierHeld: Bool {
        switch trigger.kind {
        case .hold(let m), .double(let m): return modifiers().intersection(Self.modifierMask) == m.flags
        case .key, .off: return false
        }
    }

    /// While a shortcut is being recorded in the settings no key looks anything up; after it, the
    /// trigger is whatever it has been set to.
    private func suspend(_ on: Bool) {
        suspended = on
        if on { heldSince = nil; interrupted = true }
        taps = taps.map { _ in CaptureTrigger.DoubleTap() }
        updateHotKey()
    }

    /// A key shortcut is a system-wide hot key for as long as it is a trigger.
    private func updateHotKey() {
        captureKeys.forEach { $0.unregister() }
        captureKeys = []
        // (A test presses it through the debug channel: its instance takes no key from the user.)
        guard !suspended, ProcessInfo.processInfo.environment["MOT_HOTKEY"] != "none" else { return }
        for (i, t) in triggers.enumerated() {
            guard case .key(let spec) = t.kind, let key = HotKey(spec, handler: { [weak self] in self?.hotKeyPressed(i) }) else { continue }
            captureKeys.append(key)
        }
    }

    /// A trigger's own key, where the system hands it to the monitors as well: no key "typed elsewhere".
    private func isCaptureKey(_ e: NSEvent) -> Bool {
        triggers.contains { t in
            guard case .key(let spec) = t.kind, let (code, mods) = HotKey.parse(spec) else { return false }
            return UInt32(e.keyCode) == code && HotKey.carbon(e.modifierFlags) == mods
        }
    }

    // MARK: Events (internal: the debug channel feeds simulated ones)

    /// The user's pause (the menu bar's icon): no key looks anything up until it is taken off again.
    var paused = false { didSet { if paused { heldSince = nil; interrupted = true; popup.close() } } }

    func flagsChanged(_ flags: NSEvent.ModifierFlags) {
        let now = flags.intersection(Self.modifierMask)
        defer { lastFlags = now }
        guard !suspended, !paused else { return }
        let keys = triggers
        // The press under way is over once what is held is no longer its trigger.
        var tapped = false
        if heldSince != nil {
            switch keys[active].kind {
            case .hold(let m), .double(let m):
                if now != m.flags {
                    heldSince = nil
                    // Another modifier joined: a shortcut. (Letting go of one of several is letting go.)
                    if !now.subtracting(m.flags).isEmpty { interrupted = true; dropPending() }
                    // ⌘ let go before its wait was over: a tap looks up too, as every other key's does.
                    else if holdsCommand { tapped = armCommand() }
                }
            case .key, .off:
                heldSince = nil
            }
        }
        // While the quick lookup is open, ⌘ and ⌥ are keys of what is typed there (⌘V, ⌥E for an accent), and the
        // pointer lies anywhere on the screen: no press looks up the word under it — but a word of the entry in the
        // box itself. (Before there is one, the box's rows are what it offers, not words to look up.)
        if popup.isQuick, popup.isQuickEmpty || !popup.panel.frame.contains(pointer()) { return }
        let time = ProcessInfo.processInfo.systemUptime
        for (i, key) in keys.enumerated() {
            switch key.kind {
            case .hold(let m):
                // (Nor is the tail of a tapped chord, ⇧⌘ → ⌘: it would drop the lookup just asked for.)
                guard now == m.flags, heldSince == nil, !tapped else { continue }
                active = i
                // The tail of a chord (⌘⌥ → ⌥) is not a press of its own.
                beginPress(clean: lastFlags.subtracting(m.flags).isEmpty)
            case .double(let m):
                // From its second tap on it is a press like any other: held, the popup follows the pointer.
                guard taps[i].flags(isTrigger: now == m.flags, isEmpty: now.isEmpty, at: time), heldSince == nil else { continue }
                active = i
                beginPress(clean: true)
            case .key, .off:
                break
            }
        }
    }

    private func beginPress(clean: Bool) {
        press += 1
        heldSince = Date()
        interrupted = !clean
        keyDownsAtPress = Self.keyDownCount
        commandArmed = false
        startWatchdog()
        guard clean else { return }
        guard holdsCommand else { requestCapture(at: pointer(), fresh: true); return }
        let tag = press
        Timer.scheduledTimer(withTimeInterval: Self.commandArmDelay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, tag == self.press, self.heldSince != nil else { return }
                self.armCommand()
            }
        }
    }

    /// The lookup of a press of ⌘, once: when it has been held long enough, or when it is let go before that.
    /// Not if anything else was pressed or clicked meanwhile — it was a shortcut.
    @discardableResult
    private func armCommand() -> Bool {
        guard !commandArmed, !interrupted else { return false }
        if otherKeySincePress { interrupted = true; return false }
        commandArmed = true
        requestCapture(at: pointer(), fresh: true)
        return true
    }

    /// The press under way is of ⌘ (alone or with others) held.
    private var holdsCommand: Bool {
        if case .hold(let m) = trigger.kind { return m.flags.contains(.command) }
        return false
    }

    /// Every key pressed on the Mac, counted by the system — those of shortcuts that never reach an app too.
    private static var keyDownCount: UInt32 { CGEventSource.counterForEventType(.combinedSessionState, eventType: .keyDown) }
    private var keyDownsAtPress: UInt32 = 0
    /// A key was pressed since the trigger was: it was a shortcut. (Not in tests: their input is simulated.)
    private var otherKeySincePress: Bool {
        simulatedPID == nil && !ignoresRealInput && Self.keyDownCount != keyDownsAtPress
    }

    /// The capture shortcut: one lookup at the pointer for each press. Nothing is held, so the
    /// popup does not follow the pointer; it stays until the pointer leaves it.
    /// - Parameter index: which trigger's (tests: the first that is a shortcut).
    func hotKeyPressed(_ index: Int? = nil) {
        let keys = triggers
        let isKey = { (t: CaptureTrigger) -> Bool in if case .key = t.kind { return true } else { return false } }
        guard !suspended, !paused, let i = index ?? keys.firstIndex(where: isKey), keys.indices.contains(i), isKey(keys[i]) else { return }
        active = i
        press += 1
        heldSince = nil
        interrupted = false
        requestCapture(at: pointer(), fresh: true)
    }

    func mouseMoved() {
        let p = pointer()
        guard hypot(p.x - lastPoint.x, p.y - lastPoint.y) >= 1 else { return }
        lastPoint = p
        if popup.isVisible, popup.panel.frame.contains(p) { cancelClose(); return }
        if heldSince != nil, modifierHeld, !interrupted {
            requestCapture(at: p)
            return
        }
        if popup.isVisible, !popup.keepAliveRegion.contains(p) { scheduleClose() } else { cancelClose() }
    }

    func keyDown() {
        for i in taps.indices { taps[i].disturbed() }
        if heldSince != nil { interrupted = true }
        if popup.isPending { popup.close(); return }
        guard popup.isVisible, !popup.panel.isKeyWindow else { return }
        popup.close()
    }

    /// The key pressed last is no longer a lookup: the quick lookup opens. With ⌥ the key that looks words up and ⌥Space
    /// the box's shortcut, the ⌥ comes first and the word under the pointer is being read when the box opens: what that
    /// reading comes back with is not shown, and closes nothing (`isStale`). (The box went a moment after it had opened
    /// — a second, where the screen had to be read — whenever the pointer was on no word.)
    func giveUpPress() {
        for i in taps.indices { taps[i].disturbed() }
        press += 1
        interrupted = true
        queuedPoint = nil
        queuedFresh = false
    }

    /// What was read is for a press that is no longer the one to answer: another came since, or it turned out a
    /// shortcut's. (A test's own readings are always answered.)
    private func isStale(_ context: Context) -> Bool { !context.force && (context.tag != press || interrupted) }

    func mouseDown() {
        for i in taps.indices { taps[i].disturbed() }
        if heldSince != nil { interrupted = true }
        if popup.isPending { popup.close(); return }
        guard popup.isVisible, !popup.panel.frame.contains(pointer()) else { return }
        popup.close()
    }

    /// The trigger key turned out to be part of a shortcut (a key, a click or another modifier came) while
    /// the popup was on its way: its page is still being laid out, and would show it a moment later.
    private func dropPending() { if popup.isPending { popup.close() } }

    func scrolled() {
        for i in taps.indices { taps[i].disturbed() }
        // (The quick lookup hangs from the menu bar, not from a word that scrolls away.)
        guard !(popup.isVisible && (popup.isQuick || popup.panel.frame.contains(pointer()))) else { return }
        if heldSince != nil { interrupted = true }
        popup.close()
    }

    /// The pointer left the popup and its word: if it is still away in 0.3 s the popup fades away (0.15 s more);
    /// back in that time, the popup stays. Not while something is typed in its search field (it is then the key
    /// window), nor while a mouse button is down (text of the popup is being selected, and the drag may leave it).
    static let leaveDelay: TimeInterval = 0.3
    private func scheduleClose() {
        guard closeTimer == nil else { return }
        closeTimer = Timer.scheduledTimer(withTimeInterval: Self.leaveDelay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.closeTimer = nil
                if !self.popup.keepAliveRegion.contains(self.pointer()), !self.popup.panel.isKeyWindow, !self.popup.isQuick,
                   NSEvent.pressedMouseButtons == 0 {
                    self.popup.fadeOut()
                }
            }
        }
    }

    private func cancelClose() { closeTimer?.invalidate(); closeTimer = nil; popup.cancelFade() }

    /// Safety net for missed events: notices a released key or a pointer that left the popup.
    private func startWatchdog() {
        guard watchdog == nil else { return }
        watchdog = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.heldSince != nil, !self.modifierHeld { self.flagsChanged(self.modifiers()) }
                if self.heldSince == nil, !self.popup.isVisible { self.stopWatchdog(); return }
                self.mouseMoved()
            }
        }
    }

    private func stopWatchdog() {
        guard heldSince == nil else { return }
        watchdog?.invalidate(); watchdog = nil
    }

    // MARK: Capture → lookup → popup

    /// Where a point is: Mot reads its own windows through the page, other apps through Accessibility.
    private enum Place { case popup, window(ArticleView), elsewhere }

    private func place(of point: CGPoint) -> Place {
        if popup.isVisible, popup.panel.frame.contains(point) { return .popup }
        if simulatedPID == nil, let article = windowArticle?(), let frame = article.screenFrame, frame.contains(point),
           let window = article.webView.window,
           NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0) == window.windowNumber { return .window(article) }
        return .elsewhere
    }

    /// - Parameters:
    ///   - point: Cocoa screen coordinates.
    ///   - fresh: the trigger key has just been pressed (as opposed to the pointer moving on while it is held).
    func requestCapture(at point: CGPoint, force: Bool = false, pid: pid_t? = nil, fresh: Bool = false, own: ArticleView? = nil) {
        // Tests name the view to read (the dictionary window may be behind another app's window).
        let only = testWindow
        let place: Place = own.map { $0 === popup.article ? .popup : .window($0) } ?? (only == nil ? self.place(of: point) : .elsewhere)
        // Inside the popup only a key press looks things up: its text must not change under a moving pointer.
        if case .popup = place, !fresh { return }
        // Over Mot's settings there is nothing to look up (their labels would be read off the screen like any picture).
        if case .elsewhere = place, only == nil, pid == nil,
           NSApp.windows.contains(where: { $0 is SettingsPanel && $0.isVisible && $0.frame.contains(point) }) {
            onTrace?(["result": "own window"])
            noText(at: point, for: nil)
            return
        }
        if busy {
            // A capture still out after this long will not come back (an app that never answers, a
            // system call that hangs): stop waiting for it, or no key press would be looked at again.
            // It may still be holding the queue, so the work goes to a new one.
            guard Date().timeIntervalSince(busySince) > Self.patience else {
                queuedPoint = point
                queuedFresh = queuedFresh || fresh
                return
            }
            queue = DispatchQueue(label: "mot.capture", qos: .userInteractive)
            queuedPoint = nil
            queuedFresh = false
            onTrace?(["result": "abandoned"])
        }
        busy = true
        busySince = Date()
        let tag = press
        let axPoint = ScreenGeometry.toAX(point)
        let dicts = library.popupDictionaries
        let engine = self.engine
        let context = Context(point: point, dicts: dicts, force: force, fresh: fresh, tag: tag, inPlace: false, language: pressLanguage)

        switch place {
        case .popup:
            var here = context
            here.inPlace = true
            readOwn(popup.article, at: axPoint, context: here)
            return
        case .window(let article):
            readOwn(article, at: axPoint, context: context)
            return
        case .elsewhere:
            break
        }

        let capture = axCapture
        let targetPID = pid ?? simulatedPID
        // Simulated input never reads the screen.
        let allowOCR = force || simulatedPID == nil
        let langs = OCRCapture.languages(of: dicts)
        let popupWindow = CGWindowID(popup.panel.windowNumber)
        let late = debugCaptureDelay
        queue.async {
            if late > 0 { Thread.sleep(forTimeInterval: late) }
            let t0 = Date()
            // Text the user selected and then asked about (never through the clipboard).
            var unplaced: AccessibilityCapture.Selection?
            // (Only a key press can be about the selection: the pointer moving on with the key held never asks.)
            let selected: AccessibilityCapture.Selection?
            if !fresh { selected = nil }
            else if let only { selected = capture.selection(pid: only.pid, windowTitle: only.title) }
            else { selected = capture.selection() }
            // (Simulated input reads no selection, except a test's own window's when a press is confined to it.)
            if fresh, targetPID == nil || only != nil, let s = selected, Self.isAskable(selection: s.text) {
                if let bounds = s.bounds {
                    if bounds.insetBy(dx: -24, dy: -24).contains(axPoint) {
                        DispatchQueue.main.async {
                            MainActor.assumeIsolated { self.lookupSelection(s.text, bounds: bounds, bundleID: s.bundleID, context: context) }
                        }
                        return
                    }
                } else {
                    // The app says what is selected but not where (a Chromium page): whether the pointer
                    // is on it shows once the screen has been read.
                    unplaced = s
                }
            }
            let result = only.map { capture.capture(at: axPoint, pid: $0.pid, windowTitle: $0.title) } ?? capture.capture(at: axPoint, pid: targetPID)
            let tCapture = Date().timeIntervalSince(t0)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    switch result {
                    case .text(let c):
                        self.lookup(c, engine: engine, captureTime: tCapture, context: context)
                    case .secure:
                        self.finish(trace: ["result": "secure"]); if !self.isStale(context) { self.popup.close() }
                    case .none:
                        // (A password manager's window that Accessibility could not read is not read off the screen either.)
                        if allowOCR, AccessibilityCapture.secretsWindow(at: axPoint, excluding: [popupWindow]) {
                            self.finish(trace: ["result": "secure"]); if !self.isStale(context) { self.popup.close() }; return
                        }
                        if allowOCR, !force, !OCRCapture.hasPermission, !UserDefaults.standard.bool(forKey: "askedScreenCapture") {
                            // Text Accessibility can't read (PDF pages, images): OCR needs screen access. Ask once.
                            UserDefaults.standard.set(true, forKey: "askedScreenCapture")
                            CGRequestScreenCaptureAccess()
                        }
                        guard allowOCR, OCRCapture.hasPermission else {
                            self.finish(trace: ["result": "none", "captureMs": tCapture * 1000]); self.noText(at: point, for: context); return
                        }
                        let ocr = self.ocr
                        Task {
                            let t1 = Date()
                            let c = await ocr.capture(at: axPoint, excludingWindows: [popupWindow], languages: langs, onlyWindow: only)
                            let tOCR = Date().timeIntervalSince(t1)
                            if let c, let s = unplaced, Sentence.selection(s.text, holds: c.text, offset: c.offset) {
                                let place = c.wordRect ?? CGRect(x: axPoint.x - 20, y: axPoint.y - 8, width: 40, height: 16)
                                self.lookupSelection(s.text, bounds: place, bundleID: s.bundleID, context: context, placedBy: "screen")
                            } else if let c {
                                self.lookup(c, engine: engine, captureTime: tCapture + tOCR, context: context)
                            } else {
                                self.finish(trace: ["result": "none", "ocrMs": tOCR * 1000]); self.noText(at: point, for: context)
                            }
                        }
                    }
                }
            }
        }
    }

    /// One capture request on its way to the popup.
    private struct Context {
        let point: CGPoint
        let dicts: [MotDictionary]
        let force: Bool
        let fresh: Bool
        let tag: Int
        /// The result replaces what the popup shows, where it is (a word looked up inside the popup).
        var inPlace: Bool
        /// The language the key pressed says (nil: the text is looked at to tell).
        let language: String?
    }

    /// A selection worth looking up or translating: some letters, not a page of text.
    nonisolated private static func isAskable(selection: String) -> Bool { AI.isAskable(selection) }

    /// The popup or the dictionary window: the selection there if the pointer is on it, else the word under the pointer.
    private func readOwn(_ article: ArticleView, at axPoint: CGPoint, context: Context) {
        let t0 = Date()
        let readWord = { [weak self] in
            article.captureWord(at: context.point) { c in
                guard let self else { return }
                if let c {
                    self.lookup(c, engine: self.engine, captureTime: Date().timeIntervalSince(t0), context: context)
                } else {
                    self.finish(trace: ["result": "none", "source": "own"])
                    // A press on an empty part of the popup asks about the word it shows, in its sentence.
                    if context.inPlace, context.fresh { self.askInContext(context) } else { self.noText(at: context.point, for: context) }
                }
            }
        }
        guard context.fresh else { readWord(); return }
        article.selectedText { [weak self] sel in
            guard let self else { return }
            if let sel, sel.bounds.insetBy(dx: -24, dy: -24).contains(axPoint), Self.isAskable(selection: sel.text) {
                self.lookupSelection(sel.text, bounds: sel.bounds, bundleID: Bundle.main.bundleIdentifier, context: context)
            } else {
                readWord()
            }
        }
    }

    /// What a lookup of text on screen says about the language being read.
    /// - Parameter said: the language the key pressed said (the text then tells nothing about what is being read).
    private func remember(_ result: LookupResult?, hint: String?, said: String?, in trace: inout [String: Any]) {
        if let hint { trace["hint"] = hint }
        if let said { trace["key"] = said }
        guard let result, let language = result.language else { return }
        trace["language"] = language
        trace["languageKnown"] = result.languageIsKnown
        if result.languageIsKnown, said == nil { recentLanguage = language }
    }

    /// Nothing to read where the key was pressed: the popup of the word before goes. (Not for a press given up
    /// meanwhile, and never the quick lookup's box: that is not a word's popup.)
    private func noText(at point: CGPoint, for context: Context?) {
        if let context, isStale(context) { return }
        if popup.isVisible, !popup.isQuick, !popup.keepAliveRegion.contains(point) { popup.close() }
    }

    private func lookup(_ c: CapturedText, engine: LookupEngine, captureTime: TimeInterval, context: Context) {
        guard let word = c.word else { finish(trace: ["result": "no word"]); return }
        // (The same word under the other language's key is another lookup, not a question about this one.)
        let key = "\(c.source.rawValue)|\(c.bundleID ?? "")|\(c.text.hashValue)|\(word.range.location)|\(context.language ?? "")"
        wordKey = key
        // (Pressed again on it once a link has led to another entry: the word's own entry comes back.)
        if key == currentKey, popup.isVisible ? showsPresented || !context.fresh : !context.force {
            finish(trace: ["result": "same word", "word": word.text])
            // The key pressed again on the word the popup shows: what does it mean in this sentence?
            if context.fresh, popup.isVisible { askInContext(context, read: c) }
            return
        }
        let anchor = context.inPlace ? popup.anchor
            : c.wordRect.map(ScreenGeometry.toCocoa) ?? CGRect(origin: pointer(), size: .zero).insetBy(dx: -2, dy: -9)
        let dicts = context.dicts
        let said = context.language
        let hint = said == nil ? recentLanguage : nil
        queue.async {
            let t0 = Date()
            // (Read off a picture, a capital I may have been taken for a small l: see `lookup(recognized:)`.)
            let result = c.source == .ocr ? engine.lookup(recognized: c.text, offset: c.offset, in: dicts, hint: hint, language: said)
                                          : engine.lookup(text: c.text, offset: c.offset, in: dicts, hint: hint, language: said)
            let tLookup = Date().timeIntervalSince(t0)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    var trace: [String: Any] = ["word": word.text, "source": c.source.rawValue, "bundle": c.bundleID ?? "",
                                                "captureMs": captureTime * 1000, "lookupMs": tLookup * 1000,
                                                "context": c.text, "offset": c.offset]
                    self.remember(result, hint: hint, said: said, in: &trace)
                    // A word no dictionary of its language has as written: what the Mac's spelling takes it for. (Not for a
                    // press already given up: a shortcut, another press. That takes a few lookups.)
                    let stale = !context.force && (context.tag != self.press || self.interrupted || self.otherKeySincePress)
                    let spelt = stale ? nil : self.spelt(result, word, read: c, said: said, dicts: dicts, engine: engine)
                    if case .sure(let r)? = spelt {
                        trace["result"] = "guessed"
                        trace["headword"] = r.headword
                        trace["guesses"] = r.guesses
                        trace["chinese"] = r.hasChinese
                        self.finish(trace: trace)
                        self.displayFound(r, word: word.text, anchor: anchor, key: key, capture: c, context: context)
                        return
                    }
                    guard var result else {
                        trace["result"] = "not found"
                        var unsure: Spelling.Guesses?
                        if case .unsure(let g)? = spelt { unsure = g; trace["guesses"] = g.words }
                        self.finish(trace: trace)
                        if !self.askAboutUnknown(c, word: word.text, guesses: unsure, anchor: anchor, key: key, context: context),
                           !self.isStale(context), !context.force, self.popup.isVisible, !self.popup.isQuick,
                           !self.popup.keepAliveRegion.contains(self.pointer()) { self.popup.close() }
                        return
                    }
                    if case .offered(let g)? = spelt { result.guesses = g; trace["guesses"] = g }
                    trace["result"] = "found"
                    trace["headword"] = result.headword
                    trace["sections"] = result.sections.map { "\($0.dictionary.title): \($0.articles.map(\.headword).joined(separator: ", "))" }
                    trace["chinese"] = result.hasChinese
                    self.finish(trace: trace)
                    self.displayFound(result, word: word.text, anchor: anchor, key: key, capture: c, context: context)
                }
            }
        }
    }

    /// Claude answers in Chinese: where none of the dictionaries that have the word explains it in Chinese (only an
    /// English–English or a French–English entry), Claude is asked at once, in a card above the entries — what a
    /// second press of the key would otherwise be needed for. (GPT answers in English, as those entries do: it is
    /// asked only about what no dictionary has.) (Whose key it is is known without the Keychain: with GPT's, nothing
    /// more is looked at.)
    private func asksAtOnce(_ result: LookupResult) -> Bool {
        AI.provider == .anthropic && !result.hasChinese && assistant?.isConfigured == true
    }

    /// The word the AI is asked about, for a word read as `read` whose page shows `shown`: the page's, where it is the
    /// word in capitals the read one was taken for ("AI", read off a picture as "Al": see `lookup(recognized:)`);
    /// else the word as read.
    private static func asked(_ read: String, shown: LookupResult) -> String {
        LookupEngine.capitalsReading(of: read) == shown.headword ? shown.headword : read
    }

    private func displayFound(_ result: LookupResult, word: String, anchor: CGRect, key: String, capture c: CapturedText, context: Context) {
        let asked = result.headword.contains(" ") ? result.headword : Self.asked(word, shown: result)
        guard asksAtOnce(result), Self.isAskable(word: asked) else {
            display(result, anchor: anchor, key: key, capture: c, context: context)
            return
        }
        let language = ArticleView.askedLanguage(of: result)
        let task: (CapturedText) -> AI.Task = { c in
            let sentence = Sentence.around(c.text, offset: c.offset)
            return .word(asked, sentence: Sentence.wordCount(sentence) >= 3 ? c.sentenceAsked : nil, language: language)
        }
        // (The pointer moved here with the key held: asked only once the word has stayed. Words it passes over are not.)
        display(result, anchor: anchor, key: key, capture: c, context: context, ai: task(c), top: true, widen: task,
                settle: context.fresh ? 0 : Self.restDelay)
    }

    /// - Parameter top: the answer goes above entries that are shown at once; the question itself still waits.
    /// - Parameter widen: the question again, once the lines around the word have been read in full.
    private func display(_ result: LookupResult, anchor: CGRect, key: String, capture: CapturedText?, context: Context,
                         ai task: AI.Task? = nil, empty: String? = nil, top: Bool = false, widen: ((CapturedText) -> AI.Task)? = nil,
                         settle: TimeInterval = 0) {
        if !context.force {
            guard context.tag == press, !interrupted else { return }
            if otherKeySincePress { interrupted = true; return }
            // A question to GPT waits a little longer than a dictionary popup: ⌥ may still turn out to be a shortcut.
            // (Entries with the room for an answer above them show at once: the question waits, not they.)
            let delay = max(task == nil || top ? Self.showDelay : Self.askDelay, holdsCommand ? Self.commandShowDelay : 0)
            if let since = heldSince, delay - Date().timeIntervalSince(since) > 0 {
                // Too early to tell a lookup from a shortcut: wait (a clean tap also shows).
                Timer.scheduledTimer(withTimeInterval: delay - Date().timeIntervalSince(since), repeats: false) { [weak self] _ in
                    MainActor.assumeIsolated {
                        guard let self, context.tag == self.press, !self.interrupted else { return }
                        if self.otherKeySincePress { self.interrupted = true; return }
                        self.present(result, anchor: anchor, key: key, capture: capture, ai: task, empty: empty, top: top, widen: widen, settle: settle)
                    }
                }
                return
            }
        }
        present(result, anchor: anchor, key: key, capture: capture, ai: task, empty: empty, top: top, widen: widen, settle: settle)
    }

    /// What the Mac's spelling makes of a word read.
    private enum Spelt {
        /// Surely meant as another word: its entries, under the word as written.
        case sure(LookupResult)
        /// No dictionary has it, and no guess is sure: they are offered over what GPT says.
        case unsure(Spelling.Guesses)
        /// Only an English–English or a French–English dictionary has it ("wich"): its entry stands, the guesses under it.
        case offered([String])
    }

    /// The spelling is asked about a word no dictionary has as written ("recieve"), one only another language's
    /// dictionaries have ("tres" read as French: Webster's English tres), one they have only with other accents ("eleve":
    /// élevé), one only an English–English or French–English dictionary has ("wich", which the spelling does not know),
    /// and one found as another word that the spelling does not know ("thier", found as thy).
    /// Not about a word read in Dico's own pages, nor in a text of another language than the key's: the key was the wrong
    /// one, or the word is that language's.
    private func spelt(_ result: LookupResult?, _ word: TextSpan, read c: CapturedText, said: String?, dicts: [MotDictionary],
                       engine: LookupEngine) -> Spelt? {
        guard c.bundleID != Bundle.main.bundleIdentifier else { return nil }
        let all = Array(Set(dicts.map(Spelling.wordLanguage(of:)).filter { !$0.isEmpty })).sorted()
        let sentence = { Morphology.confidentLanguage(of: Sentence.around(c.text, offset: c.offset), allowed: all).map { String($0.prefix(2)) } }
        // (No key's language — one key is off: the sentence's, where it is plain, as a key's would be; else them all.)
        let plain = said == nil ? sentence() : nil
        let keys = said.map { [String($0.prefix(2))] } ?? plain.map { [$0] } ?? all
        var languages = keys
        enum Way { case notFound, otherLanguage, otherAccents, onlyExplained, otherWord }
        let way: Way
        if let result {
            let theirs = Set(result.sections.compactMap { ArticleView.language(of: $0, in: result).map { String($0.prefix(2)) } })
            let itself = Fold.key(result.headword) == Fold.key(word.text) && !result.headword.contains(" ")
            if theirs.isDisjoint(with: languages) { way = .otherLanguage }
            else if itself, result.headword.compare(word.text, options: .caseInsensitive) != .orderedSame { way = .otherAccents }
            else if itself, !result.sections.contains(where: { $0.dictionary.languages.contains { $0.hasPrefix("zh") } }) {
                way = .onlyExplained
            } else if !itself, !result.headword.contains(" ") {
                way = .otherWord
                // (A slip of typing in the language of the word it was found as.)
                languages = languages.filter(theirs.contains)
            }
            else { return nil }
        } else { way = .notFound }
        let others = all.filter { !languages.contains($0) }
        let read = said == nil ? plain : sentence()
        if let read, !keys.contains(read) { return nil }
        // (Found as another word: the entry found stands, unless the spelling corrects it as a slip of typing — looked
        // for before anything is looked up.)
        var slips: [String] = []
        if way == .otherWord {
            slips = Spelling.slips(for: word.text, at: word.range, in: c.text, languages: languages, unless: others)
            guard !slips.isEmpty else { return nil }
        }
        // (Each guess's entries, as looked up to tell them apart: the sure one's are shown.)
        var found: [String: LookupResult] = [:]
        guard let g = Spelling.guesses(for: word.text, at: word.range, in: c.text, languages: languages,
                                       unless: way == .notFound || way == .otherWord ? others : [],
                                       resolve: { guess, l in
                                           let r = engine.lookup(selection: guess, in: dicts, hint: l, language: said)
                                           found[guess] = r
                                           return r?.headword
                                       })
        else { return nil }
        let accents = g.sure.map { Fold.key($0) == Fold.key(g.written) } ?? false
        switch way {
        case .onlyExplained:
            // (Its entry stands. Offered: a word one letter off — "wich": which.)
            let near = g.words.filter { Spelling.distance(Fold.key($0), Fold.key(g.written)) <= 1 }
            return near.isEmpty ? nil : .offered(near)
        case .otherLanguage where !accents:
            // (Too little text to tell its language, or a word of that other language — "merci" read with ⌘ in an English
            // sentence: its entry stands. Only the same letters with other accents are sure then: "tres", très.)
            if read == nil || Spelling.knows(g.written, in: others) { return nil }
        case .otherWord:
            // (Found as another word by a rule of its endings — "thier" as thy, as "happier" is happy: the slip corrected,
            // where it is the sure guess and opens another entry, is shown in its place, "their"; else the entry found
            // stands.)
            guard let sure = g.sure, slips.contains(sure), let r = found[sure], let shown = result,
                  Fold.key(r.headword) != Fold.key(shown.headword) else { return nil }
        default:
            break
        }
        guard let sure = g.sure, var r = found[sure] ?? engine.lookup(selection: sure, in: dicts, hint: said, language: said) else {
            if way == .notFound { return .unsure(g) }
            // (Only another language's dictionaries have it, and that language's spelling does not know it either —
            // "aple" read as English: a French abbreviation. That entry stands; the guesses are offered under it.)
            if way == .otherLanguage { return .offered(g.words) }
            return nil
        }
        r.asWritten = g.written
        r.guesses = g.words
        r.picked = sure
        return .sure(r)
    }

    /// What the popup says when no dictionary has the word (the website's link follows it).
    var notFound: String { library.popupDictionaries.isEmpty ? Self.noDictionaries(in: library, popup: true) : "Not in your dictionaries" }
    /// No dictionary to look in: none on the list yet (one is to be imported), none of them switched on (in the
    /// settings), or none that can be opened (the list says which file is gone) — the page says which of the three.
    static func noDictionaries(in library: Library, popup: Bool) -> String {
        switch library.absence(inPopup: popup) {
        case .off?: return "No dictionaries switched on"
        case .unavailable?: return "Dictionaries unavailable"
        default: return "No dictionaries yet"
        }
    }

    /// A word typed in the popup's search field that no dictionary has, or one found as another word by a rule of its
    /// endings though the spelling knows no such word (`found`: "thier", found as thy): the spelling's guesses, as the
    /// window has them, and the entries of the one sure enough to be shown in its place (for a word found as another,
    /// only a slip of typing corrected that opens another entry).
    private func typedGuesses(_ text: String, found shown: LookupResult? = nil, said: String?, dicts: [MotDictionary],
                              engine: LookupEngine) -> (guesses: Spelling.Guesses, sure: LookupResult?)? {
        guard !text.contains(" ") else { return nil }
        let all = Array(Set(dicts.map(Spelling.wordLanguage(of:)).filter { !$0.isEmpty })).sorted()
        var languages = said.map { [String($0.prefix(2))] } ?? all
        var slips: [String] = []
        if let shown {
            guard !shown.headword.contains(" "), Fold.key(shown.headword) != Fold.key(text) else { return nil }
            let theirs = Set(shown.sections.compactMap { ArticleView.language(of: $0, in: shown).map { String($0.prefix(2)) } })
            languages = languages.filter(theirs.contains)
            slips = Spelling.slips(for: text, languages: languages, unless: all.filter { !languages.contains($0) })
            guard !slips.isEmpty else { return nil }
        }
        var found: [String: LookupResult] = [:]
        guard let g = Spelling.guesses(for: text, languages: languages, resolve: { guess, l in
            let r = engine.lookup(selection: guess, in: dicts, hint: l, language: said)
            found[guess] = r
            return r?.headword
        }) else { return nil }
        guard let sure = g.sure, shown == nil || slips.contains(sure), var r = found[sure],
              shown.map({ Fold.key($0.headword) != Fold.key(r.headword) }) ?? true
        else { return shown == nil ? (g, nil) : nil }
        r.asWritten = g.written; r.guesses = g.words; r.picked = sure
        return (g, r)
    }

    /// What a result is about, as keys: its headword and query, those of its other reading (the word in a phrase),
    /// the other forms offered beside it, and a misspelt word as written.
    private static func subject(of r: LookupResult) -> Set<String> {
        var words = [r.headword, r.query] + r.otherForms + [r.asWritten ?? ""]
        for a in r.alternatives { words += [a.headword, a.query] + a.otherForms }
        return Set(words.map(Fold.key).filter { !$0.isEmpty })
    }

    /// The popup still shows (or is about to show) what it was opened about: no link has led to another entry since.
    /// (Another guess picked for a misspelt word is still about the word read.)
    private var showsPresented: Bool {
        guard let shown = popup.latestResult else { return false }
        return presentedSubject.contains(Fold.key(shown.headword))
            || shown.asWritten.map { presentedSubject.contains(Fold.key($0)) } == true
    }

    private func present(_ result: LookupResult, anchor: CGRect, key: String, capture: CapturedText?, ai task: AI.Task? = nil,
                         empty: String? = nil, top: Bool = false, widen: ((CapturedText) -> AI.Task)? = nil, settle: TimeInterval = 0) {
        // (Looked up from the quick lookup's field, which has been typed in since: the box is about what is typed now.)
        if popup.typedOver { return }
        currentKey = key
        currentCapture = capture
        presentedSubject = Self.subject(of: result)
        cancelClose()       // (set for the popup before this one: it would close this one on its way)
        startWatchdog()
        guard let task, let assistant else { popup.show(result, anchor: anchor, empty: empty); return }
        popup.show(result, anchor: anchor, empty: empty, ai: assistant.placeholder(for: task, top: top))
        guard top else {
            guard let capture, let widen else { assistant.ask(task, in: popup.article); return }
            // (A word no dictionary has: the popup is up; its question goes with the lines around the word read in full.)
            withItsLines(capture) { [weak self] wider in
                guard let self, self.currentKey == key, self.popup.isVisible || self.popup.isPending, self.showsPresented else { return }
                assistant.ask(widen(wider), in: self.popup.article)
            }
            return
        }
        // The entries are there at once, with the room for the answer above them. The question goes when the key
        // has been down long enough not to be a shortcut (and the word shown long enough, where the pointer moved
        // onto it), and with the lines around the word read in full.
        let shown = Date()
        let send: @MainActor (AI.Task) -> Void = { [weak self] t in
            guard let self else { return }
            let wait = max(settle - Date().timeIntervalSince(shown), self.heldSince.map { Self.askDelay - Date().timeIntervalSince($0) } ?? 0, 0)
            Timer.scheduledTimer(withTimeInterval: wait, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, self.currentKey == key, self.popup.isVisible || self.popup.isPending, self.showsPresented else { return }
                    // (Passed over: the pointer went on to another word before this one had stayed. Not asked; the room
                    // left for the answer goes. Should the pointer come back to it, it is no longer "the same word":
                    // shown again, and asked once it has stayed.)
                    if settle > 0, self.wordKey != key { self.popup.article.showAI(nil); self.currentKey = nil; return }
                    assistant.ask(t, in: self.popup.article, top: true)
                }
            }
        }
        if let capture, let widen { withItsLines(capture) { send(widen($0)) } } else { send(task) }
    }

    // MARK: The popup's own search and AI

    /// Text typed into the popup's search field, and ↩: looked up in place; what no dictionary has goes to GPT.
    /// - Parameter language: of a word picked in the list under the field, where the list knows it (found by Chinese):
    ///   it opens in that language, not in the one of the word looked up before.
    func searchTyped(_ text: String, language: String? = nil) {
        press += 1
        heldSince = nil
        interrupted = false
        busy = true; busySince = Date()
        lookupSelection(text, bounds: .zero, bundleID: "popup",
                        context: Context(point: pointer(), dicts: library.popupDictionaries, force: true, fresh: true, tag: press, inPlace: true,
                                         language: language))
    }

    /// Text that stands in the popup's search field without having been looked up, and ⌘↩ (or the AI button): looked
    /// up in place, and the AI asked about it at once. `language`: of the word chosen in the list under the field.
    func askTyped(_ text: String, language: String? = nil) {
        press += 1
        heldSince = nil
        interrupted = false
        busy = true; busySince = Date()
        lookupSelection(text, bounds: .zero, bundleID: "popup",
                        context: Context(point: pointer(), dicts: library.popupDictionaries, force: true, fresh: true, tag: press, inPlace: true,
                                         language: language), ask: true)
    }

    /// The Chinese word whose page in the popup says the indexes are being made, and the language it was asked in (nil:
    /// none said).
    private var awaitingChinese: (text: String, language: String?)?

    /// An index of a dictionary's Chinese was made: the word that waited for it is looked up again.
    private func chineseIndexesChanged() {
        guard let (text, language) = awaitingChinese else { return }
        guard popup.isVisible || popup.isPending, let shown = popup.latestResult, shown.sections.isEmpty, shown.query == text else { awaitingChinese = nil; return }
        currentKey = nil
        searchTyped(text, language: language)
    }

    /// An answer asked for by hand with no key stored.
    var onNoKey: (() -> Void)?

    /// The popup's AI button (⌘↩ there): GPT on what is shown — what the word means in the sentence it was read in,
    /// when that is known; else the word itself, or a translation of what was typed.
    func askAboutShown() {
        guard let shown = popup.result else { return }
        // (Not a letter, a number, punctuation — from anywhere, key or none: its button is dimmed. D04)
        guard AI.isAskable(ArticleView.askSubject(of: shown)) else { NSSound.beep(); return }
        guard let assistant, assistant.isConfigured else {
            if let onNoKey { onNoKey() } else { NSSound.beep() }
            return
        }
        // (The sentence it was read in, only while the popup shows that word's entry: not one a link led to.)
        if let c = currentCapture, showsPresented, c.word != nil, !shown.sections.isEmpty,
           Sentence.wordCount(Sentence.around(c.text, offset: c.offset)) >= 3 {
            askInContext(Context(point: pointer(), dicts: library.popupDictionaries, force: true, fresh: false, tag: press, inPlace: true,
                                 language: nil), read: c, named: true)
            return
        }
        // (A page with no entry: where its card stands. Of a word of two languages, the page read's: "pain" on the French
        // page is bread.)
        let card = shown.sections.isEmpty ? assistant.question(in: popup.article) : nil
        assistant.ask(Self.question(from: shown, card: card, language: popup.article.askedLanguage), in: popup.article, top: card == nil, named: true)
    }

    /// What ⌘↩ asks from a page that was not read in a sentence.
    /// - Parameters:
    ///   - card: what the card of a page with no entry is about, if it has one: nothing else is there to ask about, and it
    ///     is that question once more — with the sentence the word was read in. (Asked without it, it was another question,
    ///     and the answer that was not right came back the next time the word was read there.)
    ///   - language: the one the page is read in.
    static func question(from shown: LookupResult, card: AI.Task?, language: String?) -> AI.Task {
        if shown.sections.isEmpty, let card { return card }
        // (A misspelt word: the word as written, not the guess shown for it — what GPT says about it stays over each guess.
        // An entry found by Chinese: the Chinese, not the word the dictionaries put first for it.)
        let text = ArticleView.askSubject(of: shown)
        // (An expression the dictionaries have — "look forward to" — is explained as a word is, not translated as a sentence.)
        let words = Sentence.wordCount(text)
        let single = (words <= 1 || (!shown.sections.isEmpty && words <= 6)) && !WordAt.isCJK(text)
        return single ? .word(text, sentence: nil, language: language) : .translate(text)
    }

    // MARK: Tests

    /// Tests: text as if it had just been read under the pointer with the trigger key pressed.
    /// `moved`: as if the pointer had moved onto the word with the key held (not pressed on it).
    /// `read`: as if read off a picture of the screen (text recognition), not handed over by the app.
    func debugCapture(text: String, offset: Int, anchorAX: CGRect, moved: Bool = false, read: Bool = false) {
        var c = CapturedText(text: text, offset: offset, wordRect: anchorAX, source: read ? .ocr : .accessibility, bundleID: "test")
        if read, let debugLines { c.line = debugLines.line }
        busy = true; busySince = Date()
        lookup(c, engine: engine, captureTime: 0,
               context: Context(point: pointer(), dicts: library.popupDictionaries, force: !moved, fresh: !moved, tag: press, inPlace: false,
                                language: debugLanguage))
    }

    /// Tests: every reading of the screen comes back this much later (the pointer on a picture, read off the screen:
    /// up to a second).
    var debugCaptureDelay: TimeInterval = 0

    /// Tests: the line that text "read off the screen" (`debugCapture(read:)`) is taken to be on — the sides it was cut
    /// at —, and what the lines around its word give when they are read again, and how long that takes.
    var debugLines: (line: CapturedText.Line, after: TimeInterval, wider: CapturedText?)?

    /// Tests: as if a capture had been out for `seconds` without coming back.
    func debugStall(for seconds: TimeInterval) {
        busy = true; busySince = Date().addingTimeInterval(-seconds)
        queuedPoint = nil
        queuedFresh = false
    }

    /// Tests: a selection as if the trigger key had been pressed on it.
    func debugSelection(_ text: String, boundsAX: CGRect) {
        busy = true; busySince = Date()
        lookupSelection(text, bounds: boundsAX, bundleID: "test",
                        context: Context(point: pointer(), dicts: library.popupDictionaries, force: true, fresh: true, tag: press, inPlace: false,
                                         language: debugLanguage))
    }

    // MARK: Selection

    /// - Parameter placedBy: tests: how the selection was found to be under the pointer, when the app did not say where it is.
    /// - Parameter ask: the AI is asked about it at once, whatever the dictionaries have (⌘↩ on text typed in the popup).
    private func lookupSelection(_ raw: String, bounds: CGRect, bundleID: String?, context: Context, placedBy: String? = nil,
                                 ask: Bool = false) {
        let text = raw.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        let key = "selection|\(bundleID ?? "")|\(text.hashValue)|\(context.language ?? "")"
        if !ask, key == currentKey, popup.isVisible, showsPresented { finish(trace: ["result": "same selection"]); return }
        let anchor = context.inPlace ? popup.anchor : ScreenGeometry.toCocoa(bounds)
        let engine = self.engine
        let dicts = context.dicts
        let said = context.language
        let hint = said == nil ? recentLanguage : nil
        let library = self.library
        let typed = bundleID == "popup"
        // (Selected in another app, what is not found here is translated.)
        let translated = !typed && assistant?.isConfigured == true
        awaitingChinese = nil
        queue.async {
            let t0 = Date()
            var result = engine.lookup(selection: text, in: dicts, hint: hint, language: said)
            // Chinese typed in the popup's search field: the word whose entry gives it, as the window finds it — of the
            // language the popup was called for, where there is one. (It went to the AI, or was "not in your
            // dictionaries", though the window found it.) A Chinese word selected in another app too: typed, "苹果"
            // opened "apple"; selected, it opened nothing without a key, and with one it was sent to be translated — a
            // request, and paid for, for what the dictionaries here answer (the review of e2174df, H15). A sentence
            // selected is no word: it is translated as before, the shortest too ("我不知道" opened IDK).
            var byChinese = false
            var making = false
            if result == nil, LookupEngine.isChinese(text), let word = LookupEngine.chineseWord(in: text) ?? (typed ? text : nil),
               !(translated && LookupEngine.isRemark(word)) {
                let unmade = library.isMakingChineseIndexes
                let found = engine.headwords(forChinese: word, in: dicts, limit: 6).filter(\.exact)
                // (While the indexes are being made, a word of the key's language may still come: another language's is not
                // opened in its place. "苹果" with the French key, the English index made first, opened apple.)
                if let m = LookupEngine.opened(found, language: said, hint: hint, translated: translated || unmade) {
                    result = engine.lookup(selection: m.word, in: dicts, hint: m.language, language: m.language)
                    byChinese = result != nil
                    // (What ⌘↩ on its page asks about: what was selected, or typed and asked about at once. Typed and
                    // looked up, it gave its place in the field to the word found: its page is about that word.)
                    if ask || !typed { result?.byChinese = typed ? text : word }
                }
                // (With the AI there, what no index has yet is translated now, not waited for.)
                making = result == nil && !translated && unmade
            }
            let ms = Date().timeIntervalSince(t0) * 1000
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    var trace: [String: Any] = ["selection": text, "bundle": bundleID ?? "", "lookupMs": ms]
                    self.remember(result, hint: hint, said: said, in: &trace)
                    if let placedBy { trace["placedBy"] = placedBy }
                    if byChinese { trace["byChinese"] = true }
                    // (As for a word under the pointer: with Claude, no entry in Chinese, so it is asked at once — about
                    // what was selected or typed, as written.)
                    let show: (LookupResult) -> Void = { r in
                        // (Chinese typed and asked about at once, no word of the list chosen: the Chinese itself — the first
                        // word that gives it is the list's guess, not what was asked: "能量" asked about "zip". The review of
                        // 7fa7382, A07. A word chosen comes as itself.)
                        let asked = ask && byChinese ? text : byChinese || r.headword.contains(" ") ? r.headword : text
                        if ask {
                            let expression = Sentence.wordCount(asked) <= 6 && !WordAt.isCJK(asked)
                            // (What the AI is sent from anywhere else only: not a letter, a number, punctuation — "q" typed
                            // and ⌘↩ sends nothing, as in the window and after ↩ here. Its entry, and the Mac says so —
                            // key or none: D04.)
                            guard AI.isAskable(expression ? asked : text) else {
                                self.display(r, anchor: anchor, key: key, capture: nil, context: context)
                                NSSound.beep()
                                return
                            }
                            // (Asked for by name with no key stored: the entry, and the settings at the field for one.)
                            guard self.assistant?.isConfigured == true else {
                                self.display(r, anchor: anchor, key: key, capture: nil, context: context)
                                self.onNoKey?()
                                return
                            }
                            self.display(r, anchor: anchor, key: key, capture: nil, context: context,
                                         ai: expression ? .word(asked, sentence: nil, language: ArticleView.askedLanguage(of: r)) : .translate(text), top: true)
                        } else if self.asksAtOnce(r), Sentence.wordCount(text) <= 6, Self.isAskable(word: asked) {
                            self.display(r, anchor: anchor, key: key, capture: nil, context: context,
                                         ai: .word(asked, sentence: nil, language: ArticleView.askedLanguage(of: r)), top: true)
                        } else {
                            self.display(r, anchor: anchor, key: key, capture: nil, context: context)
                        }
                    }
                    if let result {
                        // (Typed in the popup's search field, a slip of typing found as another word: the word meant, as
                        // the window and a key press on it show — "thier": their, not thy.)
                        if bundleID == "popup", let sure = self.typedGuesses(text, found: result, said: said, dicts: dicts, engine: engine)?.sure {
                            trace["result"] = "guessed"; trace["headword"] = sure.headword; trace["guesses"] = sure.guesses
                            trace["chinese"] = sure.hasChinese
                            self.finish(trace: trace)
                            show(sure)
                            return
                        }
                        trace["result"] = "found"; trace["headword"] = result.headword
                        trace["chinese"] = result.hasChinese
                        self.finish(trace: trace)
                        show(result)
                        return
                    }
                    // Typed in the popup's search field: a misspelling, as the window takes it.
                    let typed = bundleID == "popup" ? self.typedGuesses(text, said: said, dicts: dicts, engine: engine) : nil
                    if let g = typed { trace["guesses"] = g.guesses.words }
                    if let sure = typed?.sure {
                        trace["result"] = "guessed"; trace["headword"] = sure.headword
                        trace["chinese"] = sure.hasChinese
                        self.finish(trace: trace)
                        show(sure)
                        return
                    }
                    // Chinese, while the indexes of the dictionaries' Chinese are being made: the word may be in one of
                    // them. The popup says so, and looks it up again when an index is there. (Asked for by name — ⌘↩ —,
                    // the AI answers now.)
                    if making, !ask {
                        // (Made since it was looked up: the news of that came before this page was there to hear it.)
                        guard library.isMakingChineseIndexes else {
                            self.lookupSelection(raw, bounds: bounds, bundleID: bundleID, context: context, placedBy: placedBy)
                            return
                        }
                        trace["result"] = "preparing"
                        self.finish(trace: trace)
                        self.display(LookupResult(query: text, headword: text, sections: [], language: said ?? self.pressLanguage),
                                     anchor: anchor, key: key, capture: nil, context: context, empty: PanelController.preparingChinese)
                        self.awaitingChinese = (text, said)
                        return
                    }
                    // No dictionary has it: GPT explains a single word and translates anything longer; without a key, the popup
                    // says so and leads to the website. What the AI is not sent — longer than the window sends, a number,
                    // punctuation alone (`AI.isAskable`) — is not sent from here either: its page says so.
                    let configured = self.assistant?.isConfigured == true
                    // (Selected in another app, what the dictionaries do not have is sent by itself only as a word under
                    // the pointer is — letters, no digit, no "_", not too long —, and nothing with a key in it: a key, a
                    // password, an identifier selected and the trigger key held a moment — a ⌘C taken slowly — went to
                    // the AI. ⌘↩ asks all the same; typed in the popup, anything is sent.)
                    let secret = bundleID != "popup" && !ask
                        && ((Sentence.wordCount(text) <= 1 && !WordAt.isCJK(text) && !Self.isAskable(word: text))
                            || text.split(whereSeparator: { !($0.isLetter || $0.isNumber || "-_.".contains($0)) }).contains { APIKey.looksLikeKey(String($0)) })
                    guard configured, AI.isAskable(text), !secret else {
                        trace["result"] = configured ? "not asked" : "not found"
                        self.finish(trace: trace)
                        // (Typed in the popup's search field, anything: its page says so, rather than still showing the word before.)
                        guard context.inPlace || (Sentence.wordCount(text) <= 6 && !WordAt.isCJK(text)) else { return }
                        let long = text.count > AI.longestAsked
                        var shown = LookupResult(query: text, headword: long ? "" : text, sections: [], language: said ?? self.pressLanguage)
                        if !long, let g = typed?.guesses { shown.asWritten = g.written; shown.guesses = g.words }
                        self.display(shown, anchor: anchor, key: key, capture: nil, context: context,
                                     empty: long && configured ? PanelController.tooLong : self.notFound)
                        // (Asked for by name: the settings for a key only for what would be sent — "7" with no key opened
                        // them, from the quick box: D04. Nothing to send: the Mac says so.)
                        if ask { if !AI.isAskable(text) { NSSound.beep() } else if !configured { self.onNoKey?() } }
                        return
                    }
                    trace["result"] = "ask"
                    self.finish(trace: trace)
                    let single = Sentence.wordCount(text) <= 1 && !WordAt.isCJK(text)
                    let task: AI.Task = single ? .word(text, sentence: nil) : .translate(text)
                    var shown = LookupResult(query: text, headword: single ? text : "", sections: [], language: said ?? self.pressLanguage)
                    if single, let g = typed?.guesses { shown.asWritten = g.written; shown.guesses = g.words }
                    self.display(shown, anchor: anchor, key: key, capture: nil, context: context, ai: task, empty: single ? self.notFound : nil)
                }
            }
        }
    }

    // MARK: GPT

    /// A word worth asking about: letters of an alphabet, not a number, a fragment or a long identifier.
    private static func isAskable(word: String) -> Bool {
        let letters = word.filter(\.isLetter).count
        return letters >= 2 && word.count <= 40 && !word.contains(where: \.isNumber) && !word.contains("_") && !WordAt.isCJK(word)
    }

    /// No dictionary has the word: GPT explains it.
    /// Returns false when nothing is asked.
    private func askAboutUnknown(_ c: CapturedText, word: String, guesses: Spelling.Guesses? = nil, anchor: CGRect, key: String,
                                 context: Context) -> Bool {
        guard Self.isAskable(word: word) else { return false }
        var unknown = LookupResult(query: word, headword: word, sections: [], language: context.language ?? pressLanguage)
        // (The spelling's guesses, none sure enough to be shown in its place: offered over what GPT says.)
        if let guesses { unknown.asWritten = guesses.written; unknown.guesses = guesses.words }
        let shown = unknown
        // Without a key: the popup says no dictionary has it, and leads to the website.
        guard let assistant, assistant.isConfigured else {
            display(shown, anchor: anchor, key: key, capture: c, context: context, empty: self.notFound)
            return true
        }
        let task: (CapturedText) -> AI.Task = { c in
            let sentence = Sentence.around(c.text, offset: c.offset)
            return .word(word, sentence: Sentence.wordCount(sentence) >= 3 ? c.sentenceAsked : nil)
        }
        if context.fresh || context.force {
            // The popup does not wait for the lines around the word: it is up with the room for the answer, and the
            // question goes once they are read (`present`). (It waited with them — up to a second; a sentence known for
            // a piece is now waited for longer than a popup may be: G14.)
            startLines(c)
            display(shown, anchor: anchor, key: key, capture: c, context: context, ai: task(c), empty: notFound, widen: task)
        } else {
            // The pointer moved here with the key held: ask only if it rests on the word.
            let point = context.point
            Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, context.tag == self.press, !self.interrupted, self.heldSince != nil else { return }
                    let now = self.pointer()
                    guard hypot(now.x - point.x, now.y - point.y) < 6 else { return }
                    self.present(shown, anchor: anchor, key: key, capture: c, ai: task(c), empty: self.notFound, widen: task)
                }
            }
        }
        return true
    }

    /// A word with the text around it, as far as that can be had. A word read off the screen
    /// comes with the middle of the few lines the strip showed; their ends and the lines over
    /// and under them are read from the picture taken at that key press (`OCRCapture.fuller`) —
    /// here, where a sentence is about to go to GPT, and nowhere else: looking a word up does
    /// not wait for it. Text an app handed over is whole as it is.
    private func withItsLines(_ c: CapturedText, _ then: @escaping @MainActor (CapturedText) -> Void) {
        guard c.source == .ocr, c.line != nil else { then(c); return }
        let ocr = self.ocr
        let asked = Date()
        // No longer than a question may wait: a second — after that the lines are as they were first read. Where the
        // sentence so read is known for a piece (the strip cut it: "compte des circonstances avant de partir." of "Il
        // faut tenir compte…"), up to six: the question would be about another thing than the sentence, and asked again
        // with the lines read it would be a second answer to pay for. Still a piece after that, it is asked as one,
        // marked "…" (`CapturedText.sentenceAsked`). (The review of 002d542, G14.)
        let patience = c.linesPatience
        let stand = debugLines
        Task { @MainActor [weak self] in
            let wider: CapturedText?
            if let stand {
                try? await Task.sleep(nanoseconds: UInt64(min(patience, stand.after) * 1_000_000_000))
                wider = stand.after <= patience ? stand.wider : nil
            } else {
                wider = await ocr.fuller(for: c, patience: patience)
            }
            self?.onTrace?(["lines": wider == nil ? "as first read" : "read again", "linesMs": Date().timeIntervalSince(asked) * 1000,
                            "word": c.word?.text ?? "", "sentence": (wider ?? c).sentenceAsked, "patience": patience])
            then(wider ?? c)
        }
    }

    /// The lines around a word begin to be read again, for a question that is about to be asked about it: whoever
    /// waits for them later (`withItsLines`) waits for this reading.
    private func startLines(_ c: CapturedText) {
        guard c.source == .ocr, c.line != nil, debugLines == nil else { return }
        let ocr = self.ocr
        Task { _ = await ocr.fuller(for: c, patience: 0) }
    }

    /// The trigger key pressed again on the word the popup shows (or on an empty part of the
    /// popup): a card above the dictionaries says what the word means in its sentence.
    /// - Parameter read: the word as this key press read it (the picture of the screen that is kept is this press's).
    /// - Parameter named: asked for by the AI's own key or button (`Assistant.ask`): pressed again on the answer shown,
    ///   it asks anew. The trigger key pressed again does not — it is the key that looks words up.
    private func askInContext(_ context: Context, read: CapturedText? = nil, named: Bool = false) {
        guard let assistant, assistant.isConfigured, let c = read ?? currentCapture, let word = c.word,
              let shown = popup.result, !shown.sections.isEmpty, showsPresented else { return }
        // (Its lines are read while the key's delay runs.)
        var lines: CapturedText?
        var waiting: (@MainActor () -> Void)?
        withItsLines(c) { wider in
            lines = wider
            waiting?()
        }
        // (An expression's entry — "look forward to", read at "forward": the expression is asked about, as the
        // page's title says and as the answer that comes by itself is. Asked about "forward" alone, the answer was
        // about another thing than the page.)
        let target = shown.headword.contains(" ") && !LookupResult.isPageName(shown.headword) ? shown.headword
            : Self.asked(word.text, shown: shown)
        /// The room for the answer is up, the question not yet asked: the lines are being waited for.
        var held = false
        let ask = { [weak self] in
            guard let self, self.popup.isVisible, self.popup.result?.headword == shown.headword, let c = lines else { return }
            guard Sentence.wordCount(Sentence.around(c.text, offset: c.offset)) >= 3 else {
                // (Read again, no sentence around it after all: nothing is asked, and the room held for an answer goes.)
                if held { self.popup.article.showAI(nil) }
                return
            }
            assistant.ask(.context(target, sentence: c.sentenceAsked), in: self.popup.article, top: true, named: named)
        }
        let whenRead = { [weak self] (then: @escaping @MainActor () -> Void) in
            if lines != nil { then(); return }
            waiting = then
            // The lines are not read yet — a sentence known for a piece is waited for, for seconds —: the card is up
            // meanwhile, as for a question on its way.
            guard let self, self.popup.isVisible, self.popup.result?.headword == shown.headword,
                  Sentence.wordCount(Sentence.around(c.text, offset: c.offset)) >= 3 else { return }
            held = true
            self.popup.article.showAI(assistant.placeholder(for: .context(target, sentence: c.sentenceAsked), top: true))
        }
        if context.force { whenRead(ask); return }
        let wait = heldSince.map { max(0, Self.askDelay - Date().timeIntervalSince($0)) } ?? 0
        Timer.scheduledTimer(withTimeInterval: wait, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                whenRead {
                    guard let self, context.tag == self.press, !self.interrupted else { return }
                    ask()
                }
            }
        }
    }

    private func finish(trace: [String: Any]) {
        onTrace?(trace)
        busy = false
        if let p = queuedPoint {
            let fresh = queuedFresh
            queuedPoint = nil
            queuedFresh = false
            // A key press that came while the last capture was out is looked at even when the key is up
            // again by now (a tap); the pointer moving on counts only while the key is held.
            if fresh ? !interrupted : (heldSince != nil && modifierHeld && !interrupted) { requestCapture(at: p, fresh: fresh) }
        }
    }
}
