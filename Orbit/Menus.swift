import AppKit

extension Browser {
    func installMenus() {
        let main = NSMenu()
        func menu(_ title: String) -> NSMenu {
            let item = main.addItem(withTitle: title, action: nil, keyEquivalent: "")
            let submenu = NSMenu(title: title)
            item.submenu = submenu
            return submenu
        }
        func add(_ menu: NSMenu, _ name: String, _ selector: Selector, _ key: String,
                 _ modifiers: NSEvent.ModifierFlags = .command) {
            let item = menu.addItem(withTitle: name, action: selector, keyEquivalent: key)
            item.target = self
            item.keyEquivalentModifierMask = modifiers
        }
        let app = menu("Orbit")
        app.addItem(withTitle: "About Orbit", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: "Hide Orbit", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        add(app, "Quit Orbit", #selector(quit), "q")

        let file = menu("File")
        add(file, "New Tab", #selector(newTab), "t")
        add(file, "Close Tab", #selector(closeTab), "w")
        add(file, "Put Tab to Sleep…", #selector(sleepTab), "s", [.command, .shift])

        add(file, "New Private Tab", #selector(privateTab), "p", [.command, .shift])
        let libraryMenu = menu("Library")
        add(libraryMenu, "Bookmark or Remove Page", #selector(bookmark), "d")
        add(libraryMenu, "Show Library", #selector(showLibrary), "b", [.command, .shift])
        let edit = menu("Edit")
        for (title, action, key) in [
            ("Undo", "undo:", "z"), ("Redo", "redo:", "Z"), ("Cut", "cut:", "x"),
            ("Copy", "copy:", "c"), ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a")
        ] {
            edit.addItem(withTitle: title, action: NSSelectorFromString(action), keyEquivalent: key)
        }
        let view = menu("View")
        add(view, "Toggle Sidebar", #selector(toggleSidebar), "s", [.command, .control])
        add(view, "Reload or Stop", #selector(refresh), "r")
        let go = menu("Go")
        add(go, "Open Location", #selector(focusAddress), "l")
        add(go, "Back", #selector(back), "[")
        add(go, "Forward", #selector(forward), "]")
        add(go, "Next Tab", #selector(nextTab), "\t", .control)
        add(go, "Previous Tab", #selector(previousTab), "\t", [.control, .shift])
        let windows = menu("Window")
        windows.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        NSApp.windowsMenu = windows
        NSApp.mainMenu = main
    }
}

extension Browser {
    private static let modes = ["System", "Light", "Dark"]
    private static let preference = "OrbitAppearance"

    func applyAppearance() {
        switch UserDefaults.standard.integer(forKey: Self.preference) {
        case 1: NSApp.appearance = NSAppearance(named: .aqua)
        case 2: NSApp.appearance = NSAppearance(named: .darkAqua)
        default: NSApp.appearance = nil
        }
    }

    private func appearanceMenu() -> NSMenu {
        let menu = NSMenu(title: "Appearance")
        let selected = UserDefaults.standard.integer(forKey: Self.preference)
        for (index, name) in Self.modes.enumerated() {
            let item = menu.addItem(withTitle: name, action: #selector(changeAppearance(_:)), keyEquivalent: "")
            item.target = self
            item.tag = index
            item.state = selected == index ? .on : .off
        }
        return menu
    }

    @objc func showAppearance(_ sender: NSButton) {
        appearanceMenu().popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.maxY), in: sender)
    }

    @objc private func changeAppearance(_ sender: NSMenuItem) {
        UserDefaults.standard.set(sender.tag, forKey: Self.preference)
        applyAppearance()
    }
}
