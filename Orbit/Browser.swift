import AppKit

@MainActor
private final class Tab {
    let host = NSView()
    var page: OrbitPage?
    var savedURL = ""
    var savedTitle = ""
    var puttingToSleep = false
    var creationFailed = false

    var url: String { page?.address ?? savedURL }
    var title: String {
        let name = page?.title ?? savedTitle
        if !name.isEmpty { return name }
        return URL(string: url)?.host ?? "New Tab"
    }
}

@MainActor
final class Browser: NSObject, NSWindowDelegate, NSTextFieldDelegate {
    private let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1150, height: 740),
                                  styleMask: [.titled, .resizable, .closable, .miniaturizable, .fullSizeContentView],
                                  backing: .buffered, defer: false)
    private lazy var chrome = Chrome(owner: self)
    private var tabs: [Tab] = []
    private var current: Tab?
    private var page: OrbitPage? { current?.page }
    private let smokePort = ProcessInfo.processInfo.environment["ORBIT_SMOKE_PORT"].flatMap { UInt16($0) }
    private var smokeStage = 0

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
        window.tabbingMode = .disallowed
        window.contentMinSize = NSSize(width: 720, height: 450)
        window.contentView = chrome
        window.delegate = self
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
        newTab()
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

    @objc func newTab() {
        let tab = Tab()
        tabs.append(tab)
        tab.host.fill(chrome.pages)
        select(tab)
        focusAddress()
    }

    private func select(_ tab: Tab) {
        window.makeFirstResponder(nil)
        current = tab
        chrome.search.stringValue = ""
        for item in tabs { item.host.isHidden = item !== tab }
        tab.page?.focus()
        update()
        if let index = tabs.firstIndex(where: { $0 === tab }) {
            let row = chrome.rows.arrangedSubviews[index]
            chrome.rows.layoutSubtreeIfNeeded()
            row.scrollToVisible(row.bounds)
        }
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
        chrome.layoutSubtreeIfNeeded()
        tab.host.isHidden = false
        tab.savedURL = address
        tab.creationFailed = !engine.attach(tab.host, address: address)
        if !tab.creationFailed {
            tab.page = engine
            engine.changed = { [weak self, weak tab] in
                guard let self, let tab else { return }
                if tab === self.current { self.updateContent() }
                self.updateRow(tab)
                self.checkSmoke()
            }
            engine.openTab = { [weak self] target in
                guard let self, let url = Address.webURL(target) else { return }
                self.newTab()
                self.navigate(url.absoluteString)
            }
            engine.closed = { [weak self, weak tab] in
                guard let self, let tab else { return }
                tab.page = nil
                if tab.puttingToSleep {
                    tab.puttingToSleep = false
                    self.update()
                } else {
                    self.remove(tab)
                }
            }
            engine.focus()
        }
        update()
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
    @objc func choose(_ sender: NSButton) { select(tabs[sender.tag]) }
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

    @objc func closeRow(_ sender: NSButton) { close(tabs[sender.tag]) }
    @objc func closeTab() { if let current { close(current) } }

    private func close(_ tab: Tab) {
        if tab.puttingToSleep { tab.puttingToSleep = false; return }
        if let engine = tab.page { engine.close() }
        else { remove(tab) }
    }

    private func remove(_ tab: Tab) {
        guard let index = tabs.firstIndex(where: { $0 === tab }) else { return }
        tabs.remove(at: index)
        tab.host.removeFromSuperview()
        if tabs.isEmpty {
            current = nil
            window.orderOut(nil)
            OrbitFinish()
        } else if current === tab {
            select(tabs[min(index, tabs.count - 1)])
        } else {
            update()
        }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        quit()
        return false
    }

    @objc func quit() {
        for tab in tabs { close(tab) }
    }

    private func update() {
        updateContent()
        chrome.count.stringValue = String(tabs.count)
        for row in chrome.rows.arrangedSubviews { row.removeFromSuperview() }
        for (index, tab) in tabs.enumerated() {
            let row = TabRow(index: index, selected: tab === current, owner: self)
            chrome.rows.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: chrome.rows.widthAnchor).isActive = true
            updateRow(tab)
        }
        checkSmoke()
    }

    private func updateRow(_ tab: Tab) {
        guard let index = tabs.firstIndex(where: { $0 === tab }),
              chrome.rows.arrangedSubviews.indices.contains(index),
              let row = chrome.rows.arrangedSubviews[index] as? TabRow else { return }
        let label = row.label
        label.title = "  " + tab.title
        label.toolTip = tab.url
        let symbol: String
        if let page = tab.page {
            symbol = page.loading ? "hourglass" : "globe"
        } else {
            symbol = tab.url.isEmpty ? "circle.circle" : "moon.zzz"
        }
        label.image = Design.icon(symbol, tab.title)
    }

    private func updateContent() {
        guard let tab = current else { return }
        window.title = tab.title + " — Orbit"
        chrome.back.isEnabled = page?.canGoBack ?? false
        chrome.forward.isEnabled = page?.canGoForward ?? false
        chrome.reload.isEnabled = page != nil
        chrome.sleep.isEnabled = page != nil && Address.webURL(tab.url) != nil
        chrome.share.isEnabled = chrome.sleep.isEnabled
        chrome.showLocation(tab.url, loading: page?.loading ?? false)
        let failed = tab.creationFailed || page?.failure != nil
        tab.host.isHidden = failed || page == nil
        chrome.message.isHidden = !tab.host.isHidden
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
            chrome.headline.stringValue = blank ? "Orbit" : "Tab asleep"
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
                self.newTab()
                self.previousTab()
                self.suspend(self.current!)
            }
        case 4 where tabs.count == 2 && current?.page == nil && current?.savedTitle == "42":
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
            precondition(window.isVisible && current?.host.isHidden == false)
            precondition(chrome.address.bounds.width > 100 && chrome.address.stringValue.hasSuffix("/first"))
            print("ORBIT_SMOKE_OK")
            DispatchQueue.main.async { self.quit() }
        default: break
        }
    }
}
