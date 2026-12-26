import AppKit
#if ORBIT_SCREENSHOTS
import UserNotifications
#endif

extension Browser {
    private func verify(_ condition: Bool, line: Int = #line) {
        if !condition {
            NSLog("Orbit smoke check failed at BrowserSmoke.swift:%ld", line)
            fatalError("Browser integration check failed")
        }
    }

    private func press(_ key: String, code: UInt16, flags: NSEvent.ModifierFlags = .command) {
        let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                                    windowNumber: window.windowNumber, context: nil, characters: key,
                                    charactersIgnoringModifiers: key, isARepeat: false, keyCode: code)!
        verify(window.performKeyEquivalent(with: event))
    }

    #if ORBIT_SCREENSHOTS
    private func checkPlayground() {
        app.settings.present("Playground")
        verify(!app.settings.captureWindow.isVisible)
        verify(app.settings.captureWindow.toolbar?.items.contains { $0.itemIdentifier == ToolbarID("Playground") } == false)
        let folder = library.profile.root.appendingPathComponent("Demo checkout/.orbit-development", isDirectory: true)
        do {
            let profile = try OrbitProfile(root: folder, isDevelopment: true)
            let developer = OrbitApp(library: try Library(profile: profile) { _ in fatalError() }, smokePort: nil)
            developer.showPlayground()
            let panel = developer.settings.captureWindow
            verify(panel.title == "Playground — Orbit Development")
            verify(panel.toolbar?.selectedItemIdentifier == ToolbarID("Playground"))
            let playground = panel.contentView?.subviews.compactMap { $0 as? Playground }.first
            verify(playground?.checkControls() == true)
            let example = URL(fileURLWithPath: "/tmp/Dev's Mac")
            verify(Playground.terminalCommand(in: example, command: "git status") == "cd '/tmp/Dev'\\''s Mac' && git status")
            verify(developer.about.diagnostics.contains("Xcode development"))
            verify(!developer.about.diagnostics.contains(folder.path))
            developer.settings.present("General")
            verify(panel.title.hasPrefix("General"))
            panel.close()
            window.makeKeyAndOrderFront(nil)
            print("Verified development-only Playground, all four pages, design preview and quoted commands")
        } catch { verify(false) }
    }

    private func checkShortcutRecorder() {
        func pinRecorder(in view: NSView) -> NSButton? {
            if view.identifier?.rawValue == "shortcut.pin" { return view as? NSButton }
            for child in view.subviews {
                if let button = pinRecorder(in: child) { return button }
            }
            return nil
        }

        app.settings.present("Shortcuts")
        let settings = app.settings.captureWindow
        guard let root = settings.contentView, let button = pinRecorder(in: root) else {
            verify(false)
            return
        }
        button.performClick(nil)
        let key = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
                                   windowNumber: settings.windowNumber, context: nil, characters: "i",
                                   charactersIgnoringModifiers: "i", isARepeat: false, keyCode: 34)!
        verify(settings.performKeyEquivalent(with: key))
        verify(preferences.binding(.pin) == KeyBinding("i"))
        settings.close()
        window.makeKeyAndOrderFront(nil)
        press("i", code: 34)
        verify(current?.pinned == true)
        chrome.showSpotlight(seed: "/pin")
        chrome.commands.submit(chrome.search)
        verify(current?.pinned == false)
        print("Verified native shortcut recording, dispatch and slash-command selection")
    }
    #endif

    private func checkWindows(_ port: UInt16) {
        let aboutItem = NSApp.mainMenu?.items.first?.submenu?.item(withTitle: "About Orbit")
        verify(aboutItem?.target === app && aboutItem?.action == #selector(OrbitApp.showAbout))
        app.showAbout()
        let about = app.about.window
        verify(about.isVisible && app.about.hasVersionInfo)
        app.showAbout()
        verify(app.about.window === about)
        about.performClose(nil)
        verify(!about.isVisible && app.windows.count == 1)
        print("Verified About Orbit window, embedded engine metadata, and window reuse")
        app.newWindow()
        let second = app.windows.last!
        verify(second !== self && app.windows.count == 2)
        verify(second.window.toolbar?.items.contains { $0.itemIdentifier == ToolbarID("back") } == true)
        var unloaded: [Tab] = []
        for index in 1...48 {
            let tab = second.createTab(privateMode: false, address: "http://127.0.0.1:\(port)/second#\(index)",
                                       background: true, pinned: index <= 2)
            unloaded.append(tab)
        }
        second.window.contentView?.layoutSubtreeIfNeeded()
        verify(second.tabs.count == 49 && unloaded.allSatisfy { $0.deferred && $0.page == nil && $0.host == nil })
        verify(second.chrome.strip.subviews.count < 30)
        second.moveTab(unloaded[1].id, before: unloaded[0].id)
        verify(second.tabs.first === unloaded[1])
        verify(second.sessionTabs(index: 1).count == 49)
        let last = unloaded.last!
        verify(second.suggestions("second#48").first?.target == .tab(last.id))
        second.close(last)
        verify(second.suggestions("second#48").isEmpty)
        verify(second.tabs.count == 48 && second.tabs.allSatisfy { $0.page == nil && $0.host == nil })
        app.closeWindow(second)
        app.privateWindow()
        let secret = app.windows.last!
        secret.newTab()
        verify(secret.tabs.count == 2 && secret.tabs.allSatisfy { $0.isPrivate })
        verify(secret.sessionTabs(index: 2).isEmpty)
        app.closeWindow(secret)
        verify(app.windows.count == 1 && app.windows.first === self)
        window.makeKeyAndOrderFront(nil)
        installMenus()
        print("Verified multiple windows, pinned reorder and 48 deferred tabs without renderer views")
    }

    private func checkEngineUpdate(_ port: UInt16) async {
        // Exercise a real request and sheet without depending on GitHub or
        // opening a browser. Deliberately dismiss the instructions button.
        let local = URL(string: "http://127.0.0.1:\(port)/engine")!
        let controller = AboutController(isDevelopment: true, manifestURL: local)
        controller.present()
        controller.showDiagnostics()
        await waitForUI { controller.window.attachedSheet != nil }
        controller.window.endSheet(controller.window.attachedSheet!, returnCode: .alertFirstButtonReturn)
        await waitForUI { controller.window.attachedSheet == nil }
        controller.updateButton.performClick(nil)
        verify(!controller.updateButton.isEnabled)
        await waitForUI { controller.window.attachedSheet != nil }
        let sheet = controller.window.attachedSheet!
        verify(sheet.defaultButtonCell?.title == "View Instructions")
        controller.window.endSheet(sheet, returnCode: .alertSecondButtonReturn)
        await waitForUI { controller.window.attachedSheet == nil }
        verify(controller.updateButton.isEnabled)
        controller.window.close()
        window.makeKeyAndOrderFront(nil)
        print("Verified manual engine update check against a local manifest")
    }

    func startSmoke(_ port: UInt16) {
        window.toolbar?.insertItem(withItemIdentifier: ToolbarID("back"), at: 1)
        Task {
            await waitForUI { preferences.toolbar?.contains("back") == true }
            checkWindows(port)
            await checkEngineUpdate(port)
            #if ORBIT_SCREENSHOTS
            checkPlayground()
            checkShortcutRecorder()
            #endif
            exerciseLayouts(port)
        }
    }

    private func exerciseLayouts(_ port: UInt16) {
        let originalFrame = window.frame
        window.setContentSize(window.contentMinSize)
        window.contentView?.layoutSubtreeIfNeeded()
        verify(window.toolbarStyle == .unified && window.toolbar?.allowsUserCustomization == true)
        verify(chrome.pages.bounds.width >= 420 && chrome.search.bounds.width >= 200)
        window.setFrame(originalFrame, display: true)
        window.contentView?.layoutSubtreeIfNeeded()
        verify(chrome.location.field.bounds.width > 120)
        press("s", code: 1, flags: [.control, .command])
        verify(chrome.sideMode && chrome.sidebar.selectedID == current?.id)
        verify(chrome.location.superview === chrome.sidebar.slot)
        verify(chrome.sidebar.otherTabCount == tabs.count - 1)
        verify(window.toolbarStyle == .unified && window.toolbar?.isVisible == true)
        let originalTab = current
        chrome.sidebar.control(for: .new)?.performClick(nil)
        verify(tabs.count == 2 && current !== originalTab && chrome.sidebar.otherTabCount == 1)
        let added = current!
        let list = chrome.sidebar.view.subviews.compactMap { ($0 as? NSScrollView)?.documentView as? NSTableView }.first
        verify(list?.numberOfRows == 1 && chrome.sidebar.id(at: 0) == originalTab?.id)
        verify(chrome.sidebar.id(at: -1) == nil && chrome.sidebar.id(at: 1) == nil)
        list?.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        verify(current === originalTab && chrome.sidebar.selectedID == originalTab?.id)
        closeTab(added.id)
        verify(tabs.count == 1 && chrome.sidebar.otherTabCount == 0 && list?.numberOfRows == 0)
        let first = createTab(privateMode: false, background: true, pinned: true)
        let second = createTab(privateMode: false, background: true)
        verify(list?.numberOfRows == 2 && chrome.sidebar.id(at: 0) == first.id && chrome.sidebar.id(at: 1) == second.id)
        togglePin(second)
        moveTab(second.id, before: first.id)
        verify(chrome.sidebar.id(at: 0) == second.id)
        togglePin(second)
        verify(chrome.sidebar.id(at: 0) == first.id && chrome.sidebar.id(at: 1) == second.id)
        closeTab(first.id)
        closeTab(second.id)
        verify(list?.numberOfRows == 0 && current === originalTab)
        window.setContentSize(window.contentMinSize)
        let small = window.frame
        func doubleClickHeader() {
            window.sendEvent(NSEvent.mouseEvent(with: .leftMouseDown,
                location: NSPoint(x: 108, y: window.frame.height - 26), modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 0, clickCount: 2, pressure: 1)!)
        }
        doubleClickHeader()
        verify(abs(window.frame.width - (window.screen?.visibleFrame.width ?? 0)) < 2)
        verify(abs(window.frame.height - (window.screen?.visibleFrame.height ?? 0)) < 2)
        doubleClickHeader()
        verify(abs(window.frame.width - small.width) < 2)
        window.setFrame(originalFrame, display: true)
        perform(.full)
        verify(!window.styleMask.contains(.fullScreen))
        verify(window.standardWindowButton(.closeButton)?.isHidden == true)
        verify(chrome.escape() && chrome.sideMode)
        perform(.compact)
        verify(!chrome.sideMode && chrome.location.superview === chrome.strip)
        let items = window.toolbar?.items.map(\.itemIdentifier)
        verify(items?.contains(ToolbarID("site")) == false && items?.contains(ToolbarID("settings")) == false)
        perform(.full)
        verify(window.toolbar == nil && chrome.escape())
        verify(window.toolbar?.items.map(\.itemIdentifier) == items)
        // Select each end through the actual compact buttons. The field should
        // take that button's place without moving a neighboring tab across it.
        let pin = createTab(privateMode: false, background: true, pinned: true)
        let last = createTab(privateMode: false, background: true)
        func slots() -> [NSView] {
            chrome.strip.layoutSubtreeIfNeeded()
            return chrome.strip.subviews.filter { !$0.isHidden }.sorted { $0.frame.minX < $1.frame.minX }
        }
        let initial = slots()
        verify(initial.count == 3 && initial[1] === chrome.location)
        (initial.first as? NSButton)?.performClick(nil)
        verify(current === pin && slots().first === chrome.location)
        (slots().last as? NSButton)?.performClick(nil)
        verify(current === last && slots().last === chrome.location)
        closeTab(last.id)
        closeTab(pin.id)
        verify(current === originalTab && slots().count == 1)
        print("Verified first and last compact buttons, sidebar selection, pin reorder, double-click fill and toolbar restoration")
        press("k", code: 40)
        verify(chrome.search.currentEditor() != nil && chrome.search.stringValue == "/")
        chrome.commands.cancel()
        chrome.focusNewTab()
        smokeStage = 1
        chrome.search.stringValue = "127.0.0.1:\(port)/first"
        chrome.commands.submit(chrome.search)
    }

    private func waitForUI(line: Int = #line, _ ready: () -> Bool) async {
        for _ in 0..<120 {
            if ready() { return }
            try? await Task.sleep(for: .milliseconds(50))
        }
        verify(ready(), line: line)
    }

    private func checkNativeSheets(_ port: UInt16) async {
        // The test never confirms a file write, even on a developer's Mac.
        navigate("http://127.0.0.1:\(port)/dialog")
        await waitForUI { window.attachedSheet != nil }
        let dialog = window.attachedSheet!
        window.endSheet(dialog, returnCode: .alertSecondButtonReturn)
        await waitForUI { page?.title == "Cancelled" && window.attachedSheet == nil }
        navigate("http://127.0.0.1:\(port)/download")
        await waitForUI { window.attachedSheet is NSSavePanel }
        let panel = window.attachedSheet as! NSSavePanel
        verify(panel.nameFieldStringValue == "orbit-check.txt")
        panel.cancel(nil)
        await waitForUI { window.attachedSheet == nil }
        verify(downloads.isEmpty)
        print("Verified AppKit website confirmation and download cancellation")
        print("ORBIT_SMOKE_OK")
        app.quit()
    }

    func checkSmoke() {
        guard let port = smokePort, smokeStage > 0 else { return }
        switch smokeStage {
        case 1 where page?.title == "42" && page?.loading == false:
            smokeStage = 2
            Task {
                self.press("f", code: 3)
                self.verify(self.chrome.isFinding)
                self.chrome.find.stringValue = "Orbit"
                self.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: self.chrome.find))
                await self.waitForUI { ["1 of 1", "1 match"].contains(self.chrome.findCount.stringValue) }
                self.verify(self.chrome.escape() && !self.chrome.isFinding)
                self.perform(.mute)
                self.verify(self.page?.muted == true)
                self.perform(.mute)
                self.zoomIn()
                self.verify(self.page?.zoomPercent == 110)
                self.zoomReset()
                self.page?.setRule("images", value: -1)
                self.verify(self.page?.allows("images") == false)
                self.page?.setRule("images", value: 0)
                self.verify(self.page?.allows("images") == true)
                self.press("l", code: 37)
                self.verify(self.chrome.location.field.stringValue.hasSuffix("/first"))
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
                self.verify(first.pinned && self.tabs.first === first)
                self.verify(self.current?.host == nil && first.host?.isHidden == true)
                self.perform(.previous)
                self.verify(self.current === first && self.current?.host?.isHidden == false)
                self.suspend(first)
            }
        case 4 where tabs.count == 2 && current?.page == nil && current?.savedTitle == "42":
            verify(current?.host == nil)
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
            verify(window.isVisible && current?.host?.isHidden == false && canReopen)
            verify(chrome.location.field.expandedValue.hasSuffix("/first"))
            DispatchQueue.main.async {
                self.perform(.bookmark)
                self.verify(self.library.bookmarks.count == 1)
                self.privateTab()
                self.navigate("http://127.0.0.1:\(port)/private")
            }
        case 8 where page?.title == "Isolated" && page?.loading == false:
            smokeStage = 0
            verify(current?.site == nil && !library.history.contains { $0.url.hasSuffix("/private") })
            Task { await self.checkNativeSheets(port) }
        default: break
        }
    }

    #if ORBIT_SCREENSHOTS
    func captureScenes(_ capture: WindowCapture, port: UInt16) async {
        do {
            let address = "http://127.0.0.1:\(port)/reading"
            navigate(address)
            for _ in 0..<100 {
                if page?.title == "Field Notes" && page?.loading == false { break }
                try await Task.sleep(for: .milliseconds(100))
            }
            guard page?.title == "Field Notes", page?.loading == false, let reading = current else {
                throw WindowCapture.CaptureError.pageTimeout
            }
            let singleWidth = chrome.location.frame.width
            // Deferred tabs exercise real tab layout without making external requests.
            for (name, pinned) in [("Bookmarks", true), ("Archive", true), ("Reading List", false), ("Index", false)] {
                let tab = createTab(privateMode: false, address: address + "#" + name.replacingOccurrences(of: " ", with: "-"),
                                    background: true, pinned: pinned)
                tab.savedTitle = name
            }
            moveTab(tabs[3].id, before: reading.id)
            updateTabs()
            try await capture.save(window, scene: .compact)
            verify(!chrome.sideMode && !chrome.fullMode && !chrome.spotlight && chrome.search.isHiddenOrHasHiddenAncestor)
            let groupWidth = chrome.location.frame.width
            verify(groupWidth < singleWidth)
            let strip = chrome.strip
            let visible = strip.subviews.filter { !$0.isHidden }.sorted { $0.frame.minX < $1.frame.minX }
            verify(visible.count == tabs.count && visible[3] === chrome.location)
            let group = visible.reduce(NSRect.null) { $0.union($1.frame) }
            let center = strip.convert(group, to: nil).midX
            verify(abs(center - window.frame.width / 2) <= 1)
            let originalFrame = window.frame
            window.setContentSize(NSSize(width: window.contentMinSize.width, height: 560))
            // Keep the layout checks independent of screenshot timing.
            await waitForUI { chrome.location.frame.width < groupWidth && chrome.location.field.bounds.width > 120 }
            let extra = (0..<20).map { index in
                let tab = createTab(privateMode: false, address: address + "#extra-\(index)", background: true)
                tab.savedTitle = String(UnicodeScalar(65 + index)!)
                return tab
            }
            updateTabs()
            await waitForUI { strip.subviews.contains { !$0.isHidden && $0.identifier?.rawValue == "tabs" } }
            verify(extra.allSatisfy { $0.deferred && $0.host == nil })
            verify(chrome.location.frame.width == 208)
            print("Compact address widths \(singleWidth), \(groupWidth), \(chrome.location.frame.width)")
            for tab in extra { closeTab(tab.id) }
            window.setFrame(originalFrame, display: true)
            await waitForUI { self.chrome.location.frame.width == groupWidth }
            verify(!strip.subviews.contains { !$0.isHidden && $0.identifier?.rawValue == "tabs" })
            func trafficLights() -> [NSPoint] {
                [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].compactMap { type in
                    guard let button = window.standardWindowButton(type), !button.isHidden else { return nil }
                    let center = button.convert(NSPoint(x: button.bounds.midX, y: button.bounds.midY), to: nil)
                    return NSPoint(x: center.x, y: window.frame.height - center.y)
                }
            }
            let compactPositions = trafficLights()
            perform(.sidebar)
            verify(chrome.sidebar.otherTabCount == tabs.count - 1)
            searchCommands()
            try await capture.save(window, scene: .sidebarCommands)
            verify(chrome.sideMode && chrome.spotlight && !chrome.search.isHiddenOrHasHiddenAncestor)
            verify(chrome.search.stringValue == "/")
            chrome.commands.cancel()
            let sidebarPositions = trafficLights()
            print("Compact \(compactPositions), sidebar \(sidebarPositions)")
            verify(compactPositions.count == 3 && sidebarPositions == compactPositions)
            perform(.full)
            verify(chrome.fullMode && window.toolbar == nil)
            perform(.compact)
            verify(!chrome.sideMode && !chrome.fullMode && !chrome.spotlight)
            let settings = app.settings.captureWindow
            for section in ["Websites", "Shortcuts", "Data", "Appearance", "Tabs", "Pages"] {
                app.settings.present(section)
                settings.contentView?.layoutSubtreeIfNeeded()
                verify(settings.title.hasPrefix(section))
            }
            app.settings.present("General")
            try await capture.save(settings, scene: .general)
            verify(settings.toolbar?.selectedItemIdentifier == ToolbarID("General"))
            settings.close()
            app.showAbout()
            try await capture.save(app.about.window, scene: .about)
            app.about.window.close()
            if ProcessInfo.processInfo.environment["ORBIT_CI_CAPTURE"] == "1" {
                // Inspect notification status only on the disposable CI machine.
                let status = await withCheckedContinuation { (continuation: CheckedContinuation<Int, Never>) in
                    UNUserNotificationCenter.current().getNotificationSettings { settings in
                        continuation.resume(returning: settings.authorizationStatus.rawValue)
                    }
                }
                print("macOS notification authorization status \(status)")
                verify(status == UNAuthorizationStatus.notDetermined.rawValue)
            }
            print("ORBIT_CAPTURE_OK")
        } catch {
            NSLog("Orbit capture failed: %@", String(describing: error))
        }
        app.quit()
    }
    #endif
}
