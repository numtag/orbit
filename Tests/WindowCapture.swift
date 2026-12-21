import AppKit
import ScreenCaptureKit

@MainActor
struct WindowCapture {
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

    func save(_ window: NSWindow, scene: String) async throws {
        window.contentView?.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        // Give WindowServer and the Chromium compositor time to present.
        try await Task.sleep(for: .seconds(1))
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
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        guard let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
            throw CaptureError.encoding
        }
        let url = directory.appendingPathComponent("orbit-\(scene)-\(mode).png")
        try png.write(to: url, options: .atomic)
        print("Captured \(url.lastPathComponent) (\(image.width) × \(image.height))")
    }

    enum CaptureError: Error { case missingWindow, encoding, pageTimeout }
}
