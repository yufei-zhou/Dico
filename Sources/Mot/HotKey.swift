import AppKit
import Carbon.HIToolbox

extension NSEvent {
    /// The modifiers a shortcut is made of. Caps Lock is not one (its flag is in every key event while
    /// Caps Lock is on), nor are the keypad and fn.
    var shortcutModifiers: NSEvent.ModifierFlags {
        modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.capsLock, .numericPad, .function])
    }

    /// The key of a ⌘ shortcut, in lower case: the character the input source gives for it — or, where that is
    /// none of ASCII's, the one its place on the keyboard has in the US layout. Under a Chinese input method
    /// "," is "，" and "[" is "【"; ⌘, and ⌘[ are meant all the same. (A test's key may have no character at all.)
    var shortcutKey: String {
        let c = charactersIgnoringModifiers?.lowercased() ?? ""
        if c.unicodeScalars.count == 1, let u = c.unicodeScalars.first, u.isASCII, u.value > 0x20 { return c }
        switch Int(keyCode) {
        case kVK_ANSI_LeftBracket: return "["
        case kVK_ANSI_RightBracket: return "]"
        case kVK_ANSI_Backslash: return "\\"
        default: break
        }
        if let name = HotKey.name(forKeyCode: keyCode), name.count == 1 { return name }
        return c
    }
}

extension NSEvent {
    /// A monitor of the app's own events whose handler is the main actor's. (The monitors are called on the main
    /// thread, and the event handed back never leaves it.)
    @MainActor @discardableResult
    static func addMainMonitor(matching mask: NSEvent.EventTypeMask, handler: @escaping @MainActor (NSEvent) -> NSEvent?) -> Any? {
        addLocalMonitorForEvents(matching: mask) { e in MainActor.assumeIsolated { Handed(event: handler(e)) }.event }
    }
    private struct Handed: @unchecked Sendable { let event: NSEvent? }
}

/// Mot's windows take their ⌘ keys in a key-down monitor, before macOS hands the key on, and not in
/// `performKeyEquivalent`: they are open while another app is the active one (they never take that from it),
/// and a ⌘ key pressed in them then never reaches them as a shortcut (⌘, in the dictionary window only beeped).
extension NSWindow {
    /// ⌘A ⌘C ⌘V ⌘X ⌘Z ⇧⌘Z for what has the keys in the window (a text field, a page), as an Edit menu would
    /// send them: Mot has none, and no menu of an app that is not the active one would be asked anyway.
    func performEditShortcut(_ e: NSEvent) -> Bool {
        let m = e.shortcutModifiers
        guard m == .command || m == [.command, .shift] else { return false }
        let c = e.shortcutKey
        let shift = m.contains(.shift)
        let action: Selector
        switch c {
        case "a" where !shift: action = #selector(NSText.selectAll(_:))
        case "c" where !shift: action = #selector(NSText.copy(_:))
        case "v" where !shift: action = #selector(NSText.paste(_:))
        case "x" where !shift: action = #selector(NSText.cut(_:))
        case "z": action = shift ? Selector(("redo:")) : Selector(("undo:"))
        default: return false
        }
        // The first in line from what has the keys, if it allows it now (a password field allows no copying).
        var target: NSResponder? = firstResponder ?? self
        while let t = target, !t.responds(to: action) { target = t.nextResponder }
        let item = NSMenuItem(title: "", action: action, keyEquivalent: "")
        guard let t = target,
              (t as? NSUserInterfaceValidations)?.validateUserInterfaceItem(item) ?? (t as? NSMenuItemValidation)?.validateMenuItem(item) ?? true
        else { return false }
        return NSApp.sendAction(action, to: t, from: item)
    }
}

/// A key held for the app, watched from another thread: the system hands a hot key to its app and to no other, whether
/// or not the app is there to take it — an app that had stopped answering with Esc in its hands would have taken Esc
/// from every app until it was quit. The main thread says twice a second that it is there; not heard from for
/// `limit`, the key is given back to the system from here, and the app takes it again when it answers.
private final class HotKeyWatch: @unchecked Sendable {
    static let limit: UInt64 = 2_000_000_000
    private let lock = NSLock()
    private var ref: EventHotKeyRef?
    private var heard = DispatchTime.now().uptimeNanoseconds     // (a clock that stands still while the Mac sleeps)
    private var gone = false
    private let source = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "local.dico.hotkey.watch", qos: .userInteractive))

    init(_ ref: EventHotKeyRef) {
        self.ref = ref
        source.schedule(deadline: .now() + 0.5, repeating: 0.5, leeway: .milliseconds(50))
        source.setEventHandler { [weak self] in self?.look() }
        source.resume()
    }

    private func look() {
        lock.lock(); defer { lock.unlock() }
        guard let r = ref, DispatchTime.now().uptimeNanoseconds &- heard > Self.limit else { return }
        UnregisterEventHotKey(r)
        ref = nil
        gone = true
        HotKey.stalls += 1
    }

    /// The main thread is there. False: the key was given back while it was not.
    func here() -> Bool {
        lock.lock(); defer { lock.unlock() }
        heard = DispatchTime.now().uptimeNanoseconds
        return !gone
    }

    /// Over: the key, where it is still held, is the caller's to give back.
    func end() -> EventHotKeyRef? {
        source.cancel()
        lock.lock(); defer { lock.unlock() }
        defer { ref = nil }
        return ref
    }
}

/// A system-wide shortcut (Carbon hot keys need no extra permission).
@MainActor
final class HotKey {
    private var ref: EventHotKeyRef?
    private var watch: HotKeyWatch?
    private var pulse: Timer?
    /// The key was given back to the system while the app did not answer (`HotKeyWatch`), and the app answers again.
    var onLetGo: (() -> Void)?
    /// Tests: how often that has happened.
    nonisolated(unsafe) static var stalls = 0
    private let id: UInt32
    nonisolated(unsafe) private static var handlers: [UInt32: () -> Void] = [:]
    nonisolated(unsafe) private static var nextID: UInt32 = 1
    nonisolated(unsafe) private static var installed = false

    /// "ctrl+space", "opt+cmd+d", "ctrl+shift+f1"… Returns nil when the text is invalid or the
    /// shortcut is already taken.
    convenience init?(_ spec: String, handler: @escaping () -> Void) {
        guard let (code, mods) = Self.parse(spec) else { return nil }
        self.init(code: code, modifiers: mods, handler: handler)
    }

    /// Esc by itself, which is no shortcut to record (`parse`): a popup's for as long as it is up.
    /// (No key of its own, as a shortcut is: a key every app has a use for. Watched, so that it is never kept from them.)
    static func escape(handler: @escaping () -> Void) -> HotKey? {
        guard let key = HotKey(code: UInt32(kVK_Escape), modifiers: 0, handler: handler), let ref = key.ref else { return nil }
        key.watch = HotKeyWatch(ref)
        let pulse = Timer(timeInterval: 0.5, repeats: true) { [weak key] _ in MainActor.assumeIsolated { key?.pulsed() } }
        RunLoop.main.add(pulse, forMode: .common)
        key.pulse = pulse
        return key
    }

    private func pulsed() {
        guard let watch, !watch.here() else { return }
        unregister()
        onLetGo?()
    }

    /// Tests: whether the system would give Esc to this app alone — not while the app holds it already.
    static var escapeIsFree: Bool {
        var r: EventHotKeyRef?
        let status = RegisterEventHotKey(UInt32(kVK_Escape), 0, EventHotKeyID(signature: OSType(0x4D4F5421), id: 0),
                                         GetApplicationEventTarget(), OptionBits(kEventHotKeyExclusive), &r)
        if let r { UnregisterEventHotKey(r) }
        return status == noErr
    }

    private init?(code: UInt32, modifiers mods: UInt32, handler: @escaping () -> Void) {
        Self.installHandler()
        id = Self.nextID
        Self.nextID += 1
        var r: EventHotKeyRef?
        let status = RegisterEventHotKey(code, mods, EventHotKeyID(signature: OSType(0x4D4F5421), id: id),
                                         GetApplicationEventTarget(), 0, &r)
        guard status == noErr, let r else { return nil }
        ref = r
        Self.handlers[id] = handler
    }

    func unregister() {
        pulse?.invalidate()
        pulse = nil
        if let watch { ref = watch.end(); self.watch = nil }
        if let ref { UnregisterEventHotKey(ref) }
        ref = nil
        Self.handlers[id] = nil
    }

    /// Whether the shortcut is to be had: a shortcut recorded in the settings is tried first, and refused there — the
    /// one before it stays — rather than stored and found dead later. Not to be had are the system's own that are
    /// switched on (Spotlight's, the input source's, the screenshots'…: it gives them to an app all the same, and goes
    /// on taking them itself), and what the system will not give when asked — keys another app has taken for itself
    /// alone, or this app has already. (The app's own shortcuts are let go while one is recorded: `motHotKeySuspend`.)
    /// Keys another app shares, as most do, the system gives a second time: that cannot be told from here.
    static func isFree(_ spec: String) -> Bool {
        guard let (code, mods) = parse(spec), !isSystems(code, mods) else { return false }
        var r: EventHotKeyRef?
        let status = RegisterEventHotKey(code, mods, EventHotKeyID(signature: OSType(0x4D4F5421), id: 0),
                                         GetApplicationEventTarget(), OptionBits(kEventHotKeyExclusive), &r)
        if let r { UnregisterEventHotKey(r) }
        return status == noErr
    }

    /// One of the system's own shortcuts, switched on in its settings.
    private static func isSystems(_ code: UInt32, _ mods: UInt32) -> Bool {
        var list: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&list) == noErr, let all = list?.takeRetainedValue() as? [[String: Any]] else { return false }
        let four = UInt32(cmdKey | shiftKey | optionKey | controlKey)
        return all.contains { h in
            guard h[kHISymbolicHotKeyEnabled as String] as? Bool == true, let c = h[kHISymbolicHotKeyCode as String] as? Int,
                  let m = h[kHISymbolicHotKeyModifiers as String] as? Int else { return false }
            return UInt32(truncatingIfNeeded: c) == code && UInt32(truncatingIfNeeded: m) & four == mods
        }
    }

    static func parse(_ spec: String) -> (UInt32, UInt32)? {
        var mods: UInt32 = 0
        var key: UInt32?
        for part in spec.lowercased().split(separator: "+").map({ $0.trimmingCharacters(in: .whitespaces) }) {
            switch part {
            case "ctrl", "control", "⌃": mods |= UInt32(controlKey)
            case "opt", "option", "alt", "⌥": mods |= UInt32(optionKey)
            case "cmd", "command", "⌘": mods |= UInt32(cmdKey)
            case "shift", "⇧": mods |= UInt32(shiftKey)
            default: key = keyCodes[part]
            }
        }
        guard let key, mods != 0 || part(spec).hasPrefix("f") else { return nil }
        return (key, mods)
    }

    /// The modifiers of an event as a hot key has them.
    static func carbon(_ flags: NSEvent.ModifierFlags) -> UInt32 {
        var m: UInt32 = 0
        if flags.contains(.control) { m |= UInt32(controlKey) }
        if flags.contains(.option) { m |= UInt32(optionKey) }
        if flags.contains(.command) { m |= UInt32(cmdKey) }
        if flags.contains(.shift) { m |= UInt32(shiftKey) }
        return m
    }

    /// "ctrl+space" → "⌃Space", "opt+cmd+d" → "⌥⌘D".
    static func display(_ spec: String) -> String {
        let parts = spec.lowercased().split(separator: "+").map { $0.trimmingCharacters(in: .whitespaces) }
        guard spec != "none", let key = parts.last, keyCodes[key] != nil else { return "—" }
        var s = ""
        if parts.contains(where: { ["ctrl", "control", "⌃"].contains($0) }) { s += "⌃" }
        if parts.contains(where: { ["opt", "option", "alt", "⌥"].contains($0) }) { s += "⌥" }
        if parts.contains(where: { ["shift", "⇧"].contains($0) }) { s += "⇧" }
        if parts.contains(where: { ["cmd", "command", "⌘"].contains($0) }) { s += "⌘" }
        let names = ["space": "Space", "return": "↩", "tab": "⇥", "escape": "⎋"]
        return s + (names[key] ?? key.uppercased())
    }

    /// The spec name of a key code ("space", "d", "f5"), if it can be a shortcut key.
    nonisolated static func name(forKeyCode code: UInt16) -> String? {
        keyCodes.first { $0.value == UInt32(code) }?.key
    }

    private static func part(_ spec: String) -> String { spec.lowercased().split(separator: "+").last.map(String.init) ?? "" }

    nonisolated static let keyCodes: [String: UInt32] = {
        var m: [String: UInt32] = ["space": UInt32(kVK_Space), "return": UInt32(kVK_Return), "tab": UInt32(kVK_Tab),
                                   "escape": UInt32(kVK_Escape), "`": UInt32(kVK_ANSI_Grave), "-": UInt32(kVK_ANSI_Minus),
                                   "=": UInt32(kVK_ANSI_Equal), ";": UInt32(kVK_ANSI_Semicolon), "'": UInt32(kVK_ANSI_Quote),
                                   ",": UInt32(kVK_ANSI_Comma), ".": UInt32(kVK_ANSI_Period), "/": UInt32(kVK_ANSI_Slash)]
        let letters: [(String, Int)] = [("a", kVK_ANSI_A), ("b", kVK_ANSI_B), ("c", kVK_ANSI_C), ("d", kVK_ANSI_D), ("e", kVK_ANSI_E),
            ("f", kVK_ANSI_F), ("g", kVK_ANSI_G), ("h", kVK_ANSI_H), ("i", kVK_ANSI_I), ("j", kVK_ANSI_J), ("k", kVK_ANSI_K),
            ("l", kVK_ANSI_L), ("m", kVK_ANSI_M), ("n", kVK_ANSI_N), ("o", kVK_ANSI_O), ("p", kVK_ANSI_P), ("q", kVK_ANSI_Q),
            ("r", kVK_ANSI_R), ("s", kVK_ANSI_S), ("t", kVK_ANSI_T), ("u", kVK_ANSI_U), ("v", kVK_ANSI_V), ("w", kVK_ANSI_W),
            ("x", kVK_ANSI_X), ("y", kVK_ANSI_Y), ("z", kVK_ANSI_Z), ("0", kVK_ANSI_0), ("1", kVK_ANSI_1), ("2", kVK_ANSI_2),
            ("3", kVK_ANSI_3), ("4", kVK_ANSI_4), ("5", kVK_ANSI_5), ("6", kVK_ANSI_6), ("7", kVK_ANSI_7), ("8", kVK_ANSI_8),
            ("9", kVK_ANSI_9), ("f1", kVK_F1), ("f2", kVK_F2), ("f3", kVK_F3), ("f4", kVK_F4), ("f5", kVK_F5), ("f6", kVK_F6),
            ("f7", kVK_F7), ("f8", kVK_F8), ("f9", kVK_F9), ("f10", kVK_F10), ("f11", kVK_F11), ("f12", kVK_F12)]
        for (k, v) in letters { m[k] = UInt32(v) }
        return m
    }()

    private static func installHandler() {
        guard !installed else { return }
        installed = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var hk = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
            let id = hk.id
            DispatchQueue.main.async { HotKey.handlers[id]?() }
            return noErr
        }, 1, &spec, nil, nil)
    }
}
