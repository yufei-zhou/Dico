import AppKit
import MotCore
import MotKit

/// The app's menu bar. ⌘⌫ is shown on Remove (the Dictionary menu) but never taken by it: the dictionary window takes it
/// itself with nothing typed (`PanelController.keyEquivalent`), and typing, it deletes back to the line's start — in the
/// window's field, the popup's, the settings'. (A menu item's ⌘⌫ takes the key from the field, even disabled: checked
/// with the item enabled and not.)
final class MainMenu: NSMenu {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.keyCode == 51, event.shortcutModifiers == .command { return false }
        return super.performKeyEquivalent(with: event)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private(set) var library: Library!
    private(set) var engine: LookupEngine!
    private(set) var scheme: DictionarySchemeHandler!
    private(set) var popup: PopupController!
    /// What the popup's lists say after their words.
    private var popupGlosses: Glosses!
    private(set) var hover: HoverController!
    private(set) var words: WordStore!
    private(set) var assistant: Assistant!
    private var askWork: DispatchWorkItem?
    /// The text whose question is on its way (not sent yet).
    private var asking: String?
    var panel: PanelController?
    private var debug: DebugChannel?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let env = ProcessInfo.processInfo.environment
        library = Library(root: env["MOT_ROOT"].map { URL(fileURLWithPath: $0) } ?? Library.defaultRoot)
        library.syncSystemDictionaries()
        RemoteAudio.shared.cacheDirectory = library.root.appendingPathComponent("Audio", isDirectory: true)
        engine = LookupEngine(library: library)
        scheme = DictionarySchemeHandler(library: library)
        popup = PopupController(library: library, scheme: scheme)
        popup.onQuick = { [weak self] on in self?.lightIcon(on) }
        popup.lookup = { [weak self] link in
            self.flatMap { $0.engine.lookup(link: link.key, fragment: link.fragment, from: link.dictionary, in: $0.library.popupDictionaries) }
        }
        CaptureTrigger.forgetHover()
        hover = HoverController(library: library, engine: engine, popup: popup)
        hover.start()
        words = WordStore(root: library.root)
        panel = PanelController(library: library, engine: engine, scheme: scheme, words: words)
        DockIcon.followWindows()
        popup.onOpenInWindow = { [weak self] r in
            self?.popup.close()
            // (The word as the popup's page lit reads it, in that language: French "pain" stays French.)
            self?.panel?.show(query: r.headword, language: r.language)
        }
        popup.onShown = { [weak self] r, frame in self?.popupShown(r, frame: frame) }
        popup.onLitChanged = { [weak self] in self?.popupLitChanged() }
        popup.onSearch = { [weak self] text, language in self?.hover.searchTyped(text, language: language) }
        // (A word read off the list under the field: in the history, as an entry read in the popup is — `recordWhenRead`.)
        popup.onListRead = { [weak self] word, language in self?.words.record(word, language: language) }
        // (The rows under the quick lookup's field: what the icon's menu has, a click away.)
        popup.onCommand = { [weak self] command in
            switch command {
            case .window: self?.panel?.show(query: nil, takeFocus: self?.debug == nil)
            case .settings: self?.panel?.command(",")
            case .quit: NSApp.terminate(nil)
            }
        }
        popup.onAsk = { [weak self] in self?.hover.askAboutShown() }
        popup.onAskTyped = { [weak self] text, language in self?.hover.askTyped(text, language: language) }
        hover.onNoKey = { [weak self] in self?.askForKey() }
        popup.suggest = { [weak self] text in
            guard let self else { return [] }
            let dicts = self.library.popupDictionaries
            // (Chinese typed: the words found by it, those that give it before those that are only near it — each with its
            // language, which a click on it or ↩ opens: "pain" under 面包 is the French word, under 疼痛 the English one,
            // whatever was looked up before. A spelling of both languages is there for each, "table" and "table  FR".)
            // (Those only near it come apart, under their title, as in the window: listed with the others, they were taken
            // for its translation — "电场": wind farm. The review of 7fa7382, A06)
            // (Each with what found it: its row says the definition that gives the Chinese, as the window's does — not what
            // the word's entry says first. The review of 24f0deb, B07)
            if LookupEngine.isChinese(text) { return self.engine.chineseSuggestions(for: text, in: dicts) }
            let likely = Completions.likely(text, languages: Completions.languages(of: dicts, first: self.popup.result?.language))
            return self.engine.likelySuggestions(for: text, in: dicts, likely: likely, limit: 8)
        }
        popupGlosses = Glosses(engine: engine, dictionaries: { [weak self] in self?.library.popupDictionaries ?? [] })
        popupGlosses.onRead = { [weak self] _, _ in self?.popup.glossRead() }
        popup.gloss = { [weak self] word, language in self?.popupGlosses.gloss(of: word, language: language) }
        popup.matchGloss = { [weak self] m in self?.popupGlosses.gloss(of: m) }
        popup.glossLanguage = { [weak self] word in self?.popupGlosses.language(of: word) }
        popup.glossesNewList = { [weak self] in self?.popupGlosses.newList() }
        popup.lookupWord = { [weak self] word, language in
            guard let self else { return nil }
            return self.engine.lookup(selection: word, in: self.library.popupDictionaries, hint: language)
        }
        popup.lookupGuess = { [weak self] word, language in
            guard let self else { return nil }
            return self.engine.lookup(selection: word, in: self.library.popupDictionaries, hint: language, language: language)
        }
        assistant = Assistant(root: library.root)
        hover.assistant = assistant
        hover.windowArticle = { [weak self] in self?.panel.flatMap { $0.isVisible ? $0.article : nil } }
        panel?.onShow = { [weak self] _ in
            guard let self, let panel = self.panel else { return }
            self.askWork?.cancel()
            self.asking = nil
            self.assistant.cancel(in: panel.article)
        }
        panel?.onEmptied = { [weak self] in
            guard let self, let panel = self.panel else { return false }
            // (A sentence's page has nothing but its answer: with the sentence gone from the field, the answer goes too
            // — on its way or there already. A word's answer stays with the word's page.)
            let sentence = panel.article.currentResult.map { $0.sections.isEmpty && $0.headword.isEmpty } == true
            guard self.asking != nil || sentence else { return false }
            self.askWork?.cancel()
            self.asking = nil
            if sentence { self.assistant.cancel(in: panel.article) }
            panel.article.showAI(nil)
            return true
        }
        panel?.onAsk = { [weak self] text, named in self?.askInWindow(text, named: named) }
        // ⌥Space with ⌥ as the capture key: the Space makes it a shortcut, not a lookup of the word under the
        // pointer — as any other key pressed with ⌥ does, which the key monitor sees and this one it does not.
        panel?.onHotKey = { [weak self] in self?.hover.keyDown() }
        // (The box open already: its own shortcut closes it — also where it could not take the keys, and a key typed
        // elsewhere would close it first, for the shortcut to open it again.)
        panel?.onQuickHotKey = { [weak self] in
            guard let self else { return }
            if !self.popup.isQuick { self.hover.keyDown() }
            self.toggleQuick()
        }
        panel?.aiConfigured = { [weak self] in self?.assistant.isConfigured ?? false }

        if let dir = env["MOT_DEBUG_DIR"] {
            AudioPlayer.muted = env["MOT_AUDIBLE"] == nil
            let d = DebugChannel(dir: URL(fileURLWithPath: dir), app: self)
            debug = d
            hover.onTrace = { [weak d] t in d?.trace(t) }
            popup.article.audio.onEvent = { [weak d] e in d?.trace(["audio": e]) }
            panel?.article.audio.onEvent = { [weak d] e in d?.trace(["audio": e]) }
            RemoteAudio.shared.onEvent = { [weak d] e in d?.trace(["remoteAudio": e]) }
            assistant.onRequest = { [weak d] r in d?.trace(["ai": r]) }
        }
        NotificationCenter.default.addObserver(forName: OCRCapture.wedgedNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.restartWhenIdle() }
        }
        if !AccessibilityCapture.isTrusted, debug == nil {      // tests never ask
            let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            AXIsProcessTrustedWithOptions(options)
            // Once access is granted in System Settings, listen afresh: no relaunch needed.
            trustTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] timer in
                MainActor.assumeIsolated {
                    guard AccessibilityCapture.isTrusted else { return }
                    timer.invalidate()
                    self?.trustTimer = nil
                    self?.hover.watchInput()
                }
            }
        }
        rebuildOutdatedIndexes()
        // Pictures of the screen are read in a process of their own, which is replaced when the
        // system's recognizer does not come back (`RecognitionHelper`).
        if let executable = Bundle.main.executableURL, env["MOT_NO_RECOGNIZER"] == nil {
            // Whether the system's models were prepared is true of one system version: an update starts over.
            let system = ProcessInfo.processInfo.operatingSystemVersionString, key = "recognizerReady"
            let helper = RecognitionHelper(executable: executable, arguments: ["--recognizer"], ready: UserDefaults.standard.string(forKey: key) == system)
            helper.onReadyChange = { ready in
                if ready { UserDefaults.standard.set(system, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) }
            }
            // The record the system keeps of its models for this app is looked at with each warm-up, and a
            // broken one removed (`RecognizerModel`) — five times at most on one system version. About one
            // record in four comes out broken (5 of 19), so five in a row is one case in a thousand; and if
            // a system should write it wrong every time, the app is better off reading with what there is.
            let repairs = "recognizerRepairs"
            let made = UserDefaults.standard.string(forKey: repairs).flatMap { stored -> Int? in
                let parts = stored.components(separatedBy: "|")
                return parts.count == 2 && parts[0] == system ? Int(parts[1]) : nil
            } ?? 0
            // (A test instance looks at the app's record and never removes it; it may be given one of its own.)
            helper.model = RecognizerModel.folder(for: executable).map { RecognizerModel.Record(folder: $0, removable: debug == nil) }
            if debug != nil, let own = env["MOT_MODEL_CACHE"] { helper.model = RecognizerModel.Record(folder: URL(fileURLWithPath: own), removable: true) }
            if debug != nil { helper.forcedVerdict = env["MOT_MODEL_VERDICT"].flatMap(RecognizerModel.Verdict.init(rawValue:)) }
            helper.repairsAllowed = max(0, 5 - made)
            helper.onModelChange = { status in
                if status.verdict == .whole { UserDefaults.standard.removeObject(forKey: repairs) }
                else if status.repairs > 0 { UserDefaults.standard.set("\(system)|\(made + status.repairs)", forKey: repairs) }
            }
            RecognitionHelper.shared = helper
        }
        // (Tests of the helper under a launch as the Finder's, where a test instance may not look at the screen, ask for the warm-up.)
        if OCRCapture.hasPermission || (debug != nil && env["MOT_WARM_RECOGNIZER"] != nil) {
            let languages = OCRCapture.languages(of: library.popupDictionaries), scale = NSScreen.main?.backingScaleFactor ?? 2
            if let helper = RecognitionHelper.shared { helper.warm(languages: languages, scale: scale) } else { OCRCapture.prewarm(languages: languages, scale: scale) }
        }
        warmUpLookups()
        // Started by the user (Finder, Spotlight, Launchpad), the window comes up: an app with no icon
        // would otherwise show nothing at all, as if it had not started. Started at login, again after
        // an update, or by Mot itself (`restart`) — `--args -launchHidden YES`, which lasts for that
        // start only — nothing shows. (A test instance follows this rule when it asks, MOT_LAUNCH_RULE;
        // its window then comes up without the keyboard.)
        if debug == nil { UserDefaults.standard.set(true, forKey: "launchedBefore") }
        let quiet = Self.launchedAtLogin() || UserDefaults.standard.bool(forKey: "launchHidden")
        let rule = debug == nil || env["MOT_LAUNCH_RULE"] != nil
        if library.records.isEmpty || (rule && !quiet) {
            // A window ordered in while the app is launching is made key at the end of the launch, asked or
            // not: a test instance's comes in just after it, and so never takes the keyboard.
            if debug == nil { panel?.show(query: nil) } else {
                DispatchQueue.main.async { [weak self] in MainActor.assumeIsolated { self?.panel?.show(query: nil, takeFocus: false) } }
            }
        }
        if !openedAtLaunch.isEmpty { application(NSApp, open: openedAtLaunch); openedAtLaunch = [] }
    }

    private var trustTimer: Timer?

    /// Whether the system started the app as a login item (asked while the launch is being handled).
    private static func launchedAtLogin() -> Bool {
        guard let e = NSAppleEventManager.shared().currentAppleEvent, e.eventID == kAEOpenApplication else { return false }
        return e.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }

    func applicationWillTerminate(_ notification: Notification) {
        // (A test instance stores nothing of its windows: it shares the user's preferences.)
        if ProcessInfo.processInfo.environment["MOT_DEBUG_DIR"] == nil { panel?.saveStateBeforeQuit() }
        // (The quick box open at the end — a logout, a restart: what is in it is kept as its closing keeps it.)
        popup?.keepQuickText()
        AICache.flush()
        RecognitionHelper.shared?.shutdown()
    }

    /// The first word looked up in a language makes the system load its word-form data for that
    /// language, and a few seconds later a language model once more — which the first key press
    /// would otherwise wait for. So a French and an English word are looked up at launch, in the
    /// background, while nobody is waiting.
    private func warmUpLookups() {
        let (engine, dictionaries) = (engine!, library.popupDictionaries)
        DispatchQueue.global(qos: .utility).async {
            for (text, word) in [("Les enfants jouaient dans le jardin.", "jouaient"), ("The children were playing in the garden.", "playing")] {
                _ = engine.lookup(text: text, offset: (text as NSString).range(of: word).location, in: dictionaries)
            }
        }
    }

    // MARK: Starting afresh

    private var restartTimer: Timer?

    /// Only when no helper process could be started and this process reads the screen itself:
    /// the system's text recognizer has stopped answering here (`OCRCapture.isWedged`),
    /// and only a fresh process reads the screen again: start one and leave — once none of Mot's
    /// windows is open, so that nothing being read or typed there goes away under the user's hands
    /// (the dictionary window comes back where it was). At most three times in ten minutes: when a
    /// fresh process does not help either, the next try waits for that.
    private func restartWhenIdle() {
        // Tests keep the process they started, unless they ask for this.
        guard restartTimer == nil, debug == nil || ProcessInfo.processInfo.environment["MOT_RESTART_WHEN_WEDGED"] != nil else { return }
        restartTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else { timer.invalidate(); return }
                guard OCRCapture.isWedged else {        // it has come back after all
                    timer.invalidate()
                    self.restartTimer = nil
                    return
                }
                let open = self.popup.isVisible || self.panel?.isVisible == true || NSApp.windows.contains { $0 is SettingsPanel && $0.isVisible }
                let key = "restarts", now = Date().timeIntervalSince1970
                let recent = (UserDefaults.standard.array(forKey: key) as? [Double] ?? []).filter { now - $0 < 600 }
                guard !open, recent.count < 3 else { return }
                timer.invalidate()
                UserDefaults.standard.set(recent + [now], forKey: key)
                self.restart()
            }
        }
    }

    private func restart() {
        // The shortcut is given back first: the new process asks for it before this one is gone.
        NotificationCenter.default.post(name: .motHotKeySuspend, object: nil)
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        configuration.activates = false
        configuration.addsToRecentItems = false
        // As after an update: no window comes up. None was open, and nobody asked for one.
        configuration.arguments = ["-launchHidden", "YES"]
        if debug != nil { configuration.environment = ProcessInfo.processInfo.environment }     // tests: the same library and debug folder
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { [weak self] _, error in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    if error == nil { NSApp.terminate(nil); return }
                    // No new process: stay, with the shortcut back, and try again (within the same limit).
                    NotificationCenter.default.post(name: .motHotKeyChanged, object: nil)
                    self?.restartTimer = nil
                    self?.restartWhenIdle()
                }
            }
        }
    }

    // MARK: Menus, the menu bar's icon

    private(set) var statusItem: NSStatusItem?
    private(set) var menusBuilt = false
    private var pauseItems: [NSMenuItem] = []

    private func item(_ title: String, _ command: String, key: String = "", modifiers: NSEvent.ModifierFlags = .command) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: #selector(menuCommand(_:)), keyEquivalent: key)
        i.keyEquivalentModifierMask = modifiers
        i.target = self
        i.representedObject = command
        return i
    }

    /// The app's menus. The ⌘ keys shown in them are the dictionary window's own (`PanelController.command`): with
    /// that window in front it takes them itself, and the menu is how they are found — and used with the mouse.
    func buildMenus() {
        let main = MainMenu()
        func menu(_ title: String, _ items: [NSMenuItem]) -> NSMenu {
            let m = NSMenu(title: title)
            items.forEach { m.addItem($0) }
            let top = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            top.submenu = m
            main.addItem(top)
            return m
        }
        func system(_ title: String, _ action: Selector, key: String = "", modifiers: NSEvent.ModifierFlags = .command) -> NSMenuItem {
            let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
            i.keyEquivalentModifierMask = modifiers
            return i
        }
        let pause = item("Pause Word Capture", "pause")
        pauseItems.append(pause)
        _ = menu("Dico", [
            item("About Dico", "about"), .separator(),
            item("Settings…", ",", key: ","), .separator(),
            pause, .separator(),
            system("Hide Dico", #selector(NSApplication.hide(_:)), key: "h"),
            system("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), key: "h", modifiers: [.command, .option]),
            system("Show All", #selector(NSApplication.unhideAllApplications(_:))), .separator(),
            system("Quit Dico", #selector(NSApplication.terminate(_:)), key: "q"),
        ])
        _ = menu("File", [
            item("Import Dictionary…", "o", key: "o"),
            item("Import Words…", "importwords"),
            item("Export Saved Words…", "exportwords"), .separator(),
            system("Close Window", #selector(NSWindow.performClose(_:)), key: "w"),
        ])
        _ = menu("Edit", [
            system("Undo", Selector(("undo:")), key: "z"), system("Redo", Selector(("redo:")), key: "z", modifiers: [.command, .shift]), .separator(),
            system("Cut", #selector(NSText.cut(_:)), key: "x"), system("Copy", #selector(NSText.copy(_:)), key: "c"),
            system("Paste", #selector(NSText.paste(_:)), key: "v"), system("Select All", #selector(NSText.selectAll(_:)), key: "a"),
        ])
        _ = menu("Dictionary", [
            item("Look Up", "l", key: "l"), .separator(),
            item("Recent", "1", key: "1"), item("Saved Words", "2", key: "2"), .separator(),
            item("Save / Unsave Word", "d", key: "d"), item("Remove from Recent", "delete", key: "\u{8}"), item("Pronounce", "r", key: "r"),
            item("Ask AI", "return", key: "\r"), item("Look Up Online", "e", key: "e"), .separator(),
            item("Back", "[", key: "["), item("Forward", "]", key: "]"), .separator(),
            item("Zoom In", "+", key: "+"), item("Zoom Out", "-", key: "-"), item("Actual Size", "0", key: "0"),
        ])
        NSApp.windowsMenu = menu("Window", [
            system("Minimize", #selector(NSWindow.performMiniaturize(_:)), key: "m"),
            system("Zoom", #selector(NSWindow.performZoom(_:))), .separator(),
            item("Dictionary", "window", key: "0", modifiers: [.command, .option]),
        ])
        NSApp.mainMenu = main
        menusBuilt = true
        buildStatusItem()
    }

    /// In the menu bar: a click is the quick lookup; the other button's menu has the window, a pause for the lookups
    /// on the screen, the settings.
    func buildStatusItem() {
        let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        status.button?.image = MenuBarIcon.make()
        let pause2 = item("Pause Word Capture", "pause")
        pauseItems.append(pause2)
        let m = NSMenu()
        onlyInMenus = [item("Import Dictionary…", "o"), item("Import Words…", "importwords"), item("Export Saved Words…", "exportwords"), .separator(),
                       item("About Dico", "about")]
        ([item("Open Dictionary", "window"), pause2, .separator()] + onlyInMenus + [item("Settings…", ","), .separator(),
         NSMenuItem(title: "Quit Dico", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")]).forEach { m.addItem($0) }
        // A click is the quick lookup; the menu is the other button's (or ⌃ and a click).
        statusMenu = m
        status.button?.target = self
        status.button?.action = #selector(statusPressed(_:))
        status.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])
        if #available(macOS 27.0, *) { status.expandedInterfaceDelegate = self }
        statusItem = status
    }

    /// The icon is lit for as long as its box hangs from it, as an icon whose menu is open is. (It only flashed at the
    /// click.) Since macOS 27 the system lights it itself, for a click it has handed over as a "session"
    /// (`iconSessionBegan`): the session is given back here when the box goes any other way than by the icon. Before
    /// that the button is lit by hand — it puts its own light out when the click is let go, so it is lit again then,
    /// and kept so.
    private func lightIcon(_ on: Bool) {
        iconLit = on
        if #available(macOS 27.0, *) {
            if !on { endIconSession?(); endIconSession = nil }
            return
        }
        statusItem?.button?.highlight(on)
        lightKeeper?.invalidate()
        lightKeeper = nil
        guard on else { return }
        let keeper = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.iconLit, let button = self.statusItem?.button else { return }
                if NSEvent.pressedMouseButtons == 0, !button.isHighlighted { button.highlight(true) }
            }
        }
        // (While the click is still held too: the button follows the mouse in a loop of its own.)
        RunLoop.main.add(keeper, forMode: .common)
        lightKeeper = keeper
    }
    private(set) var iconLit = false
    private var lightKeeper: Timer?

    // MARK: The icon's session (macOS 27)

    /// Gives the session under way back to the system (its light goes out). Nil: none.
    private var endIconSession: (@MainActor () -> Void)?
    private var iconSessionStart = Date.distantPast
    private var quickOpened = Date.distantPast
    /// How close two things are that one click did (the system's call and the button's own, in either order).
    private static let oneClick: TimeInterval = 0.3
    /// Tests: what the last session came to.
    private(set) var debugIconSession = ""

    /// The system has taken a click on the icon and lit it. The box opens under it; where it is open already (by its
    /// shortcut: no session then), the click closes it, as it always has. The other button's click, or ⌃ with it, is
    /// the menu's.
    /// - Parameter buttons: the mouse buttons down. end: gives the session back.
    func iconSessionBegan(buttons: Int, control: Bool, end: @escaping @MainActor () -> Void) {
        iconSessionStart = Date()
        func giveBack(_ why: String) { debugIconSession = why; DispatchQueue.main.async { end() } }
        if buttons & 2 != 0 || control {
            giveBack("menu")
            DispatchQueue.main.async { [weak self] in self?.showStatusMenu() }
            return
        }
        if popup.isQuick, popup.isVisible {
            // (Opened by this very click — the button's own call came first: the session is its light.)
            if Date().timeIntervalSince(quickOpened) < Self.oneClick { endIconSession = end; debugIconSession = "adopted"; return }
            endIconSession = end
            debugIconSession = "closed"
            popup.close()
            return
        }
        // (The click that closes the box — any click outside it does — is not to open it again.)
        if Date().timeIntervalSince(popup.quickClosed) < Self.oneClick { giveBack("closed just before"); return }
        endIconSession = end
        debugIconSession = "opened"
        toggleQuick()
        if !(popup.isQuick && popup.isVisible) { endIconSession = nil; giveBack("not opened") }
    }

    /// The system has ended the session (the icon clicked again, another icon's menu opened, …): the box goes with it.
    /// (Not one ended as it began: were the box's taking the keys to end it, the box would never open.)
    func iconSessionEnded() {
        endIconSession = nil
        guard Date().timeIntervalSince(iconSessionStart) > Self.oneClick else { debugIconSession += ", ended at once"; return }
        debugIconSession += ", ended"
        if popup.isQuick, popup.isVisible { popup.close() }
    }

    private(set) var statusMenu: NSMenu?
    /// What the app's menus have and the icon's does not: in it too while the app is out of the Dock, and so without menus.
    private var onlyInMenus: [NSMenuItem] = []

    @objc private func statusPressed(_ sender: Any?) {
        let e = NSApp.currentEvent
        guard e?.type == .rightMouseDown || e?.modifierFlags.contains(.control) == true else {
            // (This click was the session's: seen to there.)
            if Date().timeIntervalSince(iconSessionStart) < Self.oneClick { return }
            toggleQuick(byClick: true)
            return
        }
        // (…and so was this one.)
        if Date().timeIntervalSince(iconSessionStart) < Self.oneClick { return }
        showStatusMenu()
    }

    /// Tests: the icon's menu is not opened (it would be on the user's screen).
    var debugNoMenu = false

    private func showStatusMenu() {
        if popup.isQuick { popup.close() }
        prepareStatusMenu()
        if debugNoMenu { return }
        // (The item shows a menu it has: it has this one for as long as it is open.)
        statusItem?.menu = statusMenu
        statusItem?.button?.performClick(nil)
        statusItem?.menu = nil
    }

    func prepareStatusMenu() { onlyInMenus.forEach { $0.isHidden = DockIcon.isShown } }

    /// The quick lookup under the menu bar's icon: opened, or closed if it is open.
    /// - Parameter byClick: on the icon. (The click that closes it — any click outside it does — comes to the icon as
    ///   well, a moment later: it is not opened again by it.)
    func toggleQuick(byClick: Bool = false, at place: CGRect? = nil) {
        if popup.isQuick, popup.isVisible { popup.close(); return }
        if byClick, Date().timeIntervalSince(popup.quickClosed) < 0.3 { return }
        // (A word being read for the key pressed just before — the ⌥ of ⌥Space — is not this box's to show, nor to close.)
        hover.giveUpPress()
        quickOpened = Date()
        // (A test's windows take no keys — but for the one test of just that: MOT_TAKE_KEYS.)
        popup.openQuick(under: place ?? quickAnchor(), takeKeys: debug == nil || ProcessInfo.processInfo.environment["MOT_TAKE_KEYS"] != nil)
    }

    /// Where the quick lookup hangs: under the icon in the menu bar, its left edge under the icon's; where the icon
    /// is not on the screen (the notch, a tool that tidies the menu bar, a full-screen app), at the top right of the
    /// screen the pointer is on — as far from its edge as an entry is wide, which then has the room it wants.
    private func quickAnchor() -> CGRect {
        if let w = statusItem?.button?.window, w.isVisible, w.occlusionState.contains(.visible),
           NSScreen.screens.contains(where: { $0.frame.contains(CGPoint(x: w.frame.midX, y: w.frame.midY)) }) { return w.frame }
        let p = NSEvent.mouseLocation
        let s = NSScreen.screens.first { $0.frame.contains(p) } ?? NSScreen.main ?? NSScreen.screens[0]
        let left = max(s.visibleFrame.minX + 4, s.visibleFrame.maxX - 4 - popup.width)
        return CGRect(x: left, y: s.visibleFrame.maxY, width: 24, height: max(s.frame.maxY - s.visibleFrame.maxY, 1))
    }

    /// The Dictionary menu's ⌘D says the word and the language it saves or unsaves: the page's ("Unsave “pain” · FR").
    @objc func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.representedObject as? String == "d" { menuItem.title = panel?.starMenuTitle ?? "Save / Unsave Word" }
        // ⌘⌫ says the word it takes out of the list shown ("Remove “chair” from Recent"); none lit, or something typed: none.
        if menuItem.representedObject as? String == "delete" {
            let remove = panel?.removeMenuItem ?? (title: "Remove from Recent", enabled: false)
            menuItem.title = remove.title
            return remove.enabled
        }
        return true
    }

    @objc private func menuCommand(_ sender: NSMenuItem) {
        guard let command = sender.representedObject as? String, let panel else { return }
        switch command {
        case "about":
            // (Which build this is: the number of commits it was made from, and the commit — as the build wrote them.)
            let info = Bundle.main.infoDictionary ?? [:]
            let build = [info["CFBundleVersion"] as? String, info["DicoCommit"] as? String].compactMap { $0 }.filter { !$0.isEmpty && $0 != "unknown" }
            NSApp.activate(ignoringOtherApps: true)   // (from the icon's menu another app is in front)
            NSApp.orderFrontStandardAboutPanel(options: build.isEmpty ? [:] : [.version: build.joined(separator: " · ")])
        case "window": panel.show(query: nil)
        case "pause":
            hover.paused.toggle()
            pauseItems.forEach { $0.state = hover.paused ? .on : .off }
            statusItem?.button?.appearsDisabled = hover.paused
        case ",", "o", "importwords", "exportwords": panel.command(command)
        default:
            // The rest act on what the dictionary window shows: it comes up for them.
            if !panel.isVisible { panel.show(query: nil) }
            panel.command(command)
        }
    }

    /// A dictionary opened with the app (double-clicked, dropped on its icon): imported. (Opened with the app while it
    /// starts, the files come before the window is made: they wait for it.)
    func application(_ application: NSApplication, open urls: [URL]) {
        guard let panel else { openedAtLaunch += urls; return }
        panel.show(query: nil, takeFocus: debug == nil)
        panel.importDictionaries(urls)
    }
    private var openedAtLaunch: [URL] = []

    /// Closing the windows leaves the app running: it reads words on the screen.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// Opening the app again while it runs (Finder, Spotlight, Launchpad, its icon in the Dock) shows the dictionary window.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        panel?.show(query: nil, takeFocus: debug == nil)     // tests: never take the keyboard
        return false
    }

    private var historyWork: DispatchWorkItem?

    /// What the dictionary window would ask GPT about a text: a word is explained, anything
    /// longer translated. nil when there is no key or nothing to ask.
    /// - Parameter found: the dictionaries have an entry for it: an expression of a few words ("look forward to") is
    ///   explained as a word is, not translated as a sentence.
    /// - Parameter language: of the page read, for a word the dictionaries have ("pain" on a French page is another
    ///   question than on an English one).
    private func windowTask(for text: String, found: Bool = false, language: String? = nil) -> AI.Task? {
        guard assistant.isConfigured, AI.isAskable(text) else { return nil }
        let q = text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        let words = Sentence.wordCount(q)
        let single = (words <= 1 || (found && words <= 6)) && !WordAt.isCJK(q)
        return single ? .word(q, sentence: nil, language: found ? language : nil) : .translate(q)
    }

    /// An answer was asked for and no key is stored: the settings, with the cursor in the field for one.
    private func askForKey() {
        panel?.settings.show(takeFocus: debug == nil, atKey: true)
    }

    /// The dictionary window asks the AI on ↩ (about text no dictionary has), ⌘↩ and the page's button — never by
    /// itself once the typing pauses: what is typed may be a draft, and nothing of it leaves the Mac until asked about.
    /// - Parameter named: the AI was asked for by name (its button, ⌘↩): with no key stored, the settings open at the
    ///   field for one. (↩ on a word no dictionary has leaves its page as it is.)
    private func askInWindow(_ text: String, named: Bool) {
        askWork?.cancel()
        asking = nil
        // (What is not sent — a letter, a number, punctuation —, key or none: the Mac says so. The settings opened for a
        // key to send it with. The review of 7fa7382, D04)
        guard AI.isAskable(text) else { if named { NSSound.beep() }; return }
        guard assistant.isConfigured else { if named { askForKey() }; return }
        guard let panel else { return }
        let found = panel.article.currentResult.map { !$0.sections.isEmpty } ?? false
        // (Asked for by name about what is not sent — a letter, a number, punctuation —: the Mac says so; its button is
        // dimmed.)
        guard let task = windowTask(for: text, found: found, language: panel.article.askedLanguage) else { if named { NSSound.beep() }; return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, let panel = self.panel else { return }
            self.asking = nil
            guard panel.isVisible else { return }
            self.assistant.ask(task, in: panel.article, top: found, named: named)
        }
        askWork = work
        asking = text
        DispatchQueue.main.async(execute: work)
    }

    /// A word that stays in the popup for a moment was read: it goes into the history.
    private func popupShown(_ r: LookupResult, frame: NSRect) {
        debug?.popupShown(r, frame: frame, windowID: popup.panel.windowNumber)
        recordWhenRead(r)
    }

    /// Another page of the word lit in the popup: what is read now goes in the history as read — once it has stayed as
    /// long as a page shown does (a page passed through on the way to another is not), in its language; the window and
    /// the Recent list open it so ("mange" read on the English page after the French "manger": the English mange).
    private func popupLitChanged() {
        guard popup.isVisible, let r = popup.result else { return }
        recordWhenRead(r)
    }

    /// The page shown in the popup goes in the history once it has stayed 1.2 s, as the page lit then reads it.
    private func recordWhenRead(_ r: LookupResult) {
        historyWork?.cancel()
        guard !r.sections.isEmpty, !LookupResult.isPageName(r.headword) else { return }
        let headword = r.headword
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.popup.isVisible, self.popup.result?.headword == headword else { return }
            // (As the page lit reads it, in its language — the key's, its sentence's, or the other page's the reader went
            // to: the window opens it in that one.)
            let read = self.popup.article.currentReading ?? r
            self.words.record(read.headword, language: read.language)
        }
        historyWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: work)
    }

    /// Indexes from an older Mot version are rebuilt once, in the background.
    private func rebuildOutdatedIndexes() {
        let lib = library!
        let outdated = lib.records.filter { $0.kind == .mdict && lib.dictionary($0.id) == nil && FileManager.default.fileExists(atPath: $0.mdxPath) }
        // The indexes of the dictionaries' Chinese (a word found by its Chinese): made once, where missing — a minute
        // or two of one core for a large dictionary.
        // (Read again in turn with the imports asked for meanwhile: the same file dropped in again would be built into the
        // same place at the same time.)
        lib.makeChineseIndexes(after: { for r in outdated { Library.importQueue.sync { _ = try? lib.importMDX(URL(fileURLWithPath: r.mdxPath)) } } })
    }
}

/// macOS 27: an icon in the menu bar that opens a window of its own is lit by the system, for as long as the "session"
/// it begins at the click lasts. (Lighting the button by hand draws nothing there any more.)
@available(macOS 27.0, *)
extension AppDelegate: @preconcurrency NSStatusItemExpandedInterfaceDelegate {
    func statusItem(_ statusItem: NSStatusItem, didBegin session: NSStatusItemExpandedInterfaceSession) {
        iconSessionBegan(buttons: NSEvent.pressedMouseButtons, control: NSEvent.modifierFlags.contains(.control)) { session.cancel() }
    }

    func statusItemDidEndExpandedInterfaceSession(_ statusItem: NSStatusItem, animated: Bool) {
        iconSessionEnded()
    }
}
