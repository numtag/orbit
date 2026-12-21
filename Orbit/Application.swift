import AppKit

// Own the shared profile and app lifetime independently of individual windows.
@MainActor
final class OrbitApp: NSObject, NSApplicationDelegate {
    let library: Library
    let smokePort: UInt16?
    private(set) var windows: [Browser] = []
    private(set) var quitting = false
    private(set) var showDataOnExit = false
    private(set) var resetOnExit = false
    private var parked: Browser?
    weak var lastMain: Browser?
    lazy var settings = SettingsController(app: self)
    var active: Browser? { windows.first(where: { $0.window.isMainWindow }) ?? lastMain ?? windows.last ?? parked }

    init(library: Library, smokePort: UInt16?) {
        self.library = library
        self.smokePort = smokePort
        super.init()
    }

    func start() {
        NSApp.setActivationPolicy(.regular)
        NSApp.delegate = self
        applyAppearance()
        applyWebDefaults()
        if library.preferences.restore, let session = library.session, !session.tabs.isEmpty {
            let groups = Dictionary(grouping: session.tabs) { $0.windowIndex ?? 0 }
            for index in groups.keys.sorted().reversed() {
                guard let sites = groups[index] else { continue }
                let selected = sites.firstIndex { $0.selected == true } ?? (index == 0 ? session.selected : 0)
                open(sites: sites, selected: selected)
            }
        } else {
            newWindow()
        }
        NSApp.activate()
    }

    func applyAppearance() {
        switch library.appearance {
        case 1: NSApp.appearance = NSAppearance(named: .aqua)
        case 2: NSApp.appearance = NSAppearance(named: .darkAqua)
        default: NSApp.appearance = nil
        }
    }

    func applyWebDefaults() {
        let prefs = library.preferences
        OrbitSetDefaults(prefs.allowScripts, prefs.loadImages, prefs.allowSound, prefs.allowCookies)
    }

    @objc func newWindow() { open() }
    @objc func privateWindow() { open(privateMode: true) }

    private func open(sites: [Site] = [], selected: Int = 0, privateMode: Bool = false) {
        guard !quitting else { return }
        let browser = Browser(app: self, privateWindow: privateMode)
        let previous = active?.window.frame
        windows.append(browser)
        browser.start(sites: sites, selected: selected, previous: previous)
        parked = nil
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if windows.isEmpty { newWindow() }
        return true
    }

    @objc func showSettings() { settings.present() }

    private func saveSession() {
        guard library.preferences.restore else { library.save([], selected: 0); return }
        var sites: [Site] = []
        let first = active
        let ordered = windows.filter { $0 === first } + windows.filter { $0 !== first }
        var index = 0
        for browser in ordered {
            let items = browser.sessionTabs(index: index)
            if !items.isEmpty {
                sites.append(contentsOf: items)
                index += 1
            }
        }
        library.save(sites, selected: sites.firstIndex(where: { $0.selected == true }) ?? 0)
    }

    func closeWindow(_ browser: Browser) {
        if windows.count == 1 { saveSession() }
        browser.closeAll()
    }

    func finished(_ browser: Browser) {
        browser.window.orderOut(nil)
        browser.window.delegate = nil
        browser.window.browser = nil
        windows.removeAll { $0 === browser }
        if lastMain === browser { lastMain = nil }
        if quitting {
            if windows.isEmpty { finish() }
            else { windows.last?.closeAll() }
        } else if windows.isEmpty {
            parked = browser
            browser.installMenus()
        } else {
            active?.installMenus()
        }
    }

    @discardableResult
    func clearHistory() -> Bool {
        guard library.clearHistory() else { return false }
        windows.forEach { $0.forgetClosedTabs() }
        parked?.forgetClosedTabs()
        return true
    }

    func cancelled() {
        quitting = false
        showDataOnExit = false
        resetOnExit = false
    }

    @objc func quitAndShowData() {
        showDataOnExit = true
        quit()
    }

    func resetAndQuit() {
        resetOnExit = true
        quit()
    }

    @objc func quit() {
        guard !quitting else { return }
        quitting = true
        if windows.isEmpty { finish(); return }
        saveSession()
        windows.last?.closeAll()
    }

    private func finish() {
        if library.preferences.clearHistoryOnQuit { library.clearHistory() }
        OrbitFinish()
    }
}
