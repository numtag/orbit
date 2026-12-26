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
        let controls = [OrbitIcons.workspace, OrbitIcons.stop, OrbitIcons.pinned, OrbitIcons.muted,
                        OrbitIcons.asleep, OrbitIcons.loading, OrbitIcons.blank, OrbitIcons.website,
                        OrbitIcons.insecure, OrbitIcons.privateMode, OrbitIcons.more, OrbitIcons.appearance,
                        OrbitIcons.pages, OrbitIcons.shortcuts, OrbitIcons.data, OrbitIcons.playground]
        for symbol in controls {
            precondition(NSImage(systemSymbolName: symbol, accessibilityDescription: nil) != nil,
                         "Missing SF Symbol \(symbol)")
        }
        let bar = NSGlassEffectView()
        bar.contentView = NSTextField()
        precondition(bar.contentView is NSTextField)
        print("AppKit glass and action symbols passed")
    }
}
