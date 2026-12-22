import AppKit
import ServiceManagement
import MotCore
import MotKit

final class SettingsPanel: NSWindow {
    var onOpen: (() -> Void)?
    /// How the window goes from the keyboard (the controller's: it keeps a key pasted into the key field).
    var onDismiss: (() -> Void)?
    override var canBecomeKey: Bool { true }
    func dismiss() { if let onDismiss { onDismiss() } else { orderOut(nil) } }
    override func cancelOperation(_ sender: Any?) { dismiss() }
    /// Esc when no field takes the keys (the window itself has them; a field's Esc is taken by the key monitor).
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { dismiss() } else { super.keyDown(with: event) }
    }
    /// ⌘W, ⌘Q and ⌘,: what they do here they do while a shortcut is being recorded too.
    static func isOwnKey(_ e: NSEvent) -> Bool {
        guard e.shortcutModifiers == .command else { return false }
        return ["w", "q", ","].contains(e.shortcutKey)
    }
    /// ⌘W, ⌘O, ⌘Q and editing (from the window's key monitor: see SettingsController).
    func shortcut(_ e: NSEvent) -> Bool {
        if e.shortcutModifiers == .command {
            switch e.shortcutKey {
            case "w": dismiss(); return true
            case "o": onOpen?(); return true
            case "q": NSApp.terminate(nil); return true
            case ",": return true       // (open already)
            default: break
            }
        }
        return performEditShortcut(e)
    }
}

/// The × at the right end of a field that holds keys: a click takes them out (as ⌫ does while it is recording).
/// A field with none shows "—", and no ×.
final class ClearButton: NSButton {
    init(in field: NSButton, target: AnyObject, action: Selector) {
        super.init(frame: .zero)
        image = NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: "Clear")?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 11.5, weight: .regular))
        isBordered = false
        imagePosition = .imageOnly
        contentTintColor = .tertiaryLabelColor
        refusesFirstResponder = true
        self.target = target
        self.action = action
        translatesAutoresizingMaskIntoConstraints = false
        field.addSubview(self)
        NSLayoutConstraint.activate([
            trailingAnchor.constraint(equalTo: field.trailingAnchor, constant: -7),
            centerYAnchor.constraint(equalTo: field.centerYAnchor),
            widthAnchor.constraint(equalToConstant: 16), heightAnchor.constraint(equalToConstant: 16),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }
}

/// Click, then press the shortcut. ⌫ removes it (as its × does), Esc cancels. The global shortcut is paused
/// meanwhile, so pressing the current one records it instead of opening the panel.
final class ShortcutField: NSButton {
    var spec: String { didSet { refresh() } }
    var onChange: ((String) -> Void)?
    /// A shortcut that is in use for something else is refused.
    var accepts: ((String) -> Bool)?
    private(set) var recording = false { didSet { refresh() } }
    private var clear: ClearButton?

    init(spec: String) {
        self.spec = spec
        super.init(frame: .zero)
        bezelStyle = .push
        target = self
        action = #selector(begin)
        clear = ClearButton(in: self, target: self, action: #selector(cleared))
        refresh()
    }

    /// Its ×: no shortcut.
    @objc private func cleared() {
        if recording { end("none") }
        else if spec != "none" {
            spec = "none"
            onChange?("none")
            NotificationCenter.default.post(name: .motHotKeyChanged, object: nil)
        }
    }
    required init?(coder: NSCoder) { fatalError() }

    override var acceptsFirstResponder: Bool { true }

    @objc private func begin() {
        recording = true
        window?.makeFirstResponder(self)
        NotificationCenter.default.post(name: .motHotKeySuspend, object: nil)
    }

    private func end(_ newSpec: String?) {
        recording = false
        if let newSpec, newSpec != spec { spec = newSpec; onChange?(newSpec) }
        NotificationCenter.default.post(name: .motHotKeyChanged, object: nil)
    }

    override func resignFirstResponder() -> Bool {
        if recording { end(nil) }
        return super.resignFirstResponder()
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard recording, event.type == .keyDown else { return super.performKeyEquivalent(with: event) }
        keyDown(with: event)
        return true
    }

    override func keyDown(with event: NSEvent) {
        guard recording else { super.keyDown(with: event); return }
        switch event.keyCode {
        case 53: end(nil)                       // Esc
        case 51, 117: end("none")               // ⌫
        case _ where SettingsPanel.isOwnKey(event):
            // ⌘W, ⌘Q and ⌘, stay this window's keys: as a shortcut they would be taken from every app.
            end(nil)
            _ = (window as? SettingsPanel)?.shortcut(event)
        default:
            let mods = event.modifierFlags.intersection([.control, .option, .shift, .command])
            guard let key = HotKey.name(forKeyCode: event.keyCode), !mods.isEmpty || key.hasPrefix("f"),
                  ![.shift, []].contains(mods) || key.hasPrefix("f") else { NSSound.beep(); return }
            var parts: [String] = []
            if mods.contains(.control) { parts.append("ctrl") }
            if mods.contains(.option) { parts.append("opt") }
            if mods.contains(.shift) { parts.append("shift") }
            if mods.contains(.command) { parts.append("cmd") }
            let pressed = (parts + [key]).joined(separator: "+")
            // (One another app holds, or the system will not give: refused, and the one before stays.)
            guard accepts?(pressed) ?? true, pressed == spec || HotKey.isFree(pressed) else { TriggerField.refuse(); return }
            end(pressed)
        }
    }

    private func refresh() {
        setCentredTitle(recording ? "Press keys" : HotKey.display(spec))
        clear?.isHidden = recording || HotKey.display(spec) == "—"
    }
}

/// The keys that look up the word under the pointer. Click, then press them as they are to be
/// used: modifiers held and let go (⌥, ⌃⌥), one modifier tapped twice (⌥ ⌥), or a shortcut
/// (⌃⌥D, F8). Esc or another click cancels, ⌫ switches the trigger off. Meanwhile nothing is
/// looked up and no shortcut of Mot's is taken, so the keys in use can be pressed again.
final class TriggerField: NSButton {
    /// The trigger shown: its keys, or "—" when it is off.
    var keys: CaptureTrigger { didSet { refresh() } }
    /// A trigger was pressed: false refuses it.
    var onRecord: ((CaptureTrigger) -> Bool)?
    var onClear: (() -> Void)?
    private(set) var recording = false { didSet { refresh() } }
    private var recorder = CaptureTrigger.Recorder()
    private var timer: Timer?
    /// What a refused key does (tests count them instead).
    static var refuse: () -> Void = { NSSound.beep() }
    private var clear: ClearButton?

    init(keys: CaptureTrigger) {
        self.keys = keys
        super.init(frame: .zero)
        bezelStyle = .push
        target = self
        action = #selector(clicked)
        clear = ClearButton(in: self, target: self, action: #selector(cleared))
        refresh()
    }

    /// Its ×: the trigger is off.
    @objc private func cleared() {
        end()
        if !keys.display.isEmpty { onClear?() }
    }
    required init?(coder: NSCoder) { fatalError() }

    override var acceptsFirstResponder: Bool { true }

    @objc private func clicked() {
        if recording { end(); return }
        recorder = CaptureTrigger.Recorder()
        recording = true
        window?.makeFirstResponder(self)
        NotificationCenter.default.post(name: .motHotKeySuspend, object: nil)
    }

    private func end() {
        guard recording else { return }
        timer?.invalidate()
        timer = nil
        recording = false
        NotificationCenter.default.post(name: .motHotKeyChanged, object: nil)
    }

    override func resignFirstResponder() -> Bool {
        end()
        return super.resignFirstResponder()
    }

    override func flagsChanged(with event: NSEvent) {
        guard recording else { super.flagsChanged(with: event); return }
        take(recorder.flags(CaptureTrigger.Modifiers(event.modifierFlags), at: ProcessInfo.processInfo.systemUptime))
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard recording, event.type == .keyDown else { return super.performKeyEquivalent(with: event) }
        keyDown(with: event)
        return true
    }

    override func keyDown(with event: NSEvent) {
        guard recording else { super.keyDown(with: event); return }
        guard !event.isARepeat else { return }
        if SettingsPanel.isOwnKey(event) {
            // ⌘W, ⌘Q and ⌘, stay this window's keys: as a shortcut they would be taken from every app.
            let window = self.window as? SettingsPanel
            end()
            _ = window?.shortcut(event)
            return
        }
        take(recorder.key(HotKey.name(forKeyCode: event.keyCode), escape: event.keyCode == 53,
                          delete: event.keyCode == 51 || event.keyCode == 117,
                          modifiers: CaptureTrigger.Modifiers(event.modifierFlags)))
    }

    private func take(_ outcome: CaptureTrigger.Recorder.Outcome) {
        timer?.invalidate()
        timer = nil
        switch outcome {
        case .pending:
            // One modifier let go: it is the trigger unless it is tapped again at once.
            if let due = recorder.deadline {
                let wait = max(0, due - ProcessInfo.processInfo.systemUptime) + 0.01
                timer = Timer.scheduledTimer(withTimeInterval: wait, repeats: false) { [weak self] _ in
                    MainActor.assumeIsolated {
                        guard let self, self.recording else { return }
                        self.take(self.recorder.expire(at: ProcessInfo.processInfo.systemUptime))
                    }
                }
            }
            refresh()
        case .commit(let pressed):
            if onRecord?(pressed) ?? true {
                keys = pressed
                end()
            } else {
                Self.refuse()
                recorder = CaptureTrigger.Recorder()
                refresh()
            }
        case .cancel:
            end()
        case .clear:
            end()
            onClear?()
        case .refuse:
            Self.refuse()
            refresh()
        }
    }

    private func refresh() {
        if recording {
            let held = recorder.shown.symbols
            setCentredTitle(held.isEmpty ? "Press keys" : held)
        } else {
            setCentredTitle(keys.display.isEmpty ? "—" : keys.display)
        }
        clear?.isHidden = recording || keys.display.isEmpty
    }
}

/// A group of settings: rows in a white card with a line around it and a hairline between two rows. The lines take room
/// of their own — a point around the card, a pixel between two rows — so that what is seen of every row, from line to
/// line, is the row itself, and what is in the row's middle is in the middle of it. (The hairline was drawn over the
/// foot of the row above it and the card's line over the first and the last row: what was in a middle row stood a
/// quarter of a point low, in the last one half a point.)
final class SettingsCard: NSView {
    static let inset: CGFloat = 14
    /// The card's own line.
    static let edge: CGFloat = 1
    private let rows: [NSView]
    private var gaps: [NSLayoutConstraint] = []

    init(_ rows: [NSView]) {
        self.rows = rows
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        var above = topAnchor
        for (i, r) in rows.enumerated() {
            r.translatesAutoresizingMaskIntoConstraints = false
            addSubview(r)
            let top = r.topAnchor.constraint(equalTo: above, constant: i == 0 ? Self.edge : pixel)
            if i > 0 { gaps.append(top) }
            NSLayoutConstraint.activate([r.leadingAnchor.constraint(equalTo: leadingAnchor),
                                         r.trailingAnchor.constraint(equalTo: trailingAnchor), top])
            above = r.bottomAnchor
        }
        bottomAnchor.constraint(equalTo: above, constant: Self.edge).isActive = true
    }
    required init?(coder: NSCoder) { fatalError() }

    /// One pixel of the screen it is on.
    private var pixel: CGFloat { 1 / max(1, window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2) }

    override func layout() { super.layout(); needsDisplay = true }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); needsDisplay = true }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); fitGaps() }
    override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); fitGaps() }
    private func fitGaps() { for g in gaps where g.constant != pixel { g.constant = pixel } }

    override func draw(_ dirtyRect: NSRect) {
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: Self.edge / 2, dy: Self.edge / 2), xRadius: 9, yRadius: 9)
        (dark ? NSColor(white: 1, alpha: 0.045) : NSColor.white).setFill()
        shape.fill()
        (dark ? NSColor(white: 1, alpha: 0.08) : NSColor(white: 0, alpha: 0.075)).setStroke()
        shape.lineWidth = Self.edge
        shape.stroke()
        // Between two rows (the view is not flipped: a row's lower edge is its minY).
        NSColor.separatorColor.setFill()
        for r in rows.dropLast() {
            NSRect(x: Self.inset, y: r.frame.minY - pixel, width: bounds.width - 2 * Self.inset, height: pixel).fill()
        }
    }
}

/// The dictionaries (their order, labels, where each is used; ＋, ⌘O, or .mdx files or folders dropped on the
/// window import more), the capture keys, the dictionary window's shortcut, the popup's text size, GPT and the
/// login item, in groups. A window like any other: its close button, Esc or ⌘W close it.
@MainActor
final class SettingsController: NSObject, NSWindowDelegate {
    private let panel: SettingsPanel
    private let library: Library
    let dictionaries: DictionaryListView
    /// One field for each language's key, in the order of `CaptureTrigger.languages`.
    private let triggerFields = CaptureTrigger.languages.map { TriggerField(keys: CaptureTrigger.stored(for: $0)) }
    private let hotKeyField = ShortcutField(spec: UserDefaults.standard.string(forKey: "panelHotKey") ?? PanelController.defaultHotKey)
    /// The quick lookup's (the box under the menu bar's icon): none until one is recorded.
    private let quickField = ShortcutField(spec: UserDefaults.standard.string(forKey: PanelController.quickHotKeyPref) ?? "none")
    /// Files dropped on the window (or chosen with ⌘O) are imported by the panel.
    var onImport: (([URL]) -> Void)?
    var onOpen: (() -> Void)?
    private let login = NSSwitch()
    private let dock = NSSwitch()
    private let model = NSSegmentedControl()
    /// Whose models the row above the key offers: "GPT" or "Claude", as the stored key says.
    private let providerLabel = NSTextField(labelWithString: "GPT")
    private let keyField = NSSecureTextField()
    /// How much the key field held at its last change (a paste shows as a jump).
    private var keyLength = 0
    private let popupSize = NSSegmentedControl()
    private let size = NSSlider(value: 0, minValue: Double(ArticleView.scaleRange.lowerBound),
                                maxValue: Double(ArticleView.scaleRange.upperBound), target: nil, action: nil)
    static let width: CGFloat = 580       // room for most dictionaries' whole names; longer ones scroll (`MarqueeLabel`)
    /// The fields of keys, and the API key's under them: room for the longest shortcut (⌃⌥⇧⌘Space) and the × that
    /// takes it out.
    static let fieldWidth: CGFloat = 138

    var isVisible: Bool { panel.isVisible }
    var window: NSWindow { panel }
    /// Esc or ⌘W closed the window while it had the keys: they go back to the dictionary window.
    var onClosedByKeys: (() -> Void)?
    /// The window goes. A key pasted into the key field and not yet stored with ↩ is stored first (`storePendingKey`).
    /// - Parameter byKeys: by Esc or ⌘W: if the window had the keys, the dictionary window gets them back.
    func hide(byKeys: Bool = false) {
        let hadKeys = panel.isKeyWindow
        storePendingKey()
        stopRecording()
        panel.orderOut(nil)
        if byKeys, hadKeys { onClosedByKeys?() }
    }

    init(library: Library) {
        self.library = library
        dictionaries = DictionaryListView(library: library)
        panel = SettingsPanel(contentRect: NSRect(x: 0, y: 0, width: Self.width, height: 300),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        super.init()
        // Light, as the dictionary window and the popup are (most dictionaries' pages have only a light style): the
        // app has one look, whatever the system's.
        panel.appearance = NSAppearance(named: .aqua)
        build()
        panel.delegate = self
        panel.onDismiss = { [weak self] in self?.hide(byKeys: true) }
        NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: panel, queue: .main) { [weak self] _ in
            // A field left recording when the window is left would keep every shortcut of the app's waiting.
            MainActor.assumeIsolated { self?.stopRecording() }
        }
        // Its keys are taken before macOS hands them on, as the dictionary window's are (see
        // `performEditShortcut`); a field recording a shortcut gets them as they are.
        NSEvent.addMainMonitor(matching: .keyDown) { [weak self] e in
            guard let self, e.window === self.panel, !self.triggerFields.contains(where: \.recording), !self.hotKeyField.recording,
                  !self.quickField.recording else { return e }
            // Esc closes the window wherever the keys are — in the key field too, whose editor would keep the key to
            // itself — but not while a dictionary's label is being typed (there it gives the typing up).
            if e.keyCode == 53, e.shortcutModifiers.isEmpty {
                if let editor = self.panel.firstResponder as? NSTextView, editor.delegate is NSTextField,
                   (editor.delegate as? NSTextField) !== self.keyField { return e }
                self.hide(byKeys: true); return nil
            }
            guard e.shortcutModifiers.contains(.command) else { return e }
            return self.panel.shortcut(e) ? nil : e
        }
    }

    /// (The window of the app this was made from closed itself at a click anywhere else; this one is a window
    /// like any other and stays. Kept for the tests' commands.)
    func closedByThisClick() -> Bool { false }
    func pressedOutside() {}

    /// One of the app's own dialogs is up (⌘O's file dialog, an alert).
    private var dialogUp: Bool {
        NSApp.modalWindow != nil || NSApp.windows.contains { $0.isVisible && ($0 is NSSavePanel || $0.sheetParent != nil) }
    }

    /// The window itself takes the keys: a recording field ends, and Esc still closes.
    private func stopRecording() {
        if triggerFields.contains(where: { panel.firstResponder === $0 }) || panel.firstResponder === hotKeyField
            || panel.firstResponder === quickField { panel.makeFirstResponder(nil) }
    }

    /// A row of a group: its title on the left (none for a control as wide as the group), the control on the right.
    private func row(_ title: String?, _ control: NSView, width: CGFloat? = nil, label given: NSTextField? = nil) -> NSView {
        let v = NSView()
        control.translatesAutoresizingMaskIntoConstraints = false
        v.addSubview(control)
        var c = [v.heightAnchor.constraint(equalToConstant: 38),
                 control.centerYAnchor.constraint(equalTo: v.centerYAnchor),
                 control.trailingAnchor.constraint(equalTo: v.trailingAnchor, constant: -SettingsCard.inset)]
        if let width { c.append(control.widthAnchor.constraint(equalToConstant: width)) }
        if let title {
            let label = given ?? NSTextField(labelWithString: title)
            label.font = .systemFont(ofSize: 13)
            label.translatesAutoresizingMaskIntoConstraints = false
            v.addSubview(label)
            // (Its capitals in the row's middle, where its control is — and what a button, a choice or the key's field
            // says, with them: `CapitalCentre`. Before macOS 27, on the control's own baseline, where that is.)
            let says = !CapitalCentre.applies && (control is NSTextField || control is NSButton || control is NSSegmentedControl)
            c += [label.leadingAnchor.constraint(equalTo: v.leadingAnchor, constant: SettingsCard.inset),
                  says ? label.firstBaselineAnchor.constraint(equalTo: control.firstBaselineAnchor)
                      : label.firstBaselineAnchor.constraint(equalTo: v.centerYAnchor, constant: CapitalCentre.baseline(.systemFont(ofSize: 13)))]
        } else {
            c.append(control.leadingAnchor.constraint(equalTo: v.leadingAnchor, constant: SettingsCard.inset))
        }
        NSLayoutConstraint.activate(c)
        return v
    }

    private func build() {
        panel.title = "Settings"
        panel.isReleasedWhenClosed = false
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.fullScreenAuxiliary, .moveToActiveSpace]   // (as the dictionary window: over a full-screen app too)
        panel.onOpen = { [weak self] in self?.onOpen?() }
        dictionaries.onAdd = { [weak self] in self?.onOpen?() }
        dictionaries.onResize = { [weak self] in self?.fitWindow() }

        // (.mdx files or folders dropped anywhere on the window are imported.)
        let content = DropView()
        content.onDrop = { [weak self] urls in self?.onImport?(urls) }
        panel.contentView = content
        let background = NSVisualEffectView()
        background.material = .windowBackground
        background.state = .active
        background.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(background)

        for (field, language) in zip(triggerFields, CaptureTrigger.languages) {
            field.onRecord = { [weak self] pressed in self?.record(pressed, for: language) ?? false }
            field.onClear = { [weak self] in self?.setTrigger(CaptureTrigger(.off), for: language) }
            field.font = .systemFont(ofSize: 13)
        }

        // (No two of the app's shortcuts are the same keys: which would a press be?)
        hotKeyField.onChange = { spec in UserDefaults.standard.set(spec, forKey: "panelHotKey") }
        hotKeyField.accepts = { [weak self] spec in !CaptureTrigger.all.contains(CaptureTrigger(spec: "key:" + spec)) && spec != self?.quickField.spec }
        hotKeyField.font = .systemFont(ofSize: 13)
        quickField.onChange = { spec in UserDefaults.standard.set(spec, forKey: PanelController.quickHotKeyPref) }
        quickField.accepts = { [weak self] spec in !CaptureTrigger.all.contains(CaptureTrigger(spec: "key:" + spec)) && spec != self?.hotKeyField.spec }
        quickField.font = .systemFont(ofSize: 13)

        size.numberOfTickMarks = ArticleView.scaleRange.count
        size.allowsTickMarkValuesOnly = true
        size.controlSize = .small
        size.target = self
        size.action = #selector(sizeChanged)
        popupSize.segmentCount = PopupSize.allCases.count
        popupSize.trackingMode = .selectOne
        for (i, size) in PopupSize.allCases.enumerated() { popupSize.setName(size.name, forSegment: i, pad: 8) }
        popupSize.target = self
        popupSize.action = #selector(popupSizeChanged)
        popupSize.selectedSegment = PopupSize.current.rawValue

        login.controlSize = .small
        login.target = self
        login.action = #selector(loginChanged)
        dock.controlSize = .small
        dock.target = self
        dock.action = #selector(dockChanged)

        refreshModels()
        model.target = self
        model.action = #selector(modelChanged)
        keyField.target = self
        keyField.action = #selector(keyEntered)
        keyField.bezelStyle = .roundedBezel
        keyField.font = .systemFont(ofSize: 13)
        keyField.alignment = .center
        keyField.delegate = self
        // One line that scrolls sideways: a long key would otherwise wrap inside the field, which then showed
        // the last of five lines — four dots.
        keyField.usesSingleLineMode = true
        keyField.cell?.wraps = false
        keyField.cell?.isScrollable = true
        // ↩ stores what was typed; leaving the field does not (the window going does: `storePendingKey`).
        keyField.cell?.sendsActionOnEndEditing = false

        let cards = [
            SettingsCard([dictionaries]),
            SettingsCard([row("English lookup", triggerFields[0], width: Self.fieldWidth), row("French lookup", triggerFields[1], width: Self.fieldWidth),
                          row("Dictionary window", hotKeyField, width: Self.fieldWidth), row("Quick lookup", quickField, width: Self.fieldWidth),
                          row("Font size", size, width: 160), row("Popup size", popupSize, width: CapitalCentre.applies ? nil : 210)]),
            SettingsCard([row("GPT", model, label: providerLabel), row("API key", keyField, width: Self.fieldWidth)]),
            SettingsCard([row("Open at login", login), row("Show in Dock", dock)]),
        ]
        let stack = NSStackView(views: cards)
        stack.orientation = .vertical
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(stack)
        // (The window is whole points tall; the groups, with their hairlines, half a point less at times.)
        let under = stack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -16)
        under.priority = .init(999)
        NSLayoutConstraint.activate([
            background.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            background.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            background.topAnchor.constraint(equalTo: content.topAnchor),
            background.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),
            // (A point more over the groups than under them: the title bar's line is in it.)
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 17),
            under,
            stack.widthAnchor.constraint(equalToConstant: Self.width - 32),
        ] + cards.map { $0.widthAnchor.constraint(equalTo: stack.widthAnchor) })
        fitWindow()
    }

    /// As tall as the groups: the window has no size of its own. Its top edge stays where it is.
    private func fitWindow() {
        guard let content = panel.contentView else { return }
        content.layoutSubtreeIfNeeded()
        let top = panel.frame.maxY
        panel.setContentSize(NSSize(width: Self.width, height: content.fittingSize.height.rounded(.up)))
        if panel.isVisible { panel.setFrameTopLeftPoint(NSPoint(x: panel.frame.minX, y: top)) }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool { hide(byKeys: true); return false }

    /// - Parameter atKey: with the cursor in the field for the API key (an answer was asked for, and no key is stored).
    func show(takeFocus: Bool = true, atKey: Bool = false) {
        refreshTrigger()
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        dock.state = DockIcon.isShown ? .on : .off
        size.integerValue = ArticleView.storedScaleStep(.popup)
        refreshKeyField()
        // A key stored by an earlier version has no short form yet: it is read once, off the main thread (as a
        // question to GPT reads it), and gets one.
        if APIKey.source == .own, APIKey.hint == nil {
            Task.detached { [weak self] in
                guard APIKey.read() != nil else { return }
                await MainActor.run { [weak self] in
                    if let self, self.keyField.currentEditor() == nil { self.refreshKeyField() }
                }
            }
        }
        dictionaries.reload()
        // (On a small screen the last group would be behind the Dock: the list of dictionaries gives way, and scrolls.)
        if let screen = panel.screen ?? NSScreen.main { dictionaries.fit(room: screen.visibleFrame.height - panel.frame.height) }
        if !panel.isVisible { panel.center() }
        // (A test instance never takes the keyboard, not even by ⌘, in its dictionary window.)
        // (In front whatever app is active: see `PanelController.show`.)
        panel.orderFrontRegardless()
        guard takeFocus, ProcessInfo.processInfo.environment["MOT_DEBUG_DIR"] == nil else {
            panel.makeFirstResponder(atKey ? keyField : nil)
            return
        }
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        // No field takes the keys until it is clicked (not the key field either) — unless the key is what it was
        // opened for.
        panel.makeFirstResponder(atKey ? keyField : nil)
    }

    /// Tests: press keys into the shortcut recorder — the dictionary window's, or the quick lookup's.
    /// - Parameter rest: a key refused leaves the field waiting for another; so asked, it is put at rest again.
    func debugRecord(keyCode: UInt16, modifiers: NSEvent.ModifierFlags, quick: Bool = false, rest: Bool = false) -> String {
        let field = quick ? quickField : hotKeyField
        field.performClick(nil)
        let recordingTitle = field.title
        if let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
                                    windowNumber: panel.windowNumber, context: nil, characters: "",
                                    charactersIgnoringModifiers: "", isARepeat: false, keyCode: keyCode) {
            field.keyDown(with: e)
        }
        if rest, field.recording { stopRecording() }
        return "\(recordingTitle) → \(field.title)"
    }

    /// Tests: the four fields of keys as they stand (English's and French's, the window's, the quick lookup's), after
    /// the × of one of them is pressed, if asked and if it shows.
    func debugShortcuts(clear n: Int? = nil) -> [[String: Any]] {
        let fields: [NSButton] = triggerFields + [hotKeyField, quickField]
        func cross(_ f: NSButton) -> ClearButton? { f.subviews.compactMap { $0 as? ClearButton }.first }
        if let n, fields.indices.contains(n), let c = cross(fields[n]), !c.isHidden { c.performClick(nil) }
        panel.contentView?.layoutSubtreeIfNeeded()
        return fields.map { f in
            let c = cross(f)
            // (How far the keys' name is from the ×: the title is drawn in the middle of the field.)
            let title = f.attributedTitle.size().width
            return ["title": f.title, "clear": c.map { !$0.isHidden } ?? false, "width": f.frame.width,
                    "titleEnd": (f.bounds.width + title) / 2, "clearStart": c?.frame.minX ?? 0]
        }
    }

    /// Tests: keys pressed into a trigger field — English's, or the one of the language named first ("fr begin").
    func debugTrigger(_ given: [String]) -> [String: Any] {
        var args = given
        var which = 0
        if let i = CaptureTrigger.languages.firstIndex(of: args.first ?? "") { which = i; args.removeFirst() }
        let triggerField = triggerFields[which]
        func flags(_ names: ArraySlice<String>) -> NSEvent.ModifierFlags {
            var m: NSEvent.ModifierFlags = []
            if names.contains("ctrl") { m.insert(.control) }
            if names.contains("opt") { m.insert(.option) }
            if names.contains("shift") { m.insert(.shift) }
            if names.contains("cmd") { m.insert(.command) }
            return m
        }
        func event(_ type: NSEvent.EventType, _ code: UInt16, _ m: NSEvent.ModifierFlags) -> NSEvent? {
            NSEvent.keyEvent(with: type, location: .zero, modifierFlags: m, timestamp: ProcessInfo.processInfo.systemUptime,
                             windowNumber: panel.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "",
                             isARepeat: false, keyCode: code)
        }
        switch args.first {
        case "begin":
            triggerField.performClick(nil)
        case "flags":
            if triggerField.recording, let e = event(.flagsChanged, 58, flags(args.dropFirst())) { triggerField.flagsChanged(with: e) }
        case "key":
            // (As the window hands it over: a shortcut with ⌘ comes as a key equivalent.)
            if triggerField.recording, args.count > 1, let code = UInt16(args[1]), let e = event(.keyDown, code, flags(args.dropFirst(2))) {
                _ = triggerField.performKeyEquivalent(with: e)
            }
        case "leave":
            stopRecording()
        default:
            break
        }
        return ["title": triggerField.title, "recording": triggerField.recording,
                "trigger": CaptureTrigger.stored(for: CaptureTrigger.languages[which]).spec,
                "triggers": CaptureTrigger.all.map(\.spec), "titles": triggerFields.map(\.title)]
    }

    /// Tests: the key field takes `count` characters as a paste would (0: as it is) → its state: whether it is being
    /// typed in, how much it holds, and how its text lies (one line: the text as tall as the part that shows).
    /// - Parameter typed: letter by letter (in pieces too small for a paste) rather than all at once.
    /// - Parameter entered: ↩ pressed after it.
    /// - Parameter claude: a key of Anthropic's ("sk-ant-…") rather than of OpenAI's.
    func debugKeyText(_ count: Int, typed: Bool = false, entered: Bool = false, claude: Bool = false) -> [String: Any] {
        defer { if entered { keyEntered() } }
        if count > 0 {
            panel.makeFirstResponder(keyField)
            let head = claude ? "sk-ant-test-" : "sk-test-"
            let text = head + String(repeating: "x", count: max(0, count - head.count - 4)) + "a1B2"
            let editor = keyField.currentEditor() as? NSTextView
            var rest = Substring(text)
            while !rest.isEmpty {
                let piece = rest.prefix(typed ? 5 : rest.count)
                rest = rest.dropFirst(piece.count)
                editor?.insertText(String(piece), replacementRange: NSRange(location: NSNotFound, length: 0))
            }
        }
        var out: [String: Any] = ["editing": keyField.currentEditor() != nil, "length": keyField.stringValue.count,
                                  "keysAt": panel.firstResponder.map { String(describing: type(of: $0)) } ?? "none",
                                  "placeholder": keyField.placeholderAttributedString?.string ?? keyField.placeholderString ?? "", "visible": panel.isVisible,
                                  "provider": providerLabel.stringValue, "models": (0..<model.segmentCount).map { model.name(ofSegment: $0) },
                                  "model": model.selectedSegment >= 0 ? model.name(ofSegment: model.selectedSegment) : "",
                                  "time": Date().timeIntervalSince1970]
        if let editor = keyField.currentEditor() as? NSTextView, let clip = editor.superview as? NSClipView {
            out["textHeight"] = editor.frame.height
            out["shownHeight"] = clip.bounds.height
            out["textWidth"] = editor.frame.width
            out["scrolledTo"] = clip.bounds.minX
        }
        return out
    }

    // MARK: Actions

    private func refreshTrigger() {
        for (field, language) in zip(triggerFields, CaptureTrigger.languages) { field.keys = CaptureTrigger.stored(for: language) }
    }

    private func setTrigger(_ new: CaptureTrigger, for language: String) {
        CaptureTrigger.store(new, for: language)
        refreshTrigger()
        NotificationCenter.default.post(name: .motHotKeyChanged, object: nil)
    }

    /// Keys pressed into a language's field. A shortcut must be one a hot key can be, and not the dictionary
    /// window's; and no two languages have the same keys (which one would a press be?).
    private func record(_ pressed: CaptureTrigger, for language: String) -> Bool {
        if case .key(let spec) = pressed.kind {
            let panelKey = UserDefaults.standard.string(forKey: "panelHotKey") ?? PanelController.defaultHotKey
            let quickKey = UserDefaults.standard.string(forKey: PanelController.quickHotKeyPref) ?? "none"
            guard HotKey.parse(spec) != nil, CaptureTrigger(spec: "key:" + panelKey) != pressed, CaptureTrigger(spec: "key:" + quickKey) != pressed,
                  pressed == CaptureTrigger.stored(for: language) || HotKey.isFree(spec) else { return false }
        }
        guard !CaptureTrigger.languages.contains(where: { $0 != language && CaptureTrigger.stored(for: $0) == pressed }) else { return false }
        setTrigger(pressed, for: language)
        return true
    }

    @objc private func modelChanged() {
        let models = AI.models(of: AI.provider)
        AI.model = models[max(0, min(model.selectedSegment, models.count - 1))]
    }

    /// The model row offers the models of whoever the stored key is from (GPT's when there is none), each
    /// with its own choice kept.
    private func refreshModels() {
        let provider = AI.provider
        let models = AI.models(of: provider)
        providerLabel.stringValue = provider.name
        if model.segmentCount != models.count { model.segmentCount = models.count }
        for (i, m) in models.enumerated() where model.name(ofSegment: i) != m.name { model.setName(m.name, forSegment: i) }
        model.selectedSegment = models.firstIndex(of: AI.model) ?? 0
    }

    /// The field never holds a stored key. In its place stands the key's short form ("sk-…a1B2"), in the colour of
    /// the other rows' values; with no key, what to do, in the colour of a placeholder.
    /// - Parameter refused: the Keychain did not take the change just asked for (a key stored, or removed): said in
    ///   the field, in red, until it is used again — a sound alone left the key before looking replaced.
    private func refreshKeyField(refused: String? = nil) {
        refreshModels()
        keyField.stringValue = ""
        keyLength = 0
        let stored: String? = APIKey.hint ?? (APIKey.source == .own ? "••••" : nil)
        let text = refused ?? stored ?? (APIKey.source == .test ? "Test key" : "Paste key")
        let centred = NSMutableParagraphStyle()
        centred.alignment = .center
        let font = NSFont.systemFont(ofSize: 13)
        // (Set higher than the system's line has it, which is a third of a point low for capitals and more for the rest:
        // its own middle in the field's. In a line of the font's height: a baseline moved does not make it taller.)
        centred.minimumLineHeight = CentredLine.height(font)
        centred.maximumLineHeight = centred.minimumLineHeight
        let middle = text.first?.isUppercase == true ? font.capHeight / 2 : WordMiddle.height(of: text, font: font)
        let raise = CapitalCentre.applies ? CentredLine.raise(middle: middle, font: font, scale: panel.backingScaleFactor) : 0
        keyField.placeholderAttributedString = NSAttributedString(string: text, attributes: [
            .font: font, .paragraphStyle: centred, .baselineOffset: raise,
            .foregroundColor: refused != nil ? NSColor.systemRed : stored == nil ? NSColor.placeholderTextColor : NSColor.labelColor])
        keyRefusal = refused
    }
    /// What the key field says after the Keychain refused (tests read it).
    private(set) var keyRefusal: String?
    static let keyNotSaved = "Not saved: Keychain refused", keyNotRemoved = "Not removed: Keychain refused"

    /// A key pasted or typed into the field and not stored with ↩ is stored when the window goes, if it can be one
    /// (twenty characters or more, no spaces); anything else is dropped.
    private func storePendingKey() {
        let typed = keyField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if keyField.currentEditor() != nil { panel.makeFirstResponder(nil) }
        guard !typed.isEmpty else { return }
        if APIKey.looksLikeKey(typed), !APIKey.save(typed) { NSSound.beep(); refreshKeyField(refused: Self.keyNotSaved); return }
        refreshKeyField()
    }

    /// ↩ in the key field stores what was typed in the Keychain ("-" removes the stored key).
    @objc private func keyEntered() {
        let typed = keyField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty else { return }
        // A few letters typed by mistake must not take the place of the stored key.
        guard typed == "-" || APIKey.looksLikeKey(typed) else { TriggerField.refuse(); return }
        if !APIKey.save(typed == "-" ? nil : typed) {
            NSSound.beep()
            refreshKeyField(refused: typed == "-" ? Self.keyNotRemoved : Self.keyNotSaved)
        } else {
            refreshKeyField()
        }
        panel.makeFirstResponder(nil)
    }

    /// The popup's text size (the dictionary window has its own: ⌘+ ⌘− there).
    @objc private func popupSizeChanged() {
        PopupSize.current = PopupSize(rawValue: popupSize.selectedSegment) ?? .medium
    }

    @objc private func sizeChanged() {
        NotificationCenter.default.post(name: ArticleView.textScaleRequest, object: nil,
                                        userInfo: ["mode": ArticleView.Mode.popup.rawValue, "step": size.integerValue])
    }

    @objc private func loginChanged() {
        do {
            if login.state == .on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            login.state = SMAppService.mainApp.status == .enabled ? .on : .off
            NSSound.beep()
        }
    }

    @objc private func dockChanged() { DockIcon.show(dock.state == .on) }
}

extension SettingsController: NSTextFieldDelegate {
    /// A key pasted into the field is stored at once: no ↩, and no row of dots to look at. (Typed letter by letter
    /// it never grows by so much in one step, and waits for ↩.)
    func controlTextDidChange(_ obj: Notification) {
        guard (obj.object as? NSTextField) === keyField else { return }
        let typed = keyField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let grew = typed.count - keyLength
        keyLength = typed.count
        guard grew >= 16, APIKey.looksLikeKey(typed) else { return }
        // (Not from inside the editor's own change: once it is through.)
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.keyField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) == typed else { return }
                self.keyEntered()
            }
        }
    }
}

extension Notification.Name {
    static let motHotKeyChanged = Notification.Name("MotHotKeyChanged")
    static let motHotKeySuspend = Notification.Name("MotHotKeySuspend")
}
