import AppKit

@MainActor
private final class Actions: NSObject, ControlActions {
    var chosen: NSButton?
    var closed: NSButton?
    var shortcut: NSButton?

    func choose(_ sender: NSButton) { chosen = sender }
    func closeRow(_ sender: NSButton) { closed = sender }
    func openShortcut(_ sender: NSButton) { shortcut = sender }
}

// Exercise the actual AppKit controls independently of the CEF process.
@main
struct AppKitChecks {
    @MainActor
    static func main() {
        _ = NSApplication.shared
        let owner = Actions()
        let rows = NSStackView()
        rows.orientation = .vertical
        let glass: NSGlassEffectView = Design.glass(rows, radius: 24)
        precondition(glass.contentView === rows && glass.cornerRadius == 24)

        let first = TabRow(owner: owner)
        let second = TabRow(owner: owner)
        rows.addArrangedSubview(first)
        rows.addArrangedSubview(second)
        first.update(title: "First", url: "https://example.org", symbol: "globe")
        let icon = first.label.image
        first.selected = true
        first.update(title: "Updated", url: "https://example.org/page", symbol: "globe")
        precondition(icon != nil && first.label.image === icon)
        precondition(first.label.title.hasSuffix("Updated") && first.label.toolTip == "https://example.org/page")
        first.selected = false
        second.selected = true
        second.update(title: "Second", url: "", symbol: "moon.zzz")
        precondition(second.label.image != nil && second.close.image != nil)
        first.removeFromSuperview()
        precondition(rows.arrangedSubviews.count == 1 && rows.arrangedSubviews.first === second)
        precondition(second.label.sendAction(second.label.action, to: second.label.target))
        precondition(second.close.sendAction(second.close.action, to: second.close.target))
        precondition(owner.chosen === second.label && owner.closed === second.close)

        for shortcut in Shortcut.allCases {
            let button = ShortcutButton(shortcut, owner: owner)
            precondition(button.image != nil && button.tag == shortcut.rawValue)
            precondition(button.sendAction(button.action, to: button.target))
            precondition(owner.shortcut === button)
        }
        print("AppKit glass, tab control reuse, actions and shortcut symbols passed")
    }
}
