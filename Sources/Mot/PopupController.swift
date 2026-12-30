import AppKit
import MotCore
import MotKit

final class PopupPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    /// The panel came or went, took the keyboard or gave it back (`PopupController.updateEscapeKey`).
    var onState: (() -> Void)?
    override func orderFrontRegardless() { super.orderFrontRegardless(); onState?() }
    override func orderOut(_ sender: Any?) { super.orderOut(sender); onState?() }
    override func becomeKey() { super.becomeKey(); onState?() }
    override func resignKey() { super.resignKey(); onState?() }
}

/// The popup's search field: a click in it gives the popup the keyboard (without making Dico the active app).
final class PopupSearchField: CentredTextField {
    override var needsPanelToBecomeKey: Bool { true }
}

/// The popup's size, chosen in the settings: its width and how tall it may grow, at the default text size.
enum PopupSize: Int, CaseIterable {
    case small, medium, large
    var name: String { ["Small", "Medium", "Large"][rawValue] }
    var width: CGFloat { [390, 440, 530][rawValue] }
    var maxHeight: CGFloat { [460, 580, 760][rawValue] }
    static var current: PopupSize {
        get { PopupSize(rawValue: UserDefaults.standard.object(forKey: "popupSize") as? Int ?? 1) ?? .medium }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "popupSize") }
    }
}

/// A word on a dictionary's website: Merriam-Webster's for English, Larousse's for French.
enum WebDictionary {
    static func isFrench(_ language: String?) -> Bool { language == "fr" }

    /// The website's page for what a result shows (what was looked up, when nothing was found). A verb's conjugation
    /// table (the page of its model in the Larousse, which has only the forms that set it apart): the verb's whole
    /// table, every tense, on Larousse's site.
    static func link(for r: LookupResult) -> (name: String, short: String, word: String, url: URL)? {
        let word = r.headword.isEmpty ? r.query : r.headword
        guard !word.isEmpty, word.count <= 80, !WordAt.isCJK(word) else { return nil }
        let language = language(of: r)
        if r.isConjugation, isFrench(language), let url = address("https://www.larousse.fr/conjugaison/francais/", word) {
            return (name(for: language), "Conjugation", word, url)
        }
        return url(for: word, language: language).map { (name(for: language), shortName(for: language), word, $0) }
    }
    /// A word of unknown language is French if it is written with French letters.
    static func language(of r: LookupResult) -> String {
        let word = r.headword.isEmpty ? r.query : r.headword
        let french = r.language.map(isFrench) ?? word.lowercased().contains(where: { "àâäçéèêëîïôöûùüÿœæ".contains($0) })
        return french ? "fr" : "en"
    }
    static func name(for language: String?) -> String { isFrench(language) ? "Larousse" : "Merriam-Webster" }
    /// On the buttons (the popup's, the window's), as the dictionary's tab names it.
    static func shortName(for language: String?) -> String { isFrench(language) ? "Larousse" : "Webster" }
    static func url(for word: String, language: String?) -> URL? {
        address(isFrench(language) ? "https://www.larousse.fr/dictionnaires/francais/" : "https://www.merriam-webster.com/dictionary/", word)
    }
    private static func address(_ base: String, _ word: String) -> URL? {
        let w = word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !w.isEmpty, let path = w.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "/?#"))) else { return nil }
        return URL(string: base + path)
    }
}

/// The hover popup: a borderless, non-activating glass panel under (or above) the word.
/// It appears only once the open dictionaries have laid out, at its final height.
@MainActor
final class PopupController: NSObject, NSWindowDelegate, NSTextFieldDelegate {
    /// Width and height limit at the default text size (the size chosen in the settings); both follow the text size.
    static var baseWidth: CGFloat { PopupSize.current.width }
    static var baseMaxHeight: CGFloat { PopupSize.current.maxHeight }
    /// The search bar at the top: the field and the pills 12 points from the top, as the popup's corners are round,
    /// and the entry 2 points under them (its title then 17 points below the field: more than between the title and
    /// the line under it, so the bar stays apart, but not so far that the title floats).
    static let barHeight: CGFloat = 38
    static let barTop: CGFloat = 12
    /// The bar as it is now: the quick lookup's field is as far from its box's top as from its sides (`quickInset`), with
    /// an entry under it too — it stays where it is as the entry comes.
    private var barTopNow: CGFloat { isQuick ? Self.quickInset : Self.barTop }
    private var barHeightNow: CGFloat { Self.barHeight - Self.barTop + barTopNow }
    static let gap: CGFloat = 3
    /// The content's side margin: the headword lines up with the word on screen.
    static let inset: CGFloat = 20

    let panel: PopupPanel
    let article: ArticleView
    private let effect = NSVisualEffectView()

    /// Word rectangle in Cocoa screen coordinates (bottom-left origin).
    private(set) var anchor: CGRect = .zero
    private var pendingAnchor: CGRect = .zero
    private var placedBelow = true
    /// The opacity to come back to while the popup fades away (the pointer left it).
    private var restingAlpha: CGFloat?
    private var fadeToken = 0
    static let fadeDuration: TimeInterval = 0.15
    var isFading: Bool { restingAlpha != nil }
    /// What is on screen: the phrase or the word (see `toggleReading`).
    private(set) var result: LookupResult?
    private var pendingResult: LookupResult?
    /// The other reading of the same spot (the single word under a phrase, and back).
    private var otherReading: LookupResult?
    private var pendingOther: LookupResult?
    var onClose: (() -> Void)?
    var onShown: ((LookupResult, NSRect) -> Void)?
    /// Esc was pressed while the popup was up without the keyboard (`updateEscapeKey`).
    var onEscape: (() -> Void)?
    /// Esc as a key of the system's, held for as long as the popup is up and the keyboard is another window's.
    private var escapeKey: HotKey?
    /// Whether the popup is in that state. (Tests: `takesEscape` off, the key itself is not taken from the user.)
    private(set) var wantsEscape = false
    var holdsEscape: Bool { escapeKey != nil }
    var takesEscape = ProcessInfo.processInfo.environment["MOT_HOTKEY"] != "none" { didSet { wantsEscape = false; updateEscapeKey() } }
    /// Another language's page of the word shown was lit (the reader went to it).
    var onLitChanged: (() -> Void)?
    /// Looks up a cross-reference clicked inside the popup: what it leads to, and whether that is
    /// a page of the dictionary's own (shown under the word being read).
    var lookup: ((EntryLink) -> (result: LookupResult, ownPage: Bool)?)?
    /// The headword was clicked: continue in the dictionary window.
    var onOpenInWindow: ((LookupResult) -> Void)?
    /// Text typed into the search field, and ↩.
    var onSearch: ((String, String?) -> Void)?
    /// A word read off the list under the field (`armListRead`): looked up — in its language, where the list knows it.
    var onListRead: ((_ word: String, _ language: String?) -> Void)?
    /// The language a row's word is in as its gloss says it, where the row says none (`Glosses.language`): a click on the
    /// row, ⌘↩ on it, its website and the moment it counts as read take it — what the row said is what opens (F06).
    var glossLanguage: ((_ word: String) -> String?)?
    /// A row's language: its own, else its gloss's.
    private func language(of item: SuggestionList.Item) -> String? {
        item.language ?? (item.match == nil && !item.header ? glossLanguage?(item.word) : nil)
    }
    /// The AI button (⌘↩): GPT on what is shown.
    var onAsk: (() -> Void)?
    /// ⌘↩ or the AI button while other text stands in the search field than what is shown: that text, to be looked up
    /// and asked about at once.
    /// ⌘↩ (or the AI button) on what stands in the field, not yet looked up — or on the row chosen in the list under it,
    /// in its language.
    var onAskTyped: ((String, String?) -> Void)?
    /// Looks a word up by itself (one of the forms beside the headword), in a language if it is known.
    var lookupWord: ((String, String?) -> LookupResult?)?
    /// Looks up another guess for a misspelt word, in the language of the one shown.
    var lookupGuess: ((String, String?) -> LookupResult?)?
    /// Words that begin with what is typed in the search field.
    var suggest: ((String) -> [Suggestion])?
    /// What a list's row says after its word (`Glosses`): nil while it is read; `glossesNewList` when the list is
    /// another.
    var gloss: ((String, String?) -> String?)?
    /// What a row found by a Chinese word says (`Glosses.gloss(of:)`): "" while it is read, nil where it cannot be.
    var matchGloss: ((LookupEngine.ChineseMatch) -> String?)?
    var glossesNewList: (() -> Void)?

    /// What was looked up (the word as read, or what was typed): changed and ↩, the popup shows that instead.
    let searchField = PopupSearchField()
    private lazy var searchCapsule = SearchCapsule(field: searchField)
    /// The bar's ends, on the page's margins (which follow the text size).
    private var barLeading: NSLayoutConstraint?
    private var barTrailing: NSLayoutConstraint?
    private var barOver: NSLayoutConstraint?
    private let bar = NSView()
    let aiButton = PillButton("✦ Ask AI")
    let webButton = PillButton("Webster ↗")
    let suggestions = SuggestionList()

    // MARK: Quick lookup

    /// Opened from the menu bar — its icon clicked, or the shortcut pressed. It hangs from the icon as a menu does,
    /// their left edges one under the other, and is a menu's width until a word is looked up: the search field, the
    /// keyboard in it from the start, and under it what the app offers besides (`QuickCommand`) — or, once something
    /// is typed, the words that begin so. The entry looked up takes the rows' place, at the popup's own width (see
    /// `quickEntryWidth`). It goes at Esc, a click anywhere else, or the icon again; the pointer being elsewhere does
    /// not fade it away, and no key looks up the word under the pointer meanwhile (see HoverController). A word read
    /// on the screen takes the popup back.
    private(set) var isQuick = false { didSet { if isQuick != oldValue { onQuick?(isQuick) } } }
    /// The box hangs from the menu bar's icon, or no longer does (closed, or a word read on the screen took the popup).
    var onQuick: ((Bool) -> Void)?
    /// When it last went: the click that closes it (any click outside it does) comes to the icon as well, a moment later.
    private(set) var quickClosed = Date.distantPast
    /// What was left in the field (what was looked up there last, or typed) stands in it when it is opened again,
    /// selected, the words that begin so under it.
    static let quickQueryKey = "quickQuery"
    private var quickTrailing: NSLayoutConstraint?
    /// The field alone: as far from the foot as from the top.
    private var quickBarHeight: CGFloat { Self.quickInset * 2 + PillButton.height }
    /// Nothing looked up in it yet (nor on its way): the field and its rows are all there is.
    var isQuickEmpty: Bool { isQuick && result == nil && pendingResult == nil }
    /// It still looks so: no entry in it yet (one may be on its way).
    private var isQuickBox: Bool { isQuick && result == nil }
    /// The box before a word is looked up: as wide as a menu.
    static let quickWidth: CGFloat = 320
    /// The one distance of the quick lookup's box: from its edges to its field, from the field down to the line under it,
    /// from the line to the first row's highlight, from the last one's to the box's foot (`SuggestionList`). What is under
    /// the field begins inside its end — the rows' words under the middle of the magnifying glass, an entry's headword
    /// under its edge. (12 over the field, 10 under it, 6.5 under the line, 6 at the foot: neither the field was in the
    /// middle between the box's top and the line, nor the line between the field and the row.)
    static let quickInset: CGFloat = 8
    /// What the box offers under its field while nothing is typed there, as the icon's menu does.
    enum QuickCommand: String, CaseIterable { case window = "Open Dictionary", settings = "Settings…", quit = "Quit Dico" }
    var onCommand: ((QuickCommand) -> Void)?
    /// The rows under the field are those (not words to look up).
    private(set) var showingCommands = false
    /// Changes made in the search field, counted; and the count when what stood there was last looked up (↩, a word
    /// of the list, ⌘↩). Typed over since, the quick lookup's field is about the new text: an entry that comes late
    /// for the old one is not shown.
    private var fieldEdits = 0
    private var searchedAtEdit = 0
    /// The quick lookup's entry went because its field was typed in: nothing is shown for a word now.
    var onEntryGone: (() -> Void)?
    /// The quick lookup's field typed in since what stood there was last looked up: an entry for that is not shown.
    var typedOver: Bool { isQuick && fieldEdits != searchedAtEdit }

    /// - Parameters:
    ///   - icon: the menu-bar icon on the screen (Cocoa coordinates), or the place that stands for it.
    ///   - takeKeys: false in tests, whose windows never take the keyboard.
    func openQuick(under icon: CGRect, takeKeys: Bool = true) {
        close()
        isQuick = true
        anchor = icon
        pendingAnchor = icon
        placedBelow = true
        article.webView.isHidden = true
        setBar(quick: true)
        searchCapsule.showsIcon = true
        suggestions.flat = true
        if searchField.currentEditor() != nil { panel.makeFirstResponder(nil) }
        // (As it was left: what stood in the field, and under it its words — the box's own rows where it was empty.)
        searchField.stringValue = UserDefaults.standard.string(forKey: Self.quickQueryKey) ?? ""
        searchedAtEdit = fieldEdits
        updateSuggestions()
        panel.orderFrontRegardless()
        if takeKeys {
            // (A panel that activates nothing: the app in front stays the active one, and has the keys back after.)
            panel.makeKey()
            focusField()
        }
        panel.invalidateShadow()
    }

    /// The field given the keyboard, what stands in it selected. (Ordered in, the panel has given it the keyboard by
    /// itself already: made its first responder again, it ended that editing — and the end of an editing took the words
    /// under it away, those left typed back without their list.)
    func focusField() {
        if searchField.currentEditor() == nil { panel.makeFirstResponder(searchField) }
        searchField.currentEditor()?.selectAll(nil)
    }

    /// The field across the bar (nothing to ask about or look up online yet), or with the two buttons beside it.
    private func setBar(quick: Bool) {
        aiButton.isHidden = quick
        webButton.isHidden = quick
        if quick { barTrailing?.isActive = false; quickTrailing?.isActive = true }
        else { quickTrailing?.isActive = false; barTrailing?.isActive = true }
    }

    /// Nothing looked up yet: the field, and under it the rows there are (a line over them) — the box as tall as both.
    private func layoutQuick(rows: [SuggestionList.Item], menu: Bool = false) {
        alignBar()
        let list = rows.isEmpty ? 0 : suggestions.height(of: rows, menu: menu)
        let height = rows.isEmpty ? quickBarHeight : quickBarHeight + list
        panel.setFrame(frame(height: height, in: screen(for: anchor).visibleFrame, keepTop: true), display: true)
        effect.layoutSubtreeIfNeeded()
        suggestions.frame = NSRect(x: 0, y: 0, width: effect.bounds.width, height: list)
        panel.invalidateShadow()
    }

    /// Nothing typed: the rows are what the box offers besides looking a word up.
    private func showCommands() {
        showingCommands = true
        let rows = QuickCommand.allCases.map { SuggestionList.Item(word: $0.rawValue, from: nil) }
        layoutQuick(rows: rows, menu: true)
        suggestions.set(rows, menu: true)
    }

    /// A word read on the screen is shown: the popup is that word's again.
    private func endQuick() {
        guard isQuick else { return }
        // (Still the box of the field and its rows: it goes, and the word's popup comes as any other does.)
        if result == nil {
            if panel.isVisible { panel.orderOut(nil) }
            suggestions.set([])
        }
        isQuick = false
        showingCommands = false
        article.webView.isHidden = false
        setBar(quick: false)
        alignBar()
        searchCapsule.showsIcon = false
        suggestions.flat = false
    }

    /// The quick lookup's left edge: its icon's, as a menu's is — or as far left of that as the box needs to be whole
    /// on the screen.
    private func quickLeft(of icon: CGRect, in vf: CGRect) -> CGFloat {
        min(max(icon.minX, vf.minX + 4), vf.maxX - 4 - Self.quickWidth)
    }
    /// An entry in it: the popup's width where there is room for that from the box's left edge to the screen's;
    /// where there is not, what there is room for (never narrower than the box was). The left edge stays under the
    /// icon either way, and the field where it was typed in.
    private func quickEntryWidth(of icon: CGRect, in vf: CGRect) -> CGFloat {
        min(width, max(Self.quickWidth, vf.maxX - 4 - quickLeft(of: icon, in: vf)))
    }
    /// As wide as the popup will be for what is on its way to `anchor`: its page is laid out so before it is measured.
    private func pageWidth(at anchor: CGRect) -> CGFloat {
        let vf = screen(for: anchor).visibleFrame
        return isQuick ? quickEntryWidth(of: anchor, in: vf) : min(width, vf.width - 8)
    }
    /// The page under the bar, across the popup.
    private func fitPage() {
        article.webView.frame = NSRect(x: 0, y: 0, width: effect.bounds.width, height: max(0, effect.bounds.height - barHeightNow))
    }

    var isVisible: Bool { panel.isVisible }

    /// Esc closes the popup over a word, which has not the keyboard: the app in front has, and had the key too — the
    /// popup went (any key typed elsewhere closes it) and the window behind it did what it does on Esc: closed its own
    /// sheet, left full screen, stopped what it was doing. While the popup is up without the keyboard the key is the
    /// system's, handed to Dico alone; with the keyboard (clicked in, typed in, the quick lookup) the key reaches the
    /// popup as any other, and closes its list of words first. Let go the moment the popup goes, by whichever way
    /// (`PopupPanel.onState`): held a moment longer it would be taken from every app. (And let go for an app that has
    /// stopped answering: `HotKeyWatch`.)
    private func updateEscapeKey() {
        let wanted = panel.isVisible && !panel.isKeyWindow
        guard wanted != wantsEscape else { return }
        wantsEscape = wanted
        escapeKey?.unregister()
        escapeKey = nil
        guard wanted, takesEscape else { return }
        escapeKey = HotKey.escape { [weak self] in self?.escapePressed() }
        // (Given back for an app that did not answer: taken again now that it does, the popup still up.)
        escapeKey?.onLetGo = { [weak self] in
            guard let self else { return }
            self.escapeKey = nil
            self.wantsEscape = false
            self.updateEscapeKey()
        }
    }

    /// The system handed Esc over. (The popup gone all the same: the key is let go at least.)
    func escapePressed() {
        guard panel.isVisible, !panel.isKeyWindow else { updateEscapeKey(); return }
        if let onEscape { onEscape() } else { close() }
    }
    /// On its way: asked for, its page still being laid out, nothing on the screen yet.
    var isPending: Bool { pendingResult != nil && !panel.isVisible }
    /// What the popup shows, or is about to show once its page is laid out.
    var latestResult: LookupResult? { pendingResult ?? result }
    var width: CGFloat { (Self.baseWidth * article.textScale).rounded() }

    /// Area the pointer may move in without closing the popup: the word, the popup, and the gap.
    var keepAliveRegion: CGRect { panel.frame.union(anchor).insetBy(dx: -14, dy: -10) }

    init(library: Library, scheme: DictionarySchemeHandler) {
        article = ArticleView(library: library, scheme: scheme, mode: .popup)
        panel = PopupPanel(contentRect: NSRect(x: 0, y: 0, width: Self.baseWidth, height: 200),
                           styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        super.init()
        panel.isFloatingPanel = true
        panel.level = .popUpMenu
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.animationBehavior = .none
        panel.appearance = NSAppearance(named: .aqua)
        panel.delegate = self
        panel.onState = { [weak self] in self?.updateEscapeKey() }
        NotificationCenter.default.addObserver(forName: NSApplication.didHideNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateEscapeKey() }
        }

        effect.material = .popover
        effect.state = .active
        effect.blendingMode = .behindWindow
        effect.wantsLayer = true
        effect.layer?.cornerRadius = 12
        effect.layer?.cornerCurve = .continuous
        effect.layer?.masksToBounds = true
        effect.maskImage = Self.roundedMask(radius: 12)
        panel.contentView = effect
        let tint = NSView(frame: effect.bounds)
        tint.wantsLayer = true
        tint.layer?.backgroundColor = NSColor(srgbRed: 0.984, green: 0.984, blue: 0.980, alpha: 1).cgColor
        tint.autoresizingMask = [.width, .height]
        effect.addSubview(tint)
        article.webView.frame = NSRect(x: 0, y: 0, width: effect.bounds.width, height: effect.bounds.height - Self.barHeight)
        article.webView.autoresizingMask = [.width, .height]
        effect.addSubview(article.webView)
        buildBar()
        suggestions.autoresizingMask = [.minYMargin]    // (under the search field, as the bar is, when the popup changes height)
        effect.addSubview(suggestions)
        suggestions.onPick = { [weak self] item in self?.pick(item) }
        suggestions.gloss = { [weak self] item in
            guard let self, !self.showingCommands, !item.header else { return nil }
            // (A word found by a Chinese word: the definition that gives it, as the window's row says. B07)
            if let m = item.match, let g = self.matchGloss?(m) { return g.isEmpty ? nil : g }
            return self.gloss?(item.word, item.language)
        }

        article.onReady = { [weak self] h in self?.present(contentHeight: h) }
        article.onHeightChange = { [weak self] h in self?.resize(contentHeight: h) }
        article.onEntryLink = { [weak self] link in self?.follow(link) }
        article.onChip = { [weak self] in self?.toggleReading() }
        article.onBack = { [weak self] in self?.backToEntry() }
        article.onOpen = { [weak self] r in self?.onOpenInWindow?(r) }
        article.onForm = { [weak self] w in self?.goToForm(w) }
        article.webLink = { WebDictionary.link(for: $0) }
        article.onLit = { [weak self] in
            guard let self, let r = self.result else { return }
            self.labelWeb(for: r)
            self.onLitChanged?()
        }
        article.aiService = { AI.provider.name }
        article.onScaleChange = { [weak self] _ in
            self.map {
                if $0.isQuickBox { $0.alignBar(); $0.updateSuggestions(); return }
                $0.hideSuggestions(); $0.alignBar()
                $0.resize(contentHeight: $0.article.contentHeight, force: true)
            }
        }
    }

    /// The search field, and beside it GPT and the website, along the top.
    private func buildBar() {
        bar.frame = NSRect(x: 0, y: effect.bounds.height - Self.barHeight, width: effect.bounds.width, height: Self.barHeight)
        bar.autoresizingMask = [.width, .minYMargin]
        effect.addSubview(bar)
        searchField.placeholderString = "Search"
        searchField.font = .systemFont(ofSize: 13)
        searchField.lineBreakMode = .byTruncatingTail
        searchField.cell?.usesSingleLineMode = true
        searchField.cell?.isScrollable = true
        searchField.focusRingType = .none
        searchField.target = self
        searchField.action = #selector(searchEntered)
        searchField.delegate = self
        aiButton.target = self
        aiButton.action = #selector(askPressed)
        aiButton.toolTip = "Ask GPT (⌘↩)"
        webButton.target = self
        webButton.action = #selector(webPressed)
        webButton.toolTip = "Look up online (⌘E)"
        for b in [aiButton, webButton] {
            b.setContentHuggingPriority(.required, for: .horizontal)
            b.setContentCompressionResistancePriority(.required, for: .horizontal)
        }
        for v in [searchCapsule, aiButton, webButton] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            bar.addSubview(v)
        }
        // Its ends on the page's column: the field where the headword and the tabs begin, the website where the
        // lines end. One height, one gap.
        let leading = searchCapsule.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: Self.inset)
        let trailing = webButton.trailingAnchor.constraint(equalTo: bar.trailingAnchor, constant: -Self.inset)
        let top = searchCapsule.topAnchor.constraint(equalTo: bar.topAnchor, constant: Self.barTop)
        barLeading = leading
        barTrailing = trailing
        barOver = top
        // (The quick lookup with nothing looked up yet: the field alone, across the bar.)
        quickTrailing = searchCapsule.trailingAnchor.constraint(equalTo: bar.trailingAnchor, constant: -Self.inset)
        NSLayoutConstraint.activate([
            leading, trailing,
            top,
            aiButton.leadingAnchor.constraint(equalTo: searchCapsule.trailingAnchor, constant: 8),
            aiButton.centerYAnchor.constraint(equalTo: searchCapsule.centerYAnchor),
            webButton.leadingAnchor.constraint(equalTo: aiButton.trailingAnchor, constant: 8),
            webButton.centerYAnchor.constraint(equalTo: searchCapsule.centerYAnchor),
        ])
        alignBar()
    }

    /// The bar's ends where the page's margins are at the text size chosen; the quick lookup's nearer its box's edges and
    /// its top (`quickInset`), its rows as wide as its field and their words under its magnifying glass.
    private func alignBar() {
        let margin = Self.inset * article.textScale
        let ends = isQuick ? Self.quickInset : margin
        barLeading?.constant = ends
        barTrailing?.constant = -ends
        barOver?.constant = barTopNow
        bar.frame = NSRect(x: 0, y: effect.bounds.height - barHeightNow, width: effect.bounds.width, height: barHeightNow)
        quickTrailing?.constant = -ends
        suggestions.margin = isQuick ? Self.quickInset + SearchCapsule.rowsInset : margin
        suggestions.ends = ends
    }

    @objc func searchEntered() {
        endListRead()
        // (With nothing under the field yet, the list stays until the entry takes its place: no empty box between.)
        if !isQuickEmpty { hideSuggestions() }
        let text = searchField.stringValue.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        guard !text.isEmpty else { return }
        // (↩ on a misspelt word as it stands: the guess shown stays.)
        if panel.isVisible, pendingResult == nil, let r = result, r.asWritten == text, !r.sections.isEmpty { return }
        searchedAtEdit = fieldEdits
        onSearch?(text, nil)
    }

    /// The second click of a double click (or a third).
    static func isSecondClick(_ e: NSEvent?) -> Bool {
        guard let e, e.type == .leftMouseUp || e.type == .leftMouseDown else { return false }
        return e.clickCount > 1
    }

    @objc private func askPressed() {
        // (Clicked twice, once asked: the second was the button pressed again on the answer shown.)
        if Self.isSecondClick(NSApp.currentEvent) { return }
        if !aiButton.dimmed { aiButton.flash() }
        ask()
    }

    /// What is typed in the search field when it is not what the popup shows: text on its way to being looked up.
    /// ⌘↩, the AI button and ⌘E are about it, not about the word before. ("apple" looked up, "orange" typed over it:
    /// the AI was asked about apple, and the website opened at apple.)
    var typedAhead: String? {
        let text = searchField.stringValue.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        guard !text.isEmpty else { return nil }
        func looked(_ r: LookupResult?) -> String? { r.map { $0.asWritten ?? ($0.query.isEmpty ? $0.headword : $0.query) } }
        return text == looked(result) || text == looked(pendingResult) ? nil : text
    }

    /// The word of the list under the field chosen with ↓ or ↑ (none is until then: the first is no choice): ⌘↩, the AI
    /// button and ⌘E are about it, in its language, as ↩ is — not about what is typed. ("面包" typed, pain FR chosen:
    /// ⌘↩ asked about bread, ↩ then ⌘↩ about pain. The review of 7fa7382, A03)
    private var chosenRow: SuggestionList.Item? {
        guard !suggestions.isHidden, !showingCommands else { return nil }
        return suggestions.selectedItem
    }

    /// The AI button, dimmed when what it would ask about (`ask`) is not sent: a letter, a number, punctuation.
    private func refreshAsk() {
        let subject = chosenRow?.word ?? typedAhead ?? (pendingResult ?? result).map { ArticleView.askSubject(of: $0) }
        aiButton.dimmed = subject.map { !AI.isAskable($0) } ?? false
    }

    /// ⌘↩ and the AI button: about what the popup shows — or about the word chosen in the list under the field, or the
    /// text that stands in the field instead, which is looked up and asked about in one go (the quick lookup's first
    /// word too: one press, as the key says).
    func ask() {
        if let item = chosenRow {
            if !isQuickEmpty { hideSuggestions() }
            searchField.put(item.word, completing: true)
            searchField.currentEditor()?.selectAll(nil)
            searchedAtEdit = fieldEdits
            onAskTyped?(item.word, language(of: item))
        } else if let text = typedAhead {
            if !isQuickEmpty { hideSuggestions() }
            searchedAtEdit = fieldEdits
            onAskTyped?(text, nil)
        } else if latestResult != nil { onAsk?() }
    }

    @objc private func webPressed() { webButton.flash(); openWeb() }

    // MARK: Suggestions

    func controlTextDidChange(_ obj: Notification) {
        // (Pinyin on its way to characters is not what is looked for: the characters are, once chosen. Each letter of it
        // listed English words, and the box grew and shrank with them.)
        if (obj.userInfo?["NSFieldEditor"] as? NSTextView)?.hasMarkedText() == true { return }
        fieldChanged()
    }

    /// The search field typed in. In the quick lookup an entry it shows goes (and one on its way): the box is about
    /// what is typed now, as before anything was looked up — the words that begin so, the box's own rows once it is
    /// emptied. ("pomme" looked up, its last letter taken away: "pomm" and its words, the entry gone.)
    private func fieldChanged() {
        fieldEdits += 1
        if isQuick, result != nil || pendingResult != nil { backToBox() }
        updateSuggestions()
        refreshAsk()
        armListRead()
    }

    /// What is typed names a word of the list under the field (`ListRead.row`), and its row has said what the word
    /// means for as long as a page shown takes to count as read (`listReadDelay`): the word was looked up, as ↩ would
    /// have looked it up — the history has it. ("chair" typed and "椅子" read under it, the box closed: chair is in
    /// Recent. "elepha", a word only begun, 椅子 typed, the box closed sooner: nothing. "appl" stayed on is in: the
    /// dictionaries have it, an abbreviation.) Once for what is typed; not for what the quick box opens with (it was
    /// looked up when it was typed), nor once ↩ or a row has looked a word up.
    private func armListRead() {
        endListRead()
        guard !showingCommands, !suggestions.isHidden else { return }
        let items = suggestions.items
        guard let i = ListRead.row(named: searchField.stringValue, in: items.map { (word: $0.header ? "" : $0.word, from: $0.from) })
        else { return }
        listRead = (items[i], fieldEdits)
        startListRead()
    }
    static let listReadDelay: TimeInterval = 1.2
    private var listRead: (item: SuggestionList.Item, edits: Int)?
    private var listReadWork: DispatchWorkItem?

    /// The moment counts from when the row says what the word means: at once, or once that is read (`glossRead`). A
    /// row that says nothing is no word read.
    private func startListRead() {
        guard let read = listRead, read.edits == fieldEdits, listReadWork == nil else { return }
        guard let gloss = suggestions.gloss?(read.item) else { return }
        guard !gloss.isEmpty else { listRead = nil; return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, let read = self.listRead, read.edits == self.fieldEdits, self.panel.isVisible, !self.suggestions.isHidden,
                  self.suggestions.items.contains(read.item) else { return }
            self.endListRead()
            self.onListRead?(read.item.word, self.language(of: read.item))
        }
        listReadWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.listReadDelay, execute: work)
    }
    private func endListRead() {
        listReadWork?.cancel()
        listReadWork = nil
        listRead = nil
    }

    /// The quick lookup's entry given up: the field and its rows again, a menu's width, its top and left where they
    /// were; an answer on its way for the entry is not waited for.
    private func backToBox() {
        pendingResult = nil
        pendingOther = nil
        pendingPage = nil
        result = nil
        otherReading = nil
        pageFrom = nil
        article.audio.stop()
        article.webView.settle()
        article.webView.isHidden = true
        aiButton.endHover(); webButton.endHover()
        setBar(quick: true)
        suggestions.flat = true
        alignBar()
        onEntryGone?()
    }
    func controlTextDidEndEditing(_ obj: Notification) {
        debugEndEditings += 1
        // (The quick lookup's rows — its own, or the words that begin as typed — are the box while there is no entry in
        // it: they stay while it does, whatever ends the field's editing. The box closed: they go with it.)
        if isQuickBox { return }
        hideSuggestions()
    }
    /// Tests: how many times the field's editing ended.
    var debugEndEditings = 0

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.moveDown(_:)):
            if suggestions.isHidden { updateSuggestions() } else { suggestions.move(1) }
            refreshAsk()
            return !suggestions.isHidden
        case #selector(NSResponder.moveUp(_:)):
            guard !suggestions.isHidden else { return false }
            suggestions.move(-1)
            refreshAsk()
            return true
        case #selector(NSResponder.insertNewline(_:)):
            if !suggestions.isHidden, let item = suggestions.selectedItem { pick(item); return true }
            // (What is typed, looked up: selected, from its start — and before it is looked up: letters an input method still has
            // on their way are the text's by then, not typed after it. The editing goes on, as in the window: the system's own ↩
            // ends it and begins another, and ⌘Z would not bring back the word before. What is typed on from it is taken back
            // by itself.)
            textView.selectAll(nil)
            textView.scrollRangeToVisible(NSRange())
            textView.breakUndoCoalescing()
            searchEntered()
            return true
        default:
            return false
        }
    }

    /// Esc: the list of words over an entry closes, if it is open (else the popup does — and the quick lookup's rows,
    /// its words or its own, are the box while there is no entry in it: they go with it, what was typed kept for the
    /// next time).
    func dismissSuggestions() -> Bool {
        guard !suggestions.isHidden, !isQuickBox else { return false }
        hideSuggestions()
        return true
    }

    private func updateSuggestions() {
        let q = searchField.stringValue.trimmingCharacters(in: .whitespaces)
        // The quick lookup with nothing looked up yet has no entry for the list to lie over: the rows are the box's
        // own, and it is as tall as they are — what it offers while nothing is typed, else the words that begin so.
        if isQuickBox {
            if q.isEmpty { showCommands(); return }
            glossesNewList?()
            let items = Self.rows(of: suggest?(q) ?? [], most: 8)
            showingCommands = false
            layoutQuick(rows: items)
            suggestions.set(items)
            return
        }
        let found = q.isEmpty ? [] : (suggest?(q) ?? [])
        glossesNewList?()
        // Under the search field, over the entry, as many as there is room for down to the popup's bottom.
        let f = searchCapsule.convert(searchCapsule.bounds, to: effect)
        let items = suggestions.fitting(Self.rows(of: found, most: 8), room: f.minY - 4 - 8 - 6)
        let h = suggestions.height(of: items)
        let w = min(max(f.width, 240), effect.bounds.width - f.minX - 8)
        suggestions.frame = NSRect(x: f.minX, y: f.minY - 4 - h, width: w, height: h)
        suggestions.set(items)
    }

    /// A gloss read in the background: the list is drawn again.
    func glossRead() { suggestions.needsDisplay = true; startListRead() }

    /// The list's rows: the words, those only near a Chinese word typed apart under "Related", as the window has them
    /// (A06); so many rows at most, a title never the last.
    static func rows(of found: [Suggestion], most: Int) -> [SuggestionList.Item] {
        var items: [SuggestionList.Item] = []
        for s in found {
            if s.related, !items.contains(where: \.header) { items.append(SuggestionList.Item(word: "Related", from: nil, header: true)) }
            items.append(SuggestionList.Item(word: s.word, from: s.from, language: s.language, match: s.match))
        }
        items = Array(items.prefix(most))
        if items.last?.header == true { items.removeLast() }
        return items
    }

    private func hideSuggestions() {
        endListRead()
        if !suggestions.isHidden || !suggestions.items.isEmpty { suggestions.set([]) }
        showingCommands = false
        // (The quick lookup with nothing looked up yet was as tall as its rows.)
        if isQuickEmpty, panel.isVisible, panel.frame.height > quickBarHeight + 0.5 { layoutQuick(rows: []) }
    }

    /// A word of the list chosen: it is looked up as if typed — in its language, where the list knows it (a word found by
    /// Chinese). (One of the quick lookup's own rows: the box goes, and what the row says is done.)
    private func pick(_ item: SuggestionList.Item) {
        endListRead()
        let word = item.word
        if showingCommands {
            guard let command = QuickCommand(rawValue: word) else { return }
            close()
            onCommand?(command)
            return
        }
        if !isQuickEmpty { hideSuggestions() }
        searchField.put(word, completing: true)
        searchField.currentEditor()?.selectAll(nil)
        searchedAtEdit = fieldEdits
        onSearch?(word, language(of: item))
    }

    /// Tests: typed into the search field (the list follows), and a key pressed there.
    func debugType(_ text: String) {
        searchField.stringValue = text
        // (As typed: the caret after it, nothing selected.)
        searchField.currentEditor()?.selectedRange = NSRange(location: (text as NSString).length, length: 0)
        fieldChanged()
    }
    /// Tests: text typed through the field's own editor, as the keys type it — over what is selected there, a letter
    /// at a time. (A test's window never has the keys: a key posted to it goes nowhere.)
    func debugInsert(_ text: String) {
        if searchField.currentEditor() == nil { panel.makeFirstResponder(searchField) }
        guard let editor = searchField.currentEditor() as? NSTextView else { return }
        for c in text { editor.insertText(String(c), replacementRange: editor.selectedRange()) }
    }
    var debugIcon: Bool { searchCapsule.showsIcon }
    /// Tests: where the field begins and ends, where its magnifying glass and its text begin, and where the list's
    /// rows are marked from and to and their text begins — all across the popup from its left edge.
    var debugColumns: [String: [CGFloat]] {
        let f = searchCapsule.convert(searchCapsule.bounds, to: effect)
        return ["field": [f.minX, f.maxX, f.minX + SearchCapsule.iconInset, f.minX + (searchCapsule.showsIcon ? SearchCapsule.iconTextInset : SearchCapsule.textInset)],
                "rows": suggestions.debugColumns.map { suggestions.frame.minX + $0 }]
    }
    func debugKey(_ key: String) {
        let editor = NSTextView()
        switch key {
        case "down": _ = control(searchField, textView: editor, doCommandBy: #selector(NSResponder.moveDown(_:)))
        case "up": _ = control(searchField, textView: editor, doCommandBy: #selector(NSResponder.moveUp(_:)))
        case "enter": _ = control(searchField, textView: editor, doCommandBy: #selector(NSResponder.insertNewline(_:)))
        case "esc": if !dismissSuggestions() { close() }
        // (As the box takes the keys when it opens — without the keys, which a test's windows never take.)
        case "focus": focusField()
        // (The field made the first responder again, whether or not it was already being edited: what the box once did
        // when it opened.)
        case "refocus": panel.makeFirstResponder(searchField); searchField.currentEditor()?.selectAll(nil)
        default: break
        }
    }

    /// The word shown, on Merriam-Webster's website (Larousse's for French): it has more than a dictionary file.
    func openWeb() {
        guard result != nil || typedAhead != nil || chosenRow != nil else { return }
        guard let link = webLink() else { NSSound.beep(); return }
        ArticleView.openExternal(link.url)
    }

    /// The website's page ⌘E opens: the word shown — or the text that stands in the field instead, as it would be looked up.
    func webLink() -> (name: String, short: String, word: String, url: URL)? {
        if let item = chosenRow {
            let l = language(of: item)
            let r = lookupWord?(item.word, l) ?? LookupResult(query: item.word, headword: item.word, sections: [], language: l)
            return WebDictionary.link(for: r)
        }
        if let text = typedAhead {
            let language = latestResult?.language
            let r = lookupWord?(text, language) ?? LookupResult(query: text, headword: text, sections: [], language: language)
            return WebDictionary.link(for: r)
        }
        return result.flatMap { WebDictionary.link(for: reading($0)) }
    }
    /// The word shown as the dictionary being read reads it: the website's button and ⌘E follow the tab lit when the
    /// word is in dictionaries of two languages ("table": Webster's, and Larousse's on a French tab), as in the window.
    private func reading(_ r: LookupResult) -> LookupResult { ArticleView.reading(r, in: article.litLanguage) }
    private func labelWeb(for r: LookupResult) {
        let read = reading(r)
        webButton.setLabel((WebDictionary.link(for: read)?.short ?? WebDictionary.shortName(for: WebDictionary.language(of: read))) + " ↗")
    }

    /// One of the forms beside the headword: its entry, in place; the header's switch leads back.
    private func goToForm(_ word: String) {
        guard panel.isVisible, let shown = result else { return }
        // Another guess for a misspelt word: its entries in place, under the same title and guesses (they are the way back).
        if shown.asWritten != nil, shown.guesses.contains(word) {
            // (The one picked last, though its entries are still being laid out.)
            let picked = pendingResult.flatMap { $0.asWritten == shown.asWritten ? $0.picked : nil } ?? shown.picked
            guard word != picked, var found = lookupGuess?(word, shown.language), !found.sections.isEmpty else { return }
            found.asWritten = shown.asWritten
            found.guesses = shown.guesses
            found.picked = word
            pendingResult = found
            pendingOther = nil
            pendingAnchor = anchor
            article.fill = fillHeight(at: pendingAnchor)
            // (What GPT says about the word as written stays: it is still the word read.)
            article.show(found, find: found.expressions, keepAI: true)
            return
        }
        guard let found = lookupWord?(word, shown.language), !found.sections.isEmpty else { NSSound.beep(); return }
        pendingResult = found
        pendingOther = shown
        pendingAnchor = anchor
        article.fill = fillHeight(at: pendingAnchor)
        article.show(found, chip: shown.headword, find: found.expressions)
    }

    /// ⌥↑ / ⌥↓: the dictionary before or after the one being read (from HoverController's key monitor).
    func jumpSection(_ dir: Int) {
        article.webView.evaluateJavaScript("window.motTab && motTab(\(dir))", completionHandler: nil)
    }

    /// ⌘+ / ⌘− / ⌘0 change the text size, ⌘E opens the website, ⌘↩ asks GPT (once the popup has been clicked into:
    /// from HoverController's key monitor).
    func handleKey(_ e: NSEvent) -> Bool {
        guard e.shortcutModifiers.subtracting(.shift) == .command else { return false }
        // (Held down, it asks once: the key's own repeats are no second press on the answer shown.)
        if e.keyCode == 36 || e.keyCode == 76 { if !e.isARepeat { ask() }; return true }
        switch e.shortcutKey {
        case "e": openWeb(); return true
        case "=", "+": article.setScaleStep(article.scaleStep + 1); return true
        case "-", "_": article.setScaleStep(article.scaleStep - 1); return true
        case "0": article.setScaleStep(0); return true
        default: return false
        }
    }

    /// A cross-reference ("see also", entry://) replaces the content in place. A dictionary's own page (a conjugation
    /// table) stays under the word, with its way back to the entry ("← manger").
    private func follow(_ link: EntryLink) {
        guard panel.isVisible, let found = lookup?(link) else { NSSound.beep(); return }
        var r = found.result
        var page: (entry: LookupResult, dictionary: String?)?
        if found.ownPage, let shown = result {
            // (A page opened from another page leads back to the same entry.)
            let entry = pageFrom?.entry ?? shown
            r = r.titled(as: entry)
            page = (entry, link.dictionary)
        }
        show(r, anchor: anchor, focus: link.fragment == nil ? nil : link.dictionary, page: page)
    }

    /// A dictionary's own page is shown: the entry it was opened from, and the dictionary whose link led there
    /// (`pendingPage` until the page is laid out).
    private var pageFrom: (entry: LookupResult, dictionary: String?)?
    private var pendingPage: (entry: LookupResult, dictionary: String?)?

    private func backToEntry() {
        guard panel.isVisible, let from = pageFrom else { return }
        show(from.entry, anchor: anchor, focus: from.dictionary)
    }

    /// Phrase ⇄ the single word under the pointer.
    private func toggleReading() {
        guard panel.isVisible, let shown = result, let other = otherReading else { return }
        pendingResult = other
        pendingOther = shown
        pendingAnchor = anchor
        article.fill = fillHeight(at: pendingAnchor)
        article.show(other, chip: shown.headword, find: other.expressions)
    }

    static func roundedMask(radius: CGFloat) -> NSImage {
        let edge = radius * 2 + 1
        let image = NSImage(size: NSSize(width: edge, height: edge), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }

    /// Renders the result; the panel shows (or moves) when the content is laid out.
    /// - Parameter find: expressions to highlight inside the articles.
    func show(_ result: LookupResult, anchor: CGRect, find: [String] = [], empty: String? = nil, ai: AICard? = nil,
              focus: String? = nil, page: (entry: LookupResult, dictionary: String?)? = nil) {
        if isQuick, anchor != self.anchor { endQuick() }
        pendingResult = result
        pendingOther = page == nil ? result.alternatives.first : nil
        pendingPage = page
        pendingAnchor = anchor
        aiButton.toolTip = "Ask \(AI.provider.name) (⌘↩)"
        refreshAsk()
        // Lay out at the final width before measuring. (The quick lookup's box is narrower than its entry will be.)
        if !panel.isVisible { panel.setContentSize(NSSize(width: width, height: panel.frame.height)) }
        let final = pageWidth(at: anchor)
        if abs(article.webView.frame.width - final) > 0.5 { article.webView.frame.size.width = final }
        article.fill = fillHeight(at: pendingAnchor)
        article.show(result, chip: pendingOther?.headword, find: find.isEmpty ? result.expressions : find, empty: empty, ai: ai,
                     focus: focus, back: page?.entry.headword)
        // (A page that does not say it laid out within 2 s is looked at by the article view: see `recover`.)
    }

    // MARK: Fading away

    /// The pointer left the popup and stayed away: it fades away, then closes. `cancelFade` (the pointer is back
    /// in time) brings it back.
    func fadeOut() {
        guard panel.isVisible, restingAlpha == nil else { return }
        restingAlpha = panel.alphaValue
        fadeToken += 1
        let token = fadeToken
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Self.fadeDuration
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().alphaValue = 0
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.fadeDuration) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.fadeToken == token, self.restingAlpha != nil else { return }
                self.close()
            }
        }
    }

    func cancelFade() {
        guard let alpha = restingAlpha else { return }
        restingAlpha = nil
        fadeToken += 1
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.08
            panel.animator().alphaValue = alpha
        }
    }

    /// At once (the popup closed, or shows another word).
    private func endFade() {
        guard let alpha = restingAlpha else { return }
        restingAlpha = nil
        fadeToken += 1
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0
            panel.animator().alphaValue = alpha
        }
        panel.alphaValue = alpha
    }

    /// What was left in the quick box's field stands there, selected, the next time. Emptied, it is empty then too: the
    /// word before does not come back. (Pinyin not yet made into characters is not kept.)
    func keepQuickText() {
        guard isQuick else { return }
        var left = searchField.stringValue
        if let editor = searchField.currentEditor() as? NSTextView, editor.hasMarkedText(), NSMaxRange(editor.markedRange()) <= (editor.string as NSString).length {
            left = (editor.string as NSString).replacingCharacters(in: editor.markedRange(), with: "")
        }
        left = left.trimmingCharacters(in: .whitespaces)
        if left.isEmpty { UserDefaults.standard.removeObject(forKey: Self.quickQueryKey) }
        else { UserDefaults.standard.set(left, forKey: Self.quickQueryKey) }
    }

    func close() {
        endListRead()
        guard panel.isVisible || pendingResult != nil else { return }
        if isQuick {
            quickClosed = Date()
            keepQuickText()
            endQuick()
        }
        pendingResult = nil
        result = nil
        otherReading = nil
        pageFrom = nil
        pendingPage = nil
        panel.orderOut(nil)
        aiButton.endHover(); webButton.endHover()
        article.webView.settle()
        endFade()
        hideSuggestions()
        article.audio.stop()
        // (What was being typed there is given up with the popup.)
        if searchField.currentEditor() != nil { panel.makeFirstResponder(nil) }
        onClose?()
        // Closed for a second: a worn page process is started anew meanwhile.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, !self.panel.isVisible, self.pendingResult == nil else { return }
                self.article.restartIfWorn()
            }
        }
    }

    // MARK: Layout

    private func screen(for rect: CGRect) -> NSScreen {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        return NSScreen.screens.first { $0.frame.contains(center) } ?? NSScreen.main ?? NSScreen.screens[0]
    }

    private func maxHeight(in vf: CGRect) -> CGFloat {
        min(Self.baseMaxHeight * article.textScale, vf.height * 0.8)
    }

    /// The most the popup shows of a page at `anchor`: the page is shown once that much is laid out.
    private func fillHeight(at anchor: CGRect) -> CGFloat { maxHeight(in: screen(for: anchor).visibleFrame) - barHeightNow }

    private func present(contentHeight: CGFloat) {
        guard let r = pendingResult else { return }
        pendingResult = nil
        result = r
        otherReading = pendingOther
        pageFrom = pendingPage
        pendingPage = nil
        // New content for the same word (a followed link, the other reading) keeps the popup on the same side.
        let samePlace = panel.isVisible && pendingAnchor == anchor
        anchor = pendingAnchor
        let vf = screen(for: anchor).visibleFrame
        let below = anchor.minY - Self.gap - vf.minY - 4
        let above = vf.maxY - anchor.maxY - Self.gap - 4
        let wanted = min(contentHeight + barHeightNow, maxHeight(in: vf))
        endFade()
        if !samePlace { placedBelow = wanted <= below || below >= above }
        let height = max(40 + barHeightNow, min(wanted, placedBelow ? below : above))
        // What was looked up stands in the search field — selected, where it was just typed, for the next word.
        let looked = r.asWritten ?? (r.query.isEmpty ? r.headword : r.query)
        if panel.isKeyWindow, let editor = searchField.currentEditor() {
            if editor.string != looked { searchField.put(looked) }
            editor.selectAll(nil)
        } else {
            if searchField.currentEditor() != nil { panel.makeFirstResponder(nil) }
            searchField.stringValue = looked
        }
        labelWeb(for: r)
        hideSuggestions()
        if isQuick {
            // (The entry under the field, and the two buttons beside it now that there is something to ask about.
            // Words typed from here on are listed over it, as in any popup.)
            article.webView.isHidden = false
            setBar(quick: false)
            suggestions.flat = false
            UserDefaults.standard.set(looked, forKey: Self.quickQueryKey)
        }
        alignBar()
        panel.setFrame(frame(height: height, in: vf, keepTop: samePlace), display: true)
        fitPage()
        if !panel.isVisible { panel.orderFrontRegardless() }
        // (Ordered in, a window gives its first field the keyboard by itself, its text selected: here only a click
        // in the field or typing there does.)
        if !panel.isKeyWindow, searchField.currentEditor() != nil { panel.makeFirstResponder(nil) }
        panel.invalidateShadow()
        onShown?(r, panel.frame)
    }

    /// Later size changes (a section opened, the AI card, a new text size) keep the edge next to the word fixed.
    private func resize(contentHeight: CGFloat, force: Bool = false) {
        guard panel.isVisible, pendingResult == nil, !isQuickEmpty else { return }
        let vf = screen(for: anchor).visibleFrame
        let room = placedBelow ? anchor.minY - Self.gap - vf.minY - 4 : vf.maxY - anchor.maxY - Self.gap - 4
        let height = max(40 + barHeightNow, min(contentHeight + barHeightNow, maxHeight(in: vf), room))
        guard force || abs(height - panel.frame.height) >= 1 else { return }
        panel.setFrame(frame(height: height, in: vf, keepTop: true), display: true)
        panel.invalidateShadow()
    }

    /// `keepTop`: the popup changes in place (a word typed in it, a link, a section opened, the AI's answer). Above its
    /// word, its top — the search field, the word's header — then stays where it is, as long as its foot does not come
    /// down over the word: shorter, it leaves room above the word; taller, it grows up from the word. (Below its word
    /// its top is next to the word and stays anyway.)
    private func frame(height: CGFloat, in vf: CGRect, keepTop: Bool = false) -> NSRect {
        var w = min(width, vf.width - 8)
        // (A word's popup begins where the word does.)
        var x = min(max(anchor.minX - Self.inset * article.textScale, vf.minX + 4), vf.maxX - w - 4)
        if isQuick {
            // (The quick lookup hangs from its icon as a menu does: a menu's width until there is an entry in it.)
            x = quickLeft(of: anchor, in: vf)
            w = result == nil ? Self.quickWidth : quickEntryWidth(of: anchor, in: vf)
        }
        var y = placedBelow ? anchor.minY - Self.gap - height : anchor.maxY + Self.gap
        if keepTop, !placedBelow, panel.isVisible { y = max(y, panel.frame.maxY - height) }
        return NSRect(x: x, y: y, width: w, height: height)
    }

    // MARK: NSWindowDelegate

    func windowDidResignKey(_ notification: Notification) {
        // The user clicked into the popup earlier and has now clicked elsewhere.
        close()
    }
}
