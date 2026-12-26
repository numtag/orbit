import AppKit
import Security

// CEF creates the NSApplication and invokes both callbacks on the main thread.
var application: OrbitApp?

do {
    let profile = try OrbitProfile(environment: ProcessInfo.processInfo.environment)
    let smokePort = profile.smokePort
    let library = try Library(profile: profile) { error in
        DispatchQueue.main.async { NSApp.presentError(error) }
    }
    let result = OrbitRun(profile.chromium.path, profile.keychainService, {
        MainActor.assumeIsolated {
            let controller = OrbitApp(library: library, smokePort: smokePort)
            application = controller
            controller.start()
        }
    }, {
        MainActor.assumeIsolated { application?.quit() }
    })
    // A hosted test creates its own temporary keychain and checks that this
    // exact service exists inside it before removing the entire keychain.
    if smokePort != nil, ProcessInfo.processInfo.environment["ORBIT_SMOKE_CI_KEYCHAIN"] == "1" {
        print("ORBIT_TEST_SERVICE=\(profile.keychainService)")
    } else if smokePort != nil {
        // Local tests only clean up their own randomly named item.
        let item: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: profile.keychainService,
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
} catch OrbitProfile.LaunchError.invalidTest {
    NSLog("Refusing to run without an isolated Orbit test profile.")
    exit(1)
} catch {
    _ = NSApplication.shared
    NSApp.presentError(error)
    exit(1)
}
