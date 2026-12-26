import AppKit
import UniformTypeIdentifiers

extension KeyBinding {
    var mask: NSEvent.ModifierFlags {
        var result: NSEvent.ModifierFlags = []
        if modifiers.contains("⌃") { result.insert(.control) }
        if modifiers.contains("⌥") { result.insert(.option) }
        if modifiers.contains("⇧") { result.insert(.shift) }
        if modifiers.contains("⌘") { result.insert(.command) }
        return result
    }

    init?(event: NSEvent) {
        let flags = event.modifierFlags
        guard !flags.intersection([.control, .command]).isEmpty else { return nil }
        let key = event.keyCode == 48 ? "\t" : event.characters(byApplyingModifiers: [])?.lowercased() ?? ""
        guard key == "\t" || (key.count == 1 && key.first?.isASCII == true && key.first?.isWhitespace == false
                              && key.first?.asciiValue ?? 0 >= 33 && key.first?.asciiValue != 127) else { return nil }
        let modifiers = (flags.contains(.control) ? "⌃" : "") + (flags.contains(.option) ? "⌥" : "")
            + (flags.contains(.shift) ? "⇧" : "") + (flags.contains(.command) ? "⌘" : "")
        self.init(key, modifiers)
    }
}

extension OrbitApp {
    @objc func showAbout() { about.present() }
    @objc func showPlayground() { settings.present("Playground") }

    func refreshMenus() {
        if let active {
            active.installMenus()
            return
        }
        // The last window can release its toolbar, table cells and page addresses.
        // Keep window creation and Settings available in the app's main menu.
        for root in NSApp.mainMenu?.items ?? [] {
            for item in root.submenu?.items ?? [] {
                guard let name = item.representedObject as? String, let action = Action(rawValue: name) else { continue }
                let binding = library.preferences.binding(action)
                item.keyEquivalent = binding?.key ?? ""
                item.keyEquivalentModifierMask = binding?.mask ?? []
                item.target = self
                switch action {
                case .new: item.action = #selector(newWindow)
                case .privateTab: item.action = #selector(privateWindow)
                case .settings: item.action = #selector(showSettings)
                case .close:
                    item.target = nil
                    item.action = #selector(NSWindow.performClose(_:))
                    item.title = "Close"
                default:
                    item.target = nil
                    item.action = nil
                    item.state = .off
                    item.title = action.title
                }
            }
        }
    }
}

extension Browser: NSMenuDelegate, NSMenuItemValidation, NSToolbarItemValidation {
    @discardableResult
    private func item(_ menu: NSMenu, _ title: String, _ selector: Selector,
                      key: String = "", flags: NSEvent.ModifierFlags = .command, target: AnyObject? = nil) -> NSMenuItem {
        let item = menu.addItem(withTitle: title, action: selector, keyEquivalent: key)
        item.target = target ?? self
        item.keyEquivalentModifierMask = flags
        return item
    }

    private func add(_ action: Action, to menu: NSMenu, shortcut: Bool = true) {
        let binding = shortcut ? preferences.binding(action) : nil
        let entry = item(menu, action.title, #selector(menuAction(_:)), key: binding?.key ?? "", flags: binding?.mask ?? [])
        entry.representedObject = action.rawValue
        if !shortcut { entry.image = Design.icon(action.symbol, action.title) }
    }

    func installMenus() {
        let main = NSMenu()
        func menu(_ title: String) -> NSMenu {
            let entry = main.addItem(withTitle: title, action: nil, keyEquivalent: "")
            let submenu = NSMenu(title: title)
            entry.submenu = submenu
            return submenu
        }
        let orbit = menu("Orbit")
        item(orbit, "About Orbit", #selector(OrbitApp.showAbout), target: app)
        orbit.addItem(.separator())
        add(.settings, to: orbit)
        if library.profile.isDevelopment {
            item(orbit, "Developer Playground…", #selector(OrbitApp.showPlayground), target: app)
        }
        let services = NSMenu(title: "Services")
        orbit.addItem(withTitle: "Services", action: nil, keyEquivalent: "").submenu = services
        NSApp.servicesMenu = services
        orbit.addItem(.separator())
        orbit.addItem(withTitle: "Hide Orbit", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        orbit.addItem(withTitle: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
            .keyEquivalentModifierMask = [.command, .option]
        orbit.addItem(withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        orbit.addItem(.separator())
        item(orbit, "Quit and Show Data Folder in Finder", #selector(OrbitApp.quitAndShowData), target: app)
        item(orbit, "Quit Orbit", #selector(OrbitApp.quit), key: "q", target: app)

        let file = menu("File")
        item(file, "New Window", #selector(OrbitApp.newWindow), key: "n", target: app)
        item(file, "New Private Window", #selector(OrbitApp.privateWindow), key: "n", flags: [.command, .shift], target: app)
        for action: Action in [.new, .privateTab, .reopen, .duplicate, .close] { add(action, to: file) }
        file.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
            .keyEquivalentModifierMask = [.command, .shift]
        file.addItem(.separator())
        add(.share, to: file)
        add(.print, to: file)

        let edit = menu("Edit")
        for (title, action, key) in [
            ("Undo", "undo:", "z"), ("Redo", "redo:", "Z"), ("Cut", "cut:", "x"),
            ("Copy", "copy:", "c"), ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a")
        ] { edit.addItem(withTitle: title, action: NSSelectorFromString(action), keyEquivalent: key) }
        edit.addItem(.separator())
        add(.find, to: edit)
        item(edit, "Find Next", #selector(findNext), key: "g")
        item(edit, "Find Previous", #selector(findPrevious), key: "g", flags: [.command, .shift])

        let view = menu("View")
        for action: Action in [.sidebar, .compact, .full] { add(action, to: view) }
        item(view, "Customize Toolbar…", #selector(customize))
        view.addItem(.separator())
        add(.reload, to: view)
        add(.site, to: view)
        add(.mute, to: view)
        view.addItem(.separator())
        item(view, "Actual Size", #selector(zoomReset), key: "0")
        item(view, "Zoom In", #selector(zoomIn), key: "=")
        item(view, "Zoom Out", #selector(zoomOut), key: "-")
        view.addItem(.separator())
        view.addItem(withTitle: "Enter Full Screen", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
            .keyEquivalentModifierMask = [.control, .command]

        let history = menu("History")
        for action: Action in [.back, .forward, .history] { add(action, to: history) }
        item(history, "Clear History…", #selector(clearHistory))
        let bookmarks = menu("Bookmarks")
        for action: Action in [.bookmark, .bookmarks, .library, .downloads] { add(action, to: bookmarks) }
        bookmarks.addItem(.separator())
        item(bookmarks, "Import Bookmarks…", #selector(importBookmarks))
        item(bookmarks, "Export Bookmarks…", #selector(exportBookmarks))
        let tabs = menu("Tabs")
        add(.location, to: tabs)
        add(.commands, to: tabs)
        for action: Action in [.tabs, .previous, .next, .pin, .sleep] { add(action, to: tabs) }
        tabs.addItem(.separator())
        for i in 1...9 {
            item(tabs, i == 9 ? "Last Tab" : "Tab \(i)", #selector(numbered(_:)), key: String(i)).tag = i
        }
        let windows = menu("Window")
        windows.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windows.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        windows.addItem(.separator())
        windows.addItem(withTitle: "Bring All to Front", action: #selector(NSApplication.arrangeInFront(_:)), keyEquivalent: "")
        let help = menu("Help")
        add(.help, to: help)
        NSApp.mainMenu = main
        NSApp.windowsMenu = windows
        NSApp.helpMenu = help
    }

    func canPerform(_ action: Action) -> Bool {
        switch action {
        case .settings, .new, .privateTab: return true
        case .reopen: return canReopen && current != nil
        case .back: return page?.canGoBack == true
        case .forward: return page?.canGoForward == true
        case .next, .previous: return tabs.count > 1
        case .sleep: return (page != nil || current?.sleeping == true) && current?.puttingToSleep == false
        case .share, .duplicate: return current.flatMap { Address.webURL($0.url) } != nil
        case .bookmark: return current?.site != nil
        case .find, .print, .mute, .reload: return page != nil
        default: return current != nil
        }
    }

    func actionTitle(_ action: Action) -> String {
        switch action {
        case .full: return chrome.fullMode ? "Leave Full Mode" : "Enter Full Mode"
        case .sidebar: return chrome.sideMode ? "Hide Sidebar" : "Show Sidebar"
        case .pin: return current?.pinned == true ? "Unpin Tab" : "Pin Tab"
        case .sleep: return current?.sleeping == true ? "Wake Tab" : "Put Tab to Sleep…"
        case .reload: return page?.loading == true ? "Stop" : "Reload"
        case .mute: return page?.muted == true ? "Unmute Tab" : "Mute Tab"
        case .bookmark:
            return library.bookmarks.contains { $0.url == current?.url } ? "Remove Bookmark" : "Bookmark This Page"
        default: return action.title
        }
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(menuAction(_:)):
            guard let raw = menuItem.representedObject as? String, let command = Action(rawValue: raw) else { return false }
            menuItem.title = actionTitle(command)
            if command == .compact { menuItem.state = !chrome.sideMode && !chrome.fullMode ? .on : .off }
            if command == .close && NSApp.keyWindow !== window { return NSApp.keyWindow != nil }
            return canPerform(command)
        case #selector(numbered(_:)): return !tabs.isEmpty && (menuItem.tag == 9 || menuItem.tag <= tabs.count)
        case #selector(zoomIn), #selector(zoomOut), #selector(zoomReset): return page != nil
        case #selector(findNext), #selector(findPrevious): return chrome.isFinding && !chrome.find.stringValue.isEmpty
        case #selector(clearHistory): return !library.history.isEmpty || app.windows.contains { $0.canReopen }
        case #selector(exportBookmarks): return !library.bookmarks.isEmpty
        default: return true
        }
    }

    func validateToolbarItem(_ item: NSToolbarItem) -> Bool {
        guard let action = Action(rawValue: item.itemIdentifier.rawValue) else { return true }
        return canPerform(action)
    }

    @objc func toolbarAction(_ sender: NSToolbarItem) {
        if let action = Action(rawValue: sender.itemIdentifier.rawValue) { perform(action) }
    }

    @objc func buttonAction(_ sender: NSButton) {
        if let key = sender.identifier?.rawValue, let action = Action(rawValue: key) { perform(action) }
    }

    @objc func menuAction(_ sender: NSMenuItem) {
        if let key = sender.representedObject as? String, let action = Action(rawValue: key) { perform(action) }
    }

    func perform(_ action: Action) {
        if action == .close, let other = NSApp.keyWindow, other !== window {
            other.performClose(nil)
            return
        }
        guard canPerform(action) else { NSSound.beep(); return }
        switch action {
        case .new: newTab()
        case .privateTab: privateTab()
        case .close: if let current { close(current) }
        case .pin: if let current { togglePin(current); updateContent() }
        case .duplicate: if let current { createTab(privateMode: current.isPrivate, address: current.url) }
        case .next: shift(1)
        case .previous: shift(-1)
        case .reopen: reopenTab()
        case .tabs: presentMenu(allTabsMenu(), from: action)
        case .location: chrome.focusLocation()
        case .commands: searchCommands()
        case .sleep: if let current { sleepTab(current) }
        case .reload: refresh()
        case .back: page?.back()
        case .forward: page?.forward()
        case .site: showSiteSettings()
        case .share: sharePage()
        case .mute: if let current { current.page?.muted.toggle(); update(current) }
        case .find: chrome.showFind()
        case .print: page?.print()
        case .bookmark:
            if let site = current?.site { library.toggle(site); updateContent() }
        case .library, .bookmarks, .history, .downloads: presentMenu(libraryMenu(action), from: action)
        case .sidebar: chrome.toggleSidebar()
        case .compact: chrome.switchLayout(sidebar: false)
        case .full: chrome.setFull(!chrome.fullMode)
        case .settings: app.showSettings()
        case .help: showHelp()
        }
    }

    @objc func customize() { chrome.customize() }
    @objc func searchCommands() { chrome.showSpotlight(seed: "/") }
    @objc func numbered(_ sender: NSMenuItem) {
        let index = sender.tag == 9 ? tabs.count - 1 : sender.tag - 1
        if tabs.indices.contains(index) { select(tabs[index]) }
    }
    @objc func zoomReset() { page?.zoomPercent = 100 }
    @objc func zoomIn() { page?.zoomPercent = min(500, (page?.zoomPercent ?? 100) + 10) }
    @objc func zoomOut() { page?.zoomPercent = max(25, (page?.zoomPercent ?? 100) - 10) }

    private func presentMenu(_ menu: NSMenu, from action: Action) {
        if let event = NSApp.currentEvent, event.window === window,
           event.type == .leftMouseUp || event.type == .leftMouseDown {
            let point = window.convertPoint(toScreen: event.locationInWindow)
            menu.popUp(positioning: nil, at: point, in: nil)
            return
        }
        let view = chrome.anchor(action)
        let point = view === chrome.stage
            ? NSPoint(x: view.bounds.midX - menu.size.width / 2, y: view.bounds.maxY - 24)
            : NSPoint(x: view.bounds.minX, y: view.isFlipped ? view.bounds.maxY : view.bounds.minY)
        menu.popUp(positioning: nil, at: point, in: view)
    }

    func tabMenu(_ id: UUID) -> NSMenu? {
        guard let tab = tabs.first(where: { $0.id == id }) else { return nil }
        let menu = NSMenu()
        menu.autoenablesItems = false
        func row(_ title: String, _ action: Action, enabled: Bool = true) {
            let entry = item(menu, title, #selector(contextTab(_:)))
            entry.representedObject = [id.uuidString, action.rawValue]
            entry.image = Design.icon(action.symbol, title)
            entry.isEnabled = enabled
        }
        row(tab.pinned ? "Unpin Tab" : "Pin Tab", .pin)
        row("Duplicate Tab", .duplicate, enabled: !tab.url.isEmpty)
        row(tab.page?.muted == true ? "Unmute Tab" : "Mute Tab", .mute, enabled: tab.page != nil)
        row(tab.sleeping ? "Wake Tab" : "Put Tab to Sleep…", .sleep, enabled: tab.sleeping || tab.page != nil)
        menu.addItem(.separator())
        row("Close Tab", .close)
        return menu
    }

    @objc private func contextTab(_ sender: NSMenuItem) {
        guard let values = sender.representedObject as? [String], values.count == 2,
              let action = Action(rawValue: values[1]),
              let tab = tabs.first(where: { $0.id.uuidString == values[0] }) else { return }
        switch action {
        case .pin: togglePin(tab); updateContent()
        case .duplicate: createTab(privateMode: tab.isPrivate, address: tab.url)
        case .sleep: sleepTab(tab)
        case .mute: tab.page?.muted.toggle(); update(tab)
        case .close: close(tab)
        default: break
        }
    }

    private func allTabsMenu() -> NSMenu {
        let menu = NSMenu()
        for tab in tabs {
            let entry = item(menu, String(tab.title.prefix(60)), #selector(pickTab(_:)))
            entry.image = Design.icon(tab.summary.symbol, tab.title)
            entry.representedObject = tab.id.uuidString
            entry.state = tab === current ? .on : .off
            entry.toolTip = tab.url
        }
        return menu
    }

    @objc private func pickTab(_ sender: NSMenuItem) {
        if let string = sender.representedObject as? String, let id = UUID(uuidString: string) { chooseTab(id) }
    }

    func showSiteSettings() {
        guard let page, let current, let url = Address.webURL(current.url), let host = url.host, page.failure == nil else {
            app.settings.present("Websites")
            return
        }
        let menu = NSMenu()
        menu.addItem(withTitle: host, action: nil, keyEquivalent: "")
        menu.addItem(withTitle: page.secure ? "Encrypted connection" : "Connection not verified", action: nil, keyEquivalent: "")
        menu.addItem(.separator())
        for option in WebsiteRule.allCases {
            let allowed = page.allows(option.rawValue)
            let title = option.title + (allowed ? "  ·  Allowed" : "  ·  Blocked")
            let list = NSMenu(title: title)
            menu.addItem(withTitle: title, action: nil, keyEquivalent: "").submenu = list
            for (name, value) in [("Use Default", 0), ("Allow", 1), ("Block", -1)] {
                let entry = item(list, name, #selector(changeRule(_:)))
                entry.tag = value
                entry.representedObject = [option.rawValue, current.url, current.id.uuidString]
            }
        }
        menu.addItem(.separator())
        item(menu, "Zoom In", #selector(zoomIn))
        item(menu, "Actual Size  ·  \(page.zoomPercent)%", #selector(zoomReset))
        item(menu, "Zoom Out", #selector(zoomOut))
        add(.mute, to: menu, shortcut: false)
        add(.share, to: menu, shortcut: false)
        add(.bookmark, to: menu, shortcut: false)
        presentMenu(menu, from: .site)
    }

    @objc private func changeRule(_ sender: NSMenuItem) {
        guard let values = sender.representedObject as? [String], values.count == 3,
              values[1] == current?.url, values[2] == current?.id.uuidString,
              WebsiteRule(rawValue: values[0]) != nil else { return }
        page?.setRule(values[0], value: sender.tag)
        page?.reload()
    }

    private func libraryMenu(_ action: Action) -> NSMenu {
        let menu = NSMenu()
        if action == .library {
            add(.bookmark, to: menu, shortcut: false)
            add(.privateTab, to: menu, shortcut: false)
            menu.addItem(.separator())
            for (name, section) in [("Bookmarks", Action.bookmarks), ("History", .history), ("Downloads", .downloads)] {
                menu.addItem(withTitle: name, action: nil, keyEquivalent: "").submenu = libraryMenu(section)
            }
        } else if action == .downloads {
            item(menu, "Open Downloads Folder", #selector(downloadFolder))
            for download in downloads {
                if let path = download.path {
                    item(menu, download.label, #selector(reveal(_:))).representedObject = path
                } else { menu.addItem(withTitle: download.label, action: nil, keyEquivalent: "") }
            }
        } else {
            let sites = action == .bookmarks ? library.bookmarks : library.history
            if sites.isEmpty { menu.addItem(withTitle: "Empty", action: nil, keyEquivalent: "") }
            for site in sites {
                let entry = item(menu, String(site.label.prefix(64)), #selector(openSite(_:)))
                entry.representedObject = site.url
                entry.toolTip = site.url
            }
            if action == .history && !sites.isEmpty {
                menu.addItem(.separator())
                item(menu, "Clear History…", #selector(clearHistory))
            }
        }
        return menu
    }

    @objc private func openSite(_ sender: NSMenuItem) {
        guard let value = sender.representedObject as? String, let url = Address.webURL(value) else { return }
        createTab(privateMode: current?.isPrivate == true, address: url.absoluteString)
    }

    @objc func clearHistory() {
        let alert = NSAlert()
        alert.messageText = "Clear Orbit history?"
        alert.informativeText = "This clears recent addresses and recently closed tabs. Site data and restored tabs are kept."
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Clear History")
        alert.beginSheetModal(for: window) { [weak self] result in
            if result == .alertSecondButtonReturn { self?.app.clearHistory() }
        }
    }

    @objc private func downloadFolder() {
        if let url = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func reveal(_ sender: NSMenuItem) {
        guard let path = sender.representedObject as? String, !path.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }

    @objc private func exportBookmarks() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Orbit Bookmarks.json"
        panel.begin { [weak self] result in
            guard let self, result == .OK, let url = panel.url else { return }
            do { try JSONEncoder().encode(self.library.bookmarks).write(to: url, options: .atomic) }
            catch { NSApp.presentError(error) }
        }
    }

    @objc private func importBookmarks() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.begin { [weak self] result in
            guard let self, result == .OK, let url = panel.url else { return }
            do {
                let sites = try JSONDecoder().decode([Site].self, from: Data(contentsOf: url))
                self.library.mergeBookmarks(sites)
                self.updateContent()
            } catch { NSApp.presentError(error) }
        }
    }

    private func showHelp() {
        let alert = NSAlert()
        alert.messageText = "Orbit Command Bar"
        alert.informativeText = "Enter an address or search. Type / to browse actions or ! to choose a search provider. Use ↑ and ↓ or Tab, then Return. Escape dismisses the bar.\n\n" +
            Provider.allCases.map { $0.bang + "   " + $0.rawValue }.joined(separator: "\n")
        alert.beginSheetModal(for: window)
    }
}
