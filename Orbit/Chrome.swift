import AppKit
import QuartzCore

extension NSView {
    func fill(_ parent: NSView, inset: CGFloat = 0) {
        translatesAutoresizingMaskIntoConstraints = false
        parent.addSubview(self)
        NSLayoutConstraint.activate([
            leadingAnchor.constraint(equalTo: parent.leadingAnchor, constant: inset),
            trailingAnchor.constraint(equalTo: parent.trailingAnchor, constant: -inset),
            topAnchor.constraint(equalTo: parent.topAnchor, constant: inset),
            bottomAnchor.constraint(equalTo: parent.bottomAnchor, constant: -inset)
        ])
    }

    func round(_ radius: CGFloat) {
        wantsLayer = true
        layer?.cornerCurve = .continuous
        layer?.cornerRadius = radius
        layer?.masksToBounds = true
    }
}

@MainActor
enum Design {
    static func icon(_ name: String, _ label: String) -> NSImage {
        let image = NSImage(systemSymbolName: name, accessibilityDescription: label)
            ?? NSImage(named: NSImage.applicationIconName)!
        return image.withSymbolConfiguration(.init(pointSize: 14, weight: .medium)) ?? image
    }

    static func button(_ symbol: String, _ label: String, _ action: Selector) -> NSButton {
        let button = NSButton(image: icon(symbol, label), target: nil, action: action)
        button.isBordered = false
        button.toolTip = label
        button.setAccessibilityLabel(label)
        button.widthAnchor.constraint(equalToConstant: 30).isActive = true
        button.heightAnchor.constraint(equalToConstant: 30).isActive = true
        return button
    }
}

private final class OrbitMark: NSView {
    override func draw(_ dirtyRect: NSRect) {
        let ring = NSBezierPath(ovalIn: bounds.insetBy(dx: 10, dy: 10))
        ring.lineWidth = 2
        NSColor.controlAccentColor.withAlphaComponent(0.38).setStroke()
        ring.stroke()
        NSColor.controlAccentColor.setFill()
        NSBezierPath(ovalIn: NSRect(x: 59, y: 58, width: 12, height: 12)).fill()
        NSGradient(starting: .systemTeal, ending: .systemIndigo)?
            .draw(in: NSBezierPath(ovalIn: bounds.insetBy(dx: 23, dy: 23)), angle: -60)
    }
}

private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

final class Chrome: NSVisualEffectView {
    let address = NSTextField()
    let back = Design.button("chevron.left", "Back", #selector(Browser.back))
    let forward = Design.button("chevron.right", "Forward", #selector(Browser.forward))
    let reload = Design.button("arrow.clockwise", "Reload", #selector(Browser.refresh))
    let sleep = Design.button("moon", "Put Tab to Sleep", #selector(Browser.sleepTab))
    let pages = NSView()
    let sidebar = NSVisualEffectView()
    let rows = NSStackView()
    let message = NSStackView()
    let headline = NSTextField(labelWithString: "Orbit")
    let detail = NSTextField(labelWithString: "")
    let primary = NSButton(title: "Search the web", target: nil, action: #selector(Browser.primaryAction))
    private let location = NSImageView()
    private var sideOffset: NSLayoutConstraint!

    init(owner: Browser) {
        super.init(frame: NSRect(x: 0, y: 0, width: 1150, height: 740))
        material = .underWindowBackground
        blendingMode = .behindWindow
        wantsLayer = true
        let toggle = Design.button("sidebar.left", "Toggle Sidebar", #selector(Browser.toggleSidebar))
        let add = Design.button("plus", "New Tab", #selector(Browser.newTab))
        for control in [toggle, back, forward, reload, add, sleep, primary] {
            control.target = owner
        }

        address.isBordered = false
        address.focusRingType = .none
        address.drawsBackground = false
        address.font = .systemFont(ofSize: 14)
        address.placeholderString = "Search or enter address"
        address.setAccessibilityLabel("Search or enter address")
        address.cell?.usesSingleLineMode = true
        address.cell?.isScrollable = true
        address.lineBreakMode = .byTruncatingTail
        address.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        address.target = owner
        address.action = #selector(Browser.submit)
        address.delegate = owner
        location.image = Design.icon("magnifyingglass", "Search")
        location.widthAnchor.constraint(equalToConstant: 20).isActive = true
        let field = NSStackView(views: [location, address, reload])
        field.edgeInsets = NSEdgeInsets(top: 3, left: 12, bottom: 3, right: 5)
        field.alignment = .centerY
        let capsule: NSView
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView()
            glass.cornerRadius = 18
            glass.contentView = field
            capsule = glass
        } else {
            let background = NSVisualEffectView()
            background.material = .contentBackground
            background.round(18)
            field.fill(background)
            capsule = background
        }
        capsule.heightAnchor.constraint(equalToConstant: 36).isActive = true
        capsule.widthAnchor.constraint(greaterThanOrEqualToConstant: 280).isActive = true
        let bar = NSStackView(views: [toggle, back, forward, capsule, sleep, add])
        bar.alignment = .centerY
        bar.spacing = 8
        bar.setCustomSpacing(16, after: forward)
        bar.setCustomSpacing(16, after: capsule)
        bar.translatesAutoresizingMaskIntoConstraints = false
        addSubview(bar)

        sidebar.material = .sidebar
        sidebar.round(16)
        sidebar.translatesAutoresizingMaskIntoConstraints = false
        addSubview(sidebar)
        sideOffset = sidebar.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10)
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.fill(sidebar, inset: 8)
        let list = FlippedView()
        list.translatesAutoresizingMaskIntoConstraints = false
        scroll.documentView = list
        rows.orientation = .vertical
        rows.alignment = .leading
        rows.spacing = 4
        rows.fill(list)
        let clip = scroll.contentView
        pages.round(16)
        pages.translatesAutoresizingMaskIntoConstraints = false
        addSubview(pages)

        NSLayoutConstraint.activate([
            list.topAnchor.constraint(equalTo: clip.topAnchor),
            list.leadingAnchor.constraint(equalTo: clip.leadingAnchor),
            list.widthAnchor.constraint(equalTo: clip.widthAnchor),
            bar.topAnchor.constraint(equalTo: topAnchor, constant: 5),
            bar.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            bar.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            sideOffset, sidebar.widthAnchor.constraint(equalToConstant: 218),
            sidebar.topAnchor.constraint(equalTo: bar.bottomAnchor, constant: 12),
            sidebar.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -10),
            pages.leadingAnchor.constraint(equalTo: sidebar.trailingAnchor, constant: 10),
            pages.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            pages.topAnchor.constraint(equalTo: sidebar.topAnchor),
            pages.bottomAnchor.constraint(equalTo: sidebar.bottomAnchor)
        ])

        let mark = OrbitMark(frame: .zero)
        mark.widthAnchor.constraint(equalToConstant: 84).isActive = true
        mark.heightAnchor.constraint(equalToConstant: 84).isActive = true
        headline.font = .systemFont(ofSize: 32, weight: .semibold)
        detail.textColor = .secondaryLabelColor
        detail.lineBreakMode = .byTruncatingMiddle
        detail.widthAnchor.constraint(lessThanOrEqualToConstant: 370).isActive = true
        primary.bezelStyle = .rounded
        primary.controlSize = .large
        message.orientation = .vertical
        message.alignment = .centerX
        message.spacing = 10
        for item in [mark, headline, detail, primary] { message.addArrangedSubview(item) }
        message.setCustomSpacing(20, after: detail)
        message.translatesAutoresizingMaskIntoConstraints = false
        pages.addSubview(message)
        NSLayoutConstraint.activate([
            message.centerXAnchor.constraint(equalTo: pages.centerXAnchor),
            message.centerYAnchor.constraint(equalTo: pages.centerYAnchor, constant: -24)
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    func toggle() {
        sidebar.isHidden.toggle()
        // Move the sidebar outside the content area without shrinking its rows.
        sideOffset.constant = sidebar.isHidden ? -218 : 10
    }

    func showLocation(_ url: String, loading: Bool) {
        let symbol = url.isEmpty ? "magnifyingglass" : "globe"
        location.image = Design.icon(symbol, url.isEmpty ? "Search" : "Website")
        let label = loading ? "Stop" : "Reload"
        reload.image = Design.icon(loading ? "xmark" : "arrow.clockwise", label)
        reload.toolTip = label
        reload.setAccessibilityLabel(label)
        if address.currentEditor() == nil { address.stringValue = url }
    }
}
