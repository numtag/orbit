import AppKit

@MainActor
final class Tab {
    let id = UUID()
    var host: NSView?
    var page: OrbitPage?
    var savedURL = ""
    var savedTitle = ""
    var puttingToSleep = false
    var creationFailed = false
    let isPrivate: Bool
    var deferred = false
    var pinned = false
    var lastVisit = ""
    var progress = 0.0

    init(isPrivate: Bool = false) { self.isPrivate = isPrivate }

    var site: Site? {
        guard !isPrivate, Address.webURL(url) != nil else { return nil }
        return Site(url: url, title: String(title.prefix(160)))
    }
    var url: String { page?.address ?? savedURL }
    var title: String {
        let name = page?.title ?? savedTitle
        if !name.isEmpty { return name }
        return URL(string: url)?.host ?? (isPrivate ? "Private Tab" : "New Tab")
    }
    var sleeping: Bool { !deferred && page == nil && !url.isEmpty && !creationFailed }
    var summary: TabSummary {
        TabSummary(id: id, title: title, url: url, pinned: pinned, isPrivate: isPrivate,
                   sleeping: sleeping, loading: page?.loading == true, muted: page?.muted == true)
    }
}

@MainActor
final class Browser: NSObject, NSWindowDelegate, NSSearchFieldDelegate {
    unowned let app: OrbitApp
    let privateWindow: Bool
    let window = BrowserWindow(contentRect: NSRect(x: 0, y: 0, width: 1150, height: 740),
                               styleMask: [.titled, .resizable, .closable, .miniaturizable, .fullSizeContentView],
                               backing: .buffered, defer: false)
    lazy var chrome = Chrome(owner: self)
    private(set) var tabs: [Tab] = []
    private(set) var current: Tab?
    private weak var lastRegular: Tab?
    private var summaries: [TabSummary] = []
    private var displayedSelection: UUID?
    var page: OrbitPage? { current?.page }
    var library: Library { app.library }
    var preferences: Preferences { library.preferences }
    var smokePort: UInt16? { app.smokePort }
    var smokeStage = 0
    private var closing = false
    private var recentlyClosed: [Site] = []
    var downloads: [(id: UInt32, label: String, path: String?)] = []
    var canReopen: Bool { !recentlyClosed.isEmpty && !privateWindow }

    init(app: OrbitApp, privateWindow: Bool) {
        self.app = app
        self.privateWindow = privateWindow
        super.init()
    }

    func start(sites: [Site], selected: Int, previous: NSRect?) {
        #if ORBIT_SCREENSHOTS
        let capture = WindowCapture()
        #endif
        installMenus()
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.tabbingMode = .disallowed
        window.browser = self
        chrome.install()
        window.delegate = self
        window.center()
        if let previous {
            let frame = previous.offsetBy(dx: 24, dy: -24)
            window.setFrame(window.constrainFrameRect(frame, to: window.screen), display: false)
        }
        window.makeKeyAndOrderFront(nil)
        if !sites.isEmpty {
            for site in sites {
                let tab = Tab()
                tab.savedURL = Address.webURL(site.url)?.absoluteString ?? ""
                tab.savedTitle = site.title
                tab.pinned = site.pinned == true
                tab.deferred = !site.sleeping && !tab.savedURL.isEmpty
                tabs.append(tab)
            }
            select(tabs[tabs.indices.contains(selected) ? selected : 0])
        } else {
            newTab()
        }
        if let port = smokePort, app.windows.first === self {
            #if ORBIT_SCREENSHOTS
            if let capture {
                Task { await captureScenes(capture, port: port) }
                return
            }
            #endif
            DispatchQueue.main.async { self.startSmoke(port) }
        }
    }

    func sessionTabs(index: Int) -> [Site] {
        let regular = tabs.filter { !$0.isPrivate }
        let selected = regular.first(where: { $0 === lastRegular }) ?? regular.first
        return regular.map { tab in
            var site = tab.site ?? Site(url: "", title: "")
            site.sleeping = tab.sleeping
            site.pinned = tab.pinned
            site.windowIndex = index
            site.selected = tab === selected
            return site
        }
    }

    @objc func newTab() { createTab(privateMode: privateWindow) }
    @objc func privateTab() { createTab(privateMode: true) }

    @discardableResult
    func createTab(privateMode: Bool, address: String? = nil, background: Bool = false, pinned: Bool = false) -> Tab {
        let tab = Tab(isPrivate: privateWindow || privateMode)
        tab.pinned = pinned
        if let address, let url = Address.webURL(address) {
            tab.savedURL = url.absoluteString
            tab.deferred = true
        }
        let index = pinned ? pinnedCount : tabs.count
        tabs.insert(tab, at: index)
        // A new background link should never poll every live Chromium page.
        if summaries.count == tabs.count - 1 { summaries.insert(tab.summary, at: index) }
        if background && current != nil {
            // Defer the renderer until the user actually visits this tab.
            presentTabs()
        } else {
            select(tab)
            if tab.url.isEmpty { chrome.focusNewTab() }
        }
        return tab
    }

    private var pinnedCount: Int { tabs.prefix(while: { $0.pinned }).count }

    func chooseTab(_ id: UUID) {
        guard let tab = tabs.first(where: { $0.id == id }) else { return }
        select(tab)
    }

    func select(_ tab: Tab) {
        guard !closing else { return }
        chrome.commands.dismiss()
        chrome.endSpotlight()
        chrome.hideFind()
        chrome.previewLink("")
        window.makeFirstResponder(nil)
        if current !== tab {
            current?.host?.isHidden = true
            current = tab
        }
        if !tab.isPrivate { lastRegular = tab }
        if tab.deferred {
            tab.deferred = false
            navigate(tab.savedURL)
        } else {
            update(tab)
            tab.page?.focus()
        }
    }

    func togglePin(_ tab: Tab) {
        guard let index = tabs.firstIndex(where: { $0 === tab }) else { return }
        tabs.remove(at: index)
        tab.pinned.toggle()
        tabs.insert(tab, at: pinnedCount)
        updateTabs()
    }

    func moveTab(_ source: UUID, to target: UUID) {
        guard let index = tabs.firstIndex(where: { $0.id == source }),
              let end = tabs.firstIndex(where: { $0.id == target }), index != end else { return }
        let tab = tabs.remove(at: index)
        tabs.insert(tab, at: tab.pinned ? min(end, pinnedCount) : max(end, pinnedCount))
        updateTabs()
    }

    func moveTab(_ source: UUID, before target: UUID?) {
        guard let index = tabs.firstIndex(where: { $0.id == source }), source != target else { return }
        let tab = tabs.remove(at: index)
        let end = tabs.firstIndex(where: { $0.id == target }) ?? tabs.count
        tabs.insert(tab, at: tab.pinned ? min(end, pinnedCount) : max(end, pinnedCount))
        updateTabs()
    }

    func navigate(_ address: String) {
        guard let tab = current, !tab.puttingToSleep, !closing, Address.webURL(address) != nil else { return }
        window.makeFirstResponder(nil)
        if let page = tab.page {
            page.navigate(address)
            page.focus()
            return
        }

        let engine = OrbitPage()
        engine.ephemeral = tab.isPrivate
        engine.blockPopups = preferences.blockPopups
        let options = preferences.pages
        engine.textSize = options.fontSize
        engine.minimumTextSize = options.minimumSize
        engine.blockRemoteFonts = !options.remoteFonts
        engine.blockLocalStorage = !options.localStorage
        engine.blockWebGL = !options.webGL
        engine.tabToLinks = options.tabToLinks
        engine.transfer = { [weak self, weak tab] id, name, path, progress, complete in
            guard let self, let tab, !tab.isPrivate else { return }
            let file = path.isEmpty ? name : (path as NSString).lastPathComponent
            let state = complete ? "Saved" : progress == -2 ? "Stopped" :
                progress < 0 ? "Downloading" : "\(progress)%"
            self.downloads.removeAll { $0.id == id }
            self.downloads.insert((id, "\(state) · \(file)", complete ? path : nil), at: 0)
            if self.downloads.count > 30 { self.downloads.removeLast() }
        }
        window.contentView?.layoutSubtreeIfNeeded()
        let host = NSView(frame: chrome.pages.bounds)
        host.autoresizingMask = [.width, .height]
        chrome.pages.addSubview(host)
        tab.savedURL = address
        tab.creationFailed = !engine.attach(host, address: address)
        if tab.creationFailed {
            host.removeFromSuperview()
        } else {
            tab.host = host
            tab.page = engine
            var initialZoom = preferences.zoom
            engine.changed = { [weak self, weak tab] in
                guard let self, let tab else { return }
                if let page = tab.page, !page.loading, page.failure == nil {
                    if initialZoom != 100 && !page.title.isEmpty {
                        page.zoomPercent = initialZoom
                        initialZoom = 100
                    }
                    if let site = tab.site, tab.lastVisit != site.url {
                        tab.lastVisit = site.url
                        self.library.visit(site)
                    }
                }
                self.update(tab)
            }
            engine.linkPreview = { [weak self, weak tab] value in
                guard let self, let tab, tab === self.current else { return }
                self.chrome.previewLink(value)
            }
            engine.progress = { [weak self, weak tab] value in
                guard let self, let tab else { return }
                tab.progress = value
                if tab === self.current { self.chrome.location.updateProgress(value) }
            }
            engine.matches = { [weak self, weak tab] active, count in
                guard let self, let tab, tab === self.current, self.chrome.isFinding,
                      !self.chrome.find.stringValue.isEmpty else { return }
                if count == 0 { self.chrome.findCount.stringValue = "No matches" }
                else if active > 0 { self.chrome.findCount.stringValue = "\(active) of \(count)" }
                else { self.chrome.findCount.stringValue = count == 1 ? "1 match" : "\(count) matches" }
            }
            engine.openTab = { [weak self, weak tab] target, background in
                guard let self, !self.closing, let tab, let url = Address.webURL(target) else { return }
                self.createTab(privateMode: tab.isPrivate, address: url.absoluteString,
                               background: background && self.preferences.backgroundLinks)
            }
            engine.siteSettings = { [weak self, weak tab] in
                guard let self, let tab, tab === self.current else { return }
                self.showSiteSettings()
            }
            engine.closeCancelled = { [weak self] in
                guard let self else { return }
                self.closing = false
                self.app.cancelled()
                self.updateContent()
                self.updateTabs()
                self.page?.focus()
            }
            engine.closed = { [weak self, weak tab] in
                guard let self, let tab else { return }
                tab.page = nil
                tab.host?.removeFromSuperview()
                tab.host = nil
                if tab.puttingToSleep && !self.closing {
                    tab.puttingToSleep = false
                    self.update(tab)
                } else {
                    self.remove(tab)
                }
            }
            engine.focus()
        }
        update(tab)
    }

    func suggestions(_ query: String) -> [Suggestion] {
        let choices = Suggestions.matches(query, tabs: summaries, selected: current?.id,
                                          privateMode: current?.isPrivate == true, bookmarks: library.bookmarks,
                                          history: library.history, preferences: preferences)
        return choices.compactMap { choice in
            guard case .action(let action) = choice.target else { return choice }
            guard canPerform(action) else { return nil }
            let hint = preferences.binding(action).map { "   " + $0.label } ?? ""
            return Suggestion(title: actionTitle(action), detail: choice.detail + hint,
                              symbol: choice.symbol, target: choice.target)
        }
    }

    func accept(_ destination: Destination) {
        switch destination {
        case .action(let action): perform(action)
        case .tab(let id): chooseTab(id)
        case .complete(let prefix): chrome.showSpotlight(seed: prefix)
        case .web(let address):
            if NSApp.currentEvent?.modifierFlags.contains(.command) == true {
                createTab(privateMode: current?.isPrivate == true, address: address)
            } else { navigate(address) }
        }
    }

    func sharePage() {
        guard let tab = current, let url = Address.webURL(tab.url) else { return }
        let anchor = chrome.anchor(.share)
        NSSharingServicePicker(items: [url]).show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .minY)
    }

    @objc func primaryAction() {
        if let tab = current, let url = Address.webURL(tab.url) { navigate(url.absoluteString) }
    }
    @objc func refresh() {
        if page?.loading == true { page?.stop() }
        else if page?.failure != nil { primaryAction() }
        else { page?.reload() }
    }

    func shift(_ delta: Int) {
        guard let index = tabs.firstIndex(where: { $0 === current }) else { return }
        select(tabs[(index + tabs.count + delta) % tabs.count])
    }

    func sleepTab(_ tab: Tab) {
        if tab.sleeping { select(tab); primaryAction(); return }
        guard let engine = tab.page, !tab.puttingToSleep, Address.webURL(tab.url) != nil else { return }
        let alert = NSAlert()
        alert.messageText = "Put this tab to sleep?"
        alert.informativeText = "Orbit will keep its address and release the page. Unsaved work and back history will be lost."
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Put to Sleep")
        alert.beginSheetModal(for: window) { [weak self, weak tab] response in
            guard response == .alertSecondButtonReturn, let tab, let self, tab.page === engine else { return }
            self.suspend(tab)
        }
    }

    func suspend(_ tab: Tab) {
        tab.savedURL = tab.url
        tab.savedTitle = tab.title
        tab.puttingToSleep = true
        tab.page?.discard()
    }

    func closeTab(_ id: UUID) {
        if let tab = tabs.first(where: { $0.id == id }) { close(tab) }
    }

    func close(_ tab: Tab) {
        if tab.puttingToSleep { tab.puttingToSleep = false; return }
        if let engine = tab.page {
            tab.savedURL = tab.url
            tab.savedTitle = tab.title
            engine.close()
        } else { remove(tab) }
    }

    func forgetClosedTabs() { recentlyClosed.removeAll() }

    func reopenTab() {
        guard !privateWindow, let site = recentlyClosed.popLast() else { return }
        createTab(privateMode: false, address: site.url, pinned: site.pinned == true)
    }

    private func remove(_ tab: Tab) {
        guard let index = tabs.firstIndex(where: { $0 === tab }) else { return }
        if !closing, var site = tab.site {
            site.pinned = tab.pinned
            recentlyClosed.append(site)
            if recentlyClosed.count > 20 { recentlyClosed.removeFirst() }
        }
        tabs.remove(at: index)
        if summaries.indices.contains(index), summaries[index].id == tab.id {
            summaries.remove(at: index)
        }
        if tabs.isEmpty {
            if !closing && app.windows.count == 1 { library.save([], selected: 0) }
            current = nil
            chrome.commands.dismiss()
            chrome.rememberWidth()
            app.finished(self)
        } else if closing {
            closeNext()
        } else if current === tab {
            select(tabs[min(index, tabs.count - 1)])
        } else {
            presentTabs()
        }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        app.closeWindow(self)
        return false
    }

    func closeAll() {
        guard !closing else { return }
        closing = true
        chrome.commands.dismiss()
        closeNext()
    }

    private func closeNext() {
        // Close one renderer at a time so a before-unload sheet can cancel the operation.
        guard let tab = tabs.last(where: { $0.page != nil }) else {
            tabs.removeAll()
            current = nil
            chrome.rememberWidth()
            app.finished(self)
            return
        }
        if current !== tab { current?.host?.isHidden = true; current = tab; updateContent() }
        close(tab)
    }

    func windowDidBecomeMain(_ notification: Notification) {
        app.lastMain = self
        installMenus()
    }
    func windowDidResignKey(_ notification: Notification) {
        chrome.commands.dismiss()
        chrome.previewLink("")
    }
    func windowDidResize(_ notification: Notification) {
        chrome.resizeToolbar()
        chrome.commands.dismiss()
        chrome.syncTrafficLights()
    }
    func windowDidExitFullScreen(_ notification: Notification) { chrome.syncTrafficLights() }
    func windowDidEndLiveResize(_ notification: Notification) { chrome.rememberWidth() }

    func controlTextDidChange(_ notification: Notification) {
        guard notification.object as? NSSearchField === chrome.find else { return }
        let value = chrome.find.stringValue
        if value.isEmpty { page?.endFind(); chrome.findCount.stringValue = "" }
        else { page?.find(value, forward: true, again: false) }
    }
    @objc func findNext() { page?.find(chrome.find.stringValue, forward: true, again: true) }
    @objc func findPrevious() { page?.find(chrome.find.stringValue, forward: false, again: true) }

    func update(_ tab: Tab) {
        guard !closing else { return }
        let item = tab.summary
        if tab === current { updateContent(using: item) }
        if summaries.count == tabs.count, let index = summaries.firstIndex(where: { $0.id == tab.id }) {
            let changed = summaries[index] != item
            if changed { summaries[index] = item }
            // Both layouts draw the selected tab in the address field. Its
            // loading and title changes need no other tab or sidebar redraw.
            if displayedSelection != current?.id || (changed && tab !== current) { presentTabs() }
        } else {
            updateTabs()
        }
        checkSmoke()
    }

    // Rebuild all snapshots only for a restore, reordering or explicit refresh.
    func updateTabs() {
        summaries = tabs.map(\.summary)
        presentTabs()
    }

    private func presentTabs() {
        if summaries.count != tabs.count { summaries = tabs.map(\.summary) }
        displayedSelection = current?.id
        chrome.showTabs(summaries, active: displayedSelection)
    }

    func updateContent(using summary: TabSummary? = nil) {
        guard let tab = current else { return }
        let item = summary ?? tab.summary
        let appName = library.profile.isDevelopment ? "Orbit Development" : "Orbit"
        let title = (tab.isPrivate ? "Private" : item.title) + " — " + appName
        if window.title != title { window.title = title }
        let error = tab.creationFailed ? "Chromium could not start this tab." : page?.failure
        tab.host?.isHidden = error != nil
        if error != nil || page == nil || !preferences.pages.previewLinks { chrome.previewLink("") }
        chrome.showPage(item, page: page, error: error, progress: tab.progress)
    }
}
