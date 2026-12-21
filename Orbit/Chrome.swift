import AppKit
import QuartzCore

private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

final class Chrome: NSView {
    let address = NSTextField()
    let search = NSTextField()
    let searchBox = NSView()
    let back = Design.button("chevron.left", "Back", #selector(Browser.back))
    let forward = Design.button("chevron.right", "Forward", #selector(Browser.forward))
    let reload = Design.button("arrow.clockwise", "Reload", #selector(Browser.refresh))
    let sleep = Design.button("moon", "Put Tab to Sleep", #selector(Browser.sleepTab))
    let libraryButton = Design.button("books.vertical", "Library", #selector(Browser.showLibrary))
    let share = Design.button("square.and.arrow.up", "Share Page", #selector(Browser.sharePage))
    let pages = NSView()
    let rows = NSStackView()
    let count = NSTextField(labelWithString: "1")
    let message = NSStackView()
    let headline = NSTextField(labelWithString: "Orbit")
    let detail = NSTextField(labelWithString: "")
    let primary = NSButton(title: "", target: nil, action: #selector(Browser.primaryAction))
    let shortcuts = NSStackView()
    private let location = NSImageView()
    private var locationSymbol = ""
    private var loading = false
    private let sidebarContent = NSView()
    private lazy var sidebar = Design.glass(sidebarContent, radius: 24)
    private var sideOffset: NSLayoutConstraint!
    private let sideWidth: CGFloat = 216
    private let margin: CGFloat = 12
    private var collapsed = false

    init(owner: Browser) {
        super.init(frame: NSRect(x: 0, y: 0, width: 1150, height: 740))
        wantsLayer = true
        Aurora(frame: bounds).fill(self)
        buildToolbar(owner)
        buildSidebar(owner)
        pages.round(24)
        pages.place(in: self)
        NSLayoutConstraint.activate([
            pages.leadingAnchor.constraint(equalTo: sidebar.trailingAnchor, constant: margin),
            pages.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -margin),
            pages.topAnchor.constraint(equalTo: sidebar.topAnchor),
            pages.bottomAnchor.constraint(equalTo: sidebar.bottomAnchor)
        ])
        buildWelcome(owner)
    }

    required init?(coder: NSCoder) { fatalError() }

    private func buildToolbar(_ owner: Browser) {
        let toggle = Design.button("sidebar.left", "Toggle Sidebar", #selector(Browser.toggleSidebar))
        let add = Design.button("plus", "New Tab", #selector(Browser.newTab), size: 17)
        for control in [toggle, back, forward, reload, sleep, share, libraryButton, add] { control.target = owner }

        func group(_ controls: [NSButton], tint: NSColor? = nil) -> NSGlassEffectView {
            let content = NSView()
            for (index, button) in controls.enumerated() {
                button.place(in: content)
                NSLayoutConstraint.activate([
                    button.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 3 + CGFloat(index * 36)),
                    button.centerYAnchor.constraint(equalTo: content.centerYAnchor),
                    button.widthAnchor.constraint(equalToConstant: 36),
                    button.heightAnchor.constraint(equalToConstant: 36)
                ])
            }
            let surface = Design.glass(content, radius: 21, tint: tint)
            surface.place(in: self)
            NSLayoutConstraint.activate([
                surface.widthAnchor.constraint(equalToConstant: CGFloat(controls.count * 36 + 6)),
                surface.heightAnchor.constraint(equalToConstant: 42),
                surface.topAnchor.constraint(equalTo: topAnchor, constant: 12)
            ])
            return surface
        }
        let left = group([toggle, back, forward])
        let right = group([libraryButton, sleep, share])
        let plus = group([add], tint: .systemBlue)
        add.contentTintColor = .white

        for input in [address, search] {
            input.isBordered = false
            input.focusRingType = .none
            input.drawsBackground = false
            input.font = .systemFont(ofSize: input === address ? 14 : 16)
            input.placeholderString = input === address ? "Search or enter address" : "Search the web"
            input.setAccessibilityLabel(input.placeholderString)
            input.cell?.usesSingleLineMode = true
            input.cell?.isScrollable = true
            input.lineBreakMode = .byTruncatingTail
            input.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            input.target = owner
            input.delegate = owner
        }
        address.action = #selector(Browser.submit)
        search.action = #selector(Browser.submitSearch)
        location.contentTintColor = .secondaryLabelColor
        let field = NSView()
        location.place(in: field)
        address.place(in: field)
        reload.place(in: field)
        let capsule = Design.glass(field, radius: 21)
        capsule.place(in: self)
        // Balance the address field on the window, leaving room for native traffic lights.
        NSLayoutConstraint.activate([
            left.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 90),
            plus.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -margin),
            right.trailingAnchor.constraint(equalTo: plus.leadingAnchor, constant: -10),
            capsule.centerXAnchor.constraint(equalTo: centerXAnchor),
            capsule.centerYAnchor.constraint(equalTo: left.centerYAnchor),
            capsule.heightAnchor.constraint(equalToConstant: 42),
            capsule.leadingAnchor.constraint(equalTo: left.trailingAnchor, constant: 16),
            location.leadingAnchor.constraint(equalTo: field.leadingAnchor, constant: 15),
            location.centerYAnchor.constraint(equalTo: field.centerYAnchor),
            location.widthAnchor.constraint(equalToConstant: 18),
            address.leadingAnchor.constraint(equalTo: location.trailingAnchor, constant: 9),
            address.centerYAnchor.constraint(equalTo: field.centerYAnchor),
            address.trailingAnchor.constraint(equalTo: reload.leadingAnchor, constant: -4),
            reload.centerYAnchor.constraint(equalTo: field.centerYAnchor),
            reload.trailingAnchor.constraint(equalTo: field.trailingAnchor, constant: -5),
            reload.widthAnchor.constraint(equalToConstant: 32),
            reload.heightAnchor.constraint(equalToConstant: 34)
        ])
    }

    private func buildSidebar(_ owner: Browser) {
        sidebar.place(in: self)
        sideOffset = sidebar.leadingAnchor.constraint(equalTo: leadingAnchor, constant: margin)
        let title = NSTextField(labelWithString: "Tabs")
        title.font = Design.font(21, .bold)
        title.place(in: sidebarContent)
        count.font = Design.font(13, .semibold)
        count.textColor = .secondaryLabelColor
        count.place(in: sidebarContent)

        let appearance = NSButton(title: "  Appearance", target: owner, action: #selector(Browser.showAppearance(_:)))
        appearance.image = Design.icon("circle.lefthalf.filled", "Appearance")
        appearance.imagePosition = .imageLeading
        appearance.isBordered = false
        appearance.font = .systemFont(ofSize: 13, weight: .medium)
        appearance.alignment = .left
        appearance.place(in: sidebarContent)
        let arrows = NSImageView(image: Design.icon("chevron.up.chevron.down", "Choose", size: 11))
        arrows.contentTintColor = .secondaryLabelColor
        arrows.place(in: sidebarContent)
        let separator = NSBox()
        separator.boxType = .separator
        separator.place(in: sidebarContent)
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.place(in: sidebarContent)
        let list = FlippedView()
        list.translatesAutoresizingMaskIntoConstraints = false
        scroll.documentView = list
        rows.orientation = .vertical
        rows.alignment = .leading
        rows.spacing = 6
        rows.fill(list)
        let clip = scroll.contentView
        NSLayoutConstraint.activate([
            sideOffset, sidebar.widthAnchor.constraint(equalToConstant: sideWidth),
            sidebar.topAnchor.constraint(equalTo: topAnchor, constant: 66),
            sidebar.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -margin),
            title.topAnchor.constraint(equalTo: sidebarContent.topAnchor, constant: 17),
            title.leadingAnchor.constraint(equalTo: sidebarContent.leadingAnchor, constant: 19),
            count.centerYAnchor.constraint(equalTo: title.centerYAnchor),
            count.trailingAnchor.constraint(equalTo: sidebarContent.trailingAnchor, constant: -21),
            scroll.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 14),
            scroll.leadingAnchor.constraint(equalTo: sidebarContent.leadingAnchor, constant: 10),
            scroll.trailingAnchor.constraint(equalTo: sidebarContent.trailingAnchor, constant: -10),
            scroll.bottomAnchor.constraint(equalTo: separator.topAnchor, constant: -10),
            list.topAnchor.constraint(equalTo: clip.topAnchor),
            list.leadingAnchor.constraint(equalTo: clip.leadingAnchor),
            list.widthAnchor.constraint(equalTo: clip.widthAnchor),
            separator.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: count.trailingAnchor),
            separator.bottomAnchor.constraint(equalTo: appearance.topAnchor, constant: -6),
            appearance.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            appearance.trailingAnchor.constraint(equalTo: count.trailingAnchor),
            appearance.heightAnchor.constraint(equalToConstant: 36),
            appearance.bottomAnchor.constraint(equalTo: sidebarContent.bottomAnchor, constant: -10),
            arrows.centerYAnchor.constraint(equalTo: appearance.centerYAnchor),
            arrows.trailingAnchor.constraint(equalTo: appearance.trailingAnchor)
        ])
    }

    private func buildWelcome(_ owner: Browser) {
        let mark = OrbitMark(frame: .zero)
        mark.widthAnchor.constraint(equalToConstant: 112).isActive = true
        mark.heightAnchor.constraint(equalToConstant: 112).isActive = true
        headline.font = Design.font(42, .bold)
        detail.textColor = .secondaryLabelColor
        detail.lineBreakMode = .byTruncatingMiddle
        detail.widthAnchor.constraint(lessThanOrEqualToConstant: 370).isActive = true
        primary.isBordered = false
        primary.font = .systemFont(ofSize: 15, weight: .medium)
        primary.target = owner
        let holder = NSView()
        primary.fill(holder)
        searchBox.fill(holder)
        let lens = NSImageView(image: Design.icon("magnifyingglass", "Search", size: 17))
        lens.contentTintColor = .secondaryLabelColor
        lens.place(in: searchBox)
        search.place(in: searchBox)
        let go = Design.button("arrow.up.circle.fill", "Go", #selector(Browser.submitSearch), size: 25)
        go.target = owner
        go.contentTintColor = .systemBlue
        go.place(in: searchBox)
        NSLayoutConstraint.activate([
            lens.leadingAnchor.constraint(equalTo: searchBox.leadingAnchor, constant: 18),
            lens.centerYAnchor.constraint(equalTo: searchBox.centerYAnchor),
            lens.widthAnchor.constraint(equalToConstant: 20),
            search.leadingAnchor.constraint(equalTo: lens.trailingAnchor, constant: 10),
            search.centerYAnchor.constraint(equalTo: searchBox.centerYAnchor),
            search.trailingAnchor.constraint(equalTo: go.leadingAnchor, constant: -6),
            go.widthAnchor.constraint(equalToConstant: 40),
            go.heightAnchor.constraint(equalToConstant: 40),
            go.trailingAnchor.constraint(equalTo: searchBox.trailingAnchor, constant: -6),
            go.centerYAnchor.constraint(equalTo: searchBox.centerYAnchor)
        ])
        let action = Design.glass(holder, radius: 25)
        action.heightAnchor.constraint(equalToConstant: 50).isActive = true
        let actionWidth = action.widthAnchor.constraint(equalToConstant: 440)
        actionWidth.priority = .defaultHigh
        actionWidth.isActive = true
        shortcuts.orientation = .horizontal
        shortcuts.spacing = 8
        for shortcut in Shortcut.allCases {
            shortcuts.addArrangedSubview(ShortcutButton(shortcut, owner: owner))
        }
        message.orientation = .vertical
        message.alignment = .centerX
        message.spacing = 12
        for item in [mark, headline, detail, action, shortcuts] { message.addArrangedSubview(item) }
        message.setCustomSpacing(0, after: mark)
        message.setCustomSpacing(22, after: headline)
        message.setCustomSpacing(28, after: action)
        message.place(in: pages)
        action.widthAnchor.constraint(lessThanOrEqualTo: pages.widthAnchor, constant: -36).isActive = true
        NSLayoutConstraint.activate([
            message.centerXAnchor.constraint(equalTo: pages.centerXAnchor),
            message.centerYAnchor.constraint(equalTo: pages.centerYAnchor, constant: -8)
        ])
    }

    func toggle() {
        collapsed.toggle()
        let offset = collapsed ? -sideWidth : margin
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            sideOffset.constant = offset
        } else {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.22
                context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                sideOffset.animator().constant = offset
            }
        }
    }

    func showLocation(_ url: String, loading: Bool, isPrivate: Bool) {
        let symbol = isPrivate ? "lock.fill" : url.isEmpty ? "magnifyingglass" : "globe"
        if symbol != locationSymbol {
            locationSymbol = symbol
            location.contentTintColor = isPrivate ? .systemPurple : .secondaryLabelColor
            location.image = Design.icon(symbol, isPrivate ? "Private" : url.isEmpty ? "Search" : "Website")
            let prompt = isPrivate ? "Private search or address" : "Search or enter address"
            address.placeholderString = prompt
            address.setAccessibilityLabel(prompt)
        }
        if self.loading != loading {
            self.loading = loading
            let label = loading ? "Stop" : "Reload"
            reload.image = Design.icon(loading ? "xmark" : "arrow.clockwise", label)
            reload.toolTip = label
            reload.setAccessibilityLabel(label)
        }
        if address.currentEditor() == nil && address.stringValue != url { address.stringValue = url }
    }
}

final class TabRow: NSView {
    let label: NSButton
    let close = Design.button("xmark", "Close Tab", #selector(Browser.closeRow(_:)), size: 11)
    private var currentSymbol = ""
    var selected = false {
        didSet {
            guard selected != oldValue else { return }
            label.font = .systemFont(ofSize: 13, weight: selected ? .semibold : .regular)
            label.contentTintColor = selected ? .systemBlue : .secondaryLabelColor
            needsDisplay = true
        }
    }

    init(owner: Browser) {
        label = NSButton(title: "", target: owner, action: #selector(Browser.choose(_:)))
        super.init(frame: .zero)
        label.isBordered = false
        label.alignment = .left
        label.imagePosition = .imageLeading
        label.font = .systemFont(ofSize: 13)
        label.lineBreakMode = .byTruncatingTail
        label.contentTintColor = .secondaryLabelColor
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        label.place(in: self)
        close.target = owner
        close.contentTintColor = .secondaryLabelColor
        close.place(in: self)
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 42),
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 11),
            label.trailingAnchor.constraint(equalTo: close.leadingAnchor),
            label.topAnchor.constraint(equalTo: topAnchor),
            label.bottomAnchor.constraint(equalTo: bottomAnchor),
            close.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            close.widthAnchor.constraint(equalToConstant: 30),
            close.heightAnchor.constraint(equalToConstant: 30),
            close.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    func update(title: String, url: String, symbol: String) {
        let text = "  " + title
        if label.title != text {
            label.title = text
            label.setAccessibilityLabel(title)
        }
        if label.toolTip != url { label.toolTip = url }
        if currentSymbol != symbol {
            currentSymbol = symbol
            label.image = Design.icon(symbol, "Tab")
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard selected else { return }
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 14, yRadius: 14)
        NSColor.white.withAlphaComponent(dark ? 0.16 : 0.78).setFill()
        path.fill()
        NSColor.white.withAlphaComponent(dark ? 0.13 : 0.85).setStroke()
        path.stroke()
    }
}
