import AppKit
import Security

// CEF creates the NSApplication and invokes both callbacks on the main thread.
var application: OrbitApp?
let environment = ProcessInfo.processInfo.environment
let smokePort = environment["ORBIT_SMOKE_PORT"].flatMap { UInt16($0) }
let root: URL
if environment["ORBIT_SMOKE_PORT"] != nil || environment["ORBIT_SMOKE_ROOT"] != nil || environment["ORBIT_CAPTURE_MODE"] != nil {
    // Refuse to run a test against the user's real library or Chromium profile.
    guard smokePort != nil, let path = environment["ORBIT_SMOKE_ROOT"], path.hasPrefix("/"),
          !FileManager.default.fileExists(atPath: path) else { exit(1) }
    root = URL(fileURLWithPath: path, isDirectory: true)
} else {
    root = OrbitProfile.standardRoot
}

do {
    let profile = try OrbitProfile(root: root)
    let library = try Library(profile: profile) { error in
        DispatchQueue.main.async { NSApp.presentError(error) }
    }
    // Each test owns a unique, disposable item. Never inspect a user's real key.
    let testService = smokePort.map { _ in "Orbit UI Test " + UUID().uuidString }
    let result = OrbitRun(profile.chromium.path, testService ?? "Orbit Safe Storage", {
        MainActor.assumeIsolated {
            let controller = OrbitApp(library: library, smokePort: smokePort)
            application = controller
            controller.start()
        }
    }, {
        MainActor.assumeIsolated { application?.quit() }
    })
    if let testService {
        let item: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: testService,
            kSecAttrAccount: "Orbit"
        ]
        let status = SecItemDelete(item as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            NSLog("Disposable Keychain cleanup failed (%d)", status)
            exit(1)
        }
        print(status == errSecSuccess ? "Removed isolated Orbit test key" : "No test key was created")
    }
    // Only reveal the folder after CefShutdown has released the live profile.
    if result == 0 && application?.resetOnExit == true && smokePort == nil {
        try FileManager.default.trashItem(at: profile.root, resultingItemURL: nil)
    } else if result == 0 && application?.showDataOnExit == true {
        NSWorkspace.shared.activateFileViewerSelecting([profile.root])
    }
    exit(result)
} catch {
    _ = NSApplication.shared
    NSApp.presentError(error)
    exit(1)
}
