import AppKit

// One copy of Engine/version.json ships with Orbit. GitHub publishes the same
// format, so we can compare the two without downloading a Chromium archive.
private struct EngineVersion {
    let cef: String
    let chromium: String

    init?(data: Data) {
        struct Pin: Decodable { let cef_version: String }
        guard let pin = try? JSONDecoder().decode(Pin.self, from: data) else { return nil }
        let parts = pin.cef_version.components(separatedBy: "+")
        guard parts.count == 3, parts[1].wholeMatch(of: #/g[0-9a-f]+/#) != nil,
              parts[2].hasPrefix("chromium-") else { return nil }
        cef = parts[0]
        chromium = String(parts[2].dropFirst("chromium-".count))
        guard cef.wholeMatch(of: #/[0-9]+\.[0-9]+\.[0-9]+/#) != nil,
              chromium.wholeMatch(of: #/[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+/#) != nil else { return nil }
    }

    func isNewer(than other: EngineVersion) -> Bool {
        let result = chromium.compare(other.chromium, options: .numeric)
        if result != .orderedSame { return result == .orderedDescending }
        return cef.compare(other.cef, options: .numeric) == .orderedDescending
    }
}

@MainActor
final class AboutController: NSObject, NSWindowDelegate {
    // OrbitApp creates the controller on the first click and reuses its window.
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 360, height: 340),
                          styleMask: [.titled, .closable, .fullSizeContentView],
                          backing: .buffered, defer: false)
    private let isDevelopment: Bool
    private let installed: EngineVersion?
    var hasVersionInfo: Bool { installed != nil }
    private let versionText: String
    private var check: Task<Void, Never>?
    private let updateButton = NSButton(title: "Check for Engine Updates…", target: nil, action: nil)

    init(isDevelopment: Bool) {
        self.isDevelopment = isDevelopment
        let bundle = Bundle.main
        let version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
        let build = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—"
        versionText = "Version \(version) (\(build)) · Apple Silicon"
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
        let more = Design.button("ellipsis", "More options", self, #selector(showMore(_:)))

        func glassButton(_ button: NSButton, width: CGFloat) -> NSView {
            Design.styleGlassButton(button)
            let body = NSView()
            let glass = Design.glass(body, radius: 18)
            button.fill(body)
            NSLayoutConstraint.activate([
                glass.widthAnchor.constraint(equalToConstant: width),
                glass.heightAnchor.constraint(equalToConstant: 36)
            ])
            return glass
        }

        return Design.stack([glassButton(updateButton, width: 208), glassButton(more, width: 36)])
    }

    @objc private func showMore(_ sender: NSButton) {
        let menu = NSMenu()
        menu.addItem(withTitle: "Copy Version Info", action: #selector(copyInfo), keyEquivalent: "").target = self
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

    @objc private func copyInfo() {
        var text = (isDevelopment ? "Orbit Development " : "Orbit ") + versionText
        if let installed { text += "\nChromium \(installed.chromium)\nCEF \(installed.cef)" }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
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
                let address = "https://raw.githubusercontent.com/numtag/orbit/main/Engine/version.json"
                guard let url = URL(string: address) else { throw URLError(.badURL) }
                let request = URLRequest(url: url, timeoutInterval: 12)
                let (data, response) = try await session.data(for: request)
                guard (response as? HTTPURLResponse)?.statusCode == 200,
                      let latest = EngineVersion(data: data) else { throw URLError(.badServerResponse) }
                guard !Task.isCancelled else { return }
                if latest.isNewer(than: installed) {
                    report("Engine update available",
                           "Chromium \(latest.chromium) and CEF \(latest.cef) are available. Pull the latest source and rebuild Orbit.",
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
