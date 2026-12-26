import AppKit

typealias ToolbarID = NSToolbarItem.Identifier

// Let pointer events pass through to the website, including links under the preview.
private final class LinkPreview: NSVisualEffectView {
    let label = Design.label("", 12)

    init(in parent: NSView, above pages: NSView) {
        super.init(frame: .zero)
        material = .toolTip
        blendingMode = .withinWindow
        wantsLayer = true
        layer?.cornerRadius = 10
        layer?.masksToBounds = true
        label.lineBreakMode = .byTruncatingMiddle
        label.place(in: self)
        place(in: parent)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            heightAnchor.constraint(equalToConstant: 26),
            leadingAnchor.constraint(equalTo: pages.leadingAnchor, constant: 8),
            bottomAnchor.constraint(equalTo: pages.bottomAnchor, constant: -8),
            widthAnchor.constraint(lessThanOrEqualTo: pages.widthAnchor, multiplier: 0.8)
        ])
    }

    required init?(coder: NSCoder) { fatalError() }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

@MainActor
final class Chrome: NSObject {
    unowned let owner: Browser
    private var window: BrowserWindow { owner.window }
    let split = NSSplitViewController()
    let sidebar: Sidebar
    let stage = NSView(frame: NSRect(x: 0, y: 0, width: 1050, height: 710))
    let pages = NSView()
    let location: LocationBar
    let strip: TabStrip
    let search = CommandField(large: true)
    private(set) var spotlight = false
    private(set) var fullMode = false
    private(set) var sideMode = false
    private var normalTop: NSLayoutConstraint!
    private var fullTop: NSLayoutConstraint!
    private let message = NSStackView()
    private let headline = Design.label("", 34, .semibold)
    private let detail = Design.label("", 14, color: .secondaryLabelColor)
    private let favorites = NSStackView()
    private let primary = NSButton()
    private let searchBox = NSView()
    private let searchBody = NSView()
    private let inlineResults = NSView()
    private var searchHeight: NSLayoutConstraint!
    private var messageCenter: NSLayoutConstraint!
    private let findBar = NSView()
    private var preview: LinkPreview?
    let find = NSSearchField()
    let findCount = Design.label("", 12, color: .secondaryLabelColor)
    private var findHeight: NSLayoutConstraint!
    private var ready = false
    private var savingLayout = false
    private var knownFavorites: [Site] = []
    private var lastSidebarWidth: CGFloat = 0
    private var prefersSidebar = false
    private var sidebarObservation: NSKeyValueObservation?
    private let toolbar = NSToolbar(identifier: "Orbit.Compact")
    private let sideToolbar = NSToolbar(identifier: "Orbit.Sidebar")
    private static let divider = ToolbarID("Orbit.SidebarDivider")
    private static let workspace = ToolbarID("Orbit.Tabs")
    private static let optional: [Action] = [
        .sidebar, .back, .forward, .reload, .new, .library, .downloads, .share, .bookmark,
        .privateTab, .sleep, .tabs, .reopen, .pin, .mute, .find, .history, .full, .commands
    ]
    private lazy var sidebarItem = NSSplitViewItem(sidebarWithViewController: sidebar)
    lazy var commands = CommandController(owner: owner, fields: [location.field, search])
    var editingField: CommandField? { [location.field, search].first { $0.currentEditor() != nil } }
    var isFinding: Bool { !findBar.isHidden }

    init(owner: Browser) {
        self.owner = owner
        sidebar = Sidebar(owner: owner)
        location = LocationBar(owner: owner)
        strip = TabStrip(owner: owner, location: location)
        super.init()
    }

    func install() {
        _ = commands
        let content = NSViewController()
        content.view = stage
        let mainItem = NSSplitViewItem(viewController: content)
        mainItem.minimumThickness = 420
        sidebarItem.minimumThickness = 218
        sidebarItem.maximumThickness = 360
        sidebarItem.canCollapse = true
        sidebarItem.canCollapseFromWindowResize = false
        sidebarItem.allowsFullHeightLayout = true
        sidebarItem.isCollapsed = true
        split.splitView.isVertical = true
        split.splitView.dividerStyle = .thin
        split.addSplitViewItem(sidebarItem)
        split.addSplitViewItem(mainItem)
        window.contentViewController = split
        window.contentMinSize = NSSize(width: 720, height: 460)
        window.titleVisibility = .hidden
        window.titlebarSeparatorStyle = .none
        sideToolbar.delegate = self
        sideToolbar.displayMode = .iconOnly
        sideToolbar.autosavesConfiguration = false
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = true
        toolbar.autosavesConfiguration = false
        toolbar.centeredItemIdentifiers = [Self.workspace]
        window.toolbar = toolbar
        window.toolbarStyle = .unified
        restoreToolbar()
        buildStage()
        prefersSidebar = owner.preferences.sidebar
        sidebarObservation = sidebarItem.observe(\.isCollapsed) { [weak self] _, _ in
            DispatchQueue.main.async { [weak self] in
                guard let self, self.ready, !self.fullMode, self.sideMode == self.sidebarItem.isCollapsed else { return }
                self.switchLayout(sidebar: !self.sidebarItem.isCollapsed)
            }
        }
        applyLayout()
        ready = true
    }

    private func buildStage() {
        let background = NSVisualEffectView()
        background.material = .underWindowBackground
        background.blendingMode = .behindWindow
        background.fill(stage)
        findBar.place(in: stage)
        findBar.isHidden = true
        findHeight = findBar.heightAnchor.constraint(equalToConstant: 0)
        normalTop = findBar.topAnchor.constraint(equalTo: stage.safeAreaLayoutGuide.topAnchor)
        fullTop = findBar.topAnchor.constraint(equalTo: stage.topAnchor)
        pages.place(in: stage)
        NSLayoutConstraint.activate([
            findHeight, findBar.leadingAnchor.constraint(equalTo: stage.leadingAnchor),
            findBar.trailingAnchor.constraint(equalTo: stage.trailingAnchor),
            pages.leadingAnchor.constraint(equalTo: stage.leadingAnchor),
            pages.trailingAnchor.constraint(equalTo: stage.trailingAnchor),
            pages.topAnchor.constraint(equalTo: findBar.bottomAnchor),
            pages.bottomAnchor.constraint(equalTo: stage.bottomAnchor)
        ])
        let previous = Design.button(OrbitIcons.back, "Find Previous", owner, #selector(Browser.findPrevious))
        let next = Design.button(OrbitIcons.forward, "Find Next", owner, #selector(Browser.findNext))
        let done = NSButton(title: "Done", target: self, action: #selector(hideFind))
        find.placeholderString = "Find on page"
        find.target = owner
        find.action = #selector(Browser.findNext)
        find.widthAnchor.constraint(equalToConstant: 204).isActive = true
        find.delegate = owner
        let findControls = Design.stack([findCount, find, previous, next, done], spacing: 6)
        findControls.place(in: findBar)
        NSLayoutConstraint.activate([
            findControls.centerYAnchor.constraint(equalTo: findBar.centerYAnchor),
            findControls.trailingAnchor.constraint(equalTo: findBar.trailingAnchor, constant: -12)
        ])

        let icon = NSImageView()
        icon.image = Design.icon(OrbitIcons.search, "Search", size: 17)
        icon.contentTintColor = .secondaryLabelColor
        let help = NSButton(title: "/", target: self, action: #selector(listCommands))
        help.bezelStyle = .accessoryBarAction
        help.toolTip = "Browse Commands"
        help.setAccessibilityLabel("Browse Commands")
        let entry = Design.stack([icon, search, help], spacing: 12)
        entry.place(in: searchBody)
        let glass = Design.glass(searchBody, radius: Design.Metrics.searchHeight / 2)
        glass.fill(searchBox)
        message.orientation = .vertical
        message.alignment = .centerX
        message.spacing = 14
        message.place(in: stage)
        favorites.orientation = .horizontal
        favorites.spacing = 12
        favorites.alignment = .centerY
        primary.target = owner
        primary.action = #selector(Browser.primaryAction)
        primary.bezelStyle = .push
        primary.title = "Wake Tab"
        [headline, detail, searchBox, primary, favorites].forEach { message.addArrangedSubview($0) }
        message.setCustomSpacing(22, after: headline)
        let width = searchBox.widthAnchor.constraint(equalToConstant: 494)
        width.priority = .defaultHigh
        searchHeight = searchBox.heightAnchor.constraint(equalToConstant: Design.Metrics.searchHeight)
        messageCenter = message.centerYAnchor.constraint(equalTo: pages.centerYAnchor, constant: -42)
        inlineResults.place(in: searchBody)
        NSLayoutConstraint.activate([
            message.centerXAnchor.constraint(equalTo: pages.centerXAnchor),
            messageCenter, searchHeight,
            inlineResults.topAnchor.constraint(equalTo: searchBody.topAnchor, constant: Design.Metrics.searchHeight),
            inlineResults.leadingAnchor.constraint(equalTo: searchBody.leadingAnchor, constant: 9),
            inlineResults.trailingAnchor.constraint(equalTo: searchBody.trailingAnchor, constant: -9),
            inlineResults.bottomAnchor.constraint(equalTo: searchBody.bottomAnchor),
            message.widthAnchor.constraint(lessThanOrEqualTo: pages.widthAnchor, constant: -32),
            detail.widthAnchor.constraint(lessThanOrEqualTo: pages.widthAnchor, constant: -60),
            width,
            entry.leadingAnchor.constraint(equalTo: searchBody.leadingAnchor, constant: 18),
            entry.trailingAnchor.constraint(equalTo: searchBody.trailingAnchor, constant: -12),
            entry.centerYAnchor.constraint(equalTo: searchBody.topAnchor, constant: Design.Metrics.searchHeight / 2),
            help.widthAnchor.constraint(equalToConstant: 28),
            help.heightAnchor.constraint(equalToConstant: 28)
        ])
        // Overlay the Command Bar over a live page only when explicitly requested.
        message.isHidden = true
    }

    func showPage(_ tab: TabSummary, page: OrbitPage?, error: String?, progress: Double) {
        location.show(tab, fullURL: owner.preferences.showFullURL, canReload: page != nil, progress: progress)
        let blank = page == nil && error == nil && tab.url.isEmpty
        let idle = page == nil || error != nil
        message.isHidden = !spotlight && (!idle || (blank && !owner.preferences.showStart))
        if !message.isHidden {
            headline.isHidden = spotlight
            headline.stringValue = error != nil ? "Can’t Open Page" :
                blank ? (tab.isPrivate ? "Private" : "Orbit") : "Tab Asleep"
            detail.isHidden = spotlight || blank
            detail.stringValue = error ?? (blank ? "" : tab.title)
            primary.isHidden = spotlight || blank
            primary.title = error == nil ? "Wake Tab" : "Try Again"
            searchBox.isHidden = !blank && !spotlight
            search.placeholderString = tab.isPrivate ? "Private search or address" : "Search or enter address"
            favorites.isHidden = !blank || spotlight || tab.isPrivate || searchHeight.constant > Design.Metrics.searchHeight
            if !favorites.isHidden { updateFavorites() }
        }
        window.toolbar?.validateVisibleItems()
    }

    private func updateFavorites() {
        let defaults = [Site(url: "https://www.apple.com/", title: "Apple"),
                        Site(url: "https://github.com/", title: "GitHub"),
                        Site(url: "https://www.wikipedia.org/", title: "Wikipedia"),
                        Site(url: "https://maps.apple.com/", title: "Maps")]
        let items = owner.library.bookmarks.isEmpty ? defaults : Array(owner.library.bookmarks.prefix(4))
        guard items != knownFavorites else { return }
        knownFavorites = items
        for item in favorites.arrangedSubviews { item.removeFromSuperview() }
        for (index, site) in items.enumerated() {
            let button = NSButton(title: site.label, target: self, action: #selector(openFavorite(_:)))
            button.bezelStyle = .accessoryBarAction
            button.showsBorderOnlyWhileMouseInside = true
            button.contentTintColor = .secondaryLabelColor
            button.font = .systemFont(ofSize: 12, weight: .medium)
            button.lineBreakMode = .byTruncatingTail
            button.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            button.widthAnchor.constraint(lessThanOrEqualToConstant: 110).isActive = true
            button.toolTip = site.url
            button.tag = index
            favorites.addArrangedSubview(button)
        }
    }

    @objc private func openFavorite(_ sender: NSButton) {
        if knownFavorites.indices.contains(sender.tag) { owner.accept(.web(knownFavorites[sender.tag].url)) }
    }

    @objc private func listCommands() { showSpotlight(seed: "/") }

    func showInlineResults(_ scroll: NSScrollView?, count: Int) {
        let available = max(2, Int(pages.bounds.height / 90))
        let extra = scroll == nil ? 0 : CGFloat(min(count, Suggestions.limit, available)) * Design.Metrics.resultHeight + 10
        if let scroll, scroll.superview !== inlineResults { scroll.fill(inlineResults) }
        searchHeight.constant = Design.Metrics.searchHeight + extra
        messageCenter.constant = -42 + extra / 2
        inlineResults.isHidden = scroll == nil
        if scroll != nil { favorites.isHidden = true }
        else { owner.updateContent() }
        stage.layoutSubtreeIfNeeded()
    }

    func showSpotlight(seed: String? = nil) {
        spotlight = true
        previewLink("")
        owner.updateContent()
        stage.layoutSubtreeIfNeeded()
        commands.focus(search, seed: seed ?? "")
    }

    func focusLocation() {
        if fullMode || location.window == nil || location.isHiddenOrHasHiddenAncestor {
            showSpotlight(seed: owner.current?.url ?? "")
            search.selectText(nil)
        } else {
            commands.focus(location.field)
        }
    }

    func focusNewTab() {
        if owner.preferences.showStart { commands.focus(search, seed: "") }
        else if !fullMode { focusLocation() }
    }

    func endSpotlight() {
        spotlight = false
        search.stringValue = ""
    }

    func escape() -> Bool {
        if editingField != nil || spotlight { commands.cancel(); return true }
        if isFinding { hideFind(); return true }
        if fullMode { setFull(false); return true }
        return false
    }

    func previewLink(_ text: String) {
        guard !spotlight, owner.preferences.pages.previewLinks, !text.isEmpty,
              text.count < 8192, let url = Address.webURL(text) else {
            preview?.isHidden = true
            return
        }
        if preview == nil { preview = LinkPreview(in: stage, above: pages) }
        preview?.label.stringValue = url.absoluteString
        preview?.isHidden = false
    }

    func showFind() {
        findBar.isHidden = false
        findHeight.constant = 42
        window.makeFirstResponder(find)
        find.selectText(nil)
    }

    @objc func hideFind() {
        guard isFinding else { return }
        findBar.isHidden = true
        findHeight.constant = 0
        owner.page?.endFind()
        findCount.stringValue = ""
        find.stringValue = ""
        window.makeFirstResponder(nil)
        owner.page?.focus()
    }

    func showTabs(_ tabs: [TabSummary], active: UUID?) {
        if sideMode { sidebar.show(tabs, active: active) }
        else { strip.show(tabs, active: active) }
    }

    func toggleSidebar() { switchLayout(sidebar: !sideMode) }

    func switchLayout(sidebar: Bool) {
        rememberWidth()
        owner.library.change { $0.sidebar = sidebar }
        prefersSidebar = sidebar
        fullMode = false
        applyLayout()
    }

    func setFull(_ value: Bool) {
        rememberWidth()
        fullMode = value
        applyLayout()
    }

    func applyLayoutFromSettings() {
        prefersSidebar = owner.preferences.sidebar
        applyLayout()
    }

    private func applyLayout() {
        commands.dismiss()
        endSpotlight()
        window.makeFirstResponder(nil)
        previewLink("")
        sideMode = !fullMode && prefersSidebar
        NSAnimationContext.beginGrouping()
        NSAnimationContext.current.duration = 0
        NSAnimationContext.current.allowsImplicitAnimation = false
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer {
            CATransaction.commit()
            NSAnimationContext.endGrouping()
        }
        let compact = !fullMode && !sideMode
        window.titlebarAppearsTransparent = !compact
        sidebarItem.isCollapsed = !sideMode
        let target = fullMode ? nil : (sideMode ? sideToolbar : toolbar)
        if window.toolbar !== target { window.toolbar = target }
        window.toolbarStyle = .unified
        (compact ? fullTop : normalTop)?.isActive = false
        (compact ? normalTop : fullTop)?.isActive = true
        if sideMode {
            if location.superview !== sidebar.slot {
                location.removeFromSuperview()
                location.fill(sidebar.slot)
            }
            let width = max(218, min(360, owner.preferences.sidebarWidth))
            split.splitView.setPosition(width, ofDividerAt: 0)
            lastSidebarWidth = width
        } else if location.superview !== strip {
            location.removeFromSuperview()
            location.translatesAutoresizingMaskIntoConstraints = true
            strip.addSubview(location)
            strip.needsLayout = true
        }
        syncTrafficLights()
        resizeToolbar()
        window.contentView?.layoutSubtreeIfNeeded()
        owner.updateTabs()
        owner.updateContent()
        owner.page?.focus()
    }

    func syncTrafficLights() {
        guard !window.styleMask.contains(.fullScreen) else { return }
        for button: NSWindow.ButtonType in [.closeButton, .miniaturizeButton, .zoomButton] {
            window.standardWindowButton(button)?.isHidden = fullMode
        }
    }

    func rememberWidth() {
        guard sideMode, sidebar.view.frame.width >= 218 else { return }
        let width = sidebar.view.frame.width.rounded()
        if width != lastSidebarWidth {
            lastSidebarWidth = width
            owner.library.change { $0.sidebarWidth = width }
        }
    }

    func resizeToolbar() {
        let count = max(0, toolbar.items.count - 1)
        strip.preferredWidth = max(260, window.frame.width - 132 - CGFloat(count) * 42)
        strip.needsLayout = true
    }

    func anchor(_ action: Action) -> NSView {
        if sideMode { return sidebar.control(for: action) ?? sidebar.slot }
        if !fullMode, let control = toolbar.visibleItems?.first(where: { $0.itemIdentifier.rawValue == action.rawValue })?.view {
            return control
        }
        if !fullMode && location.window != nil && !location.isHiddenOrHasHiddenAncestor { return location }
        return stage
    }

    func customize() {
        if fullMode || sideMode { switchLayout(sidebar: false) }
        toolbar.runCustomizationPalette(nil)
    }
}

extension Chrome: NSToolbarDelegate {
    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [ToolbarID] {
        if toolbar === sideToolbar { return toolbarDefaultItemIdentifiers(toolbar) }
        return [Self.workspace, .space, .flexibleSpace] + Self.optional.map { ToolbarID($0.rawValue) }
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [ToolbarID] {
        if toolbar === sideToolbar {
            return [.flexibleSpace, ToolbarID("sidebar"), Self.divider, .flexibleSpace]
        }
        return [Self.workspace, ToolbarID("sidebar"), ToolbarID("new")]
    }

    func toolbarImmovableItemIdentifiers(_ toolbar: NSToolbar) -> Set<ToolbarID> { toolbar === sideToolbar ? [] : [Self.workspace] }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier identifier: ToolbarID,
                 willBeInsertedIntoToolbar inserted: Bool) -> NSToolbarItem? {
        if identifier == Self.divider {
            return NSTrackingSeparatorToolbarItem(identifier: identifier, splitView: split.splitView, dividerIndex: 0)
        }
        let item = NSToolbarItem(itemIdentifier: identifier)
        if identifier == Self.workspace {
            item.label = "Tabs and Command Bar"
            item.paletteLabel = item.label
            item.isBordered = false
            item.visibilityPriority = .user
            if inserted { item.view = strip }
            else { item.image = Design.icon(OrbitIcons.workspace, item.label) }
            return item
        }
        guard let action = Action(rawValue: identifier.rawValue) else { return nil }
        let isSidebar = toolbar === sideToolbar

        let symbol = action == .sidebar && isSidebar
            ? OrbitIcons.toCompact
            : action.symbol

        let title = action == .sidebar
            ? (isSidebar ? "Switch to Compact" : "Switch to Sidebar")
            : action.title

        item.label = title
        item.paletteLabel = title
        item.image = Design.icon(symbol, title, size: 16)
        item.toolTip = title
        item.target = owner
        item.action = #selector(Browser.toolbarAction(_:))
        return item
    }

    func restoreToolbar() {
        guard let ids = owner.preferences.toolbar, ids.contains(Self.workspace.rawValue) else { return }
        let allowed = Set(toolbarAllowedItemIdentifiers(toolbar))
        let desired = ids.map { ToolbarID($0) }.filter(allowed.contains)
        guard desired != toolbar.items.map(\.itemIdentifier) else { return }
        for i in toolbar.items.indices.reversed() where toolbar.items[i].itemIdentifier != Self.workspace {
            toolbar.removeItem(at: i)
        }
        for (index, id) in desired.enumerated() where id != Self.workspace {
            toolbar.insertItem(withItemIdentifier: id, at: min(index, toolbar.items.count))
        }
    }

    func toolbarWillAddItem(_ notification: Notification) { saveToolbar() }
    func toolbarDidRemoveItem(_ notification: Notification) { saveToolbar() }

    private func saveToolbar() {
        guard ready, !savingLayout, !sideMode, !fullMode else { return }
        savingLayout = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.savingLayout = false
            self.resizeToolbar()
            let ids = self.toolbar.items.map { $0.itemIdentifier.rawValue }
            if ids.contains(Self.workspace.rawValue) {
                self.owner.library.change { $0.toolbar = ids }
            }
        }
    }
}
