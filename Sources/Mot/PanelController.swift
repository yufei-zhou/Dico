import AppKit
import UniformTypeIdentifiers
import MotCore
import MotKit

final class SearchPanel: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    var onCancel: (() -> Void)?

    override func cancelOperation(_ sender: Any?) { onCancel?() }
}

/// The window's content: accepts dropped .mdx files (or folders of them).
final class DropView: NSView {
    var onDrop: (([URL]) -> Void)?
    /// How many times something dragged has come over the view (the settings window stays open for it).
    private(set) var dragsEntered = 0

    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes([.fileURL])
    }
    required init?(coder: NSCoder) { fatalError() }

    /// What may be a dictionary: .mdx files, and folders — which are looked through only once dropped
    /// (a big folder merely passing over the window must not hold everything up).
    private func candidates(_ info: NSDraggingInfo) -> [URL] {
        let urls = info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        return urls.filter { u in
            if u.pathExtension.lowercased() == "mdx" { return true }
            return (try? u.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
        }
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        dragsEntered += 1
        return candidates(sender).isEmpty ? [] : .copy
    }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = candidates(sender)
        guard !urls.isEmpty else { return false }
        onDrop?(urls)
        return true
    }
}

/// The window's two panes: the list on the left, the entry on the right. The line between them is dragged to give
/// the list more room or less.
final class SidebarSplitView: NSSplitView {
    /// How far either side of the line a press still takes hold of it (the line itself is one point wide).
    static let grab: CGFloat = 3
    /// The line has been dragged (called when the button is let go).
    var onDragged: (() -> Void)?

    override var dividerColor: NSColor { NSColor.black.withAlphaComponent(0.08) }
    override var dividerThickness: CGFloat { 1 }
    /// (The window is moved by its background, but a press on the line drags the line.)
    override var mouseDownCanMoveWindow: Bool { false }

    /// The place where a press takes hold of the line between the panes.
    var grabRect: NSRect {
        guard isVertical, let first = arrangedSubviews.first, arrangedSubviews.count > 1 else { return .zero }
        return NSRect(x: first.frame.maxX - Self.grab, y: bounds.minY, width: dividerThickness + 2 * Self.grab, height: bounds.height)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        if !isHidden, grabRect.contains(convert(point, from: superview)) { return self }
        return super.hitTest(point)
    }

    override func mouseDown(with event: NSEvent) {
        let before = arrangedSubviews.first?.frame.width
        super.mouseDown(with: event)    // (follows the pointer until the button is let go)
        if arrangedSubviews.first?.frame.width != before { onDragged?() }
    }
}

/// The list's side where nothing else is under the pointer: it moves the window, as the window's background does.
/// (AppKit no longer moves it from there by itself: the split view around it keeps presses for its line.)
final class WindowBackgroundView: NSView {
    override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
}

/// A list row whose selection is a soft rounded tint.
final class SidebarRowView: NSTableRowView {
    override var isEmphasized: Bool { get { false } set {} }
    override func drawSelection(in dirtyRect: NSRect) {
        NSColor(srgbRed: 0.29, green: 0.435, blue: 0.647, alpha: 0.15).setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 8, dy: 1), xRadius: 6, yRadius: 6).fill()
    }
}

/// A row of the window's list: its word — a form's "→", its language, its star — and what it means after it, on the
/// word's baseline (a gloss in Chinese, of a taller font, moves nothing: one line of the two would). Every word at one
/// height in its row (`PanelController.rowBaseline`); a group's title low in its taller row, over its group, where it was.
final class ListCell: NSTableCellView {
    static let id = NSUserInterfaceItemIdentifier("cell")
    let word = NSTextField(labelWithString: "")
    let gloss = NSTextField(labelWithString: "")
    /// What it means, whole: the field has it as its room allows (`layout`).
    private var meaning = NSAttributedString()
    private var middle: NSLayoutConstraint!
    private var low: NSLayoutConstraint!

    init() {
        super.init(frame: .zero)
        identifier = Self.id
        for t in [word, gloss] {
            t.lineBreakMode = .byTruncatingTail
            t.maximumNumberOfLines = 1
            t.cell?.usesSingleLineMode = true
            t.cell?.truncatesLastVisibleLine = true
            t.translatesAutoresizingMaskIntoConstraints = false
            addSubview(t)
        }
        textField = word
        // (Its own font what it means is written in: a label draws its text as far under its top as its font's line
        // would be — 13 pt's, a point under the baseline it says, 12 pt's.)
        gloss.font = Self.glossFont
        // The word whole before what it means: that is cut first, and the word only where it alone is too long for
        // the row — then it is cut where it always was, what it means out of sight.
        word.setContentHuggingPriority(.init(751), for: .horizontal)
        word.setContentCompressionResistancePriority(.init(750), for: .horizontal)
        gloss.setContentCompressionResistancePriority(.init(250), for: .horizontal)
        middle = word.firstBaselineAnchor.constraint(equalTo: centerYAnchor)
        low = word.firstBaselineAnchor.constraint(equalTo: bottomAnchor)
        let glossEnd = gloss.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -14)
        glossEnd.priority = .init(740)
        NSLayoutConstraint.activate([
            word.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 18),
            word.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -14),
            // (As the popup's lists have it. A label's constraints hold its text's edges, not its frame's.)
            gloss.leadingAnchor.constraint(equalTo: word.trailingAnchor, constant: SuggestionList.glossGap),
            gloss.widthAnchor.constraint(greaterThanOrEqualToConstant: 0), glossEnd,
            gloss.firstBaselineAnchor.constraint(equalTo: word.firstBaselineAnchor), middle])
    }

    /// What it means, where there is room for a few letters of it ("银…" says nothing): cut as the popup's rows are
    /// (`RowText`), to its room — from where it begins to the row's end —, not after a part of speech.
    override func layout() {
        super.layout()
        let room = bounds.width - 14 - gloss.alignmentRect(forFrame: gloss.frame).minX - 1
        let fitted = meaning.length == 0 || room < Self.leastGloss ? nil : RowText.fit(meaning, width: room)
        // (Nothing of it but "…" — its part of speech alone was too long — says nothing either.)
        let hide = fitted == nil || fitted!.string == "…"
        if let fitted, !hide, !gloss.attributedStringValue.isEqual(to: fitted) { gloss.attributedStringValue = fitted }
        if gloss.isHidden != hide { gloss.isHidden = hide }
    }
    static let leastGloss: CGFloat = 24
    static let glossFont = NSFont.systemFont(ofSize: 12)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// A word's row: its baseline so far under the row's middle. A group's title: so far over the row's bottom.
    func show(_ text: NSAttributedString, gloss g: String, header: Bool, baseline: CGFloat) {
        word.attributedStringValue = text
        // (Cut with "…": an attributed string wraps — and is cut off at the edge — unless its own paragraph style says.)
        let oneLine = NSMutableParagraphStyle()
        oneLine.lineBreakMode = .byTruncatingTail
        meaning = NSAttributedString(string: g, attributes: [.font: Self.glossFont, .foregroundColor: NSColor.tertiaryLabelColor,
                                                             .paragraphStyle: oneLine])
        gloss.attributedStringValue = meaning
        needsLayout = true
        middle.isActive = !header
        low.isActive = header
        (header ? low : middle).constant = header ? -baseline : baseline
    }
}

/// The dictionary window: search, suggestions, history and starred words on the left; the
/// entry on the right. A standard window (close, minimize, zoom) with its title bar let into the content;
/// Esc or ⌘W closes it too. The app stays in the Dock.
@MainActor
final class PanelController: NSObject, NSWindowDelegate, NSTextFieldDelegate, NSTableViewDataSource, NSTableViewDelegate, NSSplitViewDelegate {
    static let defaultSize = NSSize(width: 900, height: 620)
    static let minSize = NSSize(width: 640, height: 420)
    /// The list's width until the line between the panes is dragged (room for "By Date · 906" beside the modes),
    /// and how wide it may be made. How narrow: as narrow as its bar allows (`minimumSidebarWidth`).
    static let sidebarWidth: CGFloat = 264
    static let sidebarMaxWidth: CGFloat = 420
    /// What the entry's pane keeps of the window however wide the list is.
    static let contentMinWidth: CGFloat = 380
    /// The strip the close, minimize and zoom buttons sit in (the window is dragged by it).
    static let titleBar: CGFloat = 28
    static let defaultHotKey = "opt+space"

    let library: Library
    let engine: LookupEngine
    let words: WordStore
    let panel: SearchPanel
    let article: ArticleView
    private let root = DropView()
    private let split = SidebarSplitView()
    private let sidebar = WindowBackgroundView()
    /// The entry's pane: the page, below the strip the window is dragged by.
    private let contentPane = NSView()
    private var sidebarMin: NSLayoutConstraint!
    private let field = CentredTextField()
    private let progress = NSProgressIndicator()
    private let recentButton = NSButton(title: "Recent", target: nil, action: nil)
    private let starredButton = NSButton(title: "Saved Words", target: nil, action: nil)
    private let settingsButton = NSButton()
    private let modeBar = NSStackView()
    /// The wordbook's order: newest first, or A to Z (a click on it switches).
    private let orderButton = NSButton(title: "By Date", target: nil, action: nil)
    private enum StarredOrder: String { case newest, alphabet }
    private var starredOrder = StarredOrder(rawValue: UserDefaults.standard.string(forKey: "starredOrder") ?? "") ?? .newest
    private let table = NSTableView()
    private let listScroll = NSScrollView()
    private var listTop: NSLayoutConstraint!

    private enum Row: Equatable {
        case header(String)
        case word(String, from: String?)
        var word: String? { if case .word(let w, _) = self { return w } else { return nil } }
        /// A base form made of the text typed by a rule of its endings ("mangeons": manger), not a headword beginning so.
        var isBase: Bool { if case .word(_, let from?) = self { return !from.isEmpty } else { return false } }
    }
    /// Only base forms made of the text typed are listed: no headword begins so.
    private var onlyBases: Bool { !rows.isEmpty && rows.allSatisfy { $0.word == nil || $0.isBase } }
    private enum ListMode: String { case recent, starred }
    private var rows: [Row] = []
    /// The language of a row's word, where the row says it: found by a Chinese word typed (the language of the dictionary
    /// that gave it — "table" is two words), saved in it, read in it last (the history). Its page opens in that language.
    private var rowLanguage: [Int: String] = [:]
    /// Rows that stand for a saved word (the wordbook's list, and its words over the dictionary's when typed in it): ⌘⌫
    /// takes that one away, in the language it was saved in (none: saved before languages were kept), and no other.
    private var rowSaved: Set<Int> = []
    /// A word asked for in a language (from the popup, the trail): its page opens in it.
    private var wanted: (word: String, language: String)?
    /// For a row found by a Chinese word: where it was found.
    private var rowMatch: [Int: LookupEngine.ChineseMatch] = [:]
    /// The Chinese word whose page says the indexes of the dictionaries' Chinese are being made: looked up again when
    /// one is there.
    private var awaitingChinese: String?
    static let preparingChinese = "Preparing Chinese lookup…"
    private var listMode = ListMode(rawValue: UserDefaults.standard.string(forKey: "listMode") ?? "") ?? .recent
    /// Back/forward stack of this session (⌘[ ⌘]).
    /// The words read one after another (⌘[ and ⌘]), each in the language of the page it was read on.
    private var trail: [(word: String, language: String?)] = []
    private var trailIndex = -1
    private var renderWork: DispatchWorkItem?
    /// What the Mac's spelling takes the word typed for, where no headword begins so and none is spelt so.
    private var guessed: Spelling.Guesses?
    /// The text `guessed` was worked out for, and each guess's entries as they were looked up to tell them apart.
    private var guessedFor = ""
    private var guessFound: [String: LookupResult] = [:]
    private var dwellWork: DispatchWorkItem?
    private var hotKey: HotKey?
    private var importing = 0
    /// The files of the imports under way, and how many of them are done.
    private var importTotal = 0, importDone = 0
    private var lastImportFailures: [String] = []
    /// How far the import is (0–100), nil when none runs: shown under the search field, and in the settings' list
    /// (once the settings have been opened).
    private var importProgress: Double? {
        didSet {
            progress.isHidden = importProgress == nil
            if let v = importProgress { progress.doubleValue = v }
            madeSettings?.dictionaries.showImport(importProgress)
        }
    }
    private weak var madeSettings: SettingsController?
    private var restored = false
    /// The AI asked for: ↩ on what no dictionary has, ⌘↩, the page's button (text; asked for by name — the button,
    /// ⌘↩: with no key stored that opens the settings, where ↩ does nothing).
    var onAsk: ((String, Bool) -> Void)?
    /// Whether a key for the AI is stored.
    var aiConfigured: () -> Bool = { false }
    /// A new word is on screen (the AI card for the previous one goes away).
    var onShow: ((LookupResult?) -> Void)?
    /// The field was emptied: true when a question was dropped with it — one that waited to be sent, or a sentence's
    /// (its page is nothing but the answer: sent already or answered, it goes too).
    var onEmptied: (() -> Bool)?
    lazy var settings: SettingsController = {
        let s = SettingsController(library: library)
        madeSettings = s
        s.dictionaries.showImport(importProgress)
        s.onImport = { [weak self] urls in self?.importDictionaries(urls) }
        s.onOpen = { [weak self] in self?.openImportDialog() }
        // Esc or ⌘W in the settings: the keys go back here, where the settings were opened from.
        s.onClosedByKeys = { [weak self] in
            guard let self, self.panel.isVisible else { return }
            self.panel.makeKey()
        }
        return s
    }()

    var isVisible: Bool { panel.isVisible }
    var query: String { field.stringValue }
    /// What is typed in the search field (spaces alone are nothing typed: the list stays the wordbook or the history).
    private var typed: String { field.stringValue.trimmingCharacters(in: .whitespaces) }

    init(library: Library, engine: LookupEngine, scheme: DictionarySchemeHandler, words: WordStore) {
        self.library = library
        self.engine = engine
        self.words = words
        article = ArticleView(library: library, scheme: scheme, mode: .window)
        panel = SearchPanel(contentRect: NSRect(origin: .zero, size: Self.defaultSize),
                            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        super.init()
        buildWindow()
        registerHotKey()
        // The window's shortcuts are taken here, before macOS hands the key on (see `performEditShortcut`).
        // ⌥↑ / ⌥↓ go to the dictionary before or after (before the text field turns them into caret moves).
        NSEvent.addMainMonitor(matching: .keyDown) { [weak self] e in
            guard let self, e.window === self.panel else { return e }
            if e.modifierFlags.intersection([.option, .command, .control, .shift]) == .option, e.keyCode == 126 || e.keyCode == 125 {
                self.jumpSection(e.keyCode == 125 ? 1 : -1)
                return nil
            }
            guard e.shortcutModifiers.contains(.command) else { return e }
            return self.keyEquivalent(e) || self.panel.performEditShortcut(e) ? nil : e
        }
        article.onEntryLink = { [weak self] link in self?.followLink(link) }
        article.onForm = { [weak self] w in
            guard let self else { return }
            // Another of the guesses for a misspelt word: picked in the list, as a click there would.
            if self.guessed?.words.contains(w) == true, let i = self.rows.firstIndex(where: { $0.word == w }) {
                self.table.selectRowIndexes(IndexSet(integer: i), byExtendingSelection: false)
            } else { self.search(w, record: true) }
        }
        article.onBack = { [weak self] in self?.backToEntry() }
        article.onAskAI = { [weak self] in self?.askAI() }
        article.onLit = { [weak self] in self?.litChanged() }
        article.webLink = { WebDictionary.link(for: $0) }
        article.aiService = { AI.provider.name }
        seenDictionaries = windowDictionaries
        NotificationCenter.default.addObserver(forName: .motLibraryChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.gists = [:]; self?.forgetGuessEntries(); self?.libraryChanged() }
        }
        glosses.onRead = { [weak self] word, language in self?.glossRead(word, language) }
        NotificationCenter.default.addObserver(forName: Library.chineseIndexesChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.chineseIndexesChanged() }
        }
        NotificationCenter.default.addObserver(forName: .motWordsChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.wordsChanged() }
        }
        NotificationCenter.default.addObserver(forName: .motWordsNotSaved, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.tellNotSaved() }
        }
        NotificationCenter.default.addObserver(forName: .motHotKeyChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.registerHotKey() }
        }
        NotificationCenter.default.addObserver(forName: .motHotKeySuspend, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.hotKey?.unregister(); self?.hotKey = nil
                self?.quickHotKey?.unregister(); self?.quickHotKey = nil
            }
        }
    }

    // MARK: Window

    private func buildWindow() {
        panel.title = "Dico"
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isReleasedWhenClosed = false
        panel.level = .normal
        panel.hidesOnDeactivate = false
        // Called with its shortcut, it comes to the desktop in use (over a full-screen app too) rather than
        // taking the user to where it was left.
        panel.collectionBehavior = [.fullScreenAuxiliary, .moveToActiveSpace]
        panel.backgroundColor = NSColor(srgbRed: 0.984, green: 0.984, blue: 0.980, alpha: 1)
        panel.isMovableByWindowBackground = true
        panel.minSize = Self.minSize
        panel.appearance = NSAppearance(named: .aqua)
        panel.delegate = self
        panel.onCancel = { [weak self] in self?.hide() }

        root.wantsLayer = true
        root.layer?.backgroundColor = NSColor(srgbRed: 0.984, green: 0.984, blue: 0.980, alpha: 1).cgColor
        root.onDrop = { [weak self] urls in self?.importDictionaries(urls) }
        panel.contentView = root

        sidebar.wantsLayer = true
        sidebar.layer?.backgroundColor = NSColor(srgbRed: 0.955, green: 0.955, blue: 0.947, alpha: 1).cgColor
        sidebar.translatesAutoresizingMaskIntoConstraints = false
        contentPane.translatesAutoresizingMaskIntoConstraints = false
        // The list and the entry side by side, the line between them dragged to share the window out.
        split.isVertical = true
        split.dividerStyle = .thin
        split.delegate = self
        split.translatesAutoresizingMaskIntoConstraints = false
        split.addArrangedSubview(sidebar)
        split.addArrangedSubview(contentPane)
        // (The window made wider or narrower: the entry's pane takes it, the list keeps its width.)
        split.setHoldingPriority(NSLayoutConstraint.Priority(260), forSubviewAt: 0)
        split.setHoldingPriority(NSLayoutConstraint.Priority(250), forSubviewAt: 1)
        split.onDragged = { [weak self] in self?.sidebarDragged() }
        root.addSubview(split)
        // The bar above the list follows the list's width (the count beside the order goes where there is no room for it).
        sidebar.postsFrameChangedNotifications = true
        // (At once, in the layout that changed the width: never a moment with the title cut off.)
        NotificationCenter.default.addObserver(forName: NSView.frameDidChangeNotification, object: sidebar, queue: nil) { [weak self] _ in
            MainActor.assumeIsolated { self?.fitOrderTitle() }
        }

        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: 17, weight: .regular)
        field.placeholderString = "Search"
        // (Its capital in the middle of the caret beside it.)
        field.placeholderCentring = .capitals
        field.delegate = self
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        field.translatesAutoresizingMaskIntoConstraints = false
        // (A long search scrolls in the field: it never widens the list.)
        field.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(100), for: .horizontal)
        sidebar.addSubview(field)

        progress.style = .bar
        progress.isIndeterminate = false
        progress.controlSize = .small
        progress.isHidden = true
        progress.translatesAutoresizingMaskIntoConstraints = false

        let rule = NSBox()
        rule.boxType = .separator
        rule.translatesAutoresizingMaskIntoConstraints = false
        sidebar.addSubview(rule)
        sidebar.addSubview(progress)    // (over the line it is centred on)

        for (b, mode) in [(recentButton, ListMode.recent), (starredButton, ListMode.starred)] {
            b.isBordered = false
            b.font = .systemFont(ofSize: 12, weight: .medium)
            b.target = self
            b.action = #selector(modeClicked(_:))
            b.tag = mode == .recent ? 0 : 1
            b.refusesFirstResponder = true
            // As wide as its title. (Lit, a mode is darker, not bolder: bold letters are wider — three points over
            // "Saved Words" — and every letter of both modes moved as they were switched.)
            b.alignment = .left
            b.widthAnchor.constraint(equalToConstant: Self.modeWidth(b.title)).isActive = true
            modeBar.addArrangedSubview(b)
        }
        modeBar.orientation = .horizontal
        modeBar.spacing = 14
        modeBar.translatesAutoresizingMaskIntoConstraints = false
        sidebar.addSubview(modeBar)
        // The wordbook's order, at the other end of the bar.
        orderButton.isBordered = false
        orderButton.target = self
        orderButton.action = #selector(orderClicked)
        orderButton.refusesFirstResponder = true
        orderButton.toolTip = "Sort by date or A–Z"
        orderButton.translatesAutoresizingMaskIntoConstraints = false
        // (Its title never holds the list wide: a narrower list gives it a shorter title, see `fitOrderTitle`.)
        orderButton.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(100), for: .horizontal)
        sidebar.addSubview(orderButton)

        // The settings (also ⌘,): a gear at the foot of the list, there whatever the list shows.
        settingsButton.image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: "Settings")?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 14, weight: .regular))
        settingsButton.imagePosition = .imageOnly
        settingsButton.isBordered = false
        settingsButton.contentTintColor = .secondaryLabelColor
        settingsButton.refusesFirstResponder = true
        settingsButton.target = self
        settingsButton.action = #selector(settingsClicked)
        settingsButton.translatesAutoresizingMaskIntoConstraints = false
        sidebar.addSubview(settingsButton)

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("w"))
        table.addTableColumn(column)
        table.headerView = nil
        table.style = .plain
        table.rowHeight = 28
        table.intercellSpacing = NSSize(width: 0, height: 0)
        table.backgroundColor = .clear
        table.focusRingType = .none
        table.selectionHighlightStyle = .regular
        table.dataSource = self
        table.delegate = self
        let menu = NSMenu()
        menu.delegate = self
        table.menu = menu
        table.refusesFirstResponder = true
        table.target = self
        table.action = #selector(rowClicked)
        listScroll.documentView = table
        listScroll.drawsBackground = false
        listScroll.hasVerticalScroller = true
        listScroll.autohidesScrollers = true
        listScroll.translatesAutoresizingMaskIntoConstraints = false
        sidebar.addSubview(listScroll)

        let web = article.webView
        web.translatesAutoresizingMaskIntoConstraints = false
        contentPane.addSubview(web)

        listTop = listScroll.topAnchor.constraint(equalTo: rule.bottomAnchor, constant: 34)
        sidebarMin = sidebar.widthAnchor.constraint(greaterThanOrEqualToConstant: 200)
        NSLayoutConstraint.activate([
            split.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            split.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            split.topAnchor.constraint(equalTo: root.topAnchor),
            split.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            sidebarMin,
            sidebar.widthAnchor.constraint(lessThanOrEqualToConstant: Self.sidebarMaxWidth),
            contentPane.widthAnchor.constraint(greaterThanOrEqualToConstant: Self.contentMinWidth),
            field.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor, constant: 18),
            field.trailingAnchor.constraint(equalTo: sidebar.trailingAnchor, constant: -12),
            // (`fieldRoom` taller than its own height over it and under it: the letters drawn higher than their line
            // are not cut off. Its line in the middle of where it was.)
            field.topAnchor.constraint(equalTo: sidebar.topAnchor, constant: Self.titleBar + 12 - Self.fieldRoom),
            field.heightAnchor.constraint(equalToConstant: field.intrinsicContentSize.height + 2 * Self.fieldRoom),
            rule.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor, constant: 18),
            rule.trailingAnchor.constraint(equalTo: sidebar.trailingAnchor, constant: -18),
            // (In the middle between the two highlights, the selected text's over it and the first row's under it: 7 pt
            // from each, with `listTop` — its line is drawn half a point above its top.)
            rule.topAnchor.constraint(equalTo: field.bottomAnchor, constant: 7.5 - Self.fieldRoom),
            progress.leadingAnchor.constraint(equalTo: rule.leadingAnchor),
            progress.trailingAnchor.constraint(equalTo: rule.trailingAnchor),
            progress.centerYAnchor.constraint(equalTo: rule.centerYAnchor),
            modeBar.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor, constant: Self.textInset),
            // (Its capitals in the middle between the line and the first row's highlight.)
            modeBar.topAnchor.constraint(equalTo: rule.bottomAnchor, constant: 9.5),
            orderButton.trailingAnchor.constraint(equalTo: sidebar.trailingAnchor, constant: -16),
            orderButton.firstBaselineAnchor.constraint(equalTo: recentButton.firstBaselineAnchor),
            orderButton.leadingAnchor.constraint(greaterThanOrEqualTo: modeBar.trailingAnchor, constant: Self.orderGap),
            listTop,
            listScroll.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor),
            listScroll.trailingAnchor.constraint(equalTo: sidebar.trailingAnchor),
            // (The gear is 4.5 pt inside its button, and in the middle of what is under the list.)
            listScroll.bottomAnchor.constraint(equalTo: settingsButton.topAnchor, constant: -8),
            settingsButton.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor, constant: Self.textInset - 4.5),
            settingsButton.bottomAnchor.constraint(equalTo: sidebar.bottomAnchor, constant: -8),
            settingsButton.widthAnchor.constraint(equalToConstant: 24),
            settingsButton.heightAnchor.constraint(equalToConstant: 24),
            web.leadingAnchor.constraint(equalTo: contentPane.leadingAnchor),
            web.trailingAnchor.constraint(equalTo: contentPane.trailingAnchor),
            web.topAnchor.constraint(equalTo: contentPane.topAnchor, constant: Self.titleBar),
            web.bottomAnchor.constraint(equalTo: contentPane.bottomAnchor),
        ])
        updateModeBar()
        sidebarMin.constant = minimumSidebarWidth()
        // The width the list was given last time (within what it may have now).
        root.layoutSubtreeIfNeeded()
        let saved = CGFloat(UserDefaults.standard.double(forKey: "sidebarWidth"))
        split.setPosition(min(max(saved > 0 ? saved : Self.sidebarWidth, sidebarMin.constant), Self.sidebarMaxWidth), ofDividerAt: 0)
    }

    /// Between the modes and the order at the other end of the bar.
    private static let orderGap: CGFloat = 10
    /// Where the text of the list's column begins: the search field's, the line's under it, the bar's, the words', the
    /// gear's left edge.
    private static let textInset: CGFloat = 18

    private func orderTitle(_ s: String) -> NSAttributedString {
        NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.tertiaryLabelColor])
    }

    /// What a borderless button needs for a title.
    private static func width(of title: NSAttributedString) -> CGFloat {
        let b = NSButton(title: "", target: nil, action: nil)
        b.isBordered = false
        b.attributedTitle = title
        return ceil(b.intrinsicContentSize.width)
    }

    /// What a mode's title needs (its width whether it is lit or not).
    private static func modeWidth(_ title: String) -> CGFloat {
        width(of: NSAttributedString(string: title, attributes: [.font: NSFont.systemFont(ofSize: 12, weight: .medium)]))
    }

    /// The list is never too narrow for its bar: both modes and the order (its count may go).
    private func minimumSidebarWidth() -> CGFloat {
        let modes = Self.modeWidth(recentButton.title) + modeBar.spacing + Self.modeWidth(starredButton.title)
        let order = max(Self.width(of: orderTitle("By Date")), Self.width(of: orderTitle("A–Z")))
        return ceil(Self.textInset + modes + Self.orderGap + order + 16)
    }

    private func updateModeBar() {
        let typing = !typed.isEmpty
        modeBar.isHidden = typing
        listTop.constant = typing ? 5.5 : 34
        let left = NSMutableParagraphStyle()
        left.alignment = .left
        for (b, mode) in [(recentButton, ListMode.recent), (starredButton, ListMode.starred)] {
            b.contentTintColor = mode == listMode ? .labelColor : .tertiaryLabelColor
            b.attributedTitle = NSAttributedString(string: b.title, attributes: [
                .font: NSFont.systemFont(ofSize: 12, weight: .medium),
                .foregroundColor: mode == listMode ? NSColor.labelColor : NSColor.tertiaryLabelColor, .paragraphStyle: left])
        }
        orderButton.isHidden = typing || listMode != .starred
        fitOrderTitle()
    }

    /// The count beside the order where the list is wide enough for it; else the order alone — never cut off.
    private func fitOrderTitle() {
        let order = starredOrder == .newest ? "By Date" : "A–Z"
        let full = orderTitle(order + " · \(words.starred.count)")
        let room = sidebar.bounds.width - 16 - (Self.textInset + modeBar.fittingSize.width + Self.orderGap)
        let title = Self.width(of: full) <= room ? full : orderTitle(order)
        if orderButton.attributedTitle != title { orderButton.attributedTitle = title }
    }

    /// The line between the panes was dragged: the list keeps that width next time too.
    private func sidebarDragged() {
        UserDefaults.standard.set(Double(sidebar.frame.width.rounded()), forKey: "sidebarWidth")
    }

    // (The line between the panes takes a press a few points either side of it, where its cursor shows too.)
    func splitView(_ splitView: NSSplitView, effectiveRect proposedEffectiveRect: NSRect, forDrawnRect drawnRect: NSRect,
                   ofDividerAt dividerIndex: Int) -> NSRect {
        drawnRect.insetBy(dx: -SidebarSplitView.grab, dy: 0)
    }

    @objc private func orderClicked() {
        starredOrder = starredOrder == .newest ? .alphabet : .newest
        UserDefaults.standard.set(starredOrder.rawValue, forKey: "starredOrder")
        updateModeBar()
        if typed.isEmpty { showListAfresh() }
    }

    @objc private func modeClicked(_ sender: NSButton) { setListMode(sender.tag == 0 ? .recent : .starred) }

    /// The gear opens the settings; pressed while they are open it closes them (the press closes them: see SettingsController).
    @objc private func settingsClicked() {
        settings.isVisible && settings.window.isKeyWindow ? settings.hide() : settings.show()
    }

    private func setListMode(_ mode: ListMode) {
        listMode = mode
        UserDefaults.standard.set(mode.rawValue, forKey: "listMode")
        updateModeBar()
        // Asked for while something is typed: what is typed has the words that begin like it in the list's place, and
        // the list asked for would not show at all. It goes; the page stays (the word on it is still the one read).
        if !typed.isEmpty {
            field.stringValue = ""
            fieldChanged(byTyping: false)
        }
        showListAfresh()
    }

    /// A list switched to, or put in another order: at the word shown if it has it, else from its top — not with
    /// another word lit in that word's row, nor scrolled as the list before it was.
    private func showListAfresh() {
        // (In its language: a word saved in French only is not lit while the English page of the same spelling is
        // read — ⌘⌫ would take the French one out of the list. Found again in the review of 7fa7382's A02.)
        if let k = selectedKey { reloadList(select: k.word, language: k.language ?? readingLanguage(of: k.word)) }
        else { reloadList(select: article.currentResult?.headword, language: article.currentReading?.language) }
        if table.selectedRow < 0, !rows.isEmpty { table.scrollRowToVisible(0) }
    }

    private func registerHotKey() {
        hotKey?.unregister(); hotKey = nil
        quickHotKey?.unregister(); quickHotKey = nil
        // (A test's instance takes no key from the user: MOT_HOTKEY=none.)
        let given = ProcessInfo.processInfo.environment["MOT_HOTKEY"]
        let spec = given ?? UserDefaults.standard.string(forKey: "panelHotKey") ?? Self.defaultHotKey
        if spec != "none" { hotKey = HotKey(spec) { [weak self] in self?.hotKeyPressed() } }
        // (…but for the test of the quick lookup's own: MOT_QUICK_HOTKEY.)
        let quick = ProcessInfo.processInfo.environment["MOT_QUICK_HOTKEY"]
            ?? (given == nil ? UserDefaults.standard.string(forKey: Self.quickHotKeyPref) ?? "none" : "none")
        if quick != "none", quick != spec { quickHotKey = HotKey(quick) { [weak self] in self?.onQuickHotKey?() } }
    }

    /// The shortcut of the quick lookup (the box under the menu bar's icon): none until one is chosen in the settings.
    static let quickHotKeyPref = "quickHotKey"
    private var quickHotKey: HotKey?
    var onQuickHotKey: (() -> Void)?

    private var selectedWord: String? {
        let row = table.selectedRow
        return row >= 0 && row < rows.count ? rows[row].word : nil
    }

    /// Tests: what the window shows.
    var debugState: [String: Any] {
        ["query": field.stringValue, "sheet": panel.attachedSheet != nil, "unsaved": words.isUnsaved,
         "suggestions": rows.prefix(14).map { r -> String in
             switch r { case .header(let h): return "# " + h; case .word(let w, let from): return (from.map { $0 + " → " } ?? "") + w } },
         "selected": selectedWord ?? "", "selectedRow": table.selectedRow, "rowLanguage": rowLanguage[table.selectedRow] ?? "",
         "pageLanguage": article.currentReading?.language ?? "", "mode": listMode.rawValue, "rows": rows.prefix(60).map { $0.word ?? "—" },
         "starMenu": debugStarMenu, "starTitle": starMenuTitle, "removeItem": [removeMenuItem.title, removeMenuItem.enabled],
         "starredCount": words.starred.count, "order": starredOrder.rawValue,
         "headword": article.currentResult?.headword ?? "", "history": trail.map(\.word), "importing": importing,
         "importFailures": lastImportFailures, "starred": words.starred.prefix(10).map(\.word),
         "fieldSelection": field.currentEditor().map { [$0.selectedRange.location, $0.selectedRange.length] } ?? [],
         "field": debugField,
         "gists": rows.indices.prefix(14).compactMap { i in rows[i].word.flatMap { w in
             (rowMatch[i].flatMap { gists[Self.gistName($0)] }.flatMap { $0 == "\u{0}" ? nil : $0 }
                ?? glosses.known(w, language: rowLanguage[i])).flatMap { $0.isEmpty ? nil : w + "：" + $0 } } },
         "related": rows.indices.filter { rowMatch[$0]?.exact == false }.compactMap { rows[$0].word },
         "rowList": rows.prefix(40).map { r -> String in if case .header(let t) = r { return "# " + t } else { return r.word ?? "" } },
         "languages": rows.indices.prefix(14).map { rowLanguage[$0] ?? "" },
         "rowTexts": rows.indices.prefix(14).map { i in rowText(i, baseline: Self.starMiddle).string + (rowGloss(i).isEmpty ? "" : "   " + rowGloss(i)) },
         "layout": debugLayout]
    }

    /// Tests: the panes' widths, and where each item of the bar above the list sits against what it needs.
    private var debugLayout: [String: Any] {
        let bar = [recentButton, starredButton, orderButton].map { b -> [String: Any] in
            let f = b.convert(b.bounds, to: sidebar)
            return ["title": b.attributedTitle.string, "hidden": b.isHidden || b.superview?.isHidden == true,
                    "minX": f.minX, "maxX": f.maxX, "width": f.width, "needs": b.intrinsicContentSize.width]
        }
        return ["sidebar": sidebar.frame.width, "content": contentPane.frame.width, "web": article.webView.frame.width,
                "sidebarMin": sidebarMin.constant, "sidebarMax": Self.sidebarMaxWidth, "window": panel.frame.width,
                "grab": [split.grabRect.minX, split.grabRect.maxX], "saved": UserDefaults.standard.object(forKey: "sidebarWidth") ?? NSNull(),
                "bar": bar, "field": [field.frame.minX, field.frame.maxX], "list": listScroll.frame.width,
                "column": table.tableColumns.first?.width ?? 0, "scrollY": listScroll.contentView.bounds.minY,
                "progressOverRule": sidebar.subviews.firstIndex(of: progress).map { p in
                    sidebar.subviews.firstIndex { $0 is NSBox }.map { p > $0 } ?? true } ?? false,
                // (What a press lands on beside the field, in the list's foot and in the bar's gap: the window is moved from there.)
                "backgroundHits": [NSPoint(x: 8, y: field.frame.midY), NSPoint(x: sidebar.bounds.width - 24, y: 14),
                                   NSPoint(x: modeBar.frame.maxX + 3, y: modeBar.frame.midY)].map { p -> String in
                    panel.contentView?.hitTest(sidebar.convert(p, to: nil)).map { String(describing: type(of: $0)) } ?? "none" }]
    }

    /// Tests: the line between the panes dragged from one point of the window to another (window points from the left,
    /// at half the window's height), with the mouse events a real drag sends — none goes through the system.
    func debugDrag(from x0: CGFloat, to x1: CGFloat) {
        let y = panel.frame.height / 2
        func event(_ type: NSEvent.EventType, _ x: CGFloat) -> NSEvent? {
            NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                               windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1)
        }
        // (The split view follows a drag with its own loop, which takes the events after the press from the queue.
        // A press away from the line is a click there: what a drag would do in the list or the page is not tried.)
        let onLine = panel.contentView?.hitTest(NSPoint(x: x0, y: y)) === split
        if onLine { for i in 1...8 { if let e = event(.leftMouseDragged, x0 + (x1 - x0) * CGFloat(i) / 8) { NSApp.postEvent(e, atStart: false) } } }
        if let up = event(.leftMouseUp, onLine ? x1 : x0) { NSApp.postEvent(up, atStart: false) }
        if let down = event(.leftMouseDown, x0) { panel.sendEvent(down) }
    }

    /// Tests: the list scrolled to a point from its top (the selection stays).
    func debugScrollList(to y: CGFloat) {
        let clip = listScroll.contentView
        clip.scroll(to: clip.constrainBoundsRect(NSRect(origin: NSPoint(x: 0, y: y), size: clip.bounds.size)).origin)
        listScroll.reflectScrolledClipView(clip)
    }

    /// Tests: the window made this size (its top-left corner stays).
    func debugResize(width: CGFloat, height: CGFloat) {
        var f = panel.frame
        f.origin.y = f.maxY - height
        f.size = NSSize(width: width, height: height)
        panel.setFrame(f, display: true)
    }

    /// Tests: text typed into the search field ("" empties it), and the selection moved in the list as ↓ ↑ move it.
    func debugType(_ text: String) { field.stringValue = text; fieldChanged(byTyping: true) }
    /// Tests: text typed through the search field's own editor, as the keys type it — over what is selected there, a
    /// letter at a time.
    func debugInsert(_ text: String) {
        if field.currentEditor() == nil { panel.makeFirstResponder(field) }
        guard let editor = field.currentEditor() as? NSTextView else { return }
        for c in text { editor.insertText(String(c), replacementRange: editor.selectedRange()) }
    }
    /// Tests: how much higher than its line the search field's text is drawn, and whether the field is being edited.
    var debugField: [String: Any] { ["raise": field.raise, "middle": field.middle, "editing": field.currentEditor() != nil, "text": field.stringValue] }
    func debugMove(_ delta: Int) { moveSelection(delta) }
    /// Tests: Return in the search field (a test instance is not the key window: a key posted to it goes nowhere).
    func debugReturn() { _ = control(field, textView: NSTextView(), doCommandBy: #selector(NSResponder.insertNewline(_:))) }

    /// Tests: the gear clicked.
    func debugClickSettings() { settingsButton.performClick(nil) }
    /// Tests: the wordbook's order (By Date, A–Z) clicked.
    func debugClickOrder() { orderButton.performClick(nil) }

    /// Tests: a selection in the search field (which then has the window's keys).
    func debugSelect(_ r: NSRange) {
        panel.makeFirstResponder(field)
        field.currentEditor()?.selectedRange = r
    }

    /// Tests: the window brought up as the shortcut does it, keys and all — or, "old", as it was done before
    /// (to see where the window server puts it then).
    func debugHotKey(old: Bool) {
        if old { panel.makeKeyAndOrderFront(nil) } else { hotKeyPressed() }
    }

    /// The window's shortcut is being pressed (called before the window comes or goes). macOS hands the key of a
    /// registered shortcut to nobody else: whoever watches the keys does not see this one.
    var onHotKey: (() -> Void)?

    func hotKeyPressed() {
        onHotKey?()
        toggle()
    }

    /// The shortcut: bring the window forward, or put it away when it is already in front.
    func toggle() { panel.isVisible && panel.isKeyWindow && (NSApp.isActive || Self.isTest) ? hide() : show(query: nil) }

    /// A test instance: no icon, never the active app, never the keyboard unless a test asks.
    static let isTest = ProcessInfo.processInfo.environment["MOT_DEBUG_DIR"] != nil
    /// The app that was in front when the window was called: it is in front again when the window goes.
    private var appBefore: NSRunningApplication?

    /// Opens the window where it was, with what was there (or `query`).
    /// - Parameter language: the language the word is read in where it comes from (the popup's page lit): its page opens in it.
    func show(query: String?, takeFocus: Bool = true, language: String? = nil) {
        let wasAway = !panel.isVisible
        if wasAway { placeOnScreen(); field.settle() }
        // (The dictionaries changed while it was away: what it showed is made again from them — unless made anew here.)
        let outdated = pageOutdated && restored && query == nil, outdatedAt = outdatedPlace
        pageOutdated = false
        defer {
            if wasAway {
                // (The Chinese word that waited for the indexes, and they were made while the window was away.)
                if query == nil, let q = awaitingChinese, !library.isMakingChineseIndexes,
                   field.stringValue.trimmingCharacters(in: .whitespaces) == q {
                    awaitingChinese = nil
                    textChanged(select: nil)
                }
            }
        }
        if let q = query {
            search(q, record: true, language: language)
        } else if restored, wasAway, field.stringValue.trimmingCharacters(in: .whitespaces).isEmpty {
            // Words looked up with the popup while the window was away are in its list when it comes back. The row lit
            // stays the one it was — its word in its language: "pain" saved in English and in French is two rows, and the
            // English one, lit in place of the French one read, was the one ⌘⌫ took out (the page's ⌘D, the French). F01
            let lit = selectedKey ?? readingKey
            reloadList(select: lit?.word, language: lit?.language)
        } else if !restored {
            restored = true
            let kept = UserDefaults.standard
            let last = kept.string(forKey: "lastQuery") ?? ""
            field.stringValue = last
            textChanged(select: kept.string(forKey: "lastSelection"), language: kept.string(forKey: "lastSelectionLanguage"))
            // Nothing typed: the word read last (none kept yet: the newest of the history); the cover, where that is what
            // was left — the field emptied (`saveState`) — or there is no word at all yet.
            if last.trimmingCharacters(in: .whitespaces).isEmpty {
                let word: String?
                if let w = kept.string(forKey: "lastSelection") { word = w.isEmpty ? nil : w }
                else { word = words.history.first?.word }
                if let w = word {
                    // The row lit and the page as they were: each in its own language (the French "pain" of the second
                    // row, not the first row's English — nor the English page). F01
                    let rowWord = kept.string(forKey: "lastRow").flatMap { $0.isEmpty ? nil : $0 } ?? w
                    let rowLanguage = kept.string(forKey: "lastSelectionLanguage")
                    reloadList(select: rowWord, language: rowLanguage)
                    // Put back, not read: shown again, the word does not go into the history again — one taken out of
                    // it came back when the app started again, its page left in the window. F05
                    display(word: w, from: nil, language: kept.string(forKey: "lastPageLanguage") ?? rowLanguage, reading: false)
                } else {
                    showCover()
                }
            }
        }
        restored = true
        if outdated { showAgain(keeping: outdatedAt) }
        // In front of every app's windows: the app is not the active one when its shortcut is pressed, and a window
        // that is only asked to the front then (`makeKeyAndOrderFront`) is put under the front app's by the window
        // server — on the screen, with the keys, and out of sight behind a window that fills the screen.
        if panel.isMiniaturized { panel.deminiaturize(nil) }
        panel.orderFrontRegardless()
        if notSavedToTell {
            notSavedToTell = false
            if words.isUnsaved { DispatchQueue.main.async { [weak self] in self?.tellNotSaved() } }
        }
        guard takeFocus else { return }   // tests: never take the keyboard
        if !Self.isTest {
            if !NSApp.isActive, let front = NSWorkspace.shared.frontmostApplication, front.processIdentifier != getpid() { appBefore = front }
            NSApp.activate(ignoringOtherApps: true)
        }
        panel.makeKeyAndOrderFront(nil)
        focusField()
    }

    /// The field has the keys, what stands in it selected, from its start. (Typed in already, that goes on, as in the popup's:
    /// given the keys anew it would begin another editing, and ⌘Z would not bring back the words before.)
    private func focusField() {
        if field.currentEditor() == nil { panel.makeFirstResponder(field) }
        field.currentEditor()?.selectAll(nil)
        field.currentEditor()?.scrollRangeToVisible(NSRange())
    }

    /// The lists of words could not be written to the disk: said once, in this window — when it is there to say it
    /// in (a word starred in the popup, over another app: when the window is next opened, if it is still so).
    private var notSavedToTell = false
    private func tellNotSaved() {
        guard panel.isVisible, panel.attachedSheet == nil else { notSavedToTell = true; return }
        notSavedToTell = false
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Your words could not be saved"
        alert.informativeText = "Dico could not read or write its word lists on the disk. What changed is kept until Dico quits, and written with the next change once the disk allows it."
        alert.beginSheetModal(for: panel)
    }

    /// The close button, ⌘W: the window goes, the app stays (in the menu bar, and reading words on the screen).
    func windowShouldClose(_ sender: NSWindow) -> Bool { hide(); return false }

    private func saveState() {
        UserDefaults.standard.set(field.stringValue, forKey: "lastQuery")
        // (None: the cover — the field emptied — is what comes back.)
        UserDefaults.standard.set(article.currentResult?.headword ?? selectedWord ?? "", forKey: "lastSelection")
        // (The row lit, in its language, and the page's language: each comes back as it was. F01)
        UserDefaults.standard.set(selectedWord ?? "", forKey: "lastRow")
        UserDefaults.standard.set(rowLanguage[table.selectedRow], forKey: "lastSelectionLanguage")
        UserDefaults.standard.set(article.currentReading?.language, forKey: "lastPageLanguage")
        UserDefaults.standard.set(NSStringFromRect(panel.frame), forKey: "mainWindowFrame")
    }

    /// Mot is quitting with the window open: what is in it is there again next time.
    func saveStateBeforeQuit() { if panel.isVisible { settlePage(); saveState() } }

    func hide() {
        // (The page of the row just lit, still on its way, first: what is kept is that row and its page — the row lit and
        // the page of the row before came back apart, the second "pain" lit over the first one's English. F01)
        settlePage()
        saveState()
        let wasFront = panel.isKeyWindow && NSApp.isActive
        panel.orderOut(nil)
        article.audio.stop()
        // Away for a second: a worn page process is started anew meanwhile (the page shows what it showed).
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, !self.panel.isVisible else { return }
                self.article.restartIfWorn()
            }
        }
        // The app that was in front before the window was called has the keyboard again — unless another
        // window of ours (the settings) is still up.
        guard !Self.isTest, wasFront, !NSApp.windows.contains(where: { $0.isVisible && $0.canBecomeMain && $0 !== panel }) else { return }
        let before = appBefore
        appBefore = nil
        if let before, !before.isTerminated {
            NSApp.yieldActivation(to: before)
            before.activate()
        } else {
            NSApp.hide(nil)
        }
    }

    private func placeOnScreen() {
        if let s = UserDefaults.standard.string(forKey: "mainWindowFrame") {
            let f = NSRectFromString(s)
            if f.width >= Self.minSize.width, f.height >= Self.minSize.height,
               NSScreen.screens.contains(where: { $0.visibleFrame.intersects(f.insetBy(dx: 60, dy: 60)) }) {
                panel.setFrame(f, display: false)
                return
            }
        }
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main ?? NSScreen.screens[0]
        let vf = screen.visibleFrame
        let size = NSSize(width: min(Self.defaultSize.width, vf.width - 40), height: min(Self.defaultSize.height, vf.height - 40))
        panel.setFrame(NSRect(x: vf.midX - size.width / 2, y: vf.midY - size.height / 2 + vf.height * 0.04,
                              width: size.width, height: size.height), display: false)
    }

    func windowDidResignKey(_ notification: Notification) { saveState() }
    func windowDidEndLiveResize(_ notification: Notification) { saveState() }
    func windowDidMove(_ notification: Notification) { if panel.isVisible { UserDefaults.standard.set(NSStringFromRect(panel.frame), forKey: "mainWindowFrame") } }

    // MARK: Search

    func controlTextDidChange(_ obj: Notification) {
        let editor = obj.userInfo?["NSFieldEditor"] as? NSTextView
        // (Pinyin on its way to characters is not what is looked for — "nen" is no English word —: the characters are,
        // once chosen. Each letter of it looked up, the page went through English words, and one stayed in the history.)
        if editor?.hasMarkedText() == true { return }
        // (A line pasted with its line break — a line copied whole: one line, the break a space. Kept, it went on to a
        // second line out of sight, and what was typed next with it. As long as it was: Windows' line break, two characters
        // made one space, threw at ⌘Z.)
        if let editor, editor.string.rangeOfCharacter(from: .newlines) != nil {
            let caret = editor.selectedRange().location
            editor.string = editor.string.components(separatedBy: .newlines).joined(separator: " ")
            editor.setSelectedRange(NSRange(location: caret, length: 0))
        }
        fieldChanged(byTyping: true)
    }

    /// What is typed changed: by the keys — a paste, a cut, an undo; a test's typing — or emptied by the window itself
    /// (another list asked for). Emptied by the keys: the window as it is with nothing looked up (`textChanged`).
    private func fieldChanged(byTyping: Bool) {
        place = nil
        // (Typed on: a ⌘D that waited for the page of what was typed before is for nothing now.)
        starWork?.cancel(); starWork = nil
        textChanged(select: nil, byTyping: byTyping)
    }

    /// ⌘D pressed while the page for what was just typed is yet to come (a tenth of a second for a word found at once,
    /// half a second for a misspelt one): it is for that word, not for the one still shown. (Typed "recieve" and ⌘D
    /// at once: the word shown before was saved — or, saved already, removed.) Should no page come — the field
    /// emptied, the same word still the one meant — it is for the word shown after all.
    private var textChanges = 0, shownAtChange = 0, lastChange = Date.distantPast
    /// Pages asked for by picking a row (`display`).
    private var displays = 0
    private var starWork: DispatchWorkItem?

    private func starPressed() {
        starWork?.cancel(); starWork = nil
        let wait = lastChange.addingTimeInterval(0.9).timeIntervalSinceNow
        guard shownAtChange != textChanges, !typed.isEmpty, wait > 0 else { starShown(); return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.starWork != nil else { return }
            self.starWork = nil
            self.starShown()
        }
        starWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + wait, execute: work)
    }

    private func starShown() {
        // (The word of the page read, with its language: the saved word opens in it — "table" saved from a French page
        // stays French; "mange" saved from the English page is mange, not manger.)
        guard let r = article.currentReading, !r.headword.isEmpty else { return }
        // What the page says is done: its word saved when it shows no star ("Save “apple”"), taken out when it shows one —
        // not whatever the list read anew from its file says. (A file that could not be read when the page came, read
        // again at ⌘D with the word in it: "Save" took the word out. B01)
        let save = !article.isStarShown
        // A page of no language (no dictionary has the word) whose word is saved in two: which one goes is asked, under
        // the star — none is taken out by itself. (It was the first in the file, whichever that was, the star still lit.)
        if !save, r.language == nil {
            let languages = words.ambiguousLanguages(of: r.headword)
            if languages.count > 1 { askWhichToRemove(r.headword, languages: languages); return }
        }
        let now = words.setStarred(r.headword, save, language: r.language)
        // Saved from here in the page's language: its row, once listed, is the one lit — ⌘⌫ and ⌘D then both mean the page's
        // word. (The row of the language saved before stayed lit: ⌘⌫ took that one out, ⌘D the page's. A02)
        if now, r.language != nil { starFollow = (r.headword, r.language) }
        setStar(now)
    }

    /// The word the window has just saved, in its language: the row to light when the list next follows the words.
    private var starFollow: (word: String, language: String?)?

    /// The Dictionary menu's ⌘D, as it is for the page shown: "Save “pain” · FR", "Unsave “pain” · FR".
    var starMenuTitle: String {
        guard panel.isVisible, let r = article.currentReading, !r.headword.isEmpty else { return "Save / Unsave Word" }
        let tag = r.language.map { " · " + $0.uppercased() } ?? ""
        // (As the page shows it, which is what ⌘D does.)
        return (article.isStarShown ? "Unsave" : "Save") + " “\(r.headword)”" + tag
    }

    /// The Dictionary menu's ⌘⌫, as the key does it (`keyEquivalent`): the word lit in the list shown taken out of it —
    /// Recent, or the saved words —, nothing typed. ("Remove “chair” from Recent".) None lit, or text typed (⌘⌫ deletes
    /// some of it then), or the window away: nothing to take out. A saved word says its language, as ⌘D's does: "pain"
    /// is saved in English and in French apart ("Remove “pain” · FR from Saved Words"). F01
    var removeMenuItem: (title: String, enabled: Bool) {
        let list = listMode == .starred ? "Saved Words" : "Recent"
        let row = table.selectedRow
        guard panel.isVisible, field.stringValue.isEmpty, row >= 0, row < rows.count, let word = rows[row].word else {
            return ("Remove from \(list)", false)
        }
        let tag = listMode == .starred ? rowLanguage[row].map { " · " + $0.uppercased() } ?? "" : ""
        return ("Remove “\(word)”\(tag) from \(list)", true)
    }

    /// Tests: what the menu that asks which saved word goes is answered with ("en", "fr", "all"; "none": Esc), in place
    /// of the menu; what it offered is `debugStarMenu`.
    var debugStarChoice: String?
    private(set) var debugStarMenu: [String] = []
    /// Tests: how a text file that could be either is read, in place of asking ("lines", "columns"; "columns,lines": the
    /// first file asked about, then the next); and the lines the questions showed (none: none was asked).
    var debugImportLayout: String?
    var debugImportAsked: [String] = []
    /// Tests: the words the last import kept as already saved, their language not read (`WordStore.Imported.keptOnce`).
    private(set) var debugKeptOnce: [String] = []
    /// Tests: the words the last import saved in a language not read (`WordStore.Imported.unknown`).
    private(set) var debugUnknown: [String] = []
    /// Tests: the columns the last import did not read (F07).
    private(set) var debugUnread: [String] = []
    /// Tests: the last import read a list with no column of words (`WordList.Parsed.wordless`).
    private(set) var debugWordless = 0


    private func askWhichToRemove(_ word: String, languages: [String]) {
        let menu = NSMenu()
        menu.autoenablesItems = false
        func name(_ l: String) -> String { Locale(identifier: "en").localizedString(forLanguageCode: l) ?? l.uppercased() }
        for l in languages.sorted(by: { ($0 == "en" ? 0 : 1, $0) < ($1 == "en" ? 0 : 1, $1) }) {
            let item = menu.addItem(withTitle: "Remove \(name(l)) “\(word)”", action: #selector(removeSaved(_:)), keyEquivalent: "")
            item.target = self; item.representedObject = [word, l]
        }
        menu.addItem(.separator())
        let all = menu.addItem(withTitle: languages.count == 2 ? "Remove Both" : "Remove All", action: #selector(removeSaved(_:)), keyEquivalent: "")
        all.target = self; all.representedObject = [word]
        debugStarMenu = menu.items.map(\.title)
        if let choice = debugStarChoice {
            debugStarChoice = nil
            let item = choice == "all" ? all : menu.items.first { ($0.representedObject as? [String]).map { $0.count == 2 && $0[1] == choice } ?? false }
            if let item { removeSaved(item) }
            return
        }
        // (Under the star; Esc, or a click elsewhere, leaves both.)
        article.rect(ofElement: "star") { [weak self] r in
            guard let self, self.panel.isVisible else { return }
            let view = self.article.webView
            let at = r.map { NSPoint(x: $0.minX, y: view.isFlipped ? $0.maxY + 4 : $0.minY - 4) }
                ?? NSPoint(x: 24, y: view.isFlipped ? 64 : view.bounds.height - 64)
            menu.popUp(positioning: nil, at: at, in: view)
        }
    }

    @objc private func removeSaved(_ sender: NSMenuItem) {
        guard let a = sender.representedObject as? [String], let word = a.first else { return }
        if a.count == 2 { words.unstar(word, language: a[1]) } else { for l in words.ambiguousLanguages(of: word) { words.unstar(word, language: l) } }
        refreshStar()
    }

    /// The star beside the word: lit when the word of the page read is saved in its language.
    private func refreshStar() {
        guard let r = article.currentReading, !r.headword.isEmpty else { return }
        setStar(words.isStarred(r.headword, language: r.language))
    }

    /// Another language's page of the word: its star; and the history, the word having been recorded, has it in that
    /// language (the window opens it so next time).
    private func litChanged() {
        refreshStar()
        followLitInList()
        // (The step of the trail it is, read in this language now: ⌘[ from the next word comes back to it so — "chat"
        // read on its French page, then "book": French "chat". Noted when the next word came, it was too late: its
        // page had taken the old one's place while it was typed.)
        noteTrailReading()
        guard let r = article.currentReading, let l = r.language, let first = words.history.first,
              first.word.caseInsensitiveCompare(r.headword) == .orderedSame, first.language != l else { return }
        words.record(r.headword, language: l)
    }

    /// The list follows the page: a saved word's row lit, and the page of another language of it lit — the row of the
    /// word saved in that language, where there is one, is the row lit now (nothing looked up again). ⌘⌫ and ⌘D then
    /// both take the saved word the page shows, not the row's English and the page's French. With no row of that
    /// language the row stays: ⌘⌫ takes it out, ⌘D saves the page's.
    private func followLitInList() {
        let row = table.selectedRow
        guard let r = article.currentReading, let l = r.language, row >= 0, row < rows.count, let w = rows[row].word,
              let was = rowLanguage[row], was != l,
              let i = rows.indices.first(where: { $0 != row && rows[$0].word == w && rowLanguage[$0] == l && rowSaved.contains($0) == rowSaved.contains(row) })
        else { return }
        quiet {
            table.selectRowIndexes(IndexSet(integer: i), byExtendingSelection: false)
            table.scrollRowToVisible(i)
        }
    }

    /// The language a row of no language (a dictionary's word) opens in, as `display` has it: the one it was read in
    /// before, else its first dictionary's.
    private func opensIn(_ word: String) -> String? {
        if let l = wanted.flatMap({ $0.word == word ? $0.language : nil }) ?? words.language(of: word) { return l }
        guard let r = engine.lookup(word, in: library.panelDictionaries, hint: nil) else { return nil }
        return ArticleView.sectionLanguages(of: r).first ?? r.language
    }

    /// The row's star: its word saved in its language — a row of no language, in the one it opens in ("pain" saved
    /// in French only: no star on the dictionary's "pain" that opens the English page).
    private func rowStarred(_ word: String, _ row: Int) -> Bool {
        if let l = rowLanguage[row] { return words.isStarred(word, language: l) }
        guard words.isStarred(word) else { return false }
        let languages = Set(words.starred.filter { $0.word == word }.map(\.language))
        if languages.contains(nil) { return true }
        return opensIn(word).map { languages.contains($0) } ?? true
    }

    /// The language of the page read, when it shows this word.
    private func readingLanguage(of word: String) -> String? {
        guard let r = article.currentReading, r.headword == word || r.query == word || article.currentResult?.headword == word else { return nil }
        return r.language
    }

    /// A page is shown for what is in the field: a ⌘D that waited for it is for its word.
    private func pageShown() {
        shownAtChange = textChanges
        guard starWork != nil else { return }
        starWork?.cancel(); starWork = nil
        starShown()
    }

    private func historyRows() -> [Row] {
        switch listMode {
        case .recent:
            // (Each in the language it was read in last.)
            var out: [Row] = []
            for g in WordStore.dayGroups(Array(words.history.prefix(500))) {
                out.append(.header(g.title))
                for item in g.items { rowLanguage[out.count] = item.language; out.append(.word(item.word, from: nil)) }
            }
            return out
        case .starred:
            let items = starredOrder == .newest ? words.starred.sorted { $0.time > $1.time }
                : words.starred.sorted { $0.word.localizedCaseInsensitiveCompare($1.word) == .orderedAscending }
            // (Each in the language it was saved in.)
            for (i, item) in items.enumerated() { rowLanguage[i] = item.language; rowSaved.insert(i) }
            return items.map { Row.word($0.word, from: nil) }
        }
    }

    /// Chinese typed: the words of each language whose entries give it, those that give the word itself first;
    /// English first, the other languages after it.
    private func chineseRows(_ q: String) -> [Row] {
        var out: [Row] = []
        var last: String?? = .none
        let found = engine.headwords(forChinese: q, in: library.panelDictionaries, limit: 12)
        func add(_ m: LookupEngine.ChineseMatch) {
            if let l = m.language { rowLanguage[out.count] = l }
            rowMatch[out.count] = m
            out.append(.word(m.word, from: nil))
        }
        // The words whose entries give it, language by language; then, apart, those that are only near it: an entry
        // that speaks of it ("法国" in "G7"), or gives a longer word that holds it. (Listed with the others, the first
        // of them was taken for the word's translation: "学校" was Washington.)
        for m in found where m.exact {
            if last == nil || last! != m.language {
                last = .some(m.language)
                out.append(.header(Self.languageName(m.language)))
            }
            add(m)
        }
        let near = found.filter { !$0.exact }
        if !near.isEmpty {
            out.append(.header("Related"))
            near.forEach(add)
        }
        return out
    }

    /// A group's title: the language's name in English.
    private static func languageName(_ code: String?) -> String {
        // (A dictionary whose words' language is not known: its finds under a title too, not a blank row.)
        guard let code else { return "Other" }
        return Locale(identifier: "en").localizedString(forLanguageCode: code) ?? code.uppercased()
    }

    /// The row of a word in a language: the one that stands for it in that language; else one of no language; else, no
    /// language said, the word's first. ("pain" saved in English and in French is two rows: the French one stays the
    /// French one, whatever is recorded meanwhile.)
    private func rowIndex(_ word: String, _ language: String?) -> Int? {
        rows.indices.first { rows[$0].word == word && rowLanguage[$0] == language }
            ?? rows.indices.first { rows[$0].word == word && rowLanguage[$0] == nil }
            ?? (language == nil ? rows.firstIndex { $0.word == word } : nil)
    }

    /// The word lit in the list, and the language of its row.
    private var selectedKey: (word: String, language: String?)? {
        selectedWord.map { ($0, rowLanguage[table.selectedRow]) }
    }

    /// The word of the page read, in its language.
    private var readingKey: (word: String, language: String?)? {
        article.currentReading.flatMap { $0.headword.isEmpty ? nil : ($0.headword, $0.language) }
    }

    private func reloadList(select word: String?, language: String? = nil, scroll: Bool = true) {
        let q = field.stringValue.trimmingCharacters(in: .whitespaces)
        rowLanguage = [:]
        rowSaved = []
        rowMatch = [:]
        glosses.newList()
        if q.isEmpty {
            rows = historyRows()
        } else if LookupEngine.isChinese(q) {
            rows = chineseRows(q)
        } else {
            let suggestions = engine.suggestions(for: q, in: library.panelDictionaries).map { Row.word($0.word, from: $0.from) }
            // Typed in the wordbook: its own words that hold what is typed come first (those that begin with it before the rest).
            // (Typed with a capital, the capitals count: "GPs" is not the saved "GPS", nor "May" the saved "may"; typed
            // small, "gps" finds it.)
            let how: String.CompareOptions = q == q.lowercased() ? [.caseInsensitive, .diacriticInsensitive] : [.diacriticInsensitive]
            let mine = listMode != .starred ? [] : words.starred
                .filter { $0.word.range(of: q, options: how) != nil }
                .sorted { a, b in
                    let pa = a.word.range(of: q, options: how.union(.anchored)) != nil, pb = b.word.range(of: q, options: how.union(.anchored)) != nil
                    return pa != pb ? pa : a.word.localizedCaseInsensitiveCompare(b.word) == .orderedAscending
                }
            for (i, item) in mine.enumerated() { rowLanguage[i + 1] = item.language; rowSaved.insert(i + 1) }
            rows = mine.isEmpty ? suggestions : [Row.header("Saved Words")] + mine.map { Row.word($0.word, from: nil) } + [Row.header("Dictionary")] + suggestions
        }
        // No headword begins so and none is spelt so: what the Mac's spelling takes it for, once that is worked out
        // (after a pause in the typing: `guess`).
        if q.isEmpty || q != guessedFor || !(rows.isEmpty || onlyBases) { guessed = nil; guessFound = [:] }
        if let g = guessed { rows = [Row.header("Did you mean")] + g.words.map { Row.word($0, from: nil) } }
        table.reloadData()
        updateModeBar()
        if let word, let i = rowIndex(word, language) {
            quiet { table.selectRowIndexes(IndexSet(integer: i), byExtendingSelection: false) }
            if scroll { table.scrollRowToVisible(i) }
        } else if table.selectedRow >= 0 {
            // (Not in this list: no other word is left lit in its row.)
            quiet { table.deselectAll(nil) }
        }
    }

    /// The history or the starred words changed: the list (or its ★ marks) follows, the selection stays.
    private func wordsChanged() {
        guard panel.isVisible else { removedLit = nil; return }
        // (The page's star follows the list — one whose file could be read again, saved in the other window.)
        refreshStar()
        // (The row lit stays the same row: its word in its language. A word saved in two languages is two rows — "pain"
        // — and a word recorded meanwhile does not move the lit one to the other, whose ⌘⌫ would take the wrong one out.)
        var selected = selectedKey ?? readingKey
        // (The word just saved from the page, in another language than the row lit: its row is lit now — the row of the
        // same word, or of none. Words recorded meanwhile leave the row lit as it was.)
        let follow = starFollow
        starFollow = nil
        if let follow, selected == nil || selected?.word == follow.word { selected = follow }
        if typed.isEmpty {
            // (The list stays where it is scrolled: a word recorded while it is read does not pull the list back to it.)
            reloadList(select: selected?.word, language: selected?.language, scroll: follow != nil && selected?.word == follow?.word)
        } else {
            let lit = table.selectedRow
            // Typed in the wordbook, its own words that hold what is typed are rows of the list: one taken out of the
            // wordbook leaves them (it stayed listed under "Saved Words" until the text changed).
            if listMode == .starred, !LookupEngine.isChinese(typed) { reloadList(select: nil, scroll: false) } else { table.reloadData() }
            if let selected, let i = lit >= 0 && lit < rows.count && rows[lit].word == selected.word && rowLanguage[lit] == selected.language
                ? lit : rowIndex(selected.word, selected.language) {
                quiet { table.selectRowIndexes(IndexSet(integer: i), byExtendingSelection: false) }
            }
        }
        if let r = removedLit {
            removedLit = nil
            if !rows.indices.contains(where: { rows[$0].word == r.word && rowLanguage[$0] == r.language }) { litNext(from: r.row) }
        }
    }

    /// The word lit in the list, removed from it (⌘⌫, the list's menu): the word after it is lit, and shown, in its
    /// place — as in Mail — so a second ⌘⌫ removes a word that was seen.
    private var removedLit: (word: String, language: String?, row: Int)?
    /// The word in the language the row the list's menu was opened on stands for, and whether the menu said it was saved;
    /// nil: which of its saved ones not known.
    private var menuTarget: (word: String, language: String?, saved: Bool)?
    private func noteRemoval(of word: String, language: String?) {
        let row = table.selectedRow
        removedLit = row >= 0 && row < rows.count && rows[row].word == word && rowLanguage[row] == language ? (word, language, row) : nil
    }
    private func litNext(from row: Int) {
        let wordRows = rows.indices.filter { rows[$0].word != nil }
        guard let i = wordRows.first(where: { $0 >= row }) ?? wordRows.last else { return }
        table.selectRowIndexes(IndexSet(integer: i), byExtendingSelection: false)
        table.scrollRowToVisible(i)
    }

    private var quietSelection = false
    /// The row lit was chosen with the keys, a click or ↩ since the field last changed — not lit by the list for what is
    /// typed (its first word that begins so, or that gives a Chinese word), which is no choice: ⌘↩ and the "Ask AI"
    /// button ask about what is typed then (`askAI`).
    private var rowChosen = false
    private var autoPicking = false
    private func quiet(_ body: () -> Void) { quietSelection = true; body(); quietSelection = false }

    private var renderToken = 0
    /// The page for what was typed or picked comes after a moment (the typing may go on): `settlePage` brings it at once.
    private func later(_ delay: TimeInterval, _ body: @escaping @MainActor () -> Void) {
        renderWork?.cancel()
        renderToken += 1
        let token = renderToken
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.renderToken == token { self.renderWork = nil }
                body()
            }
        }
        renderWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    /// The page still on its way for what is in the field (or for the row picked), now: a key that acts on the page —
    /// ⌘↩, ↩, ⌘E — acts on that one, not on the word before. (Asked on the word before, the AI's answer went with that
    /// page a moment later, and the question was sent a second time for the new one.)
    private func settlePage() {
        var turns = 0
        while let work = renderWork, turns < 4 {
            renderWork = nil
            work.perform()
            work.cancel()
            turns += 1
        }
    }
    private func reselect() {
        // (The page's word in another language is not its row: see `showListAfresh`.)
        guard let r = readingKey, let i = rowIndex(r.word, r.language) ?? article.currentResult.flatMap({ c in
            rows.indices.first { rows[$0].word == c.headword && (r.language == nil || rowLanguage[$0] == nil || rowLanguage[$0] == r.language) } })
        else { return }
        quiet { table.selectRowIndexes(IndexSet(integer: i), byExtendingSelection: false) }
    }

    /// `language`: of the row to pick again, where the word is in two (found by its Chinese: "table", English and French).
    /// `byTyping`: changed by the keys (`fieldChanged`).
    private func textChanged(select word: String?, language: String? = nil, byTyping: Bool = false) {
        let q = field.stringValue.trimmingCharacters(in: .whitespaces)
        textChanges += 1; lastChange = Date()
        rowChosen = false
        reloadList(select: nil)
        guard !q.isEmpty else {
            // The text taken out before its question was sent: the card would wait for an answer for ever.
            let dropped = onEmptied?() == true
            // Emptied with the keys: the window as it is with nothing looked up — its cover, the list of past words from
            // its top, none lit (the word read is among them, a click away). A page still on its way for what was typed,
            // or for the row it picked, does not come after it. Emptied by the window — another list asked for — the
            // page stays: the word on it is still the one read; but a sentence's, nothing but the answer taken out with
            // the sentence, goes.
            if byTyping {
                renderWork?.cancel(); renderWork = nil
                showCover()
                if !rows.isEmpty { table.scrollRowToVisible(0) }
            } else if dropped, article.currentResult.map({ $0.sections.isEmpty && $0.headword.isEmpty }) == true {
                showCover()
            } else {
                reselect()
            }
            return
        }
        // (Only what a rule of its endings makes of a word the spelling corrects as a slip of typing — "thier": thy — is
        // not picked at once: the word meant may be another.)
        let unsure = onlyBases && !Spelling.slips(for: q, languages: panelLanguages).isEmpty
        if guessed == nil, !unsure,
           let i = (word.flatMap { w in language.flatMap { l in rows.indices.first { rows[$0].word == w && rowLanguage[$0] == l } }
                        ?? rows.firstIndex { $0.word == w } })
                // (Found by a Chinese word: the first that gives it. Those only near it are not shown as what it means:
                // the AI is asked, as for a word no dictionary has.)
                ?? rows.indices.first(where: { rows[$0].word != nil && rowMatch[$0]?.exact != false }) {
            let before = displays
            autoPicking = true
            table.selectRowIndexes(IndexSet(integer: i), byExtendingSelection: false)
            autoPicking = false
            table.scrollRowToVisible(i)
            // (The row that was picked already: its page stays, none is coming.)
            if displays == before { shownAtChange = textChanges }
            return
        }
        // No headword starts like this: an inflected form, a phrase, a sentence, a misspelling, or nothing at all.
        later(0.12) { [weak self] in
            guard let self, self.field.stringValue.trimmingCharacters(in: .whitespaces) == q else { return }
            let found = self.engine.lookup(q, in: self.library.panelDictionaries)
            if let r = found, !self.doubtful(q, found: r) {
                // (Nothing in doubt after all: its row is picked, as it is at once — unless one was picked meanwhile.)
                if !unsure { self.present(r) }
                else if self.table.selectedRow < 0,
                        let i = (word.flatMap { w in self.rows.firstIndex { $0.word == w } }) ?? self.rows.firstIndex(where: { $0.word != nil }) {
                    self.autoPicking = true
                    self.table.selectRowIndexes(IndexSet(integer: i), byExtendingSelection: false)
                    self.autoPicking = false
                    self.table.scrollRowToVisible(i)
                }
                return
            }
            guard self.guessed == nil, !q.contains(" ") else { self.presentGuess(for: q, pick: word, found: found); return }
            // A misspelling? The spelling is asked after a pause in the typing: what is typed on the way to a word is none.
            self.later(0.38) { [weak self] in
                guard let self, self.field.stringValue.trimmingCharacters(in: .whitespaces) == q else { return }
                self.guess(q, found: found)
                self.presentGuess(for: q, pick: word, found: found)
            }
        }
    }

    private var panelLanguages: [String] {
        Array(Set(library.panelDictionaries.map(Spelling.wordLanguage(of:)).filter { !$0.isEmpty })).sorted()
    }

    /// The languages of the words a result's dictionaries explain, among the window's.
    private func languages(of r: LookupResult) -> [String] {
        let theirs = Set(r.sections.compactMap { ArticleView.language(of: $0, in: r).map { String($0.prefix(2)) } })
        return panelLanguages.filter(theirs.contains)
    }

    /// The slips of typing the spelling corrects a word found as another to, in that word's language.
    private func slips(_ q: String, found r: LookupResult) -> [String] {
        let l = languages(of: r)
        return Spelling.slips(for: q, languages: l, unless: panelLanguages.filter { !l.contains($0) })
    }

    /// Found as another word, though the spelling corrects it as a slip of typing ("thier", found as thy by the rule
    /// that makes "happier" happy: their): the word meant may be another.
    private func doubtful(_ q: String, found r: LookupResult) -> Bool {
        !q.contains(" ") && !r.headword.contains(" ") && Fold.key(r.headword) != Fold.key(q) && !slips(q, found: r).isEmpty
    }

    /// What the Mac's spelling takes the text typed for, where no headword begins so and none is spelt so: listed under
    /// "Did you mean". For a word found as another (`found`), only the slip of typing it corrects, where that is the
    /// sure guess and opens another entry.
    private func guess(_ q: String, found shown: LookupResult? = nil) {
        guessed = nil; guessFound = [:]; guessedFor = q
        guard rows.isEmpty || onlyBases, !q.contains(" ") else { return }
        let dicts = library.panelDictionaries
        let langs = shown.map { languages(of: $0) } ?? panelLanguages
        let fixes = shown.map { slips(q, found: $0) } ?? []
        if shown != nil, fixes.isEmpty { return }
        var found: [String: LookupResult] = [:]
        guessed = Spelling.guesses(for: q, languages: langs, resolve: { [engine] g, l in
            let r = engine.lookup(g, in: dicts, hint: l)
            found[g] = r
            return r?.headword
        })
        if let shown, let g = guessed,
           !(g.sure.map { s in fixes.contains(s) && found[s].map { Fold.key($0.headword) != Fold.key(shown.headword) } == true } ?? false) {
            guessed = nil
        }
        guessFound = found
        if guessed != nil { reloadList(select: nil) }
    }

    /// The dictionaries changed: each guess's entries are looked up again, in them (those kept were the ones before's).
    /// The guesses stay as they are, in the list and on the page: the list does not empty while they would be worked
    /// out again, and a window away meanwhile comes back as it went.
    private func forgetGuessEntries() { guessFound = [:] }

    /// The text typed is in no dictionary: the entries of the guess picked before (the window opened again) or of the
    /// one sure enough, under the word as typed and picked in the list; else the page says so, the guesses offered (or
    /// shows the other word it was found as).
    private func presentGuess(for q: String, pick: String?, found: LookupResult? = nil) {
        // (The guess itself; kept when the window went, the headword of the entry it opens — "relieve" for "relieves".
        // Each in turn: accent twins fold alike — élève, élevé.)
        let picked = pick.flatMap { p in
            guessed.flatMap { g in
                g.words.first { $0 == p } ?? g.words.first { guessFound[$0]?.headword == p }
                    ?? g.words.first { guessFound[$0].map { Fold.key($0.headword) == Fold.key(p) } == true }
            }
        }
        guard let g = guessed, let shown = picked ?? g.sure,
              var r = guessFound[shown] ?? engine.lookup(shown, in: library.panelDictionaries)
        else {
            if let found { present(found); reselect() } else { presentNothing(q, guesses: guessed) }
            return
        }
        r.asWritten = g.written; r.guesses = g.words; r.picked = shown
        present(r)
        if let i = rows.firstIndex(where: { $0.word == shown }) {
            quiet { table.selectRowIndexes(IndexSet(integer: i), byExtendingSelection: false) }
        }
    }

    /// A dictionary's own page (a conjugation table, a guide to its labels) opens under the current
    /// word; a word replaces the query, and its entry opens at the place the link names.
    private func followLink(_ link: EntryLink) {
        guard let found = engine.lookup(link: link.key, fragment: link.fragment, from: link.dictionary, in: library.panelDictionaries) else {
            search(link.key, record: true)
            return
        }
        let focus = link.fragment == nil ? nil : link.dictionary
        if found.ownPage {
            if let shown = article.currentResult {
                // (A page opened from another page leads back to the same entry.)
                let entry = pageFrom?.entry ?? shown
                pageFrom = (entry, link.dictionary)
                article.show(found.result.titled(as: entry), focus: focus, back: entry.headword)
            }
            return
        }
        if let fragment = link.fragment { place = (Fold.key(found.result.headword), fragment, link.dictionary) }
        search(found.result.headword, record: true)
    }

    /// Where the entry about to be shown is opened (a link named a place inside it).
    private var place: (headword: String, fragment: String, dictionary: String?)?

    /// A dictionary's own page is shown (a conjugation table): the entry it was opened from, and the dictionary whose
    /// link led there. It is not a step of the history: Back leads to that entry, as the page's "← manger" does, and
    /// as the word clicked again in the list does.
    private var pageFrom: (entry: LookupResult, dictionary: String?)?

    @discardableResult private func backToEntry() -> Bool {
        guard let from = pageFrom else { return false }
        pageFrom = nil
        article.show(from.entry, focus: from.dictionary)
        return true
    }

    /// Looks a word up from outside, a link or the trail, replacing the query.
    /// - Parameter language: the language it is to be read in (the popup's page, a step of the trail): its page opens in it.
    func search(_ word: String, record: Bool, language: String? = nil) {
        if let p = place, p.headword != Fold.key(word) { place = nil }
        // (Before the page goes: the step of the trail it is.)
        if record { noteTrailReading() }
        recordNext = record
        wanted = language.map { (word, $0) }
        field.stringValue = word
        textChanged(select: word, language: language)
        if record { pushTrail(word, language: language) }
    }

    /// The next entry shown was asked for (not just passed while typing): it goes into the history at once.
    private var recordNext = false

    /// `language`: the language of the row it was picked from (a word found by its Chinese), kept with it in the history.
    /// The page opens in that language where the word has one in it (else at its first dictionary); what it records, its
    /// star, its sound are the word of the page read.
    /// `reading`: false — put back, not read (`display`): the page's word does not go into the history by being shown.
    private func present(_ shown: LookupResult, language: String? = nil, reading: Bool = true) {
        pageFrom = nil
        var r = shown
        var focus: String?
        if let p = place {
            place = nil
            if p.headword == Fold.key(r.headword) { r = r.anchored(at: p.fragment, in: p.dictionary); focus = p.dictionary }
        }
        // (Asked for in a language — the popup's page, the trail —: that one.)
        var language = language
        if language == nil, let w = wanted, Fold.key(w.word) == Fold.key(r.query) || Fold.key(w.word) == Fold.key(r.headword) { language = w.language }
        wanted = nil
        let again = redrawing.flatMap { $0.until > Date() && $0.headword == Fold.key(r.headword) ? $0 : nil }
        redrawing = nil
        if again == nil { onShow?(r) }
        article.show(r, chip: nil, keepAI: again != nil, focus: focus, lit: language, at: again?.place)
        refreshStar()
        pageShown()
        // (Drawn again as it stood: read already — its time to be put in the history runs on.)
        guard again == nil else { return }
        // (Put back as the window was left: read before, or taken out of the history since — it stays out. F05)
        guard reading else { dwellWork?.cancel(); return }
        if recordNext, let read = article.currentReading { recordNext = false; words.record(read.headword, language: read.language) }
        // Reading a word for a moment makes it part of the history.
        dwellWork?.cancel()
        let headword = r.headword
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.panel.isVisible, self.article.currentResult?.headword == headword, let read = self.article.currentReading else { return }
            // A word picked from the list of past words is in the history already: recorded again it would
            // jump to the top, and the list would shift under the selection (↓ would never get further down).
            if self.field.stringValue.trimmingCharacters(in: .whitespaces).isEmpty,
               self.words.history.contains(where: { $0.word.compare(read.headword, options: .caseInsensitive) == .orderedSame }) { return }
            self.words.record(read.headword, language: read.language)
        }
        dwellWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: work)
    }

    private func presentNothing(_ q: String, guesses: Spelling.Guesses? = nil) {
        // (Still in no dictionary, its dictionaries changed: a page with GPT's answer stays as it is, the answer on it.)
        if let k = redrawing, k.until > Date(), k.query == Fold.key(q), article.currentResult?.sections.isEmpty == true, article.showsAI {
            redrawing = nil; return
        }
        redrawing = nil
        pageFrom = nil
        dwellWork?.cancel()
        recordNext = false
        onShow?(nil)
        // Chinese, while the indexes of the dictionaries' Chinese are being made (the first minutes after a dictionary
        // came, or a new version of the app): the word may be in one of them. Its page says so, and the word is looked
        // up again when an index is there — the AI is not asked about a word the dictionaries are about to find.
        awaitingChinese = nil
        if LookupEngine.isChinese(q), library.isMakingChineseIndexes {
            awaitingChinese = q
            article.show(LookupResult(query: q, headword: q, sections: [], language: nil), empty: Self.preparingChinese, ai: nil)
            setStar(words.isStarred(q))
            pageShown()
            return
        }
        // Longer than anything the AI is asked about (and no word of a dictionary): said — the page was the whole
        // text set as a headline, over "Not in your dictionaries", and nothing told why no answer came. (With no
        // key the AI is not why: the text is only not set as a headline.)
        if q.count > AI.longestAsked {
            article.show(LookupResult(query: q, headword: "", sections: [], language: nil),
                         empty: aiConfigured() ? Self.tooLong : "Not in your dictionaries", ai: nil)
            setStar(false)
            pageShown()
            return
        }
        // The AI is not asked by itself: ↩ (or ⌘↩, or the page's button) asks it. What is typed may be a draft on its
        // way, and nothing of it leaves the Mac before that. A sentence the AI would translate needs no headline of its
        // own: it is in the search field (and the answer comes under the page as it is, nothing moving).
        let sentence = aiConfigured() && AI.isAskable(q) && (Sentence.wordCount(q) > 1 || WordAt.isCJK(q))
        var shown = LookupResult(query: q, headword: sentence ? "" : q, sections: [], language: nil)
        // (The spelling's guesses, none sure enough to be shown in its place: offered over what the AI says.)
        if let g = guesses, !sentence { shown.asWritten = g.written; shown.guesses = g.words }
        article.show(shown, empty: library.panelDictionaries.isEmpty ? HoverController.noDictionaries(in: library, popup: false) : "Not in your dictionaries", ai: nil,
                     asks: sentence)
        setStar(!sentence && words.isStarred(q))
        pageShown()
    }

    static let tooLong = "Too long: \(AI.longestAsked) characters at most"

    private func showCover() {
        pageFrom = nil
        shownAtChange = textChanges
        onShow?(nil)
        article.showCover(dictionaries: library.panelDictionaries.map { ($0.shortTitle, $0.title) })
    }

    private func setStar(_ on: Bool) {
        article.setStar(on)
    }

    /// - Parameter reading: false: the page put back as the window was left (the app started again) — no reading of
    ///   its own, nothing recorded by it.
    private func display(word: String, from: String?, language: String? = nil, reading: Bool = true) {
        // (Another word picked: the click that picked it does not lead back to the entry a page was opened from.)
        pageFrom = nil
        displays += 1
        later(0.04) { [weak self] in
            guard let self else { return }
            let dicts = self.library.panelDictionaries
            // A word found by its Chinese: in the language of the dictionary that gave it. A word read on the
            // screen before: in the language it was read in then. The others after it.
            let language = language ?? self.wanted.flatMap { $0.word == word ? $0.language : nil }
            let hint = language ?? self.words.language(of: word)
            // (A guess for the misspelt word typed: under the word as typed and its guesses.)
            if let g = self.guessed, g.words.contains(word), var r = self.guessFound[word] ?? self.engine.lookup(word, in: dicts, hint: hint) {
                r.asWritten = g.written; r.guesses = g.words; r.picked = word
                self.present(r, language: language, reading: reading)
            }
            else if var r = self.engine.lookup(from ?? word, in: dicts, hint: hint) ?? self.engine.lookup(word, in: dicts, hint: hint) {
                // A row of a language is that language's word: its page is the one in sight ("uni" is read as French
                // first; picked under English — 大学 —, it is the English uni). Where the word read so has no page of that
                // language, it is looked up in that language.
                if let l = language, !ArticleView.sectionLanguages(of: r).contains(l),
                   let own = self.engine.lookup(from ?? word, in: dicts, hint: l, language: l), ArticleView.sectionLanguages(of: own).contains(l) {
                    r = own
                }
                self.present(r, language: language, reading: reading)
            }
            // (Not found after all: said so, rather than the word before staying on the page.)
            else { self.presentNothing(word) }
        }
    }

    private func pushTrail(_ w: String, language: String? = nil) {
        noteTrailReading()
        if trailIndex >= 0, trailIndex < trail.count, trail[trailIndex].word == w { return }
        trail = Array(trail.prefix(trailIndex + 1)) + [(w, language)]
        trailIndex = trail.count - 1
    }

    /// The step of the trail in sight, as it is read: in the language of the page lit (⌘[ and ⌘] come back to it so —
    /// French "chat", then "book", then ⌘[: French "chat").
    private func noteTrailReading() {
        guard trailIndex >= 0, trailIndex < trail.count, let r = article.currentReading, let l = r.language else { return }
        let w = Fold.key(trail[trailIndex].word)
        if w == Fold.key(r.query) || w == Fold.key(r.headword) || w == Fold.key(article.currentResult?.headword ?? "") { trail[trailIndex].language = l }
    }

    /// The window's dictionaries as its pages show them: which, under what labels, in what order.
    private var windowDictionaries: [String] { library.panelDictionaries.map { $0.id + "\u{1}" + $0.shortTitle } }
    /// Those the window last showed what it shows from; and whether they changed while it was away.
    private var seenDictionaries: [String] = [], pageOutdated = false, outdatedPlace: String?

    /// The library changed. Where the window's dictionaries are others than they were (one added, removed, switched on
    /// or off for the window, renamed, moved), what it shows is made again from them (`showAgain`) — at once, or when
    /// the window comes back. A change that is not the window's (the popup's dictionaries; an index made anew) leaves the
    /// page as it is: an answer of the AI on it, and where it is read. (Every change made the page again: the answer
    /// went, or was given up halfway, and the page went back to its top.) The same word made again is shown where it
    /// was read, the AI's answer on it kept (`redrawing`).
    private func libraryChanged() {
        let now = windowDictionaries
        guard now != seenDictionaries else { return }
        seenDictionaries = now
        article.readingPlace { [weak self] place in
            guard let self else { return }
            if self.panel.isVisible { self.showAgain(keeping: place) } else { self.pageOutdated = true; self.outdatedPlace = place }
        }
    }
    /// The word on the page drawn again from its dictionaries changed under it (an import that ended, one switched off):
    /// at the place it was read — the dictionary lit, how far into it —, GPT's answer on it kept and one on its way
    /// let come (drawn anew, it was at the top, the answer gone). What no dictionary has stays as it is. Within a moment:
    /// a word looked up after is shown as any.
    private var redrawing: (headword: String, query: String, place: String?, until: Date)?

    /// What the window shows, made again from its dictionaries: what is typed, looked up again; nothing typed, the word on
    /// the page (picked from the past words), or the cover — which said "Drop a dictionary file here" after one had come
    /// in, and kept the labels of dictionaries removed.
    private func showAgain(keeping place: String? = nil) {
        pageOutdated = false
        outdatedPlace = nil
        if let r = article.currentResult { redrawing = (Fold.key(r.headword), Fold.key(r.query), place, Date().addingTimeInterval(1.5)) }
        let typed = !field.stringValue.trimmingCharacters(in: .whitespaces).isEmpty
        textChanged(select: selectedWord, language: rowLanguage[table.selectedRow])
        guard !typed else { return }
        if article.currentResult == nil { showCover() }
        else if let r = article.currentReading, !r.headword.isEmpty { display(word: r.headword, from: nil, language: r.language) }
    }

    /// An index of a dictionary's Chinese was made: the Chinese word that waited for it is looked up again; one whose
    /// page is shown gets the rows that are new.
    private func chineseIndexesChanged() {
        guard panel.isVisible else { return }
        let q = field.stringValue.trimmingCharacters(in: .whitespaces)
        guard LookupEngine.isChinese(q) else { awaitingChinese = nil; return }
        if awaitingChinese == q {
            awaitingChinese = nil
            textChanged(select: nil)
        } else if awaitingChinese == nil {
            let language = rowLanguage[table.selectedRow]
            reloadList(select: selectedWord)
            if let w = selectedWord, let l = language, let i = rows.indices.first(where: { rows[$0].word == w && rowLanguage[$0] == l }) {
                quiet { table.selectRowIndexes(IndexSet(integer: i), byExtendingSelection: false) }
            }
        }
    }

    // MARK: Keys

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.moveDown(_:)): moveSelection(1); return true
        case #selector(NSResponder.moveUp(_:)): moveSelection(-1); return true
        case #selector(NSResponder.pageDown(_:)), #selector(NSResponder.scrollPageDown(_:)): moveSelection(10); return true
        case #selector(NSResponder.pageUp(_:)), #selector(NSResponder.scrollPageUp(_:)): moveSelection(-10); return true
        case #selector(NSResponder.insertNewline(_:)):
            // (What is typed on from here is taken back by itself: "moon", ↩, "light" — ⌘Z is "moon" again.)
            textView.breakUndoCoalescing()
            settlePage()
            // (Like a click: a word of the wordbook or the history is not moved to the top of the history.)
            if let w = selectedWord {
                // (↩ on the row the list lit: chosen, as a click on it is — the same answer as a row chosen with the keys.
                // B08)
                rowChosen = true
                let l = rowLanguage[table.selectedRow] ?? readingLanguage(of: w)
                pushTrail(w, language: l); if !typed.isEmpty { words.record(w, language: l) }
            }
            else if !typed.isEmpty, article.currentResult?.sections.isEmpty != false {
                onAsk?(typed, false)
            }
            return true
        case #selector(NSResponder.cancelOperation(_:)): hide(); return true
        default: return false
        }
    }

    private func moveSelection(_ delta: Int) {
        guard rows.contains(where: { $0.word != nil }) else { return }
        var row = table.selectedRow < 0 ? (delta > 0 ? -1 : rows.count) : table.selectedRow
        var left = abs(delta)
        let step = delta > 0 ? 1 : -1
        var last = table.selectedRow
        while left > 0 {
            row += step
            guard row >= 0, row < rows.count else { break }
            if rows[row].word != nil { last = row; left -= 1 }
        }
        guard last >= 0 else { return }
        table.selectRowIndexes(IndexSet(integer: last), byExtendingSelection: false)
        table.scrollRowToVisible(last)
    }

    private func jumpSection(_ dir: Int) {
        article.webView.evaluateJavaScript("window.motTab && motTab(\(dir))", completionHandler: nil)
    }

    private func keyEquivalent(_ e: NSEvent) -> Bool {
        let flags = e.shortcutModifiers
        guard flags == .command || flags == [.command, .shift] else { return false }
        // (Held down, it asks once, as in the popup.)
        if e.keyCode == 36 || e.keyCode == 76 { return e.isARepeat || command("return") }
        // ⌘⌫ with nothing typed: the selected word leaves the list shown (typing, it deletes what was typed).
        if e.keyCode == 51, flags == .command, field.stringValue.isEmpty { return command("delete") }
        return command(e.shortcutKey)
    }

    /// ⌘↩ and the page's "Ask AI" button: one question — about the entry shown, or what is typed (`ArticleView.askTarget`).
    func askAI() {
        settlePage()
        switch ArticleView.askTarget(typed: field.stringValue, rowChosen: rowChosen, shown: article.currentResult) {
        case .shown: askAboutShown()
        case .typed(let text): onAsk?(text, true)
        case .nothing: NSSound.beep()
        }
    }

    /// The AI on the word shown, as it was looked up (else on what is typed).
    func askAboutShown() {
        // (A misspelt word: as written, not the guess shown for it — as in the popup.)
        let shown = article.currentResult.map { ArticleView.askSubject(of: $0) } ?? ""
        let subject = shown.isEmpty ? field.stringValue.trimmingCharacters(in: .whitespaces) : shown
        if !subject.isEmpty { onAsk?(subject, true) }
    }

    /// What a ⌘ key of the window does — and the menu item that shows the same key.
    @discardableResult
    func command(_ c: String) -> Bool {
        switch c {
        case "return":      // ⌘↩: as the page's button
            askAI()
        case "w": hide()
        case "l": focusField()
        case "r": settlePage(); article.pronounce()   // (the word typed, not the one before it: its page first)
        case "d": starPressed()
        case "[":
            if backToEntry() { return true }
            guard trailIndex > 0 else { return true }
            noteTrailReading()
            trailIndex -= 1; search(trail[trailIndex].word, record: false, language: trail[trailIndex].language)
        case "]":
            guard trailIndex + 1 < trail.count else { return true }
            noteTrailReading()
            trailIndex += 1; search(trail[trailIndex].word, record: false, language: trail[trailIndex].language)
        case "=", "+": article.setScaleStep(article.scaleStep + 1)
        case "-", "_": article.setScaleStep(article.scaleStep - 1)
        case "0": article.setScaleStep(0)
        case "1": setListMode(.recent)
        case "2": setListMode(.starred)
        case "o": openImportDialog()
        case ",": settings.show()
        case "q": hide(); NSApp.terminate(nil)
        case "importwords": openImportWordsDialog()
        case "exportwords": openExportWordsDialog()
        case "delete":
            guard table.selectedRow >= 0, table.selectedRow < rows.count, let w = rows[table.selectedRow].word else { return true }
            forget(w)
        case "e":   // the word shown, on Merriam-Webster's website (Larousse's for French)
            settlePage()
            guard let link = shownWebLink() else { NSSound.beep(); return true }
            ArticleView.openExternal(link.url)
        default: return false
        }
        return true
    }

    // MARK: Table

    /// What a word of the history or the starred list means, in a few words (its first dictionary's
    /// gist), found off the main thread the first time its row is shown.
    private var gists: [String: String] = [:]
    private var gistsAsked: Set<String> = []
    private let gistQueue = DispatchQueue(label: "mot.gists", qos: .utility)

    private static func gistName(_ m: LookupEngine.ChineseMatch) -> String {
        [m.word, m.language ?? "", m.dictionary, m.term, String(m.sense)].joined(separator: "\u{1}")
    }

    /// For a row found by a Chinese word: what its entry says where it gives that word ("bank", found by 银行: 银行 —
    /// not what its first dictionary says first: 岸、堤). "" until it is read; nil when it cannot be (the entry's first
    /// words then, as for any row).
    private func gist(for m: LookupEngine.ChineseMatch) -> String? {
        let name = Self.gistName(m)
        if let g = gists[name] { return g == "\u{0}" ? nil : g }
        guard gistsAsked.insert(name).inserted else { return "" }
        let engine = engine, dicts = library.panelDictionaries
        gistQueue.async {
            let g = engine.rowGloss(of: m, in: dicts) ?? ""
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.gists[name] = g.isEmpty ? "\u{0}" : g
                    self.gistsAsked.remove(name)
                    let shown = IndexSet(self.rows.indices.filter { self.rowMatch[$0] == m })
                    if !shown.isEmpty { self.table.reloadData(forRowIndexes: shown, columnIndexes: IndexSet(integer: 0)) }
                }
            }
        }
        return ""
    }

    /// What a row says beside its word (`Glosses`): every row's — the words typed for too, a form's entry's ("mangeons →
    /// manger"). (`language`: a row's that says it — "table" is two words.)
    private lazy var glosses = Glosses(engine: engine, dictionaries: { [unowned self] in self.library.panelDictionaries })

    private func gist(for word: String, language: String? = nil) -> String? {
        glosses.gloss(of: word, language: language)
    }

    /// A gloss read in the background: the rows of that word are drawn again.
    private func glossRead(_ word: String, _ language: String?) {
        let shown = IndexSet(rows.indices.filter { rows[$0].word == word && rowLanguage[$0] == language })
        if !shown.isEmpty { table.reloadData(forRowIndexes: shown, columnIndexes: IndexSet(integer: 0)) }
    }

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? { SidebarRowView() }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { row < rows.count && rows[row].word != nil }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        if row < rows.count, case .header = rows[row] { return row == 0 ? 24 : 34 }
        return 28
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let cell = tableView.makeView(withIdentifier: ListCell.id, owner: nil) as? ListCell ?? ListCell()
        let header: Bool
        if row < rows.count, case .header = rows[row] { header = true } else { header = false }
        let scale = tableView.window?.backingScaleFactor ?? 2
        let baseline = header ? Self.titleBaseline : Self.rowBaseline(scale: scale)
        cell.show(rowText(row, baseline: baseline), gloss: rowGloss(row), header: header, baseline: baseline)
        return cell
    }

    /// How far a row's baseline is under its middle: halfway between where a capital alone would have it and where what the
    /// word means would, which is Chinese in nearly every row. 4.5 pt, whatever the word: the lines of a list are evenly
    /// apart, and a word's capitals and its gloss are each within 0.3 pt of the middle of the lit row. (By each word's own
    /// letters, "moon" stood a pixel higher in its row than "hello" in the next.)
    static func rowBaseline(scale: CGFloat) -> CGFloat {
        ((body.capHeight / 2 + WordMiddle.chineseHeight(ListCell.glossFont)) / 2 * scale).rounded() / scale
    }

    /// How much taller the search field is than its own height, over it and under it: room for its letters, drawn
    /// higher than their line (`CentredTextField`).
    static let fieldRoom: CGFloat = 4

    /// A row's word: 13.5 pt.
    static let body = NSFont.systemFont(ofSize: 13.5)
    /// A saved word's star, and how far over its baseline its middle is (a star's ink, its points: 3.8 pt; on the grid).
    private static let starFont = NSFont.systemFont(ofSize: 10)
    static let starMiddle: CGFloat = 4
    private static let titleFont = NSFont.systemFont(ofSize: 11, weight: .medium)
    /// How far over a group's title's row's bottom its baseline is: where it was, its line 6 pt over it.
    private static let titleBaseline: CGFloat = {
        let t = NSTextField(labelWithString: "Recent")
        t.font = titleFont
        let size = t.intrinsicContentSize
        t.frame = NSRect(origin: .zero, size: size)
        return 6 + size.height - t.firstBaselineOffsetFromTop
    }()

    /// What a row says after its word (`Glosses`): every word's — a Chinese word's finds say what the entry says
    /// where it gives that word. "" while it is read, or none.
    private func rowGloss(_ row: Int) -> String {
        guard row < rows.count, case .word(let word, _) = rows[row] else { return "" }
        return (rowMatch[row].flatMap({ gist(for: $0) }) ?? gist(for: word, language: rowLanguage[row])) ?? ""
    }

    /// What a row of the list says, as it says it: its word (what it means apart: `rowGloss`), on a baseline so far under
    /// the row's middle.
    private func rowText(_ row: Int, baseline: CGFloat) -> NSAttributedString {
        let body = Self.body
        let a = NSMutableAttributedString()
        switch rows[row] {
        case .header(let title):
            a.append(NSAttributedString(string: title, attributes: [
                .font: NSFont.systemFont(ofSize: 11, weight: .medium), .foregroundColor: NSColor.tertiaryLabelColor]))
        case .word(let word, let from):
            if let from {
                a.append(NSAttributedString(string: from + " → ", attributes: [.foregroundColor: NSColor.secondaryLabelColor, .font: body]))
            }
            a.append(NSAttributedString(string: word, attributes: [.foregroundColor: NSColor.labelColor, .font: body]))
            // (A word of another language than English says so, as the page's tabs do: "pain" read on a French page
            // and the English "pain" are two rows. Not the words found by their Chinese: they stand under their
            // language's name.)
            if from == nil, rowMatch[row] == nil, let mark = Self.languageMark(rowLanguage[row]) {
                a.append(NSAttributedString(string: "  ", attributes: [.font: body]))
                a.append(NSAttributedString(string: mark, attributes: [.font: NSFont.monospacedSystemFont(ofSize: 10, weight: .semibold),
                                                                       .kern: 0.8, .foregroundColor: Self.markColor]))
            }
            if listMode == .recent || !typed.isEmpty, rowStarred(word, row) {
                // (In the row's middle, whatever its word's baseline: the stars of a list are at one height.)
                a.append(NSAttributedString(string: "  ★", attributes: [.foregroundColor: NSColor.tertiaryLabelColor, .font: Self.starFont,
                                                                       .baselineOffset: baseline - Self.starMiddle]))
            }
        }
        // An attributed string wraps unless its own paragraph style says otherwise.
        let oneLine = NSMutableParagraphStyle()
        oneLine.lineBreakMode = .byTruncatingTail
        a.addAttribute(.paragraphStyle, value: oneLine, range: NSRange(location: 0, length: a.length))
        return a
    }

    /// A row's language, as the page's tabs name it ("FR"); nil for English, and for no language known.
    static func languageMark(_ language: String?) -> String? {
        guard let code = language?.split(separator: "-").first?.lowercased(), !code.isEmpty, code != "en" else { return nil }
        return code.uppercased()
    }

    /// The grey of the page's language names (its `--ink3`).
    private static let markColor = NSColor(srgbRed: 0x8e / 255.0, green: 0x8e / 255.0, blue: 0x93 / 255.0, alpha: 1)

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard !quietSelection else { return }
        if !autoPicking { rowChosen = true }
        let row = table.selectedRow
        guard row >= 0, row < rows.count, case .word(let word, let from) = rows[row] else { return }
        display(word: word, from: from, language: rowLanguage[row])
    }

    @objc private func rowClicked() { clicked(row: table.clickedRow) }

    private func clicked(row: Int) {
        // (A click on the row the list lit — no change of selection —: chosen all the same. It was not, and ⌘↩ asked
        // about what was typed after it: the review of 24f0deb, B08.)
        if row >= 0, row < rows.count, rows[row].word != nil { rowChosen = true }
        // The word shown, clicked again: from a dictionary's own page (a conjugation table) back to its entry.
        if row >= 0, row == table.selectedRow, backToEntry() { return }
        if let w = selectedWord {
            let l = rowLanguage[table.selectedRow] ?? readingLanguage(of: w)
            pushTrail(w, language: l); if !typed.isEmpty { words.record(w, language: l) }
        }
    }

    /// (Tests: the selected word in the list clicked, as `rowClicked` has it.)
    /// The website's page for the word shown (⌘E). A word in two languages' dictionaries: the page of the language
    /// of the tab lit, like the button.
    func shownWebLink() -> (name: String, short: String, word: String, url: URL)? {
        let typed = field.stringValue.trimmingCharacters(in: .whitespaces)
        let shown = article.currentReading ?? (typed.isEmpty ? nil : LookupResult(query: typed, headword: typed, sections: [], language: nil))
        return shown.flatMap { WebDictionary.link(for: $0) }
    }

    func debugClickSelectedRow() { clicked(row: table.selectedRow) }

    // MARK: Import

    func openImportDialog() {
        let open = NSOpenPanel()
        open.allowedContentTypes = [UTType(filenameExtension: "mdx") ?? .data]
        open.allowsMultipleSelection = true
        open.canChooseDirectories = true
        NSApp.activate()
        open.begin { [weak self] response in
            guard response == .OK else { return }
            MainActor.assumeIsolated { self?.importDictionaries(open.urls) }
        }
    }

    /// The .mdx files among `urls` and in the folders among them (a folder may be big: not on the main thread).
    nonisolated private static func mdxFiles(in urls: [URL]) -> [URL] {
        var mdx: [URL] = []
        for u in urls {
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: u.path, isDirectory: &isDir), isDir.boolValue {
                let e = FileManager.default.enumerator(at: u, includingPropertiesForKeys: nil)
                while let f = e?.nextObject() as? URL { if f.pathExtension.lowercased() == "mdx" { mdx.append(f) } }
            } else if u.pathExtension.lowercased() == "mdx" { mdx.append(u) }
        }
        return mdx
    }

    func importDictionaries(_ urls: [URL]) {
        DispatchQueue.global(qos: .userInitiated).async {
            let mdx = Self.mdxFiles(in: urls)
            DispatchQueue.main.async { MainActor.assumeIsolated { self.importFiles(mdx) } }
        }
    }

    /// The files that could not be imported, said on a window of the app that is open — the settings, the dictionary
    /// window: the one with the keys first — as a sheet, there when the app is come back to: an import may end long after
    /// it was asked for, another app in use. (Said in a window of its own, the app was put in front of that app, and
    /// nothing else of it went on until it was answered: no word looked up meanwhile.)
    /// Why a file was not imported, as the alert says it: what it means for the file, not the reader's words for what
    /// it met ("Bad header: invalid header length 1852797984" was a text file named .mdx).
    nonisolated static func importFailure(_ error: Error) -> String {
        switch error {
        case MDictError.badHeader: return "This isn't a dictionary file Dico can read (MDict .mdx), or it is damaged."
        case MDictError.corrupt: return "The file is damaged or incomplete."
        case MDictError.unsupported(let what):
            return what.contains("registration key") ? "This dictionary is encrypted: it needs a registration key Dico doesn't have."
                : "This dictionary's format isn't supported (\(what))."
        case MDictError.io: return "The file couldn't be read."
        case let e as CompanionFileError:
            // (Its file of pictures and sounds — a download or a copy not finished, one encrypted —: the dictionary isn't
            // imported without it. "Foo.mdd: Bad header: file too small" was said.)
            let what: String
            switch e.underlying {
            case MDictError.unsupported(let s) where s.contains("registration key"): what = "is encrypted"
            case MDictError.unsupported: what = "is in a format Dico can't read"
            case MDictError.io: what = "couldn't be read"
            default: what = "is damaged or incomplete"
            }
            return "Its file of pictures and sounds, \(e.file), \(what). Move that file out of the folder to import the dictionary without them."
        default: return error.localizedDescription
        }
    }

    /// A dictionary imported while another of its title is away, which can't be told from it (an index made before what
    /// all of a file holds was recorded): added as another, and the user asked whether it is that one — moved — to take its
    /// place, label and settings. (The review of a979dbf, E11: it took that place unasked, another book or not.)
    private func askSamePlace(_ pairs: [(file: String, new: String, old: DictionaryRecord)]) {
        guard let (file, new, old) = pairs.first else { return }
        let alert = NSAlert()
        alert.messageText = "Is \(file) “\(old.label)”?"
        alert.informativeText = "“\(old.label)” has the same title and its file can't be found, so Dico can't tell. \(file) was added as another dictionary."
        alert.addButton(withTitle: "Keep Both")
        alert.addButton(withTitle: "Replace “\(old.label)”")
        let next = { (answer: NSApplication.ModalResponse) in
            if answer == .alertSecondButtonReturn, self.library.takePlace(of: old.id, by: new) { self.libraryChanged() }
            self.askSamePlace(Array(pairs.dropFirst()))
        }
        let open = [madeSettings?.window, panel].compactMap { $0 }.filter { $0.isVisible && $0.attachedSheet == nil }
        if let w = open.first(where: \.isKeyWindow) ?? open.first { alert.beginSheetModal(for: w) { next($0) } }
        else { RunLoop.main.perform { NSApp.activate(); next(alert.runModal()) } }
    }

    private func tellImportFailures(_ failures: [String]) {
        let alert = NSAlert()
        alert.messageText = "Couldn't import"
        alert.informativeText = failures.joined(separator: "\n")
        let open = [madeSettings?.window, panel].compactMap { $0 }.filter { $0.isVisible && $0.attachedSheet == nil }
        if let w = open.first(where: \.isKeyWindow) ?? open.first { alert.beginSheetModal(for: w) }
        else { RunLoop.main.perform { NSApp.activate(); alert.runModal() } }
    }

    private func importFiles(_ mdx: [URL]) {
        guard !mdx.isEmpty else { NSSound.beep(); return }
        // (One bar for all the files of the imports under way: a second import asked for during the first goes on from
        // where the bar is, not back to its start.)
        if importing == 0 { importProgress = 0; importTotal = 0; importDone = 0 }
        importing += mdx.count
        importTotal += mdx.count
        let lib = library
        Library.importQueue.async {
            var failures: [String] = []
            var undecided: [(file: String, new: String, old: DictionaryRecord)] = []
            for url in mdx {
                do {
                    let r = try lib.importMDX(url) { p in
                        DispatchQueue.main.async {
                            MainActor.assumeIsolated { self.importProgress = (Double(self.importDone) + p) / Double(max(1, self.importTotal)) * 100 }
                        }
                    }
                    if let old = lib.undecided(for: r.id) { undecided.append((url.lastPathComponent, r.id, old)) }
                } catch LibraryError.removedMeanwhile {
                } catch {
                    failures.append("\(url.lastPathComponent) — \(Self.importFailure(error))")
                }
                DispatchQueue.main.async { MainActor.assumeIsolated { self.importDone += 1 } }
            }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.importing -= mdx.count
                    if self.importing <= 0 { self.importProgress = nil }
                    self.forgetGuessEntries()
                    self.libraryChanged()
                    // What the new dictionaries say in Chinese: read in the background, there when it is done.
                    lib.makeChineseIndexes()
                    self.lastImportFailures = failures
                    if !failures.isEmpty, ProcessInfo.processInfo.environment["MOT_DEBUG_DIR"] == nil { self.tellImportFailures(failures) }
                    if failures.isEmpty, ProcessInfo.processInfo.environment["MOT_DEBUG_DIR"] == nil { self.askSamePlace(undecided) }
                }
            }
        }
    }
}

// MARK: The wordbook: removing, importing, exporting

extension PanelController: NSMenuDelegate {
    /// The list's menu (a right click on a word): its star, its place in the history; importing and exporting.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let row = table.clickedRow
        if row >= 0, row < rows.count, let w = rows[row].word {
            // (The row's word in its language: a saved row's own; else the row's, or the page's that shows it; else, saved
            // in one language only, that one. Saved in two, which not known: nothing to take out.)
            let saved = words.starred.filter { $0.word == w }
            let language = rowSaved.contains(row) ? rowLanguage[row] : rowLanguage[row] ?? readingLanguage(of: w) ?? (saved.count == 1 ? saved[0].language : nil)
            let known = rowSaved.contains(row) || language != nil || saved.count < 2
            let isSaved = words.isStarred(w, language: language)
            menuTarget = known ? (w, language, isSaved) : nil
            let star = menu.addItem(withTitle: isSaved ? "Remove from Saved Words" : "Add to Saved Words", action: #selector(menuStar(_:)), keyEquivalent: "")
            star.isEnabled = known
            star.representedObject = w
            if listMode == .recent, typed.isEmpty {
                menu.addItem(withTitle: "Remove from Recent", action: #selector(menuForget(_:)), keyEquivalent: "").representedObject = w
            }
            menu.addItem(.separator())
        }
        menu.addItem(withTitle: "Import Words…", action: #selector(menuImport), keyEquivalent: "")
        menu.addItem(withTitle: "Export Saved Words…", action: #selector(menuExport), keyEquivalent: "")
        menu.items.forEach { $0.target = self }
    }

    @objc private func menuStar(_ sender: NSMenuItem) {
        guard let w = sender.representedObject as? String, let target = menuTarget, target.word == w else { return }
        // (What the item said: "Add" adds — a word the list turns out to have stays.)
        let l = target.language
        if target.saved { noteRemoval(of: w, language: l); words.unstar(w, language: l) } else { words.setStarred(w, true, language: l) }
        refreshStar()
    }
    @objc private func menuForget(_ sender: NSMenuItem) {
        guard let w = sender.representedObject as? String else { return }
        noteRemoval(of: w, language: rowLanguage[table.selectedRow])
        takeOutOfHistory(w)
    }

    /// A word taken out of the history while its page is shown: that page no longer counts as read. (Its 2.5 s were
    /// running still — the page had just been opened — and the word came back to the list it had just left: the list's
    /// last word taken out, no row lit after it, its page staying. Looked up again later, it goes in again.)
    private func takeOutOfHistory(_ word: String) {
        if let shown = article.currentReading?.headword ?? article.currentResult?.headword,
           shown.caseInsensitiveCompare(word) == .orderedSame { dwellWork?.cancel() }
        words.removeFromHistory(word)
    }
    @objc private func menuImport() { openImportWordsDialog() }
    @objc private func menuExport() { openExportWordsDialog() }

    /// ⌘⌫: the word leaves the list shown — the wordbook, or the history.
    func forget(_ word: String) {
        let row = table.selectedRow
        let lit = row >= 0 && row < rows.count && rows[row].word == word
        if listMode == .starred || !typed.isEmpty {
            // The saved word the row stands for: a saved row's own, in the language it was saved in; another row's (the
            // dictionary's, a Chinese word's), in its language or that of the page that shows it. That one only.
            let l = lit && rowSaved.contains(row) ? rowLanguage[row] : (lit ? rowLanguage[row] : nil) ?? readingLanguage(of: word)
            noteRemoval(of: word, language: l)
            guard words.unstar(word, language: l) else { removedLit = nil; NSSound.beep(); return }
            refreshStar()
        } else {
            noteRemoval(of: word, language: lit ? rowLanguage[row] : nil)
            takeOutOfHistory(word)
        }
    }

    func openImportWordsDialog() {
        let open = NSOpenPanel()
        open.allowsMultipleSelection = true
        open.allowedContentTypes = [.html, .commaSeparatedText, .plainText, .text] + [UTType(filenameExtension: "webarchive")].compactMap { $0 }
        open.message = "A Merriam-Webster word list saved from the browser as a web page, a CSV file, or a text file with one word per line"
        open.prompt = "Import"
        NSApp.activate(ignoringOtherApps: true)
        open.begin { [weak self] response in
            guard response == .OK else { return }
            MainActor.assumeIsolated { _ = self?.importWords(open.urls) }
        }
    }

    /// Words from files into the wordbook (those it has not yet), in the files' order, the first newest — or, from a
    /// file this app wrote, each at the time it was added and in its language.
    /// - Parameter columns: how a text file that punctuation cannot tell (`WordList.Layout.unsure`) is read: its first
    ///   column, or (false) each line whole. Nil: asked first, its first lines shown — quiet, whole lines.
    /// Returns how many were found, how many were new, and how many lines were left out as no word.
    @discardableResult
    func importWords(_ urls: [URL], quiet: Bool = false, columns: Bool? = nil) -> (found: Int, added: Int, skipped: Int) {
        debugImportAsked = []
        return importWords(urls, quiet: quiet, columnsOf: columns.map { c in Dictionary(urls.map { ($0, c) }, uniquingKeysWith: { a, _ in a }) } ?? [:])
    }

    /// - Parameter columnsOf: how each file that punctuation cannot tell is read, as said for it — each asked about in turn,
    ///   its own first lines shown. (The first one's answer was taken for all: a file of sentences read as columns. A04)
    private func importWords(_ urls: [URL], quiet: Bool, columnsOf: [URL: Bool]) -> (found: Int, added: Int, skipped: Int) {
        if let (url, unsure) = urls.lazy.compactMap({ url -> (URL, [String])? in
            guard columnsOf[url] == nil, !["csv", "tsv", "html", "htm", "xhtml", "webarchive"].contains(url.pathExtension.lowercased()),
                  let data = try? Data(contentsOf: url) else { return nil }
            let text = WordList.text(of: data)
            guard !WordList.isWebPage(text, extension: url.pathExtension), WordList.layout(of: text) == .unsure else { return nil }
            return (url, Array(text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.prefix(3)))
        }).first {
            let whole = (try? Data(contentsOf: url)).map { WordList.text(of: $0) } ?? ""
            let mark = WordList.columnMark(of: whole)
            debugImportAsked += unsure
            var said = columnsOf
            if quiet || debugImportLayout != nil {
                var answers = (debugImportLayout ?? "lines").split(separator: ",").map(String.init)
                said[url] = answers.first == "columns"
                if answers.count > 1 { answers.removeFirst(); debugImportLayout = answers.joined(separator: ",") }
                return importWords(urls, quiet: quiet, columnsOf: said)
            }
            // (Whole lines unless the first column is asked for: nothing of a line is left out without a word. What each
            // keeps of the file's first lines is shown — the same count of words imported told nothing of what was lost:
            // "\"I agree,\" she replied." kept as "I agree,". A04)
            let alert = NSAlert()
            alert.messageText = urls.count > 1 ? "Import each line of “\(url.lastPathComponent)” whole?" : "Import each line whole?"
            // (How many words each makes of the whole file: lines whose first columns are the same make one word — "Oui,
            // merci" and "Oui, volontiers" one "Oui" —, which three lines did not show. B05)
            let excerpt = unsure.joined(separator: "\n")
            func count(_ n: Int) -> String { "\(n) \(n == 1 ? "word" : "words")" }
            alert.informativeText = "Whole Lines (\(count(WordList.parse(text: whole, wholeLines: true).items.count))):\n"
                + WordList.parse(text: excerpt, wholeLines: true).items.map(\.word).joined(separator: "\n")
                + "\n\nFirst Column Only (\(count(WordList.parse(text: whole, mark: mark).items.count))):\n"
                + WordList.parse(text: excerpt, mark: mark).items.map(\.word).joined(separator: "\n")
            alert.addButton(withTitle: "Whole Lines")
            alert.addButton(withTitle: "First Column Only")
            alert.addButton(withTitle: "Cancel")
            if !panel.isVisible { show(query: nil) }
            alert.beginSheetModal(for: panel) { [weak self] response in
                MainActor.assumeIsolated {
                    guard response != .alertThirdButtonReturn else { return }
                    said[url] = response == .alertSecondButtonReturn
                    _ = self?.importWords(urls, quiet: quiet, columnsOf: said)
                }
            }
            return (0, 0, 0)
        }
        let files = urls.map { Self.imported($0, columns: columnsOf[$0]) }
        let found = files.flatMap(\.parsed.items)
        func total(_ count: KeyPath<WordList.Parsed, Int>) -> Int { files.reduce(0) { $0 + $1.parsed[keyPath: count] } }
        let skipped = total(\.skipped), repeated = total(\.repeated), undated = total(\.undated)
        let unclosed = total(\.unclosed), unclosedNotes = total(\.unclosedNotes)
        var unread: [String] = []
        for c in files.flatMap(\.parsed.unread) where !unread.contains(c) { unread.append(c) }
        // (A web page among them: what is said when no word is found is about pages.)
        let page = files.contains(where: \.page)
        // (Lists whose first column is their languages or their dates, none named as their words: what is said then.)
        let wordless = files.filter(\.parsed.wordless).count
        let now = Date()
        // (A millisecond apart: a file's words keep their order, and a later import's are all newer.)
        let imported = words.importStarred(found.enumerated().map {
            (word: $0.element.word, time: $0.element.time ?? now.addingTimeInterval(-Double($0.offset) / 1000), language: $0.element.language)
        })
        let added = imported.added, keptOnce = imported.keptOnce, unknown = imported.unknown
        debugKeptOnce = keptOnce.map { "\($0.word) (\($0.said))" }
        debugUnknown = unknown.map { "\($0.word) (\($0.said))" }
        debugUnread = unread
        debugWordless = wordless
        if !quiet {
            if !panel.isVisible { show(query: nil) }
            setListMode(.starred)
            let alert = NSAlert()
            alert.messageText = found.isEmpty ? "No words found in the \(files.count > 1 ? "files" : "file")" : "Imported \(added) \(added == 1 ? "word" : "words")"
            var notes: [String] = []
            if found.isEmpty {
                notes.append(page ? "Save your Merriam-Webster word list from the browser as a web page (.html or .webarchive), then import that file."
                             : wordless > 0 ? "The first column is not the words. Name the column of words “Word”."
                                  : "A list is a text file with one word per line, or a CSV with the words in its first column.")
            } else if added + keptOnce.count < found.count {
                notes.append("\(found.count - added - keptOnce.count) already in Saved Words.")
            }
            // (A word saved already, said here in a language not read — "Klingon" —: kept as it was saved, and said. F04)
            if !keptOnce.isEmpty {
                let some = keptOnce.prefix(3).map { "“\($0.word)” (\($0.said))" }.joined(separator: ", ") + (keptOnce.count > 3 ? "…" : "")
                notes.append("\(keptOnce.count) kept as already saved, their language not known: \(some).")
            }
            // (Saved, in a language the list says in a way not read — "English, French" —: each its own word, in no language,
            // and said: which page it opens on is not what the list meant. G01)
            if !unknown.isEmpty {
                let some = unknown.prefix(3).map { "“\($0.word)” (\($0.said))" }.joined(separator: ", ") + (unknown.count > 3 ? "…" : "")
                notes.append("\(unknown.count) saved in a language not known: \(some).")
            }
            // (What the file held and was not taken is said: the count alone looked like the whole file.)
            if skipped > 0 { notes.append("\(skipped) \(skipped == 1 ? "line" : "lines") skipped: no letters, or too long.") }
            // (Lines that made a word an earlier line had: three lines and "Imported 2 words" said nothing of the third. B05)
            if repeated > 0 { notes.append("\(repeated) \(repeated == 1 ? "line repeated a word" : "lines repeated words") above.") }
            // (A list's column of when each word was added, in a way not read: those words are dated now, and that is said. C03)
            if undated > 0 { notes.append("\(undated) \(undated == 1 ? "date" : "dates") could not be read: \(undated == 1 ? "that word is" : "those words are") dated today.") }
            // (A quote never closed: its line read as written, the note's lines after it left out — and said. E01)
            if unclosed > 0 {
                notes.append("\(unclosed) \(unclosed == 1 ? "quote was" : "quotes were") never closed: read up to the line's end"
                    + (unclosedNotes > 0 ? ", and \(unclosedNotes) \(unclosedNotes == 1 ? "line" : "lines") of \(unclosed == 1 ? "its" : "their") note left out." : "."))
            }
            if !found.isEmpty, let none = Self.note(ofFilesWithNoWords: files) { notes.append(none) }
            // (Columns named as no list names its columns: not read, and said — F07.)
            if !unread.isEmpty {
                let some = unread.prefix(4).map { "“\($0)”" }.joined(separator: ", ") + (unread.count > 4 ? "…" : "")
                notes.append("\(unread.count == 1 ? "Column" : "Columns") not read: \(some).")
            }
            alert.informativeText = notes.joined(separator: " ")
            alert.beginSheetModal(for: panel)
        }
        return (found.count, added, skipped)
    }

    /// A file of an import, as it is read.
    struct ImportedFile {
        let name: String
        var parsed = WordList.Parsed()
        /// A web page, not a list.
        var page = false
    }

    static func imported(_ url: URL, columns: Bool?) -> ImportedFile {
        var file = ImportedFile(name: url.lastPathComponent)
        guard let data = try? Data(contentsOf: url) else { return file }
        let ext = url.pathExtension.lowercased()
        func items(_ html: String) -> [WordList.Parsed.Item] { WordList.words(fromHTML: html).map { WordList.Parsed.Item(word: $0) } }
        if ext == "webarchive" {
            // (Safari's "Web Archive": the page's HTML is inside, as its main resource.)
            let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
            if let main = plist?["WebMainResource"] as? [String: Any], let html = main["WebResourceData"] as? Data {
                file.parsed.items = items(String(decoding: html, as: UTF8.self))
            }
            file.page = true
            return file
        }
        let text = WordList.text(of: data)
        file.page = WordList.isWebPage(text, extension: ext)
        if file.page {
            file.parsed.items = items(text)
        } else {
            // (A TSV parted by its tabs, a CSV by its one mark: a column's commas are its own. A text file of one
            // expression a line keeps its commas; one of columns is parted by the mark on all its lines; one that
            // could be either, as asked.)
            file.parsed = WordList.parse(file: text, extension: ext, columns: columns)
        }
        return file
    }

    /// What is said of the files that gave no word when others gave some: which they are, whatever they are — a list with
    /// no column of words, a page with none, an empty text, a file that could not be read —, and how a list's column of
    /// words is named. (What the others gave looked like all there was: "Imported 2 words". Said of lists alone at
    /// first, and only how many: the review of 5114d87.)
    static func note(ofFilesWithNoWords files: [ImportedFile]) -> String? {
        func named(_ files: [ImportedFile]) -> String {
            files.prefix(8).map { "“\($0.name)”" }.joined(separator: ", ") + (files.count > 8 ? " and \(files.count - 8) more" : "")
        }
        let none = files.filter(\.parsed.items.isEmpty), lists = none.filter(\.parsed.wordless)
        guard !none.isEmpty else { return nil }
        return "No words found in \(named(none))."
            + (lists.isEmpty ? "" : lists.count == none.count ? " Name the column of words “Word”." : " Name the column of words “Word” in \(named(lists)).")
    }

    func openExportWordsDialog() {
        let save = NSSavePanel()
        save.allowedContentTypes = [.commaSeparatedText]
        save.nameFieldStringValue = "Saved Words.csv"
        NSApp.activate(ignoringOtherApps: true)
        save.begin { [weak self] response in
            guard response == .OK, let url = save.url else { return }
            MainActor.assumeIsolated { if self?.exportWords(to: url) == false { NSSound.beep() } }
        }
    }

    @discardableResult
    func exportWords(to url: URL) -> Bool {
        // (A language as the list it came from said it — "en-US" — written back as it was: E05.)
        // (Only as it says the language the word is saved in: one put right since is written as it is now. F04)
        let items = words.starred.sorted { $0.time > $1.time }.map { (word: $0.word, time: $0.time, language: $0.written) }
        return (try? Data(WordList.csv(items).utf8).write(to: url, options: .atomic)) != nil
    }
}
