import AppKit
import MotCore

/// The dictionaries, in the settings: their order (dragged), the label each has on its tab (typed), whether
/// each is used in the window and in the popup (ticked), one more (＋) and one less (－).
@MainActor
final class DictionaryListView: NSView, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
    private let library: Library
    private let table = NSTableView()
    private let scroll = NSScrollView()
    private let buttons = NSSegmentedControl()
    /// A dictionary being imported, beside ＋ and －.
    private let importBar = NSProgressIndicator()
    private var records: [DictionaryRecord] = []
    private static let rowType = NSPasteboard.PasteboardType("local.dico.dictionary-row")
    static let rowHeight: CGFloat = 30
    /// ＋ was pressed: the file dialog.
    var onAdd: (() -> Void)?
    /// The list has more or fewer rows: the window may want another height.
    var onResize: (() -> Void)?

    init(library: Library) {
        self.library = library
        super.init(frame: .zero)
        build()
        reload()
        NotificationCenter.default.addObserver(forName: .motLibraryChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload() }
        }
    }
    required init?(coder: NSCoder) { fatalError() }

    /// A column's name, half a point higher than the system writes it: the header's middle is that of all its height,
    /// the line under it included, and the name is read against the band over the line. And over what is in its column:
    /// the dictionaries' names begin 2 pt further in than the header of any column but the first does, the boxes ticked
    /// are in the middle of theirs. (Its `drawInterior` only: with the whole cell drawn by this class the system gives
    /// the header another ground, grey, and a second line.)
    private final class HeaderCell: NSTableHeaderCell {
        var indent: CGFloat = 0
        override func drawInterior(withFrame cellFrame: NSRect, in controlView: NSView) {
            super.drawInterior(withFrame: cellFrame.offsetBy(dx: indent, dy: controlView.isFlipped ? -0.5 : 0.5), in: controlView)
        }
    }

    private func column(_ id: String, _ title: String, width: CGFloat, range: ClosedRange<CGFloat>? = nil,
                        resizing: NSTableColumn.ResizingOptions = [], indent: CGFloat = 0, centred: Bool = false) {
        let c = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(id))
        let header = HeaderCell(textCell: title)
        header.indent = indent
        if centred { header.alignment = .center }
        c.headerCell = header
        c.width = width
        c.minWidth = range?.lowerBound ?? width
        c.maxWidth = range?.upperBound ?? width
        c.resizingMask = resizing
        table.addTableColumn(c)
    }

    private func build() {
        // The labels' edge is dragged; the dictionaries' names take whatever room is left (one too long scrolls).
        column("label", "Label", width: 120, range: 64...240, resizing: .userResizingMask)
        column("title", "Dictionary", width: 140, range: 90...2000, resizing: .autoresizingMask, indent: 2)
        column("panel", "Window", width: 50, centred: true)
        column("popup", "Popup", width: 44, centred: true)
        table.style = .inset
        table.rowHeight = Self.rowHeight
        table.usesAlternatingRowBackgroundColors = false
        table.backgroundColor = .clear
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.allowsMultipleSelection = false
        table.dataSource = self
        table.delegate = self
        table.registerForDraggedTypes([Self.rowType])
        table.setDraggingSourceOperationMask(.move, forLocal: true)
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.wantsLayer = true
        scroll.layer?.cornerRadius = 8
        scroll.layer?.maskedCorners = scroll.isFlipped ? [.layerMinXMinYCorner, .layerMaxXMinYCorner] : [.layerMinXMaxYCorner, .layerMaxXMaxYCorner]
        scroll.layer?.masksToBounds = true
        addSubview(scroll)

        buttons.segmentCount = 2
        buttons.trackingMode = .momentary
        buttons.segmentStyle = .smallSquare
        buttons.setImage(NSImage(systemSymbolName: "plus", accessibilityDescription: "Import Dictionary"), forSegment: 0)
        buttons.setImage(NSImage(systemSymbolName: "minus", accessibilityDescription: "Remove Dictionary"), forSegment: 1)
        buttons.setWidth(28, forSegment: 0)
        buttons.setWidth(28, forSegment: 1)
        buttons.target = self
        buttons.action = #selector(buttonPressed)
        buttons.translatesAutoresizingMaskIntoConstraints = false
        addSubview(buttons)

        importBar.style = .bar
        importBar.isIndeterminate = false
        importBar.controlSize = .small
        importBar.minValue = 0
        importBar.maxValue = 100
        importBar.isHidden = true
        importBar.translatesAutoresizingMaskIntoConstraints = false
        addSubview(importBar)

        heightConstraint = scroll.heightAnchor.constraint(equalToConstant: 120)
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            scroll.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -2),
            // (Under the card's upper line, no lower: the columns' names are in the middle of the band over their own
            // line — 2 pt low, with 4 pt left over them. The header is white to its corners, the card round: `build`
            // rounds the list's own upper corners inside the card's.)
            scroll.topAnchor.constraint(equalTo: topAnchor),
            heightConstraint,
            // (Its edge under the labels' first letters.)
            buttons.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 20),
            // (As far from the last row over it as from the card's line under it: the list has 5 pt of its own under
            // the row.)
            buttons.topAnchor.constraint(equalTo: scroll.bottomAnchor, constant: 5),
            buttons.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -10),
            importBar.leadingAnchor.constraint(equalTo: buttons.trailingAnchor, constant: 14),
            importBar.centerYAnchor.constraint(equalTo: buttons.centerYAnchor),
            importBar.widthAnchor.constraint(equalToConstant: 160),
        ])
    }
    private var heightConstraint: NSLayoutConstraint!

    /// The rows it shows at once, at most (fewer where the screen has no room for the window they make); more scroll.
    private(set) var most = DictionaryListView.mostRows
    static let mostRows = 9
    private var rowPitch: CGFloat { Self.rowHeight + table.intercellSpacing.height }

    /// - Parameter room: how much taller the window may become; negative: how much too tall it is.
    func fit(room: CGFloat) {
        let rows = min(max(records.count, 2), most) + Int((room / rowPitch).rounded(.down))
        most = min(max(rows, 3), Self.mostRows)
        fit()
    }

    /// As tall as its rows, up to `most` of them.
    private func fit() {
        let header = table.headerView?.frame.height ?? 0
        // (The inset style leaves a little room above the first row and as much below the last: all of it shown, the
        // list does not scroll, nor flash its scroller, for a few points.)
        let pad = records.isEmpty ? 0 : max(0, table.rect(ofRow: 0).minY)
        let wanted = header + 2 * pad + CGFloat(min(max(records.count, 2), most)) * rowPitch
        guard abs(heightConstraint.constant - wanted) >= 1 else { return }
        heightConstraint.constant = wanted
        onResize?()
    }

    func reload() {
        // (A label being typed: the list is drawn again when it is done. Drawn again under it — an import of several
        // dictionaries ending one by one —, its field went: what was typed so far, "Laro", was the label, and the rest
        // went nowhere. Its dictionary gone — removed by the list's − or from outside —: what was typed is given up,
        // and the list drawn again at once.)
        let typing = typingRow
        if typing >= 0 {
            if library.records.contains(where: { $0.id == records[typing].id }) { reloadWhenTyped = true; return }
            reloadWhenTyped = false
            labelField(typing)?.abortEditing()
        }
        let selected = table.selectedRow >= 0 && table.selectedRow < records.count ? records[table.selectedRow].id : nil
        let before = Set(records.map(\.id))
        records = library.records
        table.reloadData()
        // A dictionary come in (imported) is the one selected, and in sight: under the rows in sight, the list looked the
        // same as before.
        let added = loaded ? records.indices.last { !before.contains(records[$0].id) && records[$0].kind == .mdict } : nil
        if let i = added ?? (selected.flatMap { s in records.firstIndex { $0.id == s } }) {
            table.selectRowIndexes(IndexSet(integer: i), byExtendingSelection: false)
        }
        loaded = true
        buttons.setEnabled(table.selectedRow >= 0, forSegment: 1)
        fit()
        if let added { table.scrollRowToVisible(added) }
    }
    private var loaded = false
    private var reloadWhenTyped = false
    /// The row whose label is being typed (-1: none).
    private var typingRow: Int { (0..<records.count).first { labelField($0)?.currentEditor() != nil } ?? -1 }
    private func labelField(_ row: Int) -> NSTextField? {
        let c = table.column(withIdentifier: .init("label"))
        guard c >= 0, row >= 0, row < records.count else { return nil }
        return table.view(atColumn: c, row: row, makeIfNecessary: false)?.subviews.first as? NSTextField
    }

    /// Tests: each dictionary's name line — how much of it is cut off, whether it fades, whether it scrolls.
    var debugNames: [[String: Any]] {
        (0..<records.count).map { row in (marquee(row: row)?.debugState ?? [:]).merging(["title": records[row].title]) { a, _ in a } }
    }
    /// Tests: the pointer resting on a name, or leaving it.
    func debugHover(row: Int, _ on: Bool) { marquee(row: row)?.debugHover(on) }
    private func marquee(row: Int) -> MarqueeLabel? {
        let c = table.column(withIdentifier: .init("title"))
        guard c >= 0, row < records.count, let v = table.view(atColumn: c, row: row, makeIfNecessary: false) else { return nil }
        return v.subviews.first as? MarqueeLabel
    }
    var debugColumns: [String: Double] {
        Dictionary(uniqueKeysWithValues: table.tableColumns.map { ($0.identifier.rawValue, Double($0.width)) })
    }
    /// Tests: the labels' column dragged to a width.
    func debugLabelWidth(_ width: CGFloat) {
        guard let c = table.tableColumn(withIdentifier: .init("label")) else { return }
        c.width = width
        table.sizeToFit()                    // the names take what the labels gave up, as when the edge is dragged
    }

    /// Tests: a label being typed, as a double-click on it begins (row -1: done, as Return or a click elsewhere ends it).
    func debugEdit(row: Int) {
        if row < 0 { window?.makeFirstResponder(nil); return }
        let c = table.column(withIdentifier: .init("label"))
        guard c >= 0, row < records.count,
              let f = table.view(atColumn: c, row: row, makeIfNecessary: false)?.subviews.first as? NSTextField else { return }
        window?.makeFirstResponder(f)
    }
    /// Tests: the row whose label is being typed (-1: none).
    var debugEditingRow: Int { typingRow }
    /// Tests: the rows the list shows.
    var debugRows: Int { records.count }
    /// Tests: a row selected, as a click on it does.
    func debugSelect(row: Int) { table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false) }
    /// Tests: how tall the rows are against the room shown for them, under the header (taller: the list scrolls).
    /// A dictionary being imported: how far (0–100); nil, when none is, hides the bar.
    func showImport(_ percent: Double?) {
        importBar.isHidden = percent == nil
        if let percent { importBar.doubleValue = percent }
    }

    /// Tests: the import bar — [shown (1/0), how far].
    var debugImport: [Double] { [importBar.isHidden ? 0 : 1, importBar.doubleValue] }

    var debugScroll: [Double] {
        let c = scroll.contentView
        return [Double(table.frame.height), Double(c.bounds.height - c.contentInsets.top - c.contentInsets.bottom)]
    }

    /// Tests: what the list shows.
    var debugState: [[String: Any]] {
        records.map { ["id": $0.id, "label": $0.label, "title": $0.title, "panel": $0.inPanel, "popup": $0.inPopup, "kind": $0.kind.rawValue] }
    }

    // MARK: Rows

    func numberOfRows(in tableView: NSTableView) -> Int { records.count }

    private static let languageNames = ["en": "English", "fr": "French", "zh": "Chinese", "zh-Hans": "Chinese", "zh-Hant": "Chinese", "de": "German",
                                        "es": "Spanish", "it": "Italian", "ja": "Japanese", "la": "Latin"]

    private func detail(_ r: DictionaryRecord) -> String {
        var parts: [String] = []
        if r.kind == .system { parts.append("Built into macOS") }
        let languages = r.languages.compactMap { Self.languageNames[$0] }
        if !languages.isEmpty { parts.append(Array(NSOrderedSet(array: languages)).compactMap { $0 as? String }.joined(separator: ", ")) }
        if r.entries > 0 { parts.append("\(r.entries.formatted(.number.locale(Locale(identifier: "en_US")))) entries") }
        return parts.joined(separator: " · ")
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let id = tableColumn?.identifier.rawValue, row < records.count else { return nil }
        let r = records[row]
        switch id {
        case "label":
            let f = CentredTextField(string: r.label)
            f.isBordered = false
            f.drawsBackground = false
            f.font = .systemFont(ofSize: 13, weight: .medium)
            f.centring = .capitals
            f.lineBreakMode = .byTruncatingTail
            f.cell?.usesSingleLineMode = true
            f.delegate = self
            f.identifier = NSUserInterfaceItemIdentifier(r.id)   // its dictionary, not its row: rows move under a label being typed
            f.toolTip = "Double-click to rename"
            return centred(f, filling: true)
        case "title":
            let m = MarqueeLabel(name(r))
            // What the dictionary is, and where its file is, under the pointer.
            m.toolTip = (missing(r) ? ["File not found. Import it again."] : [detail(r)] + (r.kind == .mdict ? [r.mdxPath] : []))
                .filter { !$0.isEmpty }.joined(separator: "\n")
            return centred(m, filling: true)
        default:
            let b = NSButton(checkboxWithTitle: "", target: self, action: #selector(ticked(_:)))
            b.state = (id == "panel" ? r.inPanel : r.inPopup) ? .on : .off
            b.identifier = NSUserInterfaceItemIdentifier(r.id)
            b.tag = id == "panel" ? 0 : 1
            return centred(b, horizontally: true)
        }
    }

    /// The whole name, on one line (which scrolls when it is too long). What the dictionary is goes in its tooltip:
    /// after the name it was always cut off, and took the room of names that fit. A file gone is said first, in red.
    private func name(_ r: DictionaryRecord) -> NSAttributedString {
        let a = NSMutableAttributedString()
        if missing(r) {
            a.append(NSAttributedString(string: "File not found · ", attributes: [.font: NSFont.systemFont(ofSize: 11, weight: .medium),
                                                                                  .foregroundColor: NSColor.systemRed]))
        }
        a.append(NSAttributedString(string: r.displayTitle, attributes: [.font: NSFont.systemFont(ofSize: 12.5), .foregroundColor: NSColor.labelColor]))
        return a
    }

    private func missing(_ r: DictionaryRecord) -> Bool { r.kind == .mdict && !FileManager.default.fileExists(atPath: r.mdxPath) }

    // (A row picked for − is lit softly, as in the window's list: its text keeps its colours, readable.)
    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? { SidebarRowView() }

    /// `filling`: as tall as the row — a label (a field, a `MarqueeLabel`) that puts its capitals in the middle of
    /// itself, and so of the row, of its lit band and of the boxes ticked beside it: the two columns' text on one baseline.
    private func centred(_ v: NSView, horizontally: Bool = false, filling: Bool = false) -> NSView {
        let cell = NSView()
        v.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(v)
        var c = filling ? [v.topAnchor.constraint(equalTo: cell.topAnchor), v.bottomAnchor.constraint(equalTo: cell.bottomAnchor)]
            : [v.centerYAnchor.constraint(equalTo: cell.centerYAnchor)]
        if horizontally { c.append(v.centerXAnchor.constraint(equalTo: cell.centerXAnchor)) }
        else { c += [v.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2), v.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -2)] }
        NSLayoutConstraint.activate(c)
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        buttons.setEnabled(table.selectedRow >= 0, forSegment: 1)
    }

    // MARK: Changes

    @objc private func ticked(_ sender: NSButton) {
        guard let id = sender.identifier?.rawValue else { return }
        setUsed(id, popup: sender.tag == 1, on: sender.state == .on)
    }

    func setUsed(_ id: String, popup: Bool, on: Bool) {
        library.update(id) { if popup { $0.inPopup = on } else { $0.inPanel = on } }
        // (Switched on, a dictionary gets the index of its Chinese where it has none that is up to date: one off in both
        // places is passed over when they are made. Its Chinese words were not found until the app started again.)
        if on, library.records.first(where: { $0.id == id })?.kind == .mdict { library.makeChineseIndexes() }
    }

    /// A label typed: for the dictionary its field was made for. (By row, a label still being typed when rows
    /// moved went to the dictionary moved into its row: WordReference became "Larousse".)
    func controlTextDidEndEditing(_ obj: Notification) {
        guard let f = obj.object as? NSTextField, let id = f.identifier?.rawValue else { return }
        rename(id, to: f.stringValue)
        // (What came meanwhile, once the field is no longer being typed in.)
        if reloadWhenTyped { reloadWhenTyped = false; DispatchQueue.main.async { [weak self] in self?.reload() } }
    }

    /// A label typed for a dictionary; an empty one gives it back the one made from its title.
    func rename(_ id: String, to label: String) {
        let typed = label.trimmingCharacters(in: .whitespaces)
        guard let r = records.first(where: { $0.id == id }), typed != r.label else { return }
        library.update(id) { $0.shortTitle = typed.isEmpty ? nil : typed }
    }

    func move(_ id: String, to index: Int) { library.move(id, to: index) }

    func remove(_ id: String) { library.remove(id) }

    @objc private func buttonPressed() {
        if buttons.selectedSegment == 0 { onAdd?(); return }
        let row = table.selectedRow
        guard row >= 0, row < records.count else { return }
        let r = records[row]
        let alert = NSAlert()
        alert.messageText = "Remove “\(r.label)”?"
        alert.informativeText = r.kind == .system ? "It is built into macOS, so it will only stop being listed here." : "Only Dico's index of it is removed. The dictionary file itself stays, and you can import it again later."
        alert.addButton(withTitle: "Remove")
        alert.addButton(withTitle: "Cancel")
        guard let window else { return }
        alert.beginSheetModal(for: window) { [weak self] response in
            guard response == .alertFirstButtonReturn else { return }
            MainActor.assumeIsolated { self?.remove(r.id) }
        }
    }

    // MARK: Dragging rows

    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
        guard row < records.count else { return nil }
        let item = NSPasteboardItem()
        // (The dictionary's id, not its row: the list may change under the drag — an import ending —, and the row with it.)
        item.setString(records[row].id, forType: Self.rowType)
        return item
    }

    func tableView(_ tableView: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int,
                   proposedDropOperation dropOperation: NSTableView.DropOperation) -> NSDragOperation {
        guard info.draggingSource as? NSTableView === table, dropOperation == .above else { return [] }
        return .move
    }

    func tableView(_ tableView: NSTableView, acceptDrop info: NSDraggingInfo, row: Int, dropOperation: NSTableView.DropOperation) -> Bool {
        guard let id = info.draggingPasteboard.pasteboardItems?.first?.string(forType: Self.rowType),
              let from = records.firstIndex(where: { $0.id == id }) else { return false }
        // A label being typed is kept first, as a click elsewhere keeps it.
        tableView.window?.makeFirstResponder(tableView)
        move(records[from].id, to: from < row ? row - 1 : row)
        return true
    }
}
