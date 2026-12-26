import AppKit
import QuartzCore
import Symbols

private final class ReloadSymbolView: NSImageView {
    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }
}

final class CommandField: NSTextField {
    var expandedValue = ""
    var isAddress = false

    init(large: Bool) {
        super.init(frame: .zero)
        isBordered = false
        drawsBackground = false
        focusRingType = .none
        placeholderString = "Search or enter address"
        setAccessibilityLabel("Command Bar")
        usesSingleLineMode = true
        cell?.isScrollable = true
        font = .systemFont(ofSize: large ? 17 : 13)
        alignment = large ? .left : .center
        setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        setContentHuggingPriority(.defaultLow, for: .horizontal)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func becomeFirstResponder() -> Bool {
        if isAddress && currentEditor() == nil {
            stringValue = expandedValue
            alignment = .left
        }
        return super.becomeFirstResponder()
    }

    override func mouseDown(with event: NSEvent) {
        if isAddress && currentEditor() == nil {
            stringValue = expandedValue
            alignment = .left
            selectText(nil)
        } else { super.mouseDown(with: event) }
    }
}

private final class TabStatusButton: NSButton {
    weak var browser: Browser?

    override func menu(for event: NSEvent) -> NSMenu? {
        guard let browser, let tab = browser.current else { return nil }
        return browser.tabMenu(tab.id)
    }

    override func otherMouseDown(with event: NSEvent) {
        if event.buttonNumber == 2, let browser, let tab = browser.current { browser.close(tab) }
        else { super.otherMouseDown(with: event) }
    }
}

// Both the active tab and the sidebar host this same field and load indicator.
final class LocationBar: NSView {
    let field = CommandField(large: false)
    private let state = TabStatusButton()
    private let reload: NSButton
    private let reloadIcon = ReloadSymbolView(frame: .zero)
    private let progress = NSView()
    private var loading = false
    private var lastSymbol = ""
    private var fraction: Double = 0
    private var displayedTab: UUID?
    private var progressGeneration = 0

    init(owner: Browser) {
        reload = Design.button(OrbitIcons.reload, "Reload", owner, #selector(Browser.refresh))
        super.init(frame: .zero)
        state.browser = owner
        state.target = owner
        state.action = #selector(Browser.buttonAction(_:))
        state.imagePosition = .imageOnly
        Design.styleGlassButton(state)
        let body = NSView()
        let glass = Design.glass(body, radius: Design.Metrics.addressHeight / 2)
        glass.fill(self)
        state.place(in: body)
        field.place(in: body)
        reload.place(in: body)
        Design.styleGlassButton(reload)
        reloadIcon.image = reload.image
        reload.image = nil
        reloadIcon.contentTintColor = .labelColor
        reloadIcon.setAccessibilityElement(false)
        reloadIcon.fill(reload, inset: 4)
        field.isAddress = true
        NSLayoutConstraint.activate([
            state.leadingAnchor.constraint(equalTo: body.leadingAnchor, constant: 5),
            state.widthAnchor.constraint(equalToConstant: Design.Metrics.addressButton),
            state.heightAnchor.constraint(equalToConstant: Design.Metrics.addressButton),
            state.centerYAnchor.constraint(equalTo: body.centerYAnchor),
            field.leadingAnchor.constraint(equalTo: state.trailingAnchor, constant: 2),
            field.trailingAnchor.constraint(equalTo: reload.leadingAnchor, constant: -2),
            field.centerYAnchor.constraint(equalTo: body.centerYAnchor),
            reload.trailingAnchor.constraint(equalTo: body.trailingAnchor, constant: -4),
            reload.centerYAnchor.constraint(equalTo: body.centerYAnchor),
            reload.widthAnchor.constraint(equalToConstant: Design.Metrics.addressButton),
            reload.heightAnchor.constraint(equalToConstant: Design.Metrics.addressButton)
        ])
        // AppKit composites the glass above its host's backing layer. Keep
        // progress inside the content alongside the field and its controls.
        body.addSubview(progress)
        progress.wantsLayer = true
        progress.layer?.cornerRadius = 1
        progress.isHidden = true
        progress.setAccessibilityElement(true)
        progress.setAccessibilityRole(.progressIndicator)
        progress.setAccessibilityLabel("Loading page")
        progress.setAccessibilityMinValue(0)
        progress.setAccessibilityMaxValue(100)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        positionProgress(animated: false)
    }

    private func positionProgress(animated: Bool) {
        let rect = NSRect(x: 14, y: 2, width: max(0, bounds.width - 28) * fraction, height: 2)
        if animated && Design.allowsMotion {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = Design.Motion.progressDuration
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                progress.animator().frame = rect
            }
        } else if progress.frame != rect {
            progress.frame = rect
        }
    }

    func updateProgress(_ value: Double) {
        guard loading else { return }
        let next = min(1, max(0.03, value))
        guard next != fraction else { return }
        let animate = next > fraction
        fraction = next
        progress.setAccessibilityValue(Int((value * 100).rounded()))
        positionProgress(animated: animate)
    }

    func show(_ tab: TabSummary, fullURL: Bool, canReload: Bool, progress value: Double) {
        let symbol = tab.isPrivate ? OrbitIcons.privateMode : tab.pinned ? OrbitIcons.pinned :
        tab.url.isEmpty ? OrbitIcons.search : tab.url.hasPrefix("http:") ? OrbitIcons.insecure : OrbitIcons.website
        let action: Action = tab.url.isEmpty ? .location : .site
        if symbol != lastSymbol || state.identifier?.rawValue != action.rawValue {
            lastSymbol = symbol
            state.identifier = .init(action.rawValue)
            let label = tab.isPrivate ? "Private" : tab.pinned ? "Pinned" : tab.url.isEmpty ? "Search" : "Website"
            state.image = Design.icon(symbol, label, size: 12)
            state.toolTip = label + " · " + action.title
            state.setAccessibilityLabel(label + ", " + action.title)
            state.contentTintColor = tab.isPrivate ? .systemPurple : .labelColor
            field.placeholderString = tab.isPrivate ? "Private Tab" : "New Tab"
        }
        field.expandedValue = tab.url
        if field.currentEditor() == nil {
            field.alignment = .center
            let display = Address.display(tab.url, full: fullURL)
            if field.stringValue != display { field.stringValue = display }
        }
        field.toolTip = tab.url
        reload.isHidden = !canReload
        let changedTab = displayedTab != tab.id
        displayedTab = tab.id
        if loading != tab.loading || changedTab {
            let finish = loading && !tab.loading && !changedTab && canReload &&
                Design.allowsMotion
            progressGeneration += 1
            let generation = progressGeneration
            loading = tab.loading
            // A new load or a tab switch can interrupt the previous completion fade.
            progress.layer?.removeAllAnimations()
            reloadIcon.removeAllSymbolEffects(animated: false)

            let label = loading ? "Stop" : "Reload"
            let symbol = loading ? OrbitIcons.stop : OrbitIcons.reload
            reloadIcon.image = Design.icon(symbol, label)
            reload.toolTip = label
            reload.setAccessibilityLabel(label)

            if finish {
                reloadIcon.addSymbolEffect(
                    .rotate.clockwise.byLayer,
                    options: .nonRepeating.speed(Design.Motion.reloadSpeed)
                )
                fraction = 1
                progress.setAccessibilityValue(100)
                positionProgress(animated: true)
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = Design.Motion.completionFade
                    progress.animator().alphaValue = 0
                } completionHandler: { [weak self] in
                    Task { @MainActor [weak self] in
                        guard let self, self.progressGeneration == generation else { return }
                        self.progress.isHidden = true
                    }
                }
            } else {
                fraction = 0
                progress.alphaValue = 1
                progress.layer?.backgroundColor = NSColor.controlAccentColor.cgColor
                positionProgress(animated: false)
                progress.isHidden = !loading
            }
        }
        if loading { updateProgress(value) }
    }
}

private final class ResultCell: NSTableCellView {
    let symbol = NSImageView()
    let title = Design.label("", 13, .medium)
    let detail = Design.label("", 12, color: .secondaryLabelColor)

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        symbol.contentTintColor = .secondaryLabelColor
        symbol.widthAnchor.constraint(equalToConstant: 20).isActive = true
        detail.alignment = .right
        detail.lineBreakMode = .byTruncatingMiddle
        detail.setContentCompressionResistancePriority(.init(240), for: .horizontal)
        for view in [symbol, title, detail] as [NSView] {
            view.place(in: self)
            view.centerYAnchor.constraint(equalTo: centerYAnchor).isActive = true
        }
        NSLayoutConstraint.activate([
            symbol.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 9),
            title.leadingAnchor.constraint(equalTo: symbol.trailingAnchor, constant: 10),
            title.trailingAnchor.constraint(lessThanOrEqualTo: detail.leadingAnchor, constant: -12),
            detail.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            detail.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, multiplier: 0.52)
        ])
    }

    required init?(coder: NSCoder) { fatalError() }
}

@MainActor
final class CommandController: NSObject, NSTextFieldDelegate, NSTableViewDelegate, NSTableViewDataSource {
    private unowned let owner: Browser
    private let results = NSTableView()
    private let scroll = NSScrollView()
    private let popupBody = NSView()
    private var choices: [Suggestion] = []
    private weak var source: CommandField?
    private lazy var popup: NSPanel = makePopup()

    init(owner: Browser, fields: [CommandField]) {
        self.owner = owner
        super.init()
        for field in fields {
            field.delegate = self
            field.target = self
            field.action = #selector(submit(_:))
        }
        prepareTable()
    }

    private func makePopup() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false
        panel.isRestorable = false
        panel.collectionBehavior = [.fullScreenAuxiliary]
        panel.contentView = Design.glass(popupBody, radius: 20)
        return panel
    }

    private func prepareTable() {
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        let column = NSTableColumn(identifier: .init("result"))
        column.resizingMask = .autoresizingMask
        results.addTableColumn(column)
        results.headerView = nil
        results.backgroundColor = .clear
        results.style = .plain
        results.rowHeight = Design.Metrics.resultHeight
        results.intercellSpacing = .zero
        results.delegate = self
        results.dataSource = self
        results.target = self
        results.action = #selector(clickResult)
        results.refusesFirstResponder = true
        scroll.documentView = results
    }

    func focus(_ field: CommandField, seed: String? = nil) {
        dismiss()
        owner.window.makeFirstResponder(field)
        field.selectText(nil)
        if let seed {
            field.stringValue = seed
            field.currentEditor()?.selectedRange = NSRange(location: seed.utf16.count, length: 0)
            suggest(field)
        }
    }

    func controlTextDidChange(_ notification: Notification) {
        if let field = notification.object as? CommandField { suggest(field) }
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        // AppKit sends the field action as it finishes editing. Do not tear down
        // its selected completion before the action has consumed it.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.owner.chrome.editingField == nil else { return }
            self.dismiss()
            self.owner.chrome.endSpotlight()
            self.owner.updateContent()
        }
    }

    func outsideClick(_ event: NSEvent) {
        if source === owner.chrome.search, scroll.superview != nil,
           scroll.bounds.contains(scroll.convert(event.locationInWindow, from: nil)) { return }
        if let field = owner.chrome.editingField,
           !field.bounds.contains(field.convert(event.locationInWindow, from: nil)) {
            cancel()
        }
    }

    func dismiss() {
        guard source != nil else { return }
        let inline = source === owner.chrome.search
        source = nil
        scroll.removeFromSuperview()
        if inline {
            owner.chrome.showInlineResults(nil, count: 0)
        } else {
            popup.parent?.removeChildWindow(popup)
            popup.orderOut(nil)
        }
        choices.removeAll(keepingCapacity: true)
    }

    func cancel() {
        dismiss()
        owner.window.makeFirstResponder(nil)
        owner.chrome.endSpotlight()
        owner.updateContent()
        owner.page?.focus()
    }

    private func suggest(_ field: CommandField) {
        let items = owner.suggestions(field.stringValue)
        guard !items.isEmpty else { dismiss(); return }
        if source !== field { dismiss() }
        choices = items
        source = field
        if field === owner.chrome.search {
            owner.chrome.showInlineResults(scroll, count: choices.count)
            results.tableColumns.first?.width = max(100, scroll.contentSize.width)
        } else if scroll.superview == nil {
            scroll.fill(popupBody, inset: 7)
        }
        results.reloadData()
        results.deselectAll(nil)
        results.scrollRowToVisible(0)
        let input = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if input.hasPrefix("/") || input.hasPrefix("!") {
            results.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        }
        guard field !== owner.chrome.search else { return }
        let window = owner.window
        let bar = window.convertToScreen(field.convert(field.bounds, to: nil))
        let frame = window.screen?.visibleFrame ?? window.frame
        let width = min(frame.width - 16, max(380, bar.width + 68))
        let available = max(results.rowHeight, min(bar.minY - frame.minY - 30, bar.minY - window.frame.minY - 32))
        let height = min(available, 14 + results.rowHeight * CGFloat(min(Suggestions.limit, choices.count)))
        let x = min(max(frame.minX + 8, bar.midX - width / 2), frame.maxX - width - 8)
        let y = max(frame.minY + 4, bar.minY - height - (field.isAddress ? Design.Metrics.addressHeight / 2 : 24))
        popup.setFrame(NSRect(x: x, y: y, width: width, height: height), display: true)
        results.tableColumns.first?.width = width - 14
        if popup.parent == nil { window.addChildWindow(popup, ordered: .above) }
        popup.orderFront(nil)
    }

    func numberOfRows(in tableView: NSTableView) -> Int { choices.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard choices.indices.contains(row) else { return nil }
        let id = NSUserInterfaceItemIdentifier("suggestion")
        let cell = tableView.makeView(withIdentifier: id, owner: self) as? ResultCell ?? ResultCell(frame: .zero)
        cell.identifier = id
        let choice = choices[row]
        cell.title.stringValue = choice.title
        cell.detail.stringValue = choice.detail
        cell.symbol.image = Design.icon(choice.symbol, choice.title)
        return cell
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        guard let field = control as? CommandField, !textView.hasMarkedText() else { return false }
        switch command {
        case #selector(NSResponder.cancelOperation(_:)): cancel()
        case #selector(NSResponder.insertNewline(_:)): submit(field)
        case #selector(NSResponder.moveUp(_:)), #selector(NSResponder.moveDown(_:)),
             #selector(NSResponder.insertTab(_:)), #selector(NSResponder.insertBacktab(_:)):
            guard source === field, !choices.isEmpty else { return false }
            let up = command == #selector(NSResponder.moveUp(_:)) || command == #selector(NSResponder.insertBacktab(_:))
            let n = choices.count
            let next = results.selectedRow == -1 ? (up ? n - 1 : 0) : (results.selectedRow + (up ? n - 1 : 1)) % n
            results.selectRowIndexes(IndexSet(integer: next), byExtendingSelection: false)
            results.scrollRowToVisible(next)
        default: return false
        }
        return true
    }

    @objc private func clickResult() {
        if let source, choices.indices.contains(results.clickedRow) {
            accept(choices[results.clickedRow].target, in: source)
        }
    }

    @objc func submit(_ field: CommandField) {
        if source === field && choices.indices.contains(results.selectedRow) {
            accept(choices[results.selectedRow].target, in: field)
        } else if let destination = Destination.resolve(field.stringValue, provider: owner.preferences.provider) {
            accept(destination, in: field)
        } else {
            NSSound.beep()
        }
    }

    private func accept(_ target: Destination, in field: CommandField) {
        dismiss()
        if case .complete(let prefix) = target {
            field.stringValue = prefix
            field.currentEditor()?.selectedRange = NSRange(location: prefix.utf16.count, length: 0)
            return
        }
        owner.window.makeFirstResponder(nil)
        owner.chrome.endSpotlight()
        owner.accept(target)
    }
}
