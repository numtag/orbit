import AppKit

enum WebsiteRule: String, CaseIterable {
    case scripts, images, sound, cookies

    var title: String {
        switch self {
        case .scripts: "JavaScript"
        case .images: "Images"
        case .sound: "Sound"
        case .cookies: "Cookies"
        }
    }

    var preference: WritableKeyPath<Preferences, Bool> {
        switch self {
        case .scripts: \.allowScripts
        case .images: \.loadImages
        case .sound: \.allowSound
        case .cookies: \.allowCookies
        }
    }
}

private final class SettingsWindow: NSWindow {
    var recording: ((NSEvent) -> Void)?
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if let recording, event.type == .keyDown {
            recording(event)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func sendEvent(_ event: NSEvent) {
        if let recording, event.type == .keyDown {
            recording(event)
            return
        }
        super.sendEvent(event)
    }
}

@MainActor
final class SettingsController: NSObject, NSToolbarDelegate, NSWindowDelegate {
    private unowned let app: OrbitApp
    private let window = SettingsWindow(contentRect: NSRect(x: 0, y: 0, width: 580, height: 410),
                                        styleMask: [.titled, .closable], backing: .buffered, defer: false)
    #if ORBIT_SCREENSHOTS
    var captureWindow: NSWindow { window }
    #endif
    private let toolbar = NSToolbar(identifier: "Orbit.Settings")
    private var sections = [
        ("General", OrbitIcons.settings), ("Appearance", OrbitIcons.appearance),
        ("Tabs", OrbitIcons.allTabs), ("Websites", OrbitIcons.website), ("Pages", OrbitIcons.pages),
        ("Shortcuts", OrbitIcons.shortcuts), ("Data", OrbitIcons.data)
    ]
    private var library: Library { app.library }
    private var preferences: Preferences { library.preferences }
    private var section = "General"
    private var handlers: [(NSControl) -> Void] = []
    private var recordButton: NSButton?
    private let shortcutNote = Design.label("", 12, color: .secondaryLabelColor)
    private let dataStatus = Design.label("", 12, color: .secondaryLabelColor)
    private var measureTask: Task<Void, Never>?

    init(app: OrbitApp) {
        self.app = app
        super.init()
        if app.library.profile.isDevelopment {
            sections.append(("Playground", OrbitIcons.playground))
            window.setContentSize(NSSize(width: 720, height: 450))
        }
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.delegate = self
        toolbar.delegate = self
        toolbar.displayMode = .iconAndLabel
        toolbar.allowsDisplayModeCustomization = false
        window.toolbarStyle = .preference
        window.toolbar = toolbar
        window.center()
    }

    func present(_ name: String? = nil) {
        let target = name ?? section
        guard sections.contains(where: { $0.0 == target }) else { return }
        toolbar.selectedItemIdentifier = ToolbarID(target)
        build(target)
        window.makeKeyAndOrderFront(nil)
    }

    func windowDidResignKey(_ notification: Notification) { stopRecording() }
    func windowWillClose(_ notification: Notification) {
        stopRecording()
        measureTask?.cancel()
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [ToolbarID] {
        sections.map { ToolbarID($0.0) }
    }
    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [ToolbarID] { toolbarAllowedItemIdentifiers(toolbar) }
    func toolbarSelectableItemIdentifiers(_ toolbar: NSToolbar) -> [ToolbarID] { toolbarAllowedItemIdentifiers(toolbar) }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier id: ToolbarID,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        guard let section = sections.first(where: { $0.0 == id.rawValue }) else { return nil }
        let item = NSToolbarItem(itemIdentifier: id)
        item.label = section.0
        item.image = Design.icon(section.1, section.0, size: 19)
        item.target = self
        item.action = #selector(selectSection(_:))
        return item
    }

    @objc private func selectSection(_ sender: NSToolbarItem) { build(sender.itemIdentifier.rawValue) }

    private func bind(_ control: NSControl, _ action: @escaping (NSControl) -> Void) {
        control.target = self
        control.action = #selector(changed(_:))
        control.tag = handlers.count
        handlers.append(action)
    }
    @objc private func changed(_ sender: NSControl) {
        if handlers.indices.contains(sender.tag) { handlers[sender.tag](sender) }
    }

    private func toggle(_ title: String, _ key: WritableKeyPath<Preferences, Bool>) -> NSButton {
        let button = NSButton(checkboxWithTitle: title, target: nil, action: nil)
        button.state = preferences[keyPath: key] ? .on : .off
        bind(button) { [weak self] control in
            guard let self, let button = control as? NSButton else { return }
            self.library.change { $0[keyPath: key] = button.state == .on }
            button.state = self.preferences[keyPath: key] ? .on : .off
            if key == \.restore && button.state == .off { self.library.save([], selected: 0) }
            if WebsiteRule.allCases.contains(where: { $0.preference == key }) { self.app.applyWebDefaults() }
            for browser in self.app.windows {
                for tab in browser.tabs { tab.page?.blockPopups = self.preferences.blockPopups }
                browser.updateContent()
            }
        }
        return button
    }

    private func picker(_ values: [String], index: Int, _ select: @escaping (Int) -> Void) -> NSPopUpButton {
        let control = NSPopUpButton()
        control.addItems(withTitles: values)
        control.selectItem(at: values.indices.contains(index) ? index : 0)
        bind(control) { control in
            if let picker = control as? NSPopUpButton { select(picker.indexOfSelectedItem) }
        }
        return control
    }

    private func button(_ title: String, _ action: @escaping () -> Void) -> NSButton {
        let control = NSButton(title: title, target: nil, action: nil)
        bind(control) { _ in action() }
        return control
    }

    private func note(_ text: String) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: text)
        label.font = .systemFont(ofSize: 12)
        label.textColor = .secondaryLabelColor
        label.preferredMaxLayoutWidth = 342
        label.widthAnchor.constraint(equalToConstant: 342).isActive = true
        return label
    }

    private func build(_ section: String) {
        stopRecording()
        measureTask?.cancel()
        handlers.removeAll()
        self.section = section
        window.title = library.profile.isDevelopment ? section + " — Orbit Development" : section
        let body = NSView()
        window.contentView = body
        let grid = NSGridView()
        grid.rowSpacing = 14
        grid.columnSpacing = 14
        func row(_ title: String, _ value: NSView) {
            let heading = Design.label(title, 13, .medium)
            let entry = grid.addRow(with: [heading, value])
            entry.yPlacement = .center
            if let control = value as? NSPopUpButton { control.setAccessibilityLabel(title) }
        }

        switch section {
        case "General":
            let providers = Provider.allCases
            row("Search engine", picker(providers.map(\.rawValue), index: providers.firstIndex(of: preferences.provider) ?? 0) {
                [weak self] i in self?.library.change { $0.provider = providers[i] }
            })
            row("Suggestions", toggle("Show local suggestions while typing", \.localSuggestions))
            row("", note("Only open tabs, your bookmarks and your history are searched. Private tabs only suggest other private tabs."))
            row("Command Bar", note("Type / for commands or ! for a search shortcut. Use the arrow keys and Return to choose a result."))
            row("Downloads", button("Show Downloads Folder") {
                if let url = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first {
                    NSWorkspace.shared.open(url)
                }
            })
            row("", note("Orbit asks where to save each download. Downloads are kept separately from the browser profile."))
        case "Appearance":
            row("Appearance", picker(["System", "Light", "Dark"], index: library.appearance) { [weak self] mode in
                self?.library.setAppearance(mode)
                self?.app.applyAppearance()
            })
            row("Tab layout", picker(["Compact", "Sidebar"], index: preferences.sidebar ? 1 : 0) { [weak self] i in
                self?.library.change { $0.sidebar = i == 1 }
                self?.app.windows.forEach { $0.chrome.applyLayoutFromSettings() }
            })
            row("Address", toggle("Show the entire web address", \.showFullURL))
            row("New tabs", toggle("Show search and favorite links", \.showStart))
            row("Toolbar", button("Customize Toolbar…") { [weak self] in
                guard let self else { return }
                self.window.orderOut(nil)
                if self.app.windows.isEmpty { self.app.newWindow() }
                self.app.active?.chrome.customize()
            })
            row("", note("Full Mode hides window controls without leaving the desktop. Press Escape to restore your layout."))
        case "Tabs":
            row("On startup", toggle("Restore regular windows and tabs", \.restore))
            row("", note("Only selected tabs load. Sleeping tabs wait for you to wake them. Private tabs are always discarded."))
            row("Links", toggle("Open Command-clicked links in the background", \.backgroundLinks))
            row("", note("Background links use no renderer until selected. Drag tabs to reorder them, or Control-click for more actions."))
            row("Memory", note("Put a tab to sleep to release its Chromium page. Orbit asks before discarding unsaved work and page history."))
        case "Websites":
            let zoom = [50, 75, 90, 100, 110, 125, 150, 175, 200]
            row("Default zoom", picker(zoom.map { "\($0)%" }, index: zoom.firstIndex(of: preferences.zoom) ?? 3) {
                [weak self] i in self?.library.change { $0.zoom = zoom[i] }
            })
            for rule in WebsiteRule.allCases {
                row(rule.title, toggle("Allow by default", rule.preference))
            }
            row("Pop-ups", toggle("Block requested pop-up windows too", \.blockPopups))
            row("", note("Defaults apply to regular pages. Reload open sites for changes to take effect. Site Settings can override each default. Unsolicited pop-ups are always blocked."))
        case "Pages":
            func textPicker(_ sizes: [Int], _ key: WritableKeyPath<PageOptions, Int>) -> NSPopUpButton {
                let labels = sizes.map { $0 == 0 ? "Browser Default" : "\($0) px" }
                let index = sizes.firstIndex(of: preferences.pages[keyPath: key]) ?? 0
                return picker(labels, index: index) { [weak self] i in
                    self?.library.change { $0.pages[keyPath: key] = sizes[i] }
                }
            }
            row("Font size", textPicker([0, 12, 14, 16, 18, 20, 24], \.fontSize))
            row("Minimum size", textPicker([0, 8, 10, 12, 14, 16, 18], \.minimumSize))
            row("Fonts", toggle("Load web fonts from remote servers", \.pages.remoteFonts))
            row("Storage", toggle("Allow localStorage for websites", \.pages.localStorage))
            row("Graphics", toggle("Allow WebGL", \.pages.webGL))
            row("Keyboard", toggle("Use Tab to focus links", \.pages.tabToLinks))
            row("", note("These settings apply to new and reawakened pages. Restricting storage, fonts or graphics may affect some sites."))
            row("Link preview", toggle("Show the address when hovering over a link", \.pages.previewLinks))
        case "Playground":
            guard library.profile.isDevelopment else { return }
            let checkout = library.profile.root.deletingLastPathComponent()
            Playground(checkout: checkout).fill(body)
            return
        case "Shortcuts":
            buildShortcuts(body)
            return
        default:
            row(library.profile.isDevelopment ? "Development profile" : "Profile", button("Show in Finder") { [weak self] in
                if let self { NSWorkspace.shared.activateFileViewerSelecting([self.library.profile.root]) }
            })
            row("", dataStatus)
            row("History", toggle("Remember visited pages", \.keepHistory))
            row("", toggle("Clear Orbit history when I quit", \.clearHistoryOnQuit))
            row("", button("Clear History…") { [weak self] in self?.confirm(.history) })
            row("Websites", Design.stack([
                button("Clear Cookies…") { [weak self] in self?.confirm(.cookies) },
                button("Clear HTTP Cache…") { [weak self] in self?.confirm(.cache) }
            ]))
            row("Keychain", button("Show Keychain Details…") { [weak self] in self?.explainKeychain() })
            row("Reset", button("Move Profile to Trash and Quit…") { [weak self] in self?.confirm(.reset) })
            row("", note("Downloads and the Keychain item stay separate. Keep the key if you might restore the profile."))
            measureSize()
        }
        grid.column(at: 0).xPlacement = .trailing
        grid.column(at: 1).xPlacement = .leading
        grid.place(in: body)
        NSLayoutConstraint.activate([
            grid.topAnchor.constraint(equalTo: body.topAnchor, constant: 32),
            grid.centerXAnchor.constraint(equalTo: body.centerXAnchor)
        ])
    }

    private func buildShortcuts(_ body: NSView) {
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.place(in: body)
        let list = Design.stack([], vertical: true, spacing: 8)
        for action in Action.allCases {
            let record = NSButton(title: preferences.binding(action)?.label ?? "Add Shortcut", target: nil, action: nil)
            record.identifier = NSUserInterfaceItemIdentifier("shortcut." + action.rawValue)
            record.setAccessibilityLabel("Shortcut for " + action.title)
            record.widthAnchor.constraint(equalToConstant: 150).isActive = true
            bind(record) { [weak self] sender in
                if let button = sender as? NSButton { self?.record(action, in: button) }
            }
            let name = Design.label(action.title)
            name.widthAnchor.constraint(equalToConstant: 292).isActive = true
            list.addArrangedSubview(Design.stack([name, record], spacing: 20))
        }
        let document = FlippedList()
        document.translatesAutoresizingMaskIntoConstraints = false
        scroll.documentView = document
        list.fill(document, inset: 8)
        let reset = button("Restore Defaults") { [weak self] in
            self?.library.change { $0.shortcuts = [:] }
            self?.app.refreshMenus()
            self?.build("Shortcuts")
        }
        reset.place(in: body)
        shortcutNote.stringValue = "Select a shortcut to record new keys."
        shortcutNote.place(in: body)
        NSLayoutConstraint.activate([
            document.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
            document.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
            document.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: body.leadingAnchor, constant: 38),
            scroll.trailingAnchor.constraint(equalTo: body.trailingAnchor, constant: -38),
            scroll.topAnchor.constraint(equalTo: body.topAnchor, constant: 16),
            scroll.bottomAnchor.constraint(equalTo: reset.topAnchor, constant: -14),
            reset.trailingAnchor.constraint(equalTo: body.trailingAnchor, constant: -38),
            reset.bottomAnchor.constraint(equalTo: body.bottomAnchor, constant: -20),
            shortcutNote.leadingAnchor.constraint(equalTo: scroll.leadingAnchor),
            shortcutNote.trailingAnchor.constraint(lessThanOrEqualTo: reset.leadingAnchor, constant: -8),
            shortcutNote.centerYAnchor.constraint(equalTo: reset.centerYAnchor)
        ])
    }

    private func stopRecording() {
        window.recording = nil
        if let recordButton {
            let action = Action.allCases[recordButton.tag]
            recordButton.title = preferences.binding(action)?.label ?? "Add Shortcut"
            self.recordButton = nil
        }
    }

    private func record(_ action: Action, in button: NSButton) {
        stopRecording()
        recordButton = button
        button.title = "Press keys…"
        shortcutNote.stringValue = "Use ⌘ or ⌃ with a key. Delete resets. Esc cancels."
        window.recording = { [weak self] event in
            guard let self else { return }
            if event.keyCode == 53 {
                self.stopRecording()
                self.shortcutNote.stringValue = "Recording cancelled."
                return
            }
            if event.keyCode == 51 || event.keyCode == 117 {
                if let original = action.shortcut,
                   let conflict = self.preferences.conflict(for: original, except: action) {
                    self.shortcutNote.stringValue = "Already used by " + conflict
                    NSSound.beep()
                    return
                }
                self.library.change { $0.shortcuts.removeValue(forKey: action.rawValue) }
                self.stopRecording()
                self.app.refreshMenus()
                self.shortcutNote.stringValue = "Restored " + action.title
                return
            }
            guard let binding = KeyBinding(event: event) else { NSSound.beep(); return }
            if let existing = self.preferences.conflict(for: binding, except: action) {
                self.shortcutNote.stringValue = "Already used by " + existing
                NSSound.beep()
                return
            }
            self.library.change { $0.shortcuts[action.rawValue] = binding }
            self.stopRecording()
            self.app.refreshMenus()
            self.shortcutNote.stringValue = action.title + "    " + binding.label
        }
    }

    private func explainKeychain() {
        let alert = NSAlert()
        let service = library.profile.keychainService
        alert.messageText = service
        alert.informativeText = """
        In Keychain Access, select the login keychain and search for “\(service)” with account “Orbit”.

        Keep this item to read your encrypted site data. Only delete it after quitting Orbit and permanently retiring the profile. Leave Chromium Safe Storage in place for other apps.
        """
        alert.addButton(withTitle: "Done")
        let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.keychainaccess")
        if appURL != nil { alert.addButton(withTitle: "Open Keychain Access") }
        alert.beginSheetModal(for: window) { response in
            if response == .alertSecondButtonReturn, let appURL {
                NSWorkspace.shared.openApplication(at: appURL, configuration: .init())
            }
        }
    }

    private enum Cleanup: String {
        case history = "Clear Orbit history?"
        case cache = "Clear the HTTP cache?"
        case cookies = "Clear cookies for regular websites?"
        case reset = "Move the entire Orbit profile to Trash?"
        var detail: String {
            switch self {
            case .history: "This clears recent addresses and recently closed tabs. Bookmarks, restored tabs and site data stay."
            case .cache: "Pages may need to download their content again."
            case .cookies: "You may be signed out of websites. Other site storage stays in the profile."
            case .reset: "Orbit will quit and move your bookmarks, settings, tabs and all website data to the Trash. Save your work first. Downloads outside the profile stay in place."
            }
        }
    }

    private func confirm(_ kind: Cleanup) {
        let alert = NSAlert()
        alert.messageText = kind == .reset && library.profile.isDevelopment
            ? "Move this Xcode development profile to Trash?" : kind.rawValue
        alert.informativeText = kind.detail
        if kind == .reset {
            alert.informativeText += "\n\n" + library.profile.root.path
        }
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: kind == .reset ? "Move to Trash and Quit" : "Clear").hasDestructiveAction = true
        alert.beginSheetModal(for: window) { [weak self] response in
            guard let self, response == .alertSecondButtonReturn else { return }
            self.measureTask?.cancel()
            switch kind {
            case .history:
                self.dataStatus.stringValue = self.app.clearHistory() ? "History cleared" : "Couldn’t clear history"
            case .cache:
                self.dataStatus.stringValue = "Clearing HTTP cache…"
                OrbitClearCache { [weak self] in self?.dataStatus.stringValue = "HTTP cache cleared" }
            case .cookies:
                self.dataStatus.stringValue = "Clearing cookies…"
                OrbitClearCookies { [weak self] count in
                    self?.dataStatus.stringValue = count < 0 ? "Couldn’t clear cookies" : "Removed \(count) cookies"
                }
            case .reset:
                self.window.orderOut(nil)
                self.app.resetAndQuit()
            }
        }
    }

    private func measureSize() {
        let root = library.profile.root
        dataStatus.stringValue = "Measuring profile…"
        let measurement = Task.detached(priority: .utility) {
            let keys: Set<URLResourceKey> = [.fileSizeKey, .isRegularFileKey]
            let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: Array(keys))
            var bytes: Int64 = 0
            while !Task.isCancelled, let url = files?.nextObject() as? URL {
                let attrs = try? url.resourceValues(forKeys: keys)
                if attrs?.isRegularFile == true { bytes += Int64(attrs?.fileSize ?? 0) }
            }
            return bytes
        }
        measureTask = Task { [weak self] in
            // Leaving Data also stops the actual disk scan.
            let size = await withTaskCancellationHandler {
                await measurement.value
            } onCancel: {
                measurement.cancel()
            }
            guard !Task.isCancelled else { return }
            self?.dataStatus.stringValue = ByteCountFormatter.string(fromByteCount: size, countStyle: .file) + " in the Orbit profile"
        }
    }
}

private final class FlippedList: NSView {
    override var isFlipped: Bool { true }
}
