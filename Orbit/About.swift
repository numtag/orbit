import AppKit

@MainActor
final class AboutController: NSObject, NSWindowDelegate {
    // OrbitApp creates the controller on the first click and reuses its window.
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 360, height: 340),
                          styleMask: [.titled, .closable, .fullSizeContentView],
                          backing: .buffered, defer: false)
    private let isDevelopment: Bool
    private let manifestURL: URL
    private let installed: EngineVersion?
    var hasVersionInfo: Bool { installed != nil }
    private let versionText: String
    private var check: Task<Void, Never>?
    let updateButton = NSButton(title: "Check for Engine Updates…", target: nil, action: nil)

    init(isDevelopment: Bool,
         manifestURL: URL = URL(string: "https://raw.githubusercontent.com/numtag/orbit/main/Engine/version.json")!) {
        self.manifestURL = manifestURL
        self.isDevelopment = isDevelopment
        let bundle = Bundle.main
        let version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
        let build = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—"
        let channel = bundle.object(forInfoDictionaryKey: "OrbitChannel") as? String ?? ""
        let release = channel.isEmpty ? version : version + " " + channel
        versionText = "Version \(release) (\(build)) · Apple Silicon"
        installed = bundle.url(forResource: "version", withExtension: "json")
            .flatMap { try? Data(contentsOf: $0) }
            .flatMap { EngineVersion(data: $0) }
        super.init()

        window.title = "About Orbit"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.delegate = self
        window.contentView = makeContent()
        window.center()
    }

    func present() { window.makeKeyAndOrderFront(nil) }

    // The window follows Orbit's appearance. Only the controls use Liquid Glass.
    private func makeContent() -> NSView {
        let background = NSVisualEffectView(frame: window.contentView?.bounds ?? .zero)
        background.material = .underWindowBackground
        background.blendingMode = .behindWindow

        let icon = NSImageView()
        icon.image = NSApp.applicationIconImage
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.setAccessibilityElement(false)
        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: 100),
            icon.heightAnchor.constraint(equalTo: icon.widthAnchor)
        ])

        let title = Design.label(isDevelopment ? "Orbit Development" : "Orbit", 26, .semibold)
        let version = Design.label(versionText, 13, color: .secondaryLabelColor)
        let chromium = Design.label("Chromium \(installed?.chromium ?? "unavailable")", 13)
        let cef = Design.label("CEF \(installed?.cef ?? "unavailable")", 13, color: .secondaryLabelColor)
        let stack = Design.stack([icon, title, version, chromium, cef, makeControls()],
                                 vertical: true, spacing: 4)
        stack.alignment = .centerX
        stack.setCustomSpacing(20, after: version)
        stack.setCustomSpacing(24, after: cef)
        stack.place(in: background)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: background.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: background.centerYAnchor, constant: -4)
        ])
        return background
    }

    private func makeControls() -> NSView {
        updateButton.target = self
        updateButton.action = #selector(checkForUpdates)
        updateButton.toolTip = "Compare this build with the tested engine on GitHub"
        let more = Design.button(OrbitIcons.more, "More options", self, #selector(showMore(_:)))

        func glassButton(_ button: NSButton, width: CGFloat) -> NSView {
            Design.styleGlassButton(button)
            let body = NSView()
            let glass = Design.glass(body)
            button.fill(body)
            NSLayoutConstraint.activate([
                glass.widthAnchor.constraint(equalToConstant: width),
                glass.heightAnchor.constraint(equalToConstant: Design.Metrics.glassHeight)
            ])
            return glass
        }

        return Design.stack([glassButton(updateButton, width: 208), glassButton(more, width: Design.Metrics.glassHeight)])
    }

    @objc private func showMore(_ sender: NSButton) {
        let menu = NSMenu()
        menu.addItem(withTitle: "Copy Version Info", action: #selector(copyInfo), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Diagnostics…", action: #selector(showDiagnostics), keyEquivalent: "").target = self
        menu.addItem(.separator())
        func link(_ title: String, _ url: URL?) {
            guard let url else { return }
            let item = menu.addItem(withTitle: title, action: #selector(openLink(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = url
        }
        link("Orbit on GitHub", URL(string: "https://github.com/numtag/orbit"))
        link("Chromium Credits", Bundle.main.url(forResource: "CEF-CREDITS", withExtension: "html"))
        link("CEF License", Bundle.main.url(forResource: "CEF-LICENSE", withExtension: "txt"))
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.maxY), in: sender)
    }

    @objc private func openLink(_ sender: NSMenuItem) {
        if let url = sender.representedObject as? URL { NSWorkspace.shared.open(url) }
    }

    private var versionInfo: String {
        var text = (isDevelopment ? "Orbit Development " : "Orbit ") + versionText
        if let installed { text += "\nChromium \(installed.chromium)\nCEF \(installed.cef)" }
        return text
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    @objc private func copyInfo() { copy(versionInfo) }

    // Keep this list explicit. No paths, environment, credentials or browsing data.
    var diagnostics: String {
        let system = ProcessInfo.processInfo
        let os = system.operatingSystemVersion
        let ram = system.physicalMemory / (1024 * 1024 * 1024)
        let minimum = Bundle.main.object(forInfoDictionaryKey: "LSMinimumSystemVersion") as? String ?? "—"
        let profile = isDevelopment ? "Xcode development" : "Regular"
        return """
        \(versionInfo)
        macOS \(os.majorVersion).\(os.minorVersion).\(os.patchVersion) · arm64 · \(ram) GiB RAM
        Minimum macOS \(minimum)
        Profile · \(profile)
        Reduce Motion · \(Design.allowsMotion ? "Off" : "On")
        """
    }

    @objc func showDiagnostics() {
        let report = diagnostics
        let sheet = NSAlert()
        sheet.messageText = "Orbit Diagnostics"
        sheet.informativeText = report + "\n\nCopy only the details above. Nothing is sent."
        sheet.addButton(withTitle: "Done")
        sheet.addButton(withTitle: "Copy Diagnostics")
        sheet.beginSheetModal(for: window) { [weak self] choice in
            if choice == .alertSecondButtonReturn { self?.copy(report) }
        }
    }

    // User-initiated, read-only check. Source builds must still be rebuilt locally.
    @objc private func checkForUpdates() {
        guard check == nil else { return }
        guard let installed else {
            report("Engine details unavailable", "Rebuild Orbit to include Engine/version.json.")
            return
        }
        updateButton.isEnabled = false
        updateButton.title = "Checking…"
        check = Task {
            let session = URLSession(configuration: .ephemeral)
            defer { session.invalidateAndCancel() }
            do {
                let request = URLRequest(url: manifestURL, timeoutInterval: 12)
                let (data, response) = try await session.data(for: request)
                guard (response as? HTTPURLResponse)?.statusCode == 200,
                      let latest = EngineVersion(data: data) else { throw URLError(.badServerResponse) }
                guard !Task.isCancelled else { return }
                if latest.isNewer(than: installed) {
                    report("Engine update available",
                           "Chromium \(latest.chromium) and CEF \(latest.cef) are available. Rebuild Orbit with the tested engine from the main branch.",
                           instructions: true)
                } else {
                    report("No newer engine on GitHub", "This copy uses Chromium \(installed.chromium) and CEF \(installed.cef).")
                }
            } catch {
                guard !Task.isCancelled else { return }
                report("Couldn’t check for updates", "Orbit couldn’t read the engine version on GitHub. Try again later.")
            }
            finishCheck()
        }
    }

    private func report(_ title: String, _ message: String, instructions: Bool = false) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: instructions ? "View Instructions" : "OK")
        if instructions { alert.addButton(withTitle: "Later") }
        alert.beginSheetModal(for: window) { result in
            if instructions, result == .alertFirstButtonReturn,
               let url = URL(string: "https://github.com/numtag/orbit#chromium-updates") {
                NSWorkspace.shared.open(url)
            }
        }
    }

    private func finishCheck() {
        check = nil
        updateButton.title = "Check for Engine Updates…"
        updateButton.isEnabled = true
    }

    func windowWillClose(_ notification: Notification) {
        check?.cancel()
        finishCheck()
    }
}
