import AppKit

extension Browser {
    func startSmoke(_ port: UInt16) {
        let originalFrame = window.frame
        window.setContentSize(window.contentMinSize)
        window.contentView?.layoutSubtreeIfNeeded()
        precondition(window.toolbarStyle == .unified && window.toolbar?.allowsUserCustomization == true)
        precondition(chrome.pages.bounds.width >= 420 && chrome.search.bounds.width >= 200)
        window.setFrame(originalFrame, display: true)
        window.contentView?.layoutSubtreeIfNeeded()
        precondition(chrome.location.field.bounds.width > 120)
        perform(.sidebar)
        precondition(chrome.sideMode && chrome.sidebar.selectedID == current?.id)
        precondition(chrome.location.superview === chrome.sidebar.slot)
        perform(.full)
        precondition(!window.styleMask.contains(.fullScreen))
        precondition(window.standardWindowButton(.closeButton)?.isHidden == true)
        precondition(chrome.escape() && chrome.sideMode)
        perform(.compact)
        precondition(!chrome.sideMode && chrome.location.superview === chrome.strip)
        searchCommands()
        precondition(chrome.search.currentEditor() != nil)
        chrome.commands.cancel()
        chrome.focusNewTab()
        smokeStage = 1
        chrome.search.stringValue = "127.0.0.1:\(port)/first"
        chrome.commands.submit(chrome.search)
    }

    func checkSmoke() {
        guard let port = smokePort, smokeStage > 0 else { return }
        switch smokeStage {
        case 1 where page?.title == "42" && page?.loading == false:
            smokeStage = 2
            DispatchQueue.main.async {
                self.perform(.location)
                precondition(self.chrome.location.field.stringValue.hasSuffix("/first"))
                self.chrome.location.field.stringValue = "http://127.0.0.1:\(port)/second"
                self.chrome.commands.submit(self.chrome.location.field)
            }
        case 2 where page?.title == "Second" && page?.canGoBack == true && page?.loading == false:
            smokeStage = 3
            DispatchQueue.main.async { self.perform(.back) }
        case 3 where page?.title == "42" && page?.canGoForward == true && page?.loading == false:
            smokeStage = 4
            DispatchQueue.main.async {
                let first = self.current!
                self.perform(.pin)
                self.newTab()
                precondition(first.pinned && self.tabs.first === first)
                precondition(self.current?.host == nil && first.host?.isHidden == true)
                self.perform(.previous)
                precondition(self.current === first && self.current?.host?.isHidden == false)
                self.suspend(first)
            }
        case 4 where tabs.count == 2 && current?.page == nil && current?.savedTitle == "42":
            precondition(current?.host == nil)
            smokeStage = 5
            DispatchQueue.main.async { self.primaryAction() }
        case 5 where page?.title == "42" && page?.loading == false && page?.canGoBack == false:
            smokeStage = 6
            DispatchQueue.main.async {
                self.perform(.next)
                self.navigate("http://127.0.0.1:\(port)/second")
            }
        case 6 where page?.title == "Second" && page?.loading == false:
            smokeStage = 7
            DispatchQueue.main.async { self.perform(.close) }
        case 7 where tabs.count == 1 && page?.title == "42":
            smokeStage = 8
            precondition(window.isVisible && current?.host?.isHidden == false && canReopen)
            precondition(chrome.location.field.expandedValue.hasSuffix("/first"))
            DispatchQueue.main.async {
                self.perform(.bookmark)
                precondition(self.library.bookmarks.count == 1)
                self.privateTab()
                self.navigate("http://127.0.0.1:\(port)/private")
            }
        case 8 where page?.title == "Isolated" && page?.loading == false:
            smokeStage = 0
            precondition(current?.site == nil && !library.history.contains { $0.url.hasSuffix("/private") })
            print("ORBIT_SMOKE_OK")
            DispatchQueue.main.async { self.app.quit() }
        default: break
        }
    }

    #if ORBIT_SCREENSHOTS
    func captureScenes(_ capture: WindowCapture, port: UInt16) async {
        do {
            try await capture.save(window, scene: "new-tab")
            let address = "http://127.0.0.1:\(port)/reading"
            navigate(address)
            for _ in 0..<100 {
                if page?.title == "Field Notes" && page?.loading == false { break }
                try await Task.sleep(for: .milliseconds(100))
            }
            guard page?.title == "Field Notes", page?.loading == false, let reading = current else {
                throw WindowCapture.CaptureError.pageTimeout
            }
            // Deferred tabs exercise real tab layout without making external requests.
            for (name, pinned) in [("Bookmarks", true), ("Archive", true), ("Reading List", false), ("Index", false)] {
                let tab = createTab(privateMode: false, address: address + "#" + name.replacingOccurrences(of: " ", with: "-"),
                                    background: true, pinned: pinned)
                tab.savedTitle = name
            }
            moveTab(tabs[3].id, before: reading.id)
            updateTabs()
            try await capture.save(window, scene: "compact")
            perform(.sidebar)
            try await capture.save(window, scene: "sidebar")
            perform(.full)
            try await capture.save(window, scene: "full")
            perform(.compact)
            searchCommands()
            try await capture.save(window, scene: "commands")
            chrome.commands.cancel()
            app.settings.present("Websites")
            try await capture.save(app.settings.captureWindow, scene: "settings")
            app.settings.captureWindow.close()
            print("ORBIT_CAPTURE_OK")
        } catch {
            NSLog("Orbit capture failed: %@", String(describing: error))
        }
        app.quit()
    }
    #endif
}
