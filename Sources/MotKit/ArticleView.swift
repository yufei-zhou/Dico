import AppKit
import WebKit
import Network
import os
import MotCore

/// A web view that turns pinch and ⌘-scroll into text-size steps instead of zooming the page.
public final class ZoomableWebView: WKWebView {
    var onZoomStep: ((Int) -> Void)?
    private var pinch: CGFloat = 0
    private var wheel: CGFloat = 0
    /// When the mouse button last went down or up in the page: a web link is opened in the
    /// browser only as the answer to a click, never because a dictionary's script says so.
    private(set) var lastClick = Date.distantPast

    /// Mot's windows never take the keyboard by themselves, so a click in one usually comes while it
    /// is not the key window; the web view then took it only as making the window key, and a chip or
    /// a link needed a second click.
    public override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    /// Nothing dropped on a page is the page's: a file dropped on the window's (its cover says "Drop a dictionary file
    /// here") is the window's, to import. (Registered for files and links, the page took the drop, and its navigation
    /// was refused: nothing came of it.)
    public override func registerForDraggedTypes(_ newTypes: [NSPasteboard.PasteboardType]) {}
    public override func mouseDown(with event: NSEvent) { lastClick = Date(); super.mouseDown(with: event) }
    public override func mouseUp(with event: NSEvent) { lastClick = Date(); super.mouseUp(with: event) }

    public override func magnify(with event: NSEvent) {
        if event.phase == .began { pinch = 0 }
        pinch += event.magnification
        while pinch > 0.12 { pinch -= 0.12; onZoomStep?(1) }
        while pinch < -0.12 { pinch += 0.12; onZoomStep?(-1) }
    }

    public override func smartMagnify(with event: NSEvent) {}

    public override func scrollWheel(with event: NSEvent) {
        guard event.modifierFlags.contains(.command) else {
            if !elastic(event) { super.scrollWheel(with: event) }
            return
        }
        wheel += event.hasPreciseScrollingDeltas ? event.scrollingDeltaY : event.scrollingDeltaY * 10
        while wheel > 24 { wheel -= 24; onZoomStep?(1) }
        while wheel < -24 { wheel += 24; onZoomStep?(-1) }
    }

    // MARK: Past the top and the bottom
    //
    // The system stretches a page past its edge by as much as the flick was fast (69 px measured for a very fast
    // one, in a popup at most 540 pt high) and has no setting for how far. So the page never leaves its edges
    // (`overscroll-behavior: none` in the shell) and this view moves it instead: fingers pulling past an edge
    // stretch it by less and less, and a glide that arrives at an edge bumps it once, never by more than `limit`.

    /// How far the page is from its top and its bottom, in points, as it last said.
    var edges: (top: CGFloat, bottom: CGFloat) = (0, 0)
    /// How far the page is drawn from where it belongs: down past its top (> 0) or up past its bottom (< 0).
    public private(set) var stretch: CGFloat = 0
    /// The furthest a glide bumps the page, and what the fingers' pull comes ever closer to.
    static let limit: CGFloat = 20
    /// Points of bump for each point per second of the glide on arrival (the system's: 0.01).
    static let bumpPerSpeed: CGFloat = 0.01
    /// The spring that brings the page back: e-fold per second.
    static let springRate = 16.0
    private var pull: CGFloat = 0
    private var bumped = false
    private var lastWheel: TimeInterval = 0
    private var spring: Timer?
    private var springStart = 0.0
    private var springFrom: CGFloat = 0
    private var springPeak: CGFloat = 0
    /// (seconds, stretch) of each change, for tests.
    public private(set) var stretchLog: [[Double]] = []
    public func takeStretchLog() -> [[Double]] { defer { stretchLog = [] }; return stretchLog }

    private static func stretch(forPull p: CGFloat) -> CGFloat {
        let d = limit * 1.1
        return (p < 0 ? -1 : 1) * d * (1 - 1 / (abs(p) * 0.1 / d + 1))
    }
    private static func pull(forStretch s: CGFloat) -> CGFloat {
        let d = limit * 1.1, a = min(abs(s), d * 0.98)
        return (s < 0 ? -1 : 1) * (1 / (1 - a / d) - 1) * d / 0.1
    }

    /// True when the event was used up here (fingers pulling the page past an edge).
    private func elastic(_ e: NSEvent) -> Bool {
        defer { lastWheel = e.timestamp }
        guard e.hasPreciseScrollingDeltas else { return false }
        let dy = e.scrollingDeltaY
        let vertical = abs(dy) > abs(e.scrollingDeltaX)
        let scrolls = edges.top + edges.bottom > 1
        if e.momentumPhase.isEmpty {
            if e.phase.contains(.began) {
                // The fingers take over whatever is still stretched.
                stopSpring(); pull = Self.pull(forStretch: stretch); bumped = false
                return false
            }
            if e.phase.contains(.ended) || e.phase.contains(.cancelled) {
                pull = 0
                if stretch != 0 { bumped = true; springFrom = stretch; springPeak = 0; startSpring() }
                return false
            }
            guard e.phase.contains(.changed) else { return false }
            if pull != 0 {
                let next = pull + dy
                pull = (next > 0) == (pull > 0) ? next : 0
                setStretch(Self.stretch(forPull: pull))
                return true
            }
            guard scrolls, vertical, (dy > 0 && edges.top < 0.5) || (dy < 0 && edges.bottom < 0.5) else { return false }
            pull = dy
            setStretch(Self.stretch(forPull: pull))
            return true
        }
        // The glide after the fingers left: one bump when it arrives at an edge.
        guard scrolls, vertical, !bumped, stretch == 0, spring == nil else { return false }
        // (What the page said is a frame or two old: by now it is closer.)
        if (dy > 0 ? edges.top : edges.bottom) <= max(1, 2 * abs(dy)) {
            bumped = true
            let speed = abs(dy) / CGFloat(min(max(e.timestamp - lastWheel, 0.004), 0.02))
            let peak = min(Self.limit, speed * Self.bumpPerSpeed)
            if peak >= 1 { springFrom = 0; springPeak = dy > 0 ? peak : -peak; startSpring() }
        }
        return false
    }

    private func startSpring() {
        spring?.invalidate()
        springStart = CACurrentMediaTime()
        let rate = Double(max(60, window?.screen?.maximumFramesPerSecond ?? 60))
        let timer = Timer(timeInterval: 1 / rate, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.springStep() }
        }
        RunLoop.main.add(timer, forMode: .common)
        spring = timer
    }

    private func springStep() {
        let w = Self.springRate * (CACurrentMediaTime() - springStart)
        // A bump: out to its peak at w = 1 and back. A release: back from where the fingers left it.
        let s = springPeak != 0 ? springPeak * CGFloat(M_E * w * exp(-w)) : springFrom * CGFloat((1 + w) * exp(-w))
        if w > 1, abs(s) < 0.3 { stopSpring(); setStretch(0) } else { setStretch(s) }
    }

    private func stopSpring() { spring?.invalidate(); spring = nil }

    private func setStretch(_ s: CGFloat) {
        guard s != stretch else { return }
        stretch = s
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer?.sublayerTransform = s == 0 ? CATransform3DIdentity : CATransform3DMakeTranslation(0, isFlipped ? s : -s, 0)
        CATransaction.commit()
        if stretchLog.count < 4000 { stretchLog.append([CACurrentMediaTime(), Double(s)]) }
    }

    /// The page where it belongs, at once (other content, or its window was closed).
    public func settle() { stopSpring(); pull = 0; setStretch(0) }
}

/// What the AI card shows (see `ArticleView.showAI`).
public struct AICard: Equatable, Sendable {
    public var busy = false
    /// Who answers ("GPT", "Claude"), and with which model.
    public var service = "GPT"
    public var model = ""
    public var term = ""
    public var ipa = ""
    public var meaning = ""
    public var sentence = ""
    public var note = ""
    public var error = ""
    public var wait = ""
    public var meaningLabel = ""
    public var sentenceLabel = ""
    /// Above the dictionaries (an answer the user asked for about a word that has entries) rather than below them.
    public var top = false
    /// Lines of text to hold room for while the answer streams in (the card is exact once it is complete).
    public var reserve = 0.0
    /// The answer the card shows, asked anew: it keeps the height it has until the new one is whole, rather than a first
    /// answer's room.
    public var again = false
    /// The language of the page it was asked from ("" for any): a word of two languages has a page for each, and the
    /// card is shown on its own only.
    public var language = ""
    public init() {}
}

/// A link between entries, as an entry writes it: `entry://key#place`.
public struct EntryLink: Equatable, Sendable {
    /// What the link names: a word, or a key of the dictionary's own.
    public var key: String
    /// The id of a place inside what the key leads to.
    public var fragment: String?
    /// The dictionary whose article holds the link.
    public var dictionary: String?

    public init(key: String, fragment: String? = nil, dictionary: String? = nil) {
        self.key = key; self.fragment = fragment; self.dictionary = dictionary
    }

    /// "entry://test#h4", "bword://celestial%20sphere", "entry://Nouns-2#ref_noun". nil for a
    /// link that names nothing (a place of the same page: the page scrolls there itself).
    public init?(href: String, dictionary: String? = nil) {
        guard let colon = href.range(of: "://") else { return nil }
        let rest = href[colon.upperBound...]
        let parts = rest.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)
        func decoded(_ s: Substring) -> String { String(s).removingPercentEncoding ?? String(s) }
        let key = decoded(parts[0]).trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        guard !key.isEmpty else { return nil }
        let fragment = parts.count > 1 ? decoded(parts[1]) : ""
        self.init(key: key, fragment: fragment.isEmpty ? nil : fragment, dictionary: dictionary)
    }
}

/// Shows a lookup result: header, then one section per dictionary, then the AI card.
@MainActor
public final class ArticleView: NSObject, WKNavigationDelegate, WKScriptMessageHandler, WKUIDelegate {
    public enum Mode: String, Sendable { case popup, window }

    public let webView: ZoomableWebView
    public let mode: Mode
    let scheme: DictionarySchemeHandler
    let library: Library
    private var generation = 0
    /// The last generation the page said it laid out.
    private var laidOut = 0
    private var shellLoaded = false
    private var queued: [() -> Void] = []
    private var current: LookupResult?
    public var currentResult: LookupResult? { current }
    /// The word shown as the dictionary being read reads it: for the website (see `reading(_:in:)`).
    public var currentReading: LookupResult? { current.map { Self.reading($0, in: litLanguage) } }
    /// The language a question to the AI about the word shown is asked in: the language of the page read — of a word of
    /// two languages, the page lit ("pain": bread or suffering); of a word of one, that one (pain reached from 疼痛 is
    /// the English word, from 面包 the French: one answer would do for neither, and the same spelling with no language
    /// said was one question, answered once for both). None for a word no dictionary has.
    /// (Answers kept from before, asked with no language, are not given for a word whose language is known: it is asked
    /// once more.)
    public var askedLanguage: String? { current.flatMap { Self.askedLanguage(of: $0, lit: litLanguage) } }
    /// What the AI is asked about from a page (its button, ⌘↩): a misspelt word as written; the Chinese an entry was
    /// found by; else what was looked up, or the headword.
    public static func askSubject(of r: LookupResult) -> String { r.asWritten ?? r.byChinese ?? (r.query.isEmpty ? r.headword : r.query) }

    /// What the dictionary window's ⌘↩ and its "Ask AI" button ask about — one answer for both. (The button asked about
    /// the entry the list lit by itself — zip for "能量", couloir for "公交车" — while ⌘↩, which it names, asked about what
    /// was typed: the review of 24f0deb, B08.)
    public enum AskTarget: Equatable, Sendable {
        /// The entry shown (`askSubject`).
        case shown
        /// What is typed.
        case typed(String)
        /// Nothing: what is typed is no question (a number, a letter), and the entry shown is not it.
        case nothing
    }
    /// The entry shown where it is what is typed ("went": go) or its row was chosen — with the keys, a click, ↩ —; else
    /// what is typed, where it may be asked. (A row the list lit by itself, the first word that begins so — "7": 7-Eleven
    /// — or the first that gives a Chinese word, is no choice: the review of 7fa7382, A03 and A07.)
    public nonisolated static func askTarget(typed: String, rowChosen: Bool, shown: LookupResult?) -> AskTarget {
        let text = typed.trimmingCharacters(in: .whitespaces)
        if !text.isEmpty, !rowChosen, let shown, !shows(text, shown) { return AI.isAskable(text) ? .typed(text) : .nothing }
        if shown?.sections.isEmpty == false || text.isEmpty { return .shown }
        return .typed(text)
    }
    /// The page shows what is typed: its word, or the entry it was looked up as ("went": go; "thier": their).
    public nonisolated static func shows(_ text: String, _ r: LookupResult) -> Bool {
        let typed = Fold.key(text)
        return [r.asWritten, r.query, r.headword].contains { $0.map { Fold.key($0) == typed } ?? false }
    }
    public static func askedLanguage(of r: LookupResult, lit: String? = nil) -> String? {
        let languages = sectionLanguages(of: r)
        return languages.count > 1 ? lit ?? r.language : languages.first
    }
    /// The language of the dictionary whose tab is lit: the one the speaker reads the headword in, and whose
    /// pronunciation the header shows ("pain" under 英中 is not "pain" under 法中). Nil: the result's own.
    public private(set) var litLanguage: String?
    /// A tab of another language was lit: what stands outside the page for that language (the popup's website
    /// button) follows.
    public var onLit: (() -> Void)?
    /// Changes whenever new content replaces the AI card: an answer still streaming for the old content is dropped.
    public private(set) var aiEpoch = 0

    /// Called with the content height (in points) once the open dictionaries have laid out, and when it changes later.
    public var onReady: ((CGFloat) -> Void)?
    /// The most of a page the view shows (points): a page is ready once that much of it is laid out (the rest
    /// follows). 0: once all of it is.
    public var fill: CGFloat = 0
    public var onHeightChange: ((CGFloat) -> Void)?
    /// entry:// links ("see also") — look the word up.
    public var onEntryLink: ((EntryLink) -> Void)?
    public var onSpeak: ((LookupResult) -> Void)?
    /// The phrase/word switch in the header was clicked.
    public var onChip: (() -> Void)?
    /// The headword was clicked (popup: open it in the dictionary window).
    public var onOpen: ((LookupResult) -> Void)?
    /// One of the other forms beside the headword was clicked ("另见 find").
    public var onForm: ((String) -> Void)?
    /// The way back from a dictionary's own page (a conjugation table) to the entry it was opened from was clicked.
    public var onBack: (() -> Void)?
    /// The window's "Ask AI" button.
    public var onAskAI: (() -> Void)?
    /// Where a result's word is on the web (Merriam-Webster's site, Larousse's for French): its name, the word, the page.
    public var webLink: ((LookupResult) -> (name: String, short: String, word: String, url: URL)?)?
    /// Who answers "Ask AI" ("GPT", "Claude": whose key is stored).
    public var aiService: (() -> String)?
    public var onScaleChange: ((CGFloat) -> Void)?
    public let audio = AudioPlayer()
    /// Height of the content as last laid out, in points at the current text size.
    public var contentHeight: CGFloat { cssHeight * textScale }
    private var cssHeight: CGFloat = 0

    // MARK: Text size

    /// Steps of 8 %: −3 … +8 around the default.
    public static let scaleRange = -3...8
    private var scaleKey: String { "textScaleStep." + mode.rawValue }
    public private(set) var scaleStep: Int
    public var textScale: CGFloat { CGFloat(pow(1.08, Double(scaleStep))) }

    /// Settings asks a view to change its text size: userInfo ["mode": "popup" | "window", "step": Int].
    public static let textScaleRequest = Notification.Name("MotTextScaleRequest")
    public static func storedScaleStep(_ mode: Mode) -> Int {
        min(max(UserDefaults.standard.integer(forKey: "textScaleStep." + mode.rawValue), scaleRange.lowerBound), scaleRange.upperBound)
    }

    public func setScaleStep(_ step: Int) {
        let s = min(max(step, Self.scaleRange.lowerBound), Self.scaleRange.upperBound)
        guard s != scaleStep else { return }
        scaleStep = s
        UserDefaults.standard.set(s, forKey: scaleKey)
        webView.pageZoom = textScale
        // (WebKit: the size changed while nothing showed the page, the first entry put in it after that divided every place
        // it told by the new size once more — it was taken for shorter than it is, and cut through its last lines. Not
        // where the page has run a script since.)
        webView.evaluateJavaScript("0", completionHandler: nil)
        onScaleChange?(textScale)
    }

    /// Where the pages' network traffic goes: nowhere. The pages are made of the dictionaries' own
    /// files, served by the app; whatever a dictionary's script may try beyond them — also what a
    /// page's policy does not cover, like a connection opened ahead of a link — is sent to a proxy
    /// that does not exist. Nothing is kept on disk either.
    /// (Addresses of this Mac itself are not sent through a proxy by the system: a script can
    /// still open a connection to them, on which the page's policy lets it send nothing.)
    static let offline: WKWebsiteDataStore = {
        let store = WKWebsiteDataStore.nonPersistent()
        // A test may stand in for the proxy, to see that the traffic arrives there.
        let env = ProcessInfo.processInfo.environment
        let port = env["MOT_DEBUG_DIR"] == nil ? nil : env["MOT_DEBUG_PROXY_PORT"].flatMap(UInt16.init).flatMap(NWEndpoint.Port.init(rawValue:))
        store.proxyConfigurations = [ProxyConfiguration(socksv5Proxy: .hostPort(host: "127.0.0.1", port: port ?? 9))]
        return store
    }()

    public init(library: Library, scheme: DictionarySchemeHandler, mode: Mode = .popup) {
        self.library = library
        self.scheme = scheme
        self.mode = mode
        scaleStep = min(max(UserDefaults.standard.integer(forKey: "textScaleStep." + mode.rawValue),
                            Self.scaleRange.lowerBound), Self.scaleRange.upperBound)
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(scheme, forURLScheme: DictionarySchemeHandler.scheme)
        config.websiteDataStore = Self.offline
        config.mediaTypesRequiringUserActionForPlayback = []
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        let controller = WKUserContentController()
        controller.addUserScript(WKUserScript(source: Shell.frameScript, injectionTime: .atDocumentEnd, forMainFrameOnly: false))
        config.userContentController = controller
        config.preferences.isElementFullscreenEnabled = false
        // A hidden web view's process is suspended a few seconds after it was last shown, and the
        // popup is hidden most of the time. Its page has to run before the popup can appear (it
        // reports when it is laid out); a suspended one may not, and then no popup came until the
        // app was started again. The page has no timers of its own: idle, it costs nothing.
        config.preferences.inactiveSchedulingPolicy = .none
        webView = ZoomableWebView(frame: NSRect(x: 0, y: 0, width: 440, height: 300), configuration: config)
        super.init()
        controller.add(WeakMessageHandler(self), name: "mot")
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.setValue(false, forKey: "drawsBackground")
        webView.allowsMagnification = false
        // Apple's dictionary stylesheets follow the system appearance; the popup is always light.
        webView.appearance = NSAppearance(named: .aqua)
        webView.pageZoom = textScale
        webView.onZoomStep = { [weak self] d in self.map { $0.setScaleStep($0.scaleStep + d) } }
        NotificationCenter.default.addObserver(forName: Self.textScaleRequest, object: nil, queue: .main) { [weak self] n in
            let mode = n.userInfo?["mode"] as? String, step = n.userInfo?["step"] as? Int
            MainActor.assumeIsolated {
                guard let self, mode == self.mode.rawValue, let step else { return }
                self.setScaleStep(step)
            }
        }
        webView.load(URLRequest(url: URL(string: "mot://app/shell.html")!))
    }

    private static let log = Logger(subsystem: "local.dico.Dico", category: "page")
    /// The last page shown, to show again if the page has to be loaded anew — and what was put on it since: the AI's
    /// card as it last stood (an answer that came after the page was rendered), the star of a saved word. Without them
    /// a page started anew showed a saved word as not saved (⌘D then removed it), and a card waiting for an answer
    /// that had long come.
    private var lastRender: String?
    private var lastAI: String?
    /// Whether the page shows a card of the AI's (an answer, one on its way, or why none came).
    public var showsAI: Bool { lastAI != nil && lastAI != "ai(null)" }
    private var starShown = false
    /// Whether the page shows its word as saved: what ⌘D and the menu say they will do is decided by it.
    public var isStarShown: Bool { starShown }
    /// Where the page was when Dico started its process anew (the dictionary read, how far into it).
    private var place: String?
    private var reloads: [Date] = []
    private var pings = 0, pongs = 0
    /// When the page was last asked to load (it is made with the view).
    private var loadStarted = Date()
    /// Entries shown since the page's process started, and whether Dico is starting it anew.
    private var shownSinceStart = 0
    private var restarting = false
    /// Times Dico asked WebKit to end the page's process, and the last of them WebKit said it did.
    private var endings = 0, ended = 0
    /// A page process that has shown this many entries, or uses this much memory, is started anew while nothing shows it.
    static let restartAfterEntries = 150
    static let restartAboveMB: UInt64 = 250

    /// Loads the page anew and shows what it showed (its process ended, or it stopped answering).
    /// At most three times a minute: a page that cannot be shown is not loaded over and over.
    public func reloadPage(reason: String) {
        reloads = reloads.filter { $0.timeIntervalSinceNow > -60 }
        guard reloads.count < 3 else { Self.log.error("\(self.mode.rawValue, privacy: .public) page: \(reason, privacy: .public); not loaded again (three times this minute)"); return }
        reloads.append(Date())
        Self.log.error("\(self.mode.rawValue, privacy: .public) page: \(reason, privacy: .public); loading it again")
        loadStarted = Date()
        shellLoaded = false
        queued = []
        showAgain()
        webView.load(URLRequest(url: URL(string: "mot://app/shell.html")!))
    }

    /// The page as it stood, for one loaded anew: what it showed, then the AI's card and the star put on it since.
    private func showAgain(at place: String? = nil) {
        guard let js = lastRender else { return }
        if let place { run("window.motRestore = \(place)") }
        run(js)
        if let ai = lastAI { run(ai) }
        if starShown { run("window.setStar && setStar(true)") }
    }

    public func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        ended = endings
        shownSinceStart = 0
        guard restarting else { reloadPage(reason: "its process ended"); return }
        // Started anew by Dico while nothing showed it: not counted among the reloads. The window's page shows what it
        // showed; the popup's only what it was asked to show since (each popup shows a new page).
        restarting = false
        loadStarted = Date()
        queued = []
        if mode == .window || laidOut < generation { showAgain(at: place) }
        place = nil
        webView.load(URLRequest(url: URL(string: "mot://app/shell.html")!))
    }

    /// The page has not said it laid out what it was given. Does its process run scripts at all? One that answers is
    /// loaded again. One that does not within a second is ended: WebKit starts a new process, where the page is loaded
    /// and shows what it showed. (A page process once spun for good, and no popup showed again until the app was
    /// quit; loading the page again in a process that spins does nothing. That time it was the entry pages' wait for
    /// their fonts, since put right: this is for whatever else may do it.)
    private func recover(reason: String) {
        pings += 1
        let ping = pings
        webView.evaluateJavaScript("0") { [weak self] _, _ in
            MainActor.assumeIsolated { if let self { self.pongs = max(self.pongs, ping) } }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                guard self.pongs < ping, self.endProcess() else { self.reloadPage(reason: reason); return }
                Self.log.error("\(self.mode.rawValue, privacy: .public) page: \(reason, privacy: .public); its process runs no script: ended")
            }
        }
    }

    /// Ends the page's process (WebKit then says so, and the page is loaded in a new one). False where WebKit cannot.
    /// (`_killWebContentProcess` does nothing on macOS 27: the variant that also resets the page's state ends it.)
    private func endProcess() -> Bool {
        let names = ["_killWebContentProcessAndResetState", "_killWebContentProcess"]
        guard let kill = names.map({ NSSelectorFromString($0) }).first(where: { webView.responds(to: $0) }) else { return false }
        // (What is asked of the page from now on waits for the new one.)
        shellLoaded = false
        queued = []
        endings += 1
        let ending = endings
        webView.perform(kill)
        // WebKit says so (`webViewWebContentProcessDidTerminate`). Should it not, the page is loaded anyway: a page left
        // waiting for a process that never ends would show nothing again.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.endings == ending, self.ended < ending else { return }
                self.restarting = false
                self.reloadPage(reason: "its process did not end")
            }
        }
        return true
    }

    /// Where the page is read — the dictionary lit, how far into it —, for `show(…, at:)`. Nil: a page with no entries,
    /// or one that does not answer.
    public func readingPlace(_ then: @escaping @MainActor (String?) -> Void) {
        guard shellLoaded, current != nil else { then(nil); return }
        readingAsks += 1
        let ask = readingAsks
        // (Once: what the page says, or nothing after half a second — a page that does not answer.)
        let answer: @MainActor (String?) -> Void = { [weak self] said in
            guard let self, self.readingAnswers < ask else { return }
            self.readingAnswers = ask
            then(said)
        }
        webView.evaluateJavaScript("window.motPlace ? motPlace() : null") { value, _ in
            let said = value as? String
            MainActor.assumeIsolated { answer(said) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { MainActor.assumeIsolated { answer(nil) } }
    }
    private var readingAsks = 0, readingAnswers = 0

    /// While nothing shows the page: a process that has shown many entries, or grown big, is started anew. (The page's
    /// process grows with every entry shown, a few MB each, and gives nothing back when the page is loaded again:
    /// a GB in a couple of hundred lookups.)
    public func restartIfWorn() {
        guard !restarting, shellLoaded else { return }
        let mb = Self.footprintMB(of: webView)
        guard shownSinceStart >= Self.restartAfterEntries || mb >= Self.restartAboveMB else { return }
        Self.log.notice("\(self.mode.rawValue, privacy: .public) page: started anew after \(self.shownSinceStart, privacy: .public) entries, \(mb, privacy: .public) MB")
        restarting = true
        place = nil
        // The window's page is shown again where it was: the page says where (the popup shows a new page each time).
        guard mode == .window, current != nil else { if !endProcess() { restarting = false }; return }
        placeAsks += 1
        let ask = placeAsks, asked = generation
        webView.evaluateJavaScript("window.motPlace ? motPlace() : null") { [weak self] value, _ in
            let said = value as? String
            MainActor.assumeIsolated { self?.startAnew(ask: ask, generation: asked, said: said) }
        }
        // (A page that does not answer is started anew all the same.)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            MainActor.assumeIsolated { self?.startAnew(ask: ask, generation: asked, said: nil) }
        }
    }

    private var placeAsks = 0, placeAnswers = 0
    /// The page said where it is (or did not, in half a second): its process is ended.
    private func startAnew(ask: Int, generation asked: Int, said: String?) {
        guard placeAnswers < ask else { return }
        placeAnswers = ask
        // (Shown again meanwhile: its page is not taken from under the reader.)
        guard restarting, webView.window?.isVisible != true else { restarting = false; return }
        if generation == asked, let data = said?.data(using: .utf8),
           let told = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let dict = told["dict"] as? String, let y = told["y"] as? Double,
           let json = try? JSONSerialization.data(withJSONObject: ["dict": dict, "y": y, "held": told["held"] as? Bool ?? false]) {
            place = String(data: json, encoding: .utf8)
        }
        if !endProcess() { restarting = false }
    }

    /// The memory the page's process uses (its footprint, as Activity Monitor shows it), in MB; 0 where unknown.
    static func footprintMB(of webView: WKWebView) -> UInt64 {
        guard webView.responds(to: NSSelectorFromString("_webProcessIdentifier")),
              let pid = (webView.value(forKey: "_webProcessIdentifier") as? NSNumber)?.int32Value, pid > 0 else { return 0 }
        var usage = rusage_info_v2()
        let rc = withUnsafeMutablePointer(to: &usage) { p in
            p.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V2, $0) }
        }
        return rc == 0 ? usage.ri_phys_footprint / 1_048_576 : 0
    }

    /// - Parameter failed: what to do instead where the page could not run it (an error in it is no longer only lost).
    private func run(_ js: String, failed: (@MainActor () -> Void)? = nil) {
        let work = { [weak self] in
            guard let self else { return }
            guard let failed else { self.webView.evaluateJavaScript(js, completionHandler: nil); return }
            self.webView.evaluateJavaScript(js) { _, error in
                guard let error else { return }
                Self.log.error("page: \(js.prefix(60), privacy: .public): \(String(describing: error), privacy: .public)")
                MainActor.assumeIsolated { failed() }
            }
        }
        if shellLoaded { work() } else { queued.append(work) }
    }

    /// The languages of a result's dictionaries (of the words they explain), in the order of their tabs.
    public static func sectionLanguages(of r: LookupResult) -> [String] {
        var out: [String] = []
        for s in r.sections {
            if let l = language(of: s, in: r), !out.contains(l) { out.append(l) }
        }
        return out
    }

    /// The language of the words a section's entries explain: its dictionary's — of a dictionary of two (Collins
    /// English–French and French–English), the one the word was found in, as the lookup says, else the word's ("apple"
    /// is on the English page, "pomme" on the French one; it was on its first language's page for both).
    public nonisolated static func language(of s: LookupSection, in r: LookupResult) -> String? {
        let own = wordLanguages(of: s.dictionary)
        if own.count > 1 {
            for l in [s.language, r.language].compactMap({ $0 }) where own.contains(l) { return l }
        }
        return own.first ?? s.dictionary.languages.first
    }

    /// The result as the dictionaries of one of its languages read it — for the website button, which follows the tab
    /// lit when the word is in dictionaries of two languages ("table": Webster, and Larousse on a French tab).
    public static func reading(_ r: LookupResult, in language: String?) -> LookupResult {
        let languages = sectionLanguages(of: r)
        guard let l = language, l != r.language, languages.count > 1, languages.contains(l) else { return r }
        // (That language's own headword when it reads the word otherwise: typed "mange", the French one's is "manger".)
        let key = Fold.key(r.headword)
        let theirs = r.sections.filter { Self.language(of: $0, in: r) == l }.flatMap(\.articles)
        let headword = theirs.contains { Fold.key($0.headword) == key } ? r.headword : theirs.first?.headword ?? r.headword
        var read = LookupResult(query: r.query, headword: headword, sections: r.sections, language: l)
        read.pageName = r.pageName
        return read
    }

    /// The languages of the words a dictionary explains: Oxford Chinese (Chinese and English) explains English words.
    nonisolated static func wordLanguages(of d: MotDictionary) -> [String] {
        let other = d.languages.filter { !$0.hasPrefix("zh") }
        return other.isEmpty ? d.languages : other
    }

    /// The line under the title for a word read as a form of it: the word, and what it is to the title ("chosen" ·
    /// "past participle of choose"; "a form of …" where nothing says).
    static func fromNote(_ r: LookupResult) -> [String: String]? {
        guard r.isInflection, !r.isPhrase else { return nil }
        // ("presqu'îles" is presqu'île's: its "presqu'" is no elided word.)
        let word = Fold.punctuation(r.headword).contains("'") ? r.query : (WordAt.splitElision(r.query) ?? r.query)
        // ("l'école" read is école: nothing to say; nor "d'aujourd'hui", aujourd'hui.)
        guard Fold.key(word) != Fold.key(r.headword), Fold.key(WordAt.splitElision(r.query) ?? "") != Fold.key(r.headword) else { return nil }
        // A learner's past of an irregular verb: what it stands for, and what that is ("catched" → caught · past tense of
        // catch) — not that it is the past tense (E12). A regular form with its ending put on as English does not
        // likewise ("studyed" → studied, "stoped" → stopped) — where the spelling alone says so. Where it took the
        // analysis to say ("occured": the stress doubles the r), the Mac's spelling is asked as well, and a word it knows
        // is "a form of" the title and nothing more: the analysis has its slips (it has no "kidnaped", nor "focussed").
        if r.formTags.isEmpty, !r.standardForms.isEmpty,
           FormTags.learnersPast(of: word) != nil || FormTags.spellingRefutes(word, base: r.headword)
            || !Spelling.knows(word, in: ["en"]) {
            let note = GrammarNote.note(r.standardTags, language: r.language).map { "\($0) of \(r.headword)" } ?? ""
            return ["word": word, "instead": r.standardForms.joined(separator: ", "), "note": note]
        }
        let note = GrammarNote.note(r.formTags, language: r.language).map { "\($0) of \(r.headword)" }
        if note == nil, isContraction(r) {
            // "children's": what its word is to the title ("plural of child").
            let q = Fold.punctuation(word)
            if q.lowercased().hasSuffix("'s"), case let stem = String(q.dropLast(2)), Fold.key(stem) != Fold.key(r.headword),
               let n = GrammarNote.note(FormTags.tags(of: stem, base: r.headword, language: "en"), language: "en") {
                return ["word": word, "note": "\(n) of \(r.headword)"]
            }
            // "can't", "it's": no inflection of the title — the word alone.
            return ["word": word, "note": ""]
        }
        return ["word": word, "note": note ?? "a form of \(r.headword)"]
    }

    /// An English word with an apostrophe, not a French elision: "can't", "it's", "we've".
    static func isContraction(_ r: LookupResult) -> Bool {
        (r.language == nil || r.language == "en") && WordAt.isContraction(r.query)
    }

    /// The other entries beside the title, in groups the page labels: the word as written with a line of its own entry
    /// ("Also chosen 精选的；选中的"), the words it is a form of by what it is to them ("Also comparative of good, well";
    /// "a form of" where that is several things or nothing says).
    static func alsoGroups(_ r: LookupResult) -> [[String: Any]] {
        var groups: [[String: Any]] = []
        func put(_ word: String, label: String, gloss: String = "") {
            if gloss.isEmpty, let i = groups.firstIndex(where: { $0["label"] as? String == label && ($0["gloss"] as? String ?? "").isEmpty }) {
                groups[i]["words"] = (groups[i]["words"] as? [String] ?? []) + [word]
            } else {
                groups.append(["label": label, "words": [word], "gloss": gloss])
            }
        }
        for f in r.otherForms {
            switch r.otherFormNotes[f] {
            case .itself(let gloss)?: put(f, label: "Also", gloss: gloss)
            case .base(let tags)?:
                let note = GrammarNote.note(tags, language: r.language)
                // ("it" for "it's": the word it begins with, no form of it.)
                put(f, label: note.map { $0.contains(" or ") ? "Also a form of" : "Also \($0) of" } ?? (isContraction(r) ? "Also" : "Also a form of"))
            case nil: put(f, label: "Also")
            }
        }
        return groups
    }

    /// - Parameters:
    ///   - chip: label of the header's switch (the single word when a phrase is shown, and back).
    ///   - find: expressions to highlight inside the articles (an idiom inside its head word's entry).
    ///   - empty: text for "nothing found" (the header then shows the query).
    ///   - focus: the dictionary whose article is opened at a place (a link followed inside it): the page starts there.
    ///   - back: a dictionary's own page is shown (a conjugation table): the word of the entry it was opened from,
    ///     whose way back ("← manger") stands under the header in place of the note and the other forms.
    ///   - lit: the language whose page is in sight first, where the word has one in it (a word picked in a list of that
    ///     language, saved in it, read in it before); nil: the first dictionary's.
    ///   - asks: text no dictionary has, which the AI is asked about only when asked to: the header's buttons stand
    ///     with no headline over them (a sentence's is the search field), "✦ Ask AI" among them.
    ///   - place: where the page was read (`readingPlace`): it is shown there again — the same word, its dictionaries changed.
    public func show(_ result: LookupResult, chip: String? = nil, find: [String] = [], empty: String? = nil, keepAI: Bool = false,
                     ai: AICard? = nil, focus: String? = nil, back: String? = nil, lit: String? = nil, asks: Bool = false,
                     at place: String? = nil) {
        // (Where nothing says which dictionary to open at, the result may: the one that explains the expression read.)
        let focus = focus ?? result.focus
        current = result
        generation += 1
        giveUpAwaited()
        if !keepAI { aiEpoch += 1; lastAI = nil }
        starShown = false
        // (Under a misspelt word, each entry shows its own headword.)
        let headKey = Fold.key(result.asWritten ?? result.headword)
        // The header's pronunciation, for each language: one for the word, whichever dictionary is read — the first
        // dictionary's that gives one (English: Oxford Chinese's American one; French: Larousse's).
        var ipas: [String: String] = [:]
        // The dictionaries of each language together, the languages in the order their first dictionary comes: a French
        // dictionary between two English ones (or one of two languages, read in French) split the English tabs in two
        // runs, each named EN.
        var languageOrder: [String] = [], byLanguage: [String: [LookupSection]] = [:]
        for s in result.sections {
            let l = Self.language(of: s, in: result) ?? ""
            if byLanguage[l] == nil { languageOrder.append(l) }
            byLanguage[l, default: []].append(s)
        }
        let sections: [[String: Any]] = languageOrder.flatMap { byLanguage[$0] ?? [] }.map { s in
            let several = Set(s.articles.map { Fold.key($0.headword) }).count > 1
            // Only from a dictionary of that one language (Chinese aside): a French–English dictionary's "manger"
            // may be the English noun.
            let own = Self.wordLanguages(of: s.dictionary)
            if own.count == 1, ipas[own[0]] == nil,
               let a = s.articles.first(where: { $0.ipa != nil && Fold.key($0.headword) == headKey }) { ipas[own[0]] = a.ipa }
            return ["dict": s.dictionary.id,
                    "title": s.dictionary.shortTitle,
                    "style": s.articles.first?.style.rawValue ?? "mdict",
                    "lang": Self.language(of: s, in: result) ?? "",
                    "urls": s.articles.map { a in
                        scheme.url(for: a, in: s.dictionary, showHeadword: several || Fold.key(a.headword) != headKey || a.anchor != nil,
                                   find: a.anchor == nil ? find : [])
                    }]
        }
        // (The tab lit first: the first dictionary's, or the one a link inside it leads to — or the first of the language
        // asked for.)
        func language(of s: LookupSection) -> String? { Self.language(of: s, in: result) }
        let first = result.sections.first(where: { $0.dictionary.id == focus })
            ?? lit.flatMap { l in result.sections.first { language(of: $0) == l } } ?? result.sections.first
        litLanguage = first.flatMap(language)
        let ipa = (litLanguage ?? result.language).flatMap { ipas[$0] } ?? (result.language == nil ? ipas.values.first : nil)
        // A misspelt word: its title as written, no pronunciation of its own; its guesses in place of the other forms,
        // the one whose entries are shown lit.
        let written = result.asWritten
        var payload: [String: Any] = ["generation": generation, "mode": mode.rawValue, "calm": true,
                                      "headword": result.headword, "title": written ?? "", "misspelt": written != nil,
                                      "language": result.language ?? "",
                                      "from": back == nil && written == nil ? Self.fromNote(result) ?? [:] : [:],
                                      "ipa": written == nil ? ipa ?? "" : "", "ipas": written == nil ? ipas : [String: String](),
                                      "chip": chip ?? "",
                                      "forms": back != nil ? [] : result.guesses,
                                      "also": back != nil || written != nil || !result.guesses.isEmpty ? [] : Self.alsoGroups(result),
                                      "picked": result.picked ?? "", "back": back ?? "",
                                      "sections": sections, "empty": empty ?? "", "keepAI": keepAI, "asks": asks,
                                      "focus": focus ?? "", "start": first?.dictionary.id ?? "",
                                      "fill": fill > 0 ? Double(fill / textScale) : 0]
        // A word of two languages: each page has its header — the word as that language's dictionaries have it, and its
        // note ("mange" on the French page is manger's present; on the English one, a word of its own). The other forms
        // under it are the first reading's, shown on its page only.
        let languages = Self.sectionLanguages(of: result)
        if languages.count > 1, written == nil, back == nil {
            var heads: [String: Any] = [:]
            for l in languages {
                let r = Self.reading(result, in: l)
                heads[l] = ["headword": r.headword, "from": Self.fromNote(r) ?? [:], "own": l == (result.language ?? languages.first)]
            }
            payload["heads"] = heads
        }
        payload["aiService"] = aiService?() ?? "GPT"
        // (What the page's ✦ Ask AI would ask about, not worth sending — a letter, a number, punctuation —: the button is
        // dimmed, as the AI is asked about none of it from anywhere.)
        payload["askable"] = AI.isAskable(Self.askSubject(of: result))
        if let web = webLink?(result) { payload["web"] = ["name": web.name, "short": web.short, "word": web.word, "url": web.url.absoluteString] }
        // A word in dictionaries of two languages: the website of the language of the tab lit (Larousse on a French
        // dictionary's tab, Webster on an English one's).
        var webs: [String: Any] = [:]
        for l in Self.sectionLanguages(of: result) {
            if let web = webLink?(Self.reading(result, in: l)) { webs[l] = ["name": web.name, "short": web.short, "word": web.word, "url": web.url.absoluteString] }
        }
        if webs.count > 1 { payload["webs"] = webs }
        // The AI card arrives with the page, so the first layout already has room for it.
        if let ai { payload["ai"] = Self.payload(ai) }
        guard let json = try? JSONSerialization.data(withJSONObject: payload), let js = String(data: json, encoding: .utf8) else { return }
        lastRender = "render(\(js))"
        if let place { run("window.motRestore = \(place)") }
        run("render(\(js))")
        shownSinceStart += result.sections.reduce(0) { $0 + $1.articles.count }
        // The page says when it has laid out, within a third of a second; one that has not after two seconds is looked at.
        let shown = generation
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.generation == shown, self.laidOut < shown else { return }
                // (Still loading, not long since: it shows the content once loaded.)
                if !self.shellLoaded, Date().timeIntervalSince(self.loadStarted) < 8 { return }
                self.recover(reason: "the page did not answer in 2 s")
            }
        }
    }

    /// Nothing looked up yet (the window): the app's icon and the dictionaries in use.
    public func showCover(dictionaries: [(label: String, title: String)]) {
        current = nil
        generation += 1
        giveUpAwaited()
        aiEpoch += 1
        lastAI = nil
        starShown = false
        // (No dictionary yet: how one comes in. With only the icon, the window looked ready, and every word "not in
        // your dictionaries".)
        let payload: [String: Any] = ["generation": generation, "mode": mode.rawValue, "icon": Self.iconURL(),
                                      "dicts": dictionaries.map { ["label": $0.label, "title": $0.title] },
                                      "hint": dictionaries.isEmpty ? "Drop a dictionary file here" : ""]
        guard let json = try? JSONSerialization.data(withJSONObject: payload), let js = String(data: json, encoding: .utf8) else { return }
        lastRender = "cover(\(js))"
        run("cover(\(js))")
    }

    /// The app's icon as the page can show it (a PNG of 152 px, for 76 pt).
    private static func iconURL() -> String {
        guard let image = NSApp.applicationIconImage,
              let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 152, pixelsHigh: 152, bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        else { return "" }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(x: 0, y: 0, width: 152, height: 152))
        NSGraphicsContext.restoreGraphicsState()
        guard let png = rep.representation(using: .png, properties: [:]) else { return "" }
        return "data:image/png;base64," + png.base64EncodedString()
    }

    /// Shows, updates or (nil) removes the AI card under the dictionaries.
    public func showAI(_ card: AICard?) {
        guard let card else { lastAI = "ai(null)"; run("ai(null)"); return }
        guard let json = try? JSONSerialization.data(withJSONObject: Self.payload(card)), let js = String(data: json, encoding: .utf8) else { return }
        lastAI = "ai(\(js))"
        run("ai(\(js))")
    }

    /// The star beside the word (the window: a saved word's).
    public func setStar(_ on: Bool) {
        starShown = on
        run("window.setStar && setStar(\(on))")
    }

    static func payload(_ card: AICard) -> [String: Any] {
        ["busy": card.busy, "service": card.service, "model": card.model, "term": card.term, "ipa": card.ipa,
         "meaning": card.meaning, "sentence": card.sentence, "note": card.note,
         "error": card.error, "wait": card.wait, "top": card.top, "reserve": card.reserve, "again": card.again,
         "meaningLabel": card.meaningLabel, "sentenceLabel": card.sentenceLabel, "lang": card.language]
    }

    // MARK: Reading Mot's own text

    /// Where the web view is on screen (Cocoa coordinates); nil when it isn't.
    public var screenFrame: CGRect? {
        guard let window = webView.window, window.isVisible else { return nil }
        return window.convertToScreen(webView.convert(webView.bounds, to: nil))
    }

    /// A screen point (Cocoa) as a viewport point of the page, in CSS pixels.
    private func pagePoint(_ screenPoint: CGPoint) -> CGPoint? {
        guard let window = webView.window else { return nil }
        let p = webView.convert(window.convertPoint(fromScreen: screenPoint), from: nil)
        let y = webView.isFlipped ? p.y : webView.bounds.height - p.y
        return CGPoint(x: p.x / textScale, y: y / textScale)
    }

    /// A viewport rectangle of the page as a screen rectangle with a top-left origin (as Accessibility reports them).
    private func screenRect(_ d: [String: Any]) -> CGRect? {
        guard let window = webView.window, let x = d["x"] as? Double, let y = d["y"] as? Double,
              let w = d["w"] as? Double, let h = d["h"] as? Double else { return nil }
        let s = Double(textScale)
        var r = CGRect(x: x * s, y: y * s, width: w * s, height: h * s)
        if !webView.isFlipped { r.origin.y = webView.bounds.height - r.maxY }
        let onScreen = window.convertToScreen(webView.convert(r, to: nil))
        let top = NSScreen.screens.first?.frame.height ?? 0
        return CGRect(x: onScreen.minX, y: top - onScreen.maxY, width: onScreen.width, height: onScreen.height)
    }

    /// Where an element of the page is (by its id), in the web view's own coordinates; nil when it is not shown.
    public func rect(ofElement id: String, completion: @escaping @MainActor (NSRect?) -> Void) {
        guard shellLoaded else { completion(nil); return }
        let js = "(() => { const e = document.getElementById('\(id)'); if (!e || e.hidden || e.offsetParent === null) return null;"
            + " const r = e.getBoundingClientRect(); return {x: r.left, y: r.top, w: r.width, h: r.height} })()"
        webView.evaluateJavaScript(js) { [weak self] value, _ in
            MainActor.assumeIsolated {
                guard let self, let d = value as? [String: Any], let x = (d["x"] as? NSNumber)?.doubleValue, let y = (d["y"] as? NSNumber)?.doubleValue,
                      let w = (d["w"] as? NSNumber)?.doubleValue, let h = (d["h"] as? NSNumber)?.doubleValue else { completion(nil); return }
                let s = Double(self.textScale)
                var r = NSRect(x: x * s, y: y * s, width: w * s, height: h * s)
                if !self.webView.isFlipped { r.origin.y = self.webView.bounds.height - r.maxY }
                completion(r)
            }
        }
    }

    /// The word under a screen point (Cocoa coordinates) in one of the articles or in the AI card.
    public func captureWord(at screenPoint: CGPoint, completion: @escaping @MainActor (CapturedText?) -> Void) {
        guard shellLoaded, let p = pagePoint(screenPoint) else { completion(nil); return }
        webView.evaluateJavaScript("motWordAt(\(p.x), \(p.y))") { [weak self] value, _ in
            MainActor.assumeIsolated {
                guard let self, let d = value as? [String: Any], let text = d["text"] as? String,
                      let offset = (d["offset"] as? NSNumber)?.intValue else { completion(nil); return }
                completion(CapturedText(text: text, offset: offset, wordRect: self.screenRect(d), source: .web,
                                        bundleID: Bundle.main.bundleIdentifier))
            }
        }
    }

    /// Text selected in the articles, and where it is (top-left-origin screen coordinates).
    public func selectedText(completion: @escaping @MainActor ((text: String, bounds: CGRect)?) -> Void) {
        guard shellLoaded else { completion(nil); return }
        webView.evaluateJavaScript("motSelection()") { [weak self] value, _ in
            MainActor.assumeIsolated {
                guard let self, let d = value as? [String: Any], let text = d["text"] as? String, !text.isEmpty,
                      let r = self.screenRect(d) else { completion(nil); return }
                completion((text, r))
            }
        }
    }

    public func scroll(by points: CGFloat) { run("motScrollBy(\(points / textScale))") }

    // MARK: WKNavigationDelegate

    public func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if webView.url?.path == "/shell.html", !shellLoaded {
            shellLoaded = true
            queued.forEach { $0() }
            queued = []
        }
    }

    public func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                        decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url, let scheme = url.scheme?.lowercased() else { decisionHandler(.cancel); return }
        switch scheme {
        case DictionarySchemeHandler.scheme, "about", "data", "blob":
            // (The view's own page is the shell and nothing else: a dictionary's script that sends it elsewhere — a page
            // made to look like the app's — is refused. The entries are its frames.)
            if action.targetFrame?.isMainFrame == true, !(scheme == DictionarySchemeHandler.scheme && url.path == "/shell.html") {
                decisionHandler(.cancel); return
            }
            decisionHandler(.allow)
        case "sound":
            decisionHandler(.cancel)
            play(url, from: action.sourceFrame.request.url)
        case "entry", "bword", "x-dictionary":
            decisionHandler(.cancel)
            // entry://word · bword://word · x-dictionary:r:<id>?… (Apple cross-reference: use the link's own text)
            // (Clicks on entry:// links usually arrive as a message from the page, see "link" below.)
            let source = Self.dictionaryID(of: action.sourceFrame.request.url)
            if scheme == "x-dictionary" {
                let word = soundText.flatMap { Date().timeIntervalSince($0.time) < 2 ? $0.text : nil } ?? ""
                if !word.isEmpty { onEntryLink?(EntryLink(key: word, dictionary: source)) }
            } else if let link = EntryLink(href: url.absoluteString, dictionary: source) {
                onEntryLink?(link)
            }
        case "http", "https", "mailto":
            decisionHandler(.cancel)
            if action.navigationType == .linkActivated, clickedJustNow { Self.openExternal(url) }
        default:
            decisionHandler(.cancel)
        }
    }

    public func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                        for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = action.request.url, ["http", "https"].contains(url.scheme?.lowercased() ?? ""), clickedJustNow { Self.openExternal(url) }
        return nil
    }

    private var clickedJustNow: Bool { Date().timeIntervalSince(webView.lastClick) < 1.5 }

    /// Opens a web link in the browser (tests record it instead).
    public static var openExternal: (URL) -> Void = { NSWorkspace.shared.open($0) }

    /// The dictionary an article's frame shows: mot://app/d/<dictionary>/?a=…
    static func dictionaryID(of frameURL: URL?) -> String? {
        guard let f = frameURL, f.scheme == DictionarySchemeHandler.scheme, f.pathComponents.count > 2, f.pathComponents[1] == "d" else { return nil }
        return f.pathComponents[2]
    }

    /// sound://path — the file belongs to the dictionary whose iframe was clicked.
    private func play(_ url: URL, from frameURL: URL?) {
        var path = url.absoluteString.dropFirst("sound://".count)
        while path.hasPrefix("/") { path = path.dropFirst() }
        var candidates: [MotDictionary] = []
        if let f = frameURL, f.pathComponents.count > 2, f.pathComponents[1] == "d", let d = library.dictionary(f.pathComponents[2]) {
            candidates.append(d)
        }
        candidates += (current?.sections.map(\.dictionary) ?? []).filter { c in !candidates.contains { $0.id == c.id } }
        let language = candidates.first?.languages.first
        if path.hasPrefix("commons/") {
            playRemote(String(path), language: language)
            return
        }
        for d in candidates {
            if let data = d.resource(String(path)) {
                let asked = asking()
                awaited = asked
                audio.play(data, name: String(path)) { [weak self] plays in
                    self?.awaited = nil
                    if !plays { self?.speakInstead(language: d.languages.first, asked: asked) }
                }
                return
            }
        }
        speakInstead(language: language, asked: asking())
    }

    /// A Wikimedia Commons recording: downloaded once, then played from the cache.
    public func playRemote(_ path: String, language: String?) {
        let asked = asking()
        RemoteAudio.shared.fetch(path) { [weak self] data in
            // (Downloaded after another word came on show: not that word's to play.)
            guard let self, self.stillShown(asked) else { return }
            guard let data else { self.speakInstead(language: language, asked: asked); return }
            self.awaited = asked
            self.audio.play(data, name: path) { [weak self] plays in
                self?.awaited = nil
                if !plays { self?.speakInstead(language: language, asked: asked) }
            }
        }
    }

    /// ⌘R: what the page's speaker does — the recording of the dictionary whose tab is lit, else of another of its
    /// language, where its entry has one; else `speakHeadword`. (The recordings of an entry are in its page alone.)
    /// The page can't: `speakHeadword`.
    public func pronounce() { run(Self.pronounceScript) { [weak self] in self?.speakHeadword() } }
    /// The speaker's own function — not its click(): it is an SVG, which has none (⌘R said nothing: B03).
    /// (Its value a plain one: an error is the page's alone.)
    static let pronounceScript = "motSpeak(); true"


    /// Plays the headword in the language of the dictionary whose tab is lit: a recording when one of that
    /// language's dictionaries has one, else the system voice.
    public func speakHeadword() {
        guard let r = currentReading else { return }
        let key = Fold.key(r.headword)
        let language = litLanguage ?? r.language
        for s in r.sections where language == nil || s.dictionary.languages.isEmpty || s.dictionary.languages.contains(language!) {
            if let a = s.articles.first(where: { $0.audio != nil && Fold.key($0.headword) == key }), let audio = a.audio,
               audio.hasPrefix("sound://commons/") {
                soundText = (r.headword, Date())
                playRemote(String(audio.dropFirst("sound://".count)), language: language)
                return
            }
        }
        audio.speak(r.headword, language: language)
    }

    private var soundText: (text: String, time: Date)?

    /// What a recording was asked of: the word on show and the page's language then, and the words beside the speaker
    /// that was clicked, which the page tells a moment before. An answer may come late — the recording downloaded, the
    /// system's player waiting for the sound device —, when another word is on show, or the page of its other language.
    struct Asked {
        let headword: String?, language: String?, lit: String?
        let words: String?
    }
    private func asking() -> Asked {
        // (A speaker icon is not what a recording says.)
        let recent = soundText.flatMap { Date().timeIntervalSince($0.time) < 4 && $0.text.contains(where: \.isLetter) ? $0.text : nil }
        soundText = nil
        return Asked(headword: current?.headword, language: current?.language, lit: litLanguage, words: recent)
    }
    private func stillShown(_ asked: Asked) -> Bool {
        asked.headword == current?.headword && asked.language == current?.language && asked.lit == litLanguage
    }
    /// A recording asked for and not yet answered: the player still waits for the sound device.
    private var awaited: Asked?
    /// Another word came on show, or the page of the other language: a recording still waited for is given up — it
    /// does not start when the device answers at last, under a word it is not of. (One that plays goes on.)
    private func giveUpAwaited() {
        guard let asked = awaited, !stillShown(asked) else { return }
        awaited = nil
        audio.stop()
    }

    /// A recording that can't be played or is missing: read its words — those of the speaker it was asked of, to the
    /// reader of the page it was asked on (not the next word's, in the voice of the language since lit).
    private func speakInstead(language: String?, asked: Asked) {
        guard stillShown(asked) else { return }
        guard let text = asked.words ?? current?.headword else { NSSound.beep(); return }
        audio.speak(text, language: language ?? current?.language)
    }

    // MARK: Messages from the page

    public func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let type = body["type"] as? String else { return }
        // The page measures in CSS pixels; the view is `textScale` points per pixel.
        func height() -> CGFloat {
            cssHeight = CGFloat((body["height"] as? NSNumber)?.doubleValue ?? 0)
            return contentHeight
        }
        switch type {
        case "note":
            Self.log.notice("\(self.mode.rawValue, privacy: .public) page: \((body["text"] as? String) ?? "", privacy: .public)")
        case "ready":
            if let gen = body["generation"] as? Int { laidOut = max(laidOut, gen) }
            if let gen = body["generation"] as? Int, gen != generation { return }
            onReady?(height())
        case "edges":
            let s = textScale
            webView.edges = (CGFloat((body["top"] as? NSNumber)?.doubleValue ?? 0) * s, CGFloat((body["bottom"] as? NSNumber)?.doubleValue ?? 0) * s)
        case "height":
            onHeightChange?(height())
        case "speak":
            if let r = currentReading { if let onSpeak { onSpeak(r) } else { speakHeadword() } }
        case "lit":
            // A tab was lit (a click on it): its dictionary's language.
            if let gen = body["generation"] as? Int, gen == generation, let l = body["lang"] as? String {
                let lit = l.isEmpty ? nil : l
                if lit != litLanguage { litLanguage = lit; giveUpAwaited(); onLit?() }
            }
        case "chip":
            onChip?()
        case "open":
            if let r = currentReading { onOpen?(r) }
        case "form":
            if let w = body["word"] as? String, !w.isEmpty { onForm?(w) }
        case "back":
            onBack?()
        case "ask":
            // (Only from the page itself, not from a dictionary's own script in an entry — which can reach the page's
            // button —: and only as the answer to a click.)
            if message.frameInfo.isMainFrame, clickedJustNow { onAskAI?() }
        case "soundText":
            soundText = ((body["text"] as? String) ?? "", Date())
        case "link":
            if let href = body["href"] as? String,
               let link = EntryLink(href: href, dictionary: Self.dictionaryID(of: message.frameInfo.request.url)) { onEntryLink?(link) }
        case "web":
            // (Any script of a page can send this: only what follows a real click is opened.)
            if let href = body["href"] as? String, let url = URL(string: href),
               ["http", "https", "mailto"].contains(url.scheme?.lowercased() ?? ""), clickedJustNow { Self.openExternal(url) }
        default: break
        }
    }
}

/// Avoids the retain cycle WKUserContentController → handler → web view.
final class WeakMessageHandler: NSObject, WKScriptMessageHandler {
    weak var target: (NSObject & WKScriptMessageHandler)?
    init(_ target: NSObject & WKScriptMessageHandler) { self.target = target }
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
        target?.userContentController(c, didReceive: m)
    }
}
