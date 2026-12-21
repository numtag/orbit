import AppKit

@MainActor
private final class Tab {
    let row: TabRow
    var host: NSView?
    var page: OrbitPage?
    var savedURL = ""
    var savedTitle = ""
    var puttingToSleep = false
    var creationFailed = false
    let isPrivate: Bool
    var deferred = false
    var lastVisit = ""

    init(owner: Browser, isPrivate: Bool = false) {
        row = TabRow(owner: owner)
        self.isPrivate = isPrivate
    }

    var site: Site? {
        guard !isPrivate, Address.webURL(url) != nil else { return nil }
        return Site(url: url, title: String(title.prefix(160)))
    }

    var url: String { page?.address ?? savedURL }
    var title: String {
        let name = page?.title ?? savedTitle
        if !name.isEmpty { return name }
        return URL(string: url)?.host ?? "New Tab"
    }
}

@MainActor
final class Browser: NSObject, NSWindowDelegate, NSTextFieldDelegate, ControlActions {
    private let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1150, height: 740),
                                  styleMask: [.titled, .resizable, .closable, .miniaturizable, .fullSizeContentView],
                                  backing: .buffered, defer: false)
    private lazy var chrome = Chrome(owner: self)
    private var tabs: [Tab] = []
    private var current: Tab?
    private var page: OrbitPage? { current?.page }
    private let smokePort: UInt16?
    private var smokeStage = 0
    let library: Library
    private(set) var showDataOnExit = false
    private var quitting = false
    private var downloads: [(id: UInt32, label: String, path: String?)] = []

    init(library: Library, smokePort: UInt16?) {
        self.library = library
        self.smokePort = smokePort
        super.init()
    }

    func start() {
        NSApp.setActivationPolicy(.regular)
        applyAppearance()
        #if ORBIT_SCREENSHOTS
        let capture = WindowCapture()
        #endif
        installMenus()
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.tabbingMode = .disallowed
        window.contentMinSize = NSSize(width: 720, height: 450)
        window.contentView = chrome
        window.delegate = self
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
        if let session = library.session, !session.tabs.isEmpty {
            for site in session.tabs {
                let tab = Tab(owner: self)
                tab.savedURL = site.url
                tab.savedTitle = site.title
                tab.deferred = !site.sleeping && Address.webURL(site.url) != nil
                append(tab)
            }
            select(tabs[tabs.indices.contains(session.selected) ? session.selected : 0])
        } else {
            newTab()
        }
        if let port = smokePort {
            #if ORBIT_SCREENSHOTS
            if let capture {
                Task { await captureScenes(capture, port: port) }
                return
            }
            #endif
            let originalFrame = window.frame
            window.setContentSize(window.contentMinSize)
            chrome.layoutSubtreeIfNeeded()
            precondition(chrome.address.bounds.width >= 190 && chrome.pages.bounds.width >= 450)
            window.setFrame(originalFrame, display: true)
            chrome.layoutSubtreeIfNeeded()
            precondition(chrome.address.bounds.width >= chrome.bounds.width - 530)
            precondition(chrome.search.bounds.width >= 280 && !chrome.searchBox.isHidden)
            smokeStage = 1
            chrome.search.stringValue = "127.0.0.1:\(port)/first"
            submitSearch()
        }
    }

    @objc func newTab() { createTab(privateMode: false) }
    @objc func privateTab() { createTab(privateMode: true) }

    private func createTab(privateMode: Bool) {
        let tab = Tab(owner: self, isPrivate: privateMode)
        append(tab)
        select(tab)
        focusAddress()
    }

    private func append(_ tab: Tab) {
        tabs.append(tab)
        chrome.rows.addArrangedSubview(tab.row)
        tab.row.widthAnchor.constraint(equalTo: chrome.rows.widthAnchor).isActive = true
        chrome.count.stringValue = String(tabs.count)
        updateRow(tab)
    }

    private func select(_ tab: Tab) {
        window.makeFirstResponder(nil)
        if current !== tab {
            current?.host?.isHidden = true
            current?.row.selected = false
            current = tab
            tab.row.selected = true
        }
        chrome.search.stringValue = ""
        if tab.deferred && !quitting {
            tab.deferred = false
            navigate(tab.savedURL)
        } else {
            updateContent()
            tab.page?.focus()
            checkSmoke()
        }
        chrome.rows.layoutSubtreeIfNeeded()
        tab.row.scrollToVisible(tab.row.bounds)
    }

    private func navigate(_ address: String) {
        guard let tab = current, !tab.puttingToSleep else { return }
        window.makeFirstResponder(nil)
        if let page = tab.page {
            page.navigate(address)
            page.focus()
            return
        }

        // New and sleeping tabs do not own a Chromium browser.
        let engine = OrbitPage()
        engine.ephemeral = tab.isPrivate
        engine.transfer = { [weak self, weak tab] id, name, path, progress, complete in
            guard let self, let tab, !tab.isPrivate else { return }
            let file = path.isEmpty ? name : (path as NSString).lastPathComponent
            let state = complete ? "Saved" : progress == -2 ? "Stopped" :
                progress < 0 ? "Downloading" : "\(progress)%"
            self.downloads.removeAll { $0.id == id }
            self.downloads.insert((id, "\(state) · \(file)", complete ? path : nil), at: 0)
            if self.downloads.count > 30 { self.downloads.removeLast() }
        }
        chrome.layoutSubtreeIfNeeded()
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
            engine.changed = { [weak self, weak tab] in
                guard let self, let tab else { return }
                if let page = tab.page, !page.loading, page.failure == nil,
                   let site = tab.site, tab.lastVisit != site.url {
                    tab.lastVisit = site.url
                    self.library.visit(site)
                }
                self.update(tab)
            }
            engine.openTab = { [weak self, weak tab] target in
                guard let self, let tab, let url = Address.webURL(target) else { return }
                self.createTab(privateMode: tab.isPrivate)
                self.navigate(url.absoluteString)
            }
            engine.closed = { [weak self, weak tab] in
                guard let self, let tab else { return }
                tab.page = nil
                tab.host?.removeFromSuperview()
                tab.host = nil
                if tab.puttingToSleep {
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

    @objc func focusAddress() {
        window.makeFirstResponder(chrome.address)
        chrome.address.selectText(nil)
    }

    @objc func submit() { navigateFrom(chrome.address) }
    @objc func submitSearch() { navigateFrom(chrome.search) }

    private func navigateFrom(_ field: NSTextField) {
        guard let url = Address.resolve(field.stringValue) else {
            NSSound.beep()
            field.selectText(nil)
            return
        }
        navigate(url.absoluteString)
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        DispatchQueue.main.async { [weak self] in self?.updateContent() }
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        guard command == #selector(NSResponder.cancelOperation(_:)) else { return false }
        window.makeFirstResponder(nil)
        page?.focus()
        return true
    }

    @objc func openShortcut(_ sender: NSButton) {
        guard let shortcut = Shortcut(rawValue: sender.tag) else { return }
        navigate(shortcut.item.address)
    }

    @objc func sharePage() {
        guard let tab = current, let url = Address.webURL(tab.url) else { return }
        NSSharingServicePicker(items: [url]).show(relativeTo: chrome.share.bounds, of: chrome.share, preferredEdge: .minY)
    }

    @objc func primaryAction() {
        guard let tab = current else { return }
        if let url = Address.webURL(tab.url) { navigate(url.absoluteString) }
    }

    @objc func back() { page?.back() }
    @objc func forward() { page?.forward() }
    @objc func refresh() {
        if page?.loading == true { page?.stop() }
        else if page?.failure != nil { primaryAction() }
        else { page?.reload() }
    }
    @objc func toggleSidebar() { chrome.toggle() }
    @objc func choose(_ sender: NSButton) {
        if let tab = tabs.first(where: { $0.row.label === sender }) { select(tab) }
    }
    @objc func nextTab() { shift(1) }
    @objc func previousTab() { shift(-1) }

    private func shift(_ delta: Int) {
        guard let index = tabs.firstIndex(where: { $0 === current }) else { return }
        select(tabs[(index + tabs.count + delta) % tabs.count])
    }

    @objc func sleepTab() {
        guard let tab = current, let engine = page, !tab.puttingToSleep,
              Address.webURL(tab.url) != nil else { return }
        let alert = NSAlert()
        alert.messageText = "Put this tab to sleep?"
        alert.informativeText = "Orbit will keep the address and release the page. Unsaved work and back history will be lost."
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Put to Sleep")
        alert.beginSheetModal(for: window) { [weak self, weak tab] response in
            guard response == .alertSecondButtonReturn, let tab, let self, tab.page === engine else { return }
            self.suspend(tab)
        }
    }

    private func suspend(_ tab: Tab) {
        tab.savedURL = tab.url
        tab.savedTitle = tab.title
        tab.puttingToSleep = true
        tab.page?.discard()
    }

    @objc func closeRow(_ sender: NSButton) {
        if let tab = tabs.first(where: { $0.row.close === sender }) { close(tab) }
    }
    @objc func closeTab() { if let current { close(current) } }

    private func close(_ tab: Tab) {
        if tab.puttingToSleep { tab.puttingToSleep = false; return }
        if let engine = tab.page { engine.close() }
        else { remove(tab) }
    }

    private func remove(_ tab: Tab) {
        guard let index = tabs.firstIndex(where: { $0 === tab }) else { return }
        tabs.remove(at: index)
        tab.row.removeFromSuperview()
        chrome.count.stringValue = String(tabs.count)
        if tabs.isEmpty {
            if !quitting { library.save([], selected: 0) }
            current = nil
            window.orderOut(nil)
            OrbitFinish()
        } else if current === tab {
            select(tabs[min(index, tabs.count - 1)])
        }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        quit()
        return false
    }

    @objc func quitAndShowData() {
        showDataOnExit = true
        quit()
    }

    @objc func quit() {
        if !quitting {
            let normal = tabs.filter { !$0.isPrivate }
            let sites = normal.map { tab -> Site in
                var site = tab.site ?? Site(url: "", title: "")
                site.sleeping = !tab.deferred && tab.page == nil && !site.url.isEmpty
                return site
            }
            library.save(sites, selected: normal.firstIndex { $0 === current } ?? 0)
            quitting = true
        }
        for tab in tabs { close(tab) }
    }

    private func update(_ tab: Tab) {
        if tab === current { updateContent() }
        updateRow(tab)
        checkSmoke()
    }

    private func updateRow(_ tab: Tab) {
        let symbol: String
        if let page = tab.page {
            symbol = page.loading ? "hourglass" : "globe"
        } else {
            symbol = tab.url.isEmpty ? "circle.circle" : "moon.zzz"
        }
        let title = (tab.isPrivate ? "Private · " : "") + tab.title
        tab.row.update(title: title, url: tab.url, symbol: tab.isPrivate ? "lock.fill" : tab.deferred ? "globe" : symbol)
    }

    private func updateContent() {
        guard let tab = current else { return }
        window.title = tab.isPrivate ? "Private — Orbit" : tab.title + " — Orbit"
        chrome.back.isEnabled = page?.canGoBack ?? false
        chrome.forward.isEnabled = page?.canGoForward ?? false
        chrome.reload.isEnabled = page != nil
        chrome.sleep.isEnabled = page != nil && Address.webURL(tab.url) != nil
        chrome.share.isEnabled = chrome.sleep.isEnabled
        chrome.showLocation(tab.url, loading: page?.loading ?? false, isPrivate: tab.isPrivate)
        let failed = tab.creationFailed || page?.failure != nil
        let showPage = !failed && page != nil
        tab.host?.isHidden = !showPage
        chrome.message.isHidden = showPage
        let blank = !failed && page == nil && tab.url.isEmpty
        chrome.detail.isHidden = blank
        chrome.shortcuts.isHidden = !blank
        chrome.primary.isHidden = blank
        chrome.searchBox.isHidden = !blank
        if failed {
            chrome.headline.stringValue = "Can’t open page"
            chrome.detail.stringValue = page?.failure ?? "Chromium could not start this tab."
            chrome.primary.title = "Try Again"
        } else if page == nil {
            chrome.headline.stringValue = blank ? (tab.isPrivate ? "Private" : "Orbit") : "Tab asleep"
            chrome.detail.stringValue = blank ? "" : tab.title
            chrome.primary.title = "Wake Tab"
        }
    }

    #if ORBIT_SCREENSHOTS
    private func captureScenes(_ capture: WindowCapture, port: UInt16) async {
        do {
            try await capture.save(window, scene: "new-tab")
            navigate("http://127.0.0.1:\(port)/moonrise")
            for _ in 0..<100 {
                if page?.title == "Moonrise" && page?.loading == false { break }
                try await Task.sleep(for: .milliseconds(100))
            }
            guard page?.title == "Moonrise", page?.loading == false else {
                throw WindowCapture.CaptureError.pageTimeout
            }
            newTab()
            // Let AppKit present the new tab before switching back.
            try await Task.sleep(for: .milliseconds(300))
            previousTab()
            try await capture.save(window, scene: "browsing")
            toggleSidebar()
            try await capture.save(window, scene: "compact")
            print("ORBIT_CAPTURE_OK")
        } catch {
            NSLog("Orbit capture failed: %@", String(describing: error))
        }
        quit()
    }
    #endif

    private func checkSmoke() {
        guard let port = smokePort, smokeStage > 0 else { return }
        switch smokeStage {
        case 1 where page?.title == "42" && page?.loading == false:
            smokeStage = 2
            DispatchQueue.main.async {
                self.chrome.address.stringValue = "http://127.0.0.1:\(port)/second"
                self.submit()
            }
        case 2 where page?.title == "Second" && page?.canGoBack == true && page?.loading == false:
            smokeStage = 3
            DispatchQueue.main.async { self.back() }
        case 3 where page?.title == "42" && page?.canGoForward == true && page?.loading == false:
            smokeStage = 4
            DispatchQueue.main.async {
                let first = self.current!
                let row = first.row
                self.newTab()
                precondition(self.current?.host == nil && !row.selected && first.host?.isHidden == true)
                self.previousTab()
                precondition(self.current === first && self.chrome.rows.arrangedSubviews.first === row && row.selected)
                self.suspend(first)
            }
        case 4 where tabs.count == 2 && current?.page == nil && current?.savedTitle == "42":
            precondition(current?.host == nil)
            smokeStage = 5
            DispatchQueue.main.async { self.primaryAction() }
        case 5 where page?.title == "42" && page?.loading == false && page?.canGoBack == false:
            smokeStage = 6
            DispatchQueue.main.async {
                self.nextTab()
                self.chrome.address.stringValue = "http://127.0.0.1:\(port)/second"
                self.submit()
            }
        case 6 where page?.title == "Second" && page?.loading == false:
            smokeStage = 7
            DispatchQueue.main.async { self.closeTab() }
        case 7 where tabs.count == 1 && page?.title == "42":
            smokeStage = 0
            precondition(window.isVisible && current?.host?.isHidden == false)
            precondition(chrome.address.bounds.width > 100 && chrome.address.stringValue.hasSuffix("/first"))
            smokeStage = 8
            DispatchQueue.main.async {
                self.bookmark()
                precondition(self.library.bookmarks.count == 1)
                self.privateTab()
                self.navigate("http://127.0.0.1:\(port)/private")
            }
        case 8 where page?.title == "Isolated" && page?.loading == false:
            smokeStage = 0
            precondition(current?.site == nil && !library.history.contains { $0.url.hasSuffix("/private") })
            print("ORBIT_SMOKE_OK")
            DispatchQueue.main.async { self.quit() }
        default: break
        }
    }
}

extension Browser {
    @objc func bookmark() {
        guard let site = current?.site else { NSSound.beep(); return }
        library.toggle(site)
    }

    @objc func showLibrary() {
        let menu = NSMenu()
        @discardableResult
        func item(_ parent: NSMenu, _ title: String, _ action: Selector?) -> NSMenuItem {
            let entry = parent.addItem(withTitle: title, action: action, keyEquivalent: "")
            entry.target = self
            return entry
        }
        func section(_ title: String) -> NSMenu {
            let submenu = NSMenu(title: title)
            item(menu, title, nil).submenu = submenu
            return submenu
        }
        if let site = current?.site {
            let saved = library.bookmarks.contains { $0.url == site.url }
            item(menu, saved ? "Remove Bookmark" : "Bookmark This Page", #selector(bookmark))
        }
        item(menu, "New Private Tab", #selector(privateTab))
        menu.addItem(.separator())
        for (title, sites) in [("Bookmarks", library.bookmarks), ("History", library.history)] {
            let list = section(title)
            if sites.isEmpty { item(list, "Empty", nil) }
            for site in sites {
                let entry = item(list, String(site.label.prefix(64)), #selector(openSite(_:)))
                entry.representedObject = site.url
                entry.toolTip = site.url
            }
            if title == "History" && !sites.isEmpty {
                list.addItem(.separator())
                item(list, "Clear History", #selector(clearHistory))
            }
        }
        let list = section("Downloads")
        item(list, "Open Downloads Folder", #selector(downloadFolder))
        for download in downloads {
            let entry = item(list, download.label, download.path == nil ? nil : #selector(reveal(_:)))
            entry.representedObject = download.path
        }
        let button = chrome.libraryButton
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.maxY), in: button)
    }

    @objc private func openSite(_ sender: NSMenuItem) {
        guard let value = sender.representedObject as? String, let url = Address.webURL(value) else { return }
        createTab(privateMode: current?.isPrivate == true)
        navigate(url.absoluteString)
    }

    @objc private func clearHistory() { library.clearHistory() }

    @objc private func downloadFolder() {
        if let url = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func reveal(_ sender: NSMenuItem) {
        guard let path = sender.representedObject as? String, !path.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }
}
