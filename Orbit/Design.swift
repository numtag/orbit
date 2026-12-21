import AppKit
import QuartzCore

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

    func round(_ radius: CGFloat) {
        wantsLayer = true
        layer?.cornerCurve = .continuous
        layer?.cornerRadius = radius
        layer?.masksToBounds = true
    }

    var dark: Bool { effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }
}

@MainActor
@objc protocol ControlActions: AnyObject {
    func openShortcut(_ sender: NSButton)
    func choose(_ sender: NSButton)
    func closeRow(_ sender: NSButton)
}

@MainActor
enum Design {
    static func font(_ size: CGFloat, _ weight: NSFont.Weight) -> NSFont {
        let base = NSFont.systemFont(ofSize: size, weight: weight)
        guard let rounded = base.fontDescriptor.withDesign(.rounded) else { return base }
        return NSFont(descriptor: rounded, size: size) ?? base
    }

    static func icon(_ name: String, _ label: String, size: CGFloat = 15) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: label)?
            .withSymbolConfiguration(.init(pointSize: size, weight: .medium))
    }

    static func button(_ symbol: String, _ label: String, _ action: Selector, size: CGFloat = 15) -> NSButton {
        let button = NSButton(title: "", target: nil, action: action)
        button.imagePosition = .imageOnly
        button.image = icon(symbol, label, size: size)
        button.isBordered = false
        button.toolTip = label
        button.setAccessibilityLabel(label)
        button.contentTintColor = .labelColor
        return button
    }

    static func glass(_ content: NSView, radius: CGFloat, tint: NSColor? = nil) -> NSGlassEffectView {
        let glass = NSGlassEffectView()
        glass.cornerRadius = radius
        glass.tintColor = tint
        glass.contentView = content
        return glass
    }
}

// A static, resolution-independent wallpaper. Only redraw on resize and appearance changes.
final class Aurora: NSView {
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let night = dark
        let w = bounds.width, h = bounds.height
        func color(_ hex: Int, _ alpha: CGFloat = 1) -> NSColor {
            NSColor(srgbRed: CGFloat((hex >> 16) & 255) / 255,
                    green: CGFloat((hex >> 8) & 255) / 255,
                    blue: CGFloat(hex & 255) / 255, alpha: alpha)
        }
        func gradient(_ values: [Int]) -> NSGradient? {
            NSGradient(colors: values.map { color($0) })
        }
        gradient(night ? [0x172953, 0x101831, 0x201941] : [0xc4e5ff, 0xe8f1ff, 0xddd9ff])?
            .draw(in: bounds, angle: 30)

        func glow(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat, _ hex: Int, _ opacity: CGFloat) {
            let p = NSPoint(x: x * w, y: y * h)
            NSGradient(starting: color(hex, opacity), ending: color(hex, 0))?
                .draw(fromCenter: p, radius: 0, toCenter: p, radius: radius * h, options: [])
        }
        glow(0.08, 0.83, 0.80, night ? 0x106587 : 0x81f3f4, 0.54)
        glow(0.75, 0.96, 0.65, night ? 0x5036a2 : 0xc1baff, 0.50)
        glow(0.56, 0.50, 0.44, night ? 0x304c88 : 0xffffff, 0.68)

        // Broad arcs give the translucent controls something to refract.
        func arc(_ y: CGFloat, _ end: CGFloat, _ bend: CGFloat, _ colors: [Int]) {
            let path = NSBezierPath()
            path.move(to: NSPoint(x: 0, y: h * y))
            path.curve(to: NSPoint(x: w, y: h * end),
                       controlPoint1: NSPoint(x: w * 0.44, y: h * bend),
                       controlPoint2: NSPoint(x: w * 0.80, y: h * (bend - 0.10)))
            path.line(to: NSPoint(x: w, y: 0))
            path.line(to: .zero)
            path.close()
            gradient(colors)?.draw(in: path, angle: 14)
            color(0xffffff, night ? 0.12 : 0.44).setStroke()
            path.stroke()
        }
        arc(0.43, 0.77, 0.01, night ? [0x154a71, 0x222e6a, 0x493598] : [0x82d9ff, 0xbccfff, 0xc0aaff])
        arc(0.21, 0.54, 0.12, night ? [0x117398, 0x27449b, 0x6242bc] : [0x82eeeb, 0x87beff, 0xae94ff])
        arc(0.30, 0.23, -0.07, night ? [0x152e60, 0x101b47, 0x27216a] : [0x80c6fa, 0x819ff5, 0x9285ed])
        glow(0.94, 0.28, 0.44, night ? 0xB866FC : 0xffc8f2, 0.46)
    }
}

final class OrbitMark: NSView {
    override func draw(_ dirtyRect: NSRect) {
        let sphere = NSBezierPath(ovalIn: bounds.insetBy(dx: 23, dy: 23))
        let ring = NSBezierPath(ovalIn: NSRect(x: 4, y: 39, width: 104, height: 34))
        var tilt = AffineTransform()
        tilt.translate(x: 56, y: 56)
        tilt.rotate(byDegrees: 28)
        tilt.translate(x: -56, y: -56)
        ring.transform(using: tilt)
        ring.lineWidth = 3.5
        (dark ? NSColor.white : NSColor.systemIndigo).setStroke()
        ring.stroke()
        NSGradient(colors: [.systemCyan, .systemBlue, .systemIndigo])?
            .draw(in: sphere, angle: -55)
        NSGraphicsContext.saveGraphicsState()
        sphere.addClip()
        let front = NSBezierPath(rect: NSRect(x: -10, y: -10, width: 132, height: 66))
        front.transform(using: tilt)
        front.addClip()
        NSColor.white.setStroke()
        ring.stroke()
        NSGraphicsContext.restoreGraphicsState()
        NSColor.systemTeal.setFill()
        NSBezierPath(ovalIn: NSRect(x: 88, y: 80, width: 12, height: 12)).fill()
    }
}

enum Shortcut: Int, CaseIterable {
    case apple, github, wikipedia, youtube, maps

    var item: (name: String, symbol: String, color: NSColor, address: String) {
        switch self {
        case .apple: return ("Apple", "apple.logo", .black, "https://www.apple.com/")
        case .github: return ("GitHub", "chevron.left.forwardslash.chevron.right", .systemIndigo, "https://github.com/")
        case .wikipedia: return ("Wikipedia", "book.fill", .systemBlue, "https://www.wikipedia.org/")
        case .youtube: return ("YouTube", "play.fill", .systemRed, "https://www.youtube.com/")
        case .maps: return ("Maps", "map.fill", .systemGreen, "https://maps.apple.com/")
        }
    }
}

// Draw the tile and label together so the entire shortcut is one keyboard and click target.
final class ShortcutButton: NSButton {
    init(_ shortcut: Shortcut, owner: ControlActions) {
        super.init(frame: .zero)
        let item = shortcut.item
        tag = shortcut.rawValue
        title = item.name
        let configuration = NSImage.SymbolConfiguration(pointSize: 22, weight: .medium)
            .applying(.init(paletteColors: [.white]))
        image = NSImage(systemSymbolName: item.symbol, accessibilityDescription: item.name)?
            .withSymbolConfiguration(configuration)
        isBordered = false
        toolTip = item.address
        setAccessibilityLabel(item.name)
        target = owner
        action = #selector(ControlActions.openShortcut(_:))
        widthAnchor.constraint(equalToConstant: 78).isActive = true
        heightAnchor.constraint(equalToConstant: 84).isActive = true
    }

    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        guard let item = Shortcut(rawValue: tag)?.item else { return }
        let tile = NSRect(x: 13, y: 4, width: 52, height: 52)
        let path = NSBezierPath(roundedRect: tile, xRadius: 15, yRadius: 15)
        let top = item.color.blended(withFraction: 0.25, of: .white) ?? item.color
        NSGradient(starting: top, ending: item.color)?.draw(in: path, angle: 90)
        NSColor.white.withAlphaComponent(0.35).setStroke()
        path.stroke()
        if let image {
            let origin = NSPoint(x: tile.midX - image.size.width / 2, y: tile.midY - image.size.height / 2)
            image.draw(in: NSRect(origin: origin, size: image.size), from: .zero,
                       operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
        let label = NSAttributedString(string: item.name, attributes: [
            .font: Design.font(12, .medium), .foregroundColor: NSColor.labelColor
        ])
        label.draw(at: NSPoint(x: (bounds.width - label.size().width) / 2, y: 64))
        if cell?.isHighlighted == true {
            NSColor.black.withAlphaComponent(0.2).setFill()
            path.fill()
        }
    }
}

final class TabRow: NSView {
    let label: NSButton
    let close = Design.button("xmark", "Close Tab", #selector(ControlActions.closeRow(_:)), size: 11)
    private var currentSymbol = ""
    var selected = false {
        didSet {
            guard selected != oldValue else { return }
            label.font = .systemFont(ofSize: 13, weight: selected ? .semibold : .regular)
            label.contentTintColor = selected ? .systemBlue : .secondaryLabelColor
            needsDisplay = true
        }
    }

    init(owner: ControlActions) {
        label = NSButton(title: "", target: owner, action: #selector(ControlActions.choose(_:)))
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
