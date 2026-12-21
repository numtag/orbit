import AppKit

@main
struct AppKitChecks {
    @MainActor
    static func main() {
        _ = NSApplication.shared
        for action in Action.allCases {
            precondition(NSImage(systemSymbolName: action.symbol, accessibilityDescription: nil) != nil,
                         "Missing SF Symbol for \(action.title)")
        }
        let bar = NSGlassEffectView()
        bar.contentView = NSTextField()
        precondition(bar.contentView is NSTextField)
        print("AppKit glass and action symbols passed")
    }
}
