import AppKit

// CEF creates the NSApplication and invokes both callbacks on the main thread.
var browser: Browser?
let environment = ProcessInfo.processInfo.environment
let smokePort = environment["ORBIT_SMOKE_PORT"].flatMap { UInt16($0) }
#if ORBIT_TEST_HOST
guard smokePort != nil else { exit(1) }
#endif
let root: URL
if environment["ORBIT_SMOKE_PORT"] != nil {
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
    let result = OrbitRun(profile.chromium.path, {
        MainActor.assumeIsolated {
            let controller = Browser(library: library, smokePort: smokePort)
            browser = controller
            controller.start()
        }
    }, {
        MainActor.assumeIsolated { browser?.quit() }
    })
    // Only reveal the folder after CefShutdown has released the live profile.
    if result == 0 && browser?.showDataOnExit == true {
        NSWorkspace.shared.activateFileViewerSelecting([profile.root])
    }
    exit(result)
} catch {
    _ = NSApplication.shared
    NSApp.presentError(error)
    exit(1)
}
