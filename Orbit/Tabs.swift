import AppKit

private let tabType = NSPasteboard.PasteboardType("com.numtag.orbit.tab")

private final class CompactTab: NSButton {
    weak var browser: Browser?
    var tabID: UUID?
    private var pressedAt: NSPoint?
    private var lastTab: TabSummary?
    private var lastNarrow = false

    init(_ owner: Browser) {
        super.init(frame: .zero)
        browser = owner
        bezelStyle = .accessoryBarAction
        showsBorderOnlyWhileMouseInside = true
        font = .systemFont(ofSize: 12, weight: .medium)
        lineBreakMode = .byTruncatingTail
        target = self
        action = #selector(choose)
    }

    required init?(coder: NSCoder) { fatalError() }

    func configure(_ tab: TabSummary, width: CGFloat) {
        tabID = tab.id
        let narrow = tab.pinned || width < 64
        guard tab != lastTab || lastNarrow != narrow else { return }
        lastTab = tab
        lastNarrow = narrow
        imagePosition = narrow ? .imageOnly : .imageLeading
        title = narrow ? "" : "  " + tab.title
        image = Design.icon(narrow ? tab.compactSymbol : tab.symbol, tab.title, size: narrow ? 15 : 12)
        contentTintColor = tab.isPrivate ? .systemPurple : .secondaryLabelColor
        toolTip = tab.title + (tab.url.isEmpty ? "" : "\n" + tab.url)
        setAccessibilityLabel((tab.pinned ? "Pinned, " : "") + tab.title)
    }

    @objc private func choose() {
        if let tabID { browser?.chooseTab(tabID) }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        tabID.flatMap { browser?.tabMenu($0) }
    }

    override func otherMouseDown(with event: NSEvent) {
        if event.buttonNumber == 2, let tabID { browser?.closeTab(tabID) }
        else { super.otherMouseDown(with: event) }
    }

    override func mouseDown(with event: NSEvent) {
        guard !event.modifierFlags.contains(.control) else { super.mouseDown(with: event); return }
        pressedAt = event.locationInWindow
        highlight(true)
    }

    override func mouseUp(with event: NSEvent) {
        highlight(false)
        guard let point = pressedAt, let tabID else { return }
        pressedAt = nil
        let end = event.locationInWindow
        if abs(point.x - end.x) > 8, let strip = superview as? TabStrip {
            strip.drop(tabID, at: strip.convert(end, from: nil))
        } else if bounds.contains(convert(end, from: nil)) {
            choose()
        }
    }

    override func mouseDragged(with event: NSEvent) {
        highlight(bounds.contains(convert(event.locationInWindow, from: nil)))
    }
}

// Keep the selected tab centered. Render only the buttons that fit beside it.
final class TabStrip: NSView {
    unowned let owner: Browser
    let location: LocationBar
    private let overflow: NSButton
    private var buttons: [CompactTab] = []
    private var tabs: [TabSummary] = []
    private var active: UUID?
    var preferredWidth: CGFloat = 760 {
        didSet { if oldValue != preferredWidth { invalidateIntrinsicContentSize() } }
    }

    init(owner: Browser, location: LocationBar) {
        self.owner = owner
        self.location = location
        overflow = Design.rowButton(.tabs, owner: owner)
        super.init(frame: NSRect(x: 0, y: 0, width: 760, height: 36))
        addSubview(overflow)
        addSubview(location)
        setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        setContentHuggingPriority(.defaultLow, for: .horizontal)
        widthAnchor.constraint(greaterThanOrEqualToConstant: 260).isActive = true
        heightAnchor.constraint(equalToConstant: 36).isActive = true
    }

    required init?(coder: NSCoder) { fatalError() }
    override var intrinsicContentSize: NSSize { NSSize(width: preferredWidth, height: 36) }

    func show(_ tabs: [TabSummary], active: UUID?) {
        guard self.active != active || self.tabs != tabs else { return }
        self.tabs = tabs
        self.active = active
        needsLayout = true
    }

    func drop(_ source: UUID, at point: NSPoint) {
        if let target = buttons.first(where: { !$0.isHidden && $0.frame.contains(point) })?.tabID {
            owner.moveTab(source, to: target)
        } else if location.frame.contains(point), let active {
            owner.moveTab(source, to: active)
        }
    }

    override func layout() {
        super.layout()
        guard location.superview === self else { return }
        let width = bounds.width
        let addressWidth = min(width, min(480, max(214, floor(width * 0.48))))
        // Balance against the window center even when the user adds items to just one side.
        let middle = window.map { convert(NSPoint(x: $0.frame.width / 2, y: 0), from: nil).x } ?? width / 2
        let reserve = min(42, (width - addressWidth) / 2)
        let origin = min(width - addressWidth - reserve, max(reserve, floor(middle - addressWidth / 2)))
        location.frame = NSRect(x: origin, y: (bounds.height - 34) / 2, width: addressWidth, height: 34)
        var used = 0
        defer { for button in buttons.dropFirst(used) where !button.isHidden { button.isHidden = true } }
        guard let selected = tabs.firstIndex(where: { $0.id == active }) else { return }
        let leftRoom = max(0, location.frame.minX - 6)
        let rightRoom = max(0, width - location.frame.maxX - 6)
        let leftCapacity = Int(leftRoom / 36)
        var left = Array(tabs[..<selected].prefix(leftCapacity).prefix(while: \.pinned))
        var next = selected + 1
        if tabs[selected].pinned {
            while next < tabs.count, tabs[next].pinned {
                if left.count < leftCapacity { left.append(tabs[next]) }
                next += 1
            }
        } else {
            left += tabs[..<selected].dropFirst(left.count).suffix(leftCapacity - left.count)
        }
        var right = Array(tabs.dropFirst(next).prefix(Int(rightRoom / 36)))
        let needsOverflow = left.count + right.count < tabs.count - 1
        overflow.isHidden = !needsOverflow
        if needsOverflow {
            if rightRoom < 34 {
                // Preserve access to all tabs even when customization leaves very little space.
                location.frame = NSRect(x: 0, y: 1, width: max(0, width - 38), height: 34)
                left.removeAll()
                right.removeAll()
            } else if right.count * 36 + 36 > Int(rightRoom) && !right.isEmpty {
                right.removeLast()
            }
            overflow.frame = NSRect(x: width - 32, y: 3, width: 32, height: 30)
        }
        func drawGroup(_ group: [TabSummary], from start: CGFloat, available: CGFloat) {
            guard !group.isEmpty else { return }
            let pinned = group.filter(\.pinned).count
            let regular = group.count - pinned
            let unit = min(144, floor((available - CGFloat(pinned * 36)) / CGFloat(max(regular, 1))))
            var x = start
            for tab in group {
                if used == buttons.count {
                    let button = CompactTab(owner)
                    addSubview(button)
                    buttons.append(button)
                }
                let button = buttons[used]
                let slot: CGFloat = tab.pinned ? 36 : unit
                let frame = NSRect(x: x, y: 3, width: max(30, slot - 3), height: 30)
                if button.frame != frame { button.frame = frame }
                button.configure(tab, width: frame.width)
                if button.isHidden { button.isHidden = false }
                used += 1
                x += slot
            }
        }
        drawGroup(left, from: 0, available: leftRoom)
        drawGroup(right, from: location.frame.maxX + 6, available: rightRoom - (needsOverflow ? 36 : 0))
    }
}

private final class SidebarTable: NSTableView {
    weak var sidebar: Sidebar?

    override func menu(for event: NSEvent) -> NSMenu? {
        let index = row(at: convert(event.locationInWindow, from: nil))
        guard let id = sidebar?.id(at: index) else { return nil }
        return sidebar?.owner.tabMenu(id)
    }

    override func otherMouseDown(with event: NSEvent) {
        if event.buttonNumber == 2, let id = sidebar?.id(at: row(at: convert(event.locationInWindow, from: nil))) {
            sidebar?.owner.closeTab(id)
        } else { super.otherMouseDown(with: event) }
    }
}

private final class SidebarCell: NSTableCellView {
    let icon = NSImageView()
    let title = Design.label("")
    private let close = NSButton()
    private var hover: NSTrackingArea?
    private var id: UUID?
    private var lastTab: TabSummary?
    private weak var browser: Browser?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        close.title = ""
        close.image = Design.icon("xmark", "Close Tab", size: 10)
        close.imagePosition = .imageOnly
        close.bezelStyle = .accessoryBarAction
        close.showsBorderOnlyWhileMouseInside = true
        close.toolTip = "Close Tab"
        close.target = self
        close.action = #selector(closeTab)
        close.alphaValue = 0
        icon.place(in: self)
        title.place(in: self)
        close.place(in: self)
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 3),
            icon.widthAnchor.constraint(equalToConstant: 18),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            title.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 8),
            title.centerYAnchor.constraint(equalTo: centerYAnchor),
            title.trailingAnchor.constraint(equalTo: close.leadingAnchor, constant: -3),
            close.trailingAnchor.constraint(equalTo: trailingAnchor),
            close.centerYAnchor.constraint(equalTo: centerYAnchor),
            close.widthAnchor.constraint(equalToConstant: 22),
            close.heightAnchor.constraint(equalToConstant: 22)
        ])
    }

    required init?(coder: NSCoder) { fatalError() }
    func configure(_ tab: TabSummary, owner: Browser) {
        guard lastTab != tab else { return }
        lastTab = tab
        id = tab.id
        browser = owner
        icon.image = Design.icon(tab.symbol, tab.title)
        icon.contentTintColor = tab.isPrivate ? .systemPurple : .secondaryLabelColor
        title.stringValue = tab.title
        title.textColor = tab.sleeping ? .secondaryLabelColor : .labelColor
        toolTip = tab.url
        close.setAccessibilityLabel("Close " + tab.title)
    }

    @objc private func closeTab() { if let id { browser?.closeTab(id) } }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hover { removeTrackingArea(hover) }
        let area = NSTrackingArea(rect: .zero, options: [.activeInKeyWindow, .mouseEnteredAndExited, .inVisibleRect],
                                  owner: self)
        addTrackingArea(area)
        hover = area
        if let point = window?.mouseLocationOutsideOfEventStream {
            close.alphaValue = bounds.contains(convert(point, from: nil)) ? 1 : 0
        }
    }
    override func mouseEntered(with event: NSEvent) { close.alphaValue = 1 }
    override func mouseExited(with event: NSEvent) { close.alphaValue = 0 }
}

final class Sidebar: NSViewController, NSTableViewDelegate, NSTableViewDataSource {
    unowned let owner: Browser
    let slot = NSView()
    private let table = SidebarTable()
    private var controls: [Action: NSButton] = [:]
    func control(for action: Action) -> NSButton? { controls[action] }
    private var rows: [TabSummary?] = []
    private var syncing = false
    var selectedID: UUID? { id(at: table.selectedRow) }

    init(owner: Browser) {
        self.owner = owner
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 250, height: 700))
        slot.place(in: view)
        let footer = Design.stack([Action.sidebar, .new, .library, .downloads, .site, .settings].map {
            let button = Design.rowButton($0, owner: owner)
            controls[$0] = button
            return button
        }, spacing: 3)
        footer.place(in: view)

        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.place(in: view)
        let column = NSTableColumn(identifier: .init("tab"))
        column.resizingMask = .autoresizingMask
        column.minWidth = 80
        table.addTableColumn(column)
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.headerView = nil
        table.style = .sourceList
        table.rowHeight = 33
        table.backgroundColor = .clear
        table.allowsMultipleSelection = false
        table.sidebar = self
        table.delegate = self
        table.dataSource = self
        table.registerForDraggedTypes([tabType])
        table.setDraggingSourceOperationMask(.move, forLocal: true)
        table.setAccessibilityLabel("Tabs")
        scroll.documentView = table
        NSLayoutConstraint.activate([
            slot.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            slot.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            slot.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 9),
            slot.heightAnchor.constraint(equalToConstant: 34),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 4),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -4),
            scroll.topAnchor.constraint(equalTo: slot.bottomAnchor, constant: 10),
            scroll.bottomAnchor.constraint(equalTo: footer.topAnchor, constant: -10),
            footer.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            footer.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -12)
        ])
    }

    func show(_ tabs: [TabSummary], active: UUID?) {
        syncing = true
        defer { syncing = false }
        let old = rows.map { $0?.id }
        let wasPinned = rows.dropFirst().first.flatMap { $0?.pinned }
        rows.removeAll(keepingCapacity: true)
        for tab in tabs {
            if rows.isEmpty || rows.last.flatMap({ $0 })?.pinned != tab.pinned { rows.append(nil) }
            rows.append(tab)
        }
        if old != rows.map({ $0?.id }) || wasPinned != tabs.first?.pinned {
            table.reloadData()
        } else {
            let range = table.rows(in: table.visibleRect)
            for row in range.location..<NSMaxRange(range) where rows.indices.contains(row) {
                if let tab = rows[row], let cell = table.view(atColumn: 0, row: row, makeIfNecessary: false) as? SidebarCell {
                    cell.configure(tab, owner: owner)
                }
            }
        }
        if let active, let index = rows.firstIndex(where: { $0?.id == active }), table.selectedRow != index {
            table.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
            table.scrollRowToVisible(index)
        }
    }

    func id(at index: Int) -> UUID? { rows.indices.contains(index) ? rows[index]?.id : nil }
    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }
    func tableView(_ tableView: NSTableView, isGroupRow row: Int) -> Bool { id(at: row) == nil }
    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { id(at: row) != nil }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard rows.indices.contains(row) else { return nil }
        guard let tab = rows[row] else {
            let pinned = rows.indices.contains(row + 1) && rows[row + 1]?.pinned == true
            return Design.label(pinned ? "Pinned" : "Tabs", 11, .semibold, color: .secondaryLabelColor)
        }
        let id = NSUserInterfaceItemIdentifier("tabCell")
        let cell = table.makeView(withIdentifier: id, owner: self) as? SidebarCell ?? SidebarCell(frame: .zero)
        cell.identifier = id
        cell.configure(tab, owner: owner)
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        if !syncing, let selectedID { owner.chooseTab(selectedID) }
    }

    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
        guard let id = id(at: row) else { return nil }
        let payload = NSPasteboardItem()
        payload.setString(id.uuidString, forType: tabType)
        return payload
    }

    func tableView(_ tableView: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int,
                   proposedDropOperation operation: NSTableView.DropOperation) -> NSDragOperation {
        guard info.draggingSource as? NSTableView === table else { return [] }
        table.setDropRow(max(1, row), dropOperation: .above)
        return .move
    }

    func tableView(_ tableView: NSTableView, acceptDrop info: NSDraggingInfo, row: Int,
                   dropOperation: NSTableView.DropOperation) -> Bool {
        guard info.draggingSource as? NSTableView === table,
              let raw = info.draggingPasteboard.string(forType: tabType), let source = UUID(uuidString: raw) else { return false }
        owner.moveTab(source, before: rows.dropFirst(max(0, row)).compactMap { $0?.id }.first)
        return true
    }
}
