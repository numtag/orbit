import AppKit
import ScreenCaptureKit

@MainActor
struct WindowCapture {
    enum Scene: String {
        case compact, general, about
        case sidebarCommands = "sidebar-commands"
    }

    let mode: String
    let directory: URL

    init?() {
        let env = ProcessInfo.processInfo.environment
        guard let mode = env["ORBIT_CAPTURE_MODE"], ["light", "dark"].contains(mode),
              let path = env["ORBIT_CAPTURE_DIR"] else { return nil }
        self.mode = mode
        directory = URL(fileURLWithPath: path, isDirectory: true)
        NSApp.appearance = NSAppearance(named: mode == "dark" ? .darkAqua : .aqua)
    }

    func save(_ window: NSWindow, scene: Scene) async throws {
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        window.contentView?.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        // Give WindowServer and the Chromium compositor time to present.
        try await Task.sleep(for: .seconds(1))
        print("Window \(scene) key=\(window.isKeyWindow) active=\(NSApp.isActive)")
        let content = try await SCShareableContent.currentProcess
        guard let target = content.windows.first(where: { Int($0.windowID) == window.windowNumber }) else {
            throw CaptureError.missingWindow
        }
        let config = SCStreamConfiguration()
        config.width = Int(window.frame.width * window.backingScaleFactor)
        config.height = Int(window.frame.height * window.backingScaleFactor)
        config.ignoreShadowsSingleWindow = true
        config.showsCursor = false
        let filter = SCContentFilter(desktopIndependentWindow: target)
        for attempt in 1...12 {
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            let bitmap = NSBitmapImageRep(cgImage: image)
            if (scene == .compact || scene == .sidebarCommands) && !hasPageContent(bitmap) {
                print("Waiting for Chromium to paint \(scene), attempt \(attempt)")
                try await Task.sleep(for: .milliseconds(350))
                continue
            }
            guard let png = bitmap.representation(using: .png, properties: [:]) else {
                throw CaptureError.encoding
            }
            let url = directory.appendingPathComponent("orbit-\(scene.rawValue)-\(mode).png")
            try png.write(to: url, options: .atomic)
            print("Captured \(url.lastPathComponent) (\(image.width) × \(image.height))")
            return
        }
        throw CaptureError.pageTimeout
    }

    // A load callback can arrive before the composited frame after a tab switch.
    // Sample the center of the page or Command Bar, away from the window chrome.
    private func hasPageContent(_ bitmap: NSBitmapImageRep) -> Bool {
        var low: CGFloat = 1
        var high: CGFloat = 0
        for x in stride(from: 44, through: 72, by: 2) {
            for y in stride(from: 26, through: 74, by: 2) {
                guard let color = bitmap.colorAt(x: bitmap.pixelsWide * x / 100,
                                                 y: bitmap.pixelsHigh * y / 100)?.usingColorSpace(.sRGB)
                else { continue }
                let value = (color.redComponent + color.greenComponent + color.blueComponent) / 3
                low = min(low, value)
                high = max(high, value)
            }
        }
        return high - low > 0.18
    }

    enum CaptureError: Error { case missingWindow, encoding, pageTimeout }
}
