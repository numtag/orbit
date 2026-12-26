import AppKit

extension NSView {
    func place(in parent: NSView) {
        translatesAutoresizingMaskIntoConstraints = false
        parent.addSubview(self)
    }

    func fill(_ parent: NSView, inset: CGFloat = 0) {
        place(in: parent)
        NSLayoutConstraint.activate([
            leadingAnchor.constraint(equalTo: parent.leadingAnchor, constant: inset),
            trailingAnchor.constraint(equalTo: parent.trailingAnchor, constant: -inset),
            topAnchor.constraint(equalTo: parent.topAnchor, constant: inset),
            bottomAnchor.constraint(equalTo: parent.bottomAnchor, constant: -inset)
        ])
    }
}

@MainActor
enum Design {
    // Change native symbols in OrbitIcons. Their weight and motion live here.
    static let symbolWeight: NSFont.Weight = .light

    enum Motion {
        static let reloadSpeed = 2.5
        static let progressDuration = 0.16
        static let completionFade = 0.26
    }

    enum Metrics {
        static let glassHeight: CGFloat = 36
        static let addressHeight: CGFloat = 34
        static let addressButton: CGFloat = 28
        static let searchHeight: CGFloat = 50
        static let resultHeight: CGFloat = 34
    }

    static var allowsMotion: Bool { !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    static func icon(_ name: String, _ label: String, size: CGFloat = 14) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: label)?
            .withSymbolConfiguration(.init(pointSize: size, weight: symbolWeight))
    }

    static func button(_ symbol: String, _ label: String, _ owner: AnyObject, _ action: Selector,
                       size: CGFloat = 14) -> NSButton {
        let button = NSButton(title: "", target: owner, action: action)
        button.imagePosition = .imageOnly
        button.image = icon(symbol, label, size: size)
        button.bezelStyle = .accessoryBarAction
        button.showsBorderOnlyWhileMouseInside = true
        button.toolTip = label
        button.setAccessibilityLabel(label)
        return button
    }

    static func glass(_ content: NSView, radius: CGFloat = Metrics.glassHeight / 2) -> NSGlassEffectView {
        let view = NSGlassEffectView()
        view.cornerRadius = radius
        view.contentView = content
        return view
    }

    static func label(_ text: String, _ size: CGFloat = 13, _ weight: NSFont.Weight = .regular,
                      color: NSColor = .labelColor) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: size, weight: weight)
        label.textColor = color
        label.lineBreakMode = .byTruncatingTail
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return label
    }

    static func stack(_ views: [NSView], vertical: Bool = false, spacing: CGFloat = 8) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = vertical ? .vertical : .horizontal
        stack.alignment = vertical ? .leading : .centerY
        stack.spacing = spacing
        return stack
    }

    static func setSymbol(_ button: NSButton, _ symbol: String, _ title: String) {
        button.image = icon(symbol, title)
        button.toolTip = title
        button.setAccessibilityLabel(title)
    }

    // Accessory bar buttons dim their image outside a toolbar until hover.
    // The enclosing glass already supplies the bezel for these controls.
    static func styleGlassButton(_ button: NSButton) {
        button.showsBorderOnlyWhileMouseInside = false
        button.bezelStyle = .push
        button.isBordered = false
        button.contentTintColor = .labelColor
    }

    static func rowButton(_ action: Action, owner: Browser, size: CGFloat = 15) -> NSButton {
        let item = button(action.symbol, action.title, owner, #selector(Browser.buttonAction(_:)), size: size)
        item.identifier = NSUserInterfaceItemIdentifier(action.rawValue)
        item.widthAnchor.constraint(equalToConstant: 32).isActive = true
        item.heightAnchor.constraint(equalToConstant: 30).isActive = true
        return item
    }
}

final class BrowserWindow: NSWindow {
    weak var browser: Browser?
    private var frameBeforeFill: NSRect?

    func toggleDesktopFill() {
        guard !styleMask.contains(.fullScreen), let screen else { return }
        let area = screen.visibleFrame
        let filled = abs(frame.width - area.width) < 2 && abs(frame.height - area.height) < 2
        if filled {
            let previous = frameBeforeFill ?? area.insetBy(dx: area.width * 0.08, dy: area.height * 0.08)
            frameBeforeFill = nil
            setFrame(constrainFrameRect(previous, to: screen), display: true, animate: false)
        } else {
            frameBeforeFill = frame
            setFrame(area, display: true, animate: false)
        }
    }

    override func sendEvent(_ event: NSEvent) {
        if let browser, attachedSheet == nil {
            switch event.type {
            case .otherMouseDown where event.buttonNumber == 3 || event.buttonNumber == 4:
                browser.perform(event.buttonNumber == 3 ? .back : .forward)
                return
            case .swipe where abs(event.deltaX) > abs(event.deltaY):
                browser.perform(event.deltaX > 0 ? .back : .forward)
                return
            case .keyDown where event.keyCode == 53:
                if browser.chrome.escape() { return }
            case .leftMouseDown where event.clickCount == 2 && browser.chrome.sideMode:
                let point = event.locationInWindow
                let sidebar = browser.chrome.sidebar.view
                if point.y >= frame.height - 48, point.x > 88, point.x < sidebar.bounds.width - 58 {
                    toggleDesktopFill()
                    return
                }
                browser.chrome.commands.outsideClick(event)
            case .leftMouseDown, .rightMouseDown:
                browser.chrome.commands.outsideClick(event)
            default: break
            }
        }
        super.sendEvent(event)
    }

    // Let menu key equivalents reach Orbit before a focused Chromium child handles them.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if attachedSheet == nil, event.type == .keyDown,
           !event.modifierFlags.intersection([.command, .control]).isEmpty,
           NSApp.mainMenu?.performKeyEquivalent(with: event) == true { return true }
        return super.performKeyEquivalent(with: event)
    }
}
