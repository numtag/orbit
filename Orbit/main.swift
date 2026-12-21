import AppKit

// CEF creates the NSApplication and invokes both callbacks on the main thread.
var browser: Browser?
let result = OrbitRun({
    MainActor.assumeIsolated {
        let controller = Browser()
        browser = controller
        controller.start()
    }
}, {
    MainActor.assumeIsolated { browser?.quit() }
})
exit(result)
