import Foundation

enum OrbitIcons {
    // Layout
    static let toSidebar = "sidebar.left"
    static let toCompact = "menubar.rectangle"
    static let workspace = "rectangle.topthird.inset.filled"
    static let full = "rectangle.inset.filled"

    // Navigation
    static let back = "chevron.left"
    static let forward = "chevron.right"
    static let reload = "arrow.clockwise"
    static let stop = "xmark"
    static let find = "text.magnifyingglass"
    static let commands = "command"

    // Tabs
    static let newTab = "plus"
    static let closeTab = "xmark"
    static let pinned = "pin.fill"
    static let allTabs = "square.on.square"
    static let privateTab = "hand.raised"
    static let reopen = "arrow.uturn.backward"
    static let duplicate = "plus.square.on.square"
    static let pin = "pin"
    static let sleep = "moon"
    static let mute = "speaker.slash"
    static let next = "chevron.right.square"
    static let previous = "chevron.left.square"
    static let muted = "speaker.slash.fill"
    static let asleep = "moon.zzz"
    static let loading = "hourglass"
    static let blank = "plus.square"

    // Address bar
    static let search = "magnifyingglass"
    static let website = "globe"
    static let insecure = "exclamationmark.triangle"
    static let privateMode = "hand.raised.fill"

    // Utilities
    static let library = "books.vertical"
    static let downloads = "arrow.down.circle"
    static let settings = "gearshape"
    static let siteSettings = "slider.horizontal.3"
    static let bookmark = "bookmark"
    static let share = "square.and.arrow.up"
    static let print = "printer"
    static let bookmarks = "book"
    static let history = "clock"
    static let help = "questionmark.circle"
    static let more = "ellipsis"
    static let appearance = "circle.lefthalf.filled"
    static let pages = "textformat.size"
    static let shortcuts = "keyboard"
    static let data = "internaldrive"
    static let playground = "hammer"
}

enum Provider: String, CaseIterable, Codable {
    case duck = "DuckDuckGo", google = "Google", brave = "Brave Search", bing = "Bing"
    case wikipedia = "Wikipedia", youtube = "YouTube", github = "GitHub", maps = "Apple Maps"

    var bang: String {
        switch self {
        case .duck: "!d"
        case .google: "!g"
        case .brave: "!b"
        case .bing: "!bing"
        case .wikipedia: "!w"
        case .youtube: "!yt"
        case .github: "!gh"
        case .maps: "!maps"
        }
    }

    func search(_ text: String) -> URL? {
        let host: String = switch self {
        case .duck: "https://duckduckgo.com/"
        case .google: "https://www.google.com/search"
        case .brave: "https://search.brave.com/search"
        case .bing: "https://www.bing.com/search"
        case .wikipedia: "https://en.wikipedia.org/w/index.php"
        case .youtube: "https://www.youtube.com/results"
        case .github: "https://github.com/search"
        case .maps: "https://maps.apple.com/"
        }
        let key = self == .wikipedia ? "search" : self == .youtube ? "search_query" : "q"
        var url = URLComponents(string: host)!
        url.queryItems = [URLQueryItem(name: key, value: text)]
        url.percentEncodedQuery = url.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return url.url
    }
}

struct KeyBinding: Codable, Equatable {
    let key: String
    let modifiers: String

    init(_ key: String, _ modifiers: String = "⌘") {
        self.key = key
        self.modifiers = modifiers
    }

    var label: String { modifiers + (key == "\t" ? "⇥" : key.uppercased()) }
}

enum Action: String, CaseIterable {
    case new, privateTab = "private", reopen, pin, sleep, duplicate, close, tabs, next, previous
    case location, commands, back, forward, reload, find, mute, site, share, print
    case bookmark, library, bookmarks, history, downloads
    case sidebar, compact, full, settings, help

    var title: String {
        switch self {
        case .new: "New Tab"
        case .privateTab: "New Private Tab"
        case .reopen: "Reopen Closed Tab"
        case .pin: "Pin or Unpin Tab"
        case .sleep: "Sleep or Wake Tab"
        case .duplicate: "Duplicate Tab"
        case .close: "Close Tab"
        case .tabs: "Show All Tabs"
        case .next: "Next Tab"
        case .previous: "Previous Tab"
        case .location: "Open Location"
        case .commands: "Search Commands"
        case .back: "Back"
        case .forward: "Forward"
        case .reload: "Reload or Stop"
        case .find: "Find on Page"
        case .mute: "Mute or Unmute Tab"
        case .site: "Site Settings"
        case .share: "Share Page"
        case .print: "Print…"
        case .bookmark: "Add or Remove Bookmark"
        case .library: "Show Library"
        case .bookmarks: "Show Bookmarks"
        case .history: "Show History"
        case .downloads: "Show Downloads"
        case .sidebar: "Toggle Sidebar"
        case .compact: "Use Compact Toolbar"
        case .full: "Toggle Full Mode"
        case .settings: "Settings…"
        case .help: "Command Bar Help"
        }
    }

    var symbol: String {
        switch self {
        case .new: OrbitIcons.newTab
        case .privateTab: OrbitIcons.privateTab
        case .reopen: OrbitIcons.reopen
        case .pin: OrbitIcons.pin
        case .sleep: OrbitIcons.sleep
        case .duplicate: OrbitIcons.duplicate
        case .close: OrbitIcons.closeTab
        case .tabs: OrbitIcons.allTabs
        case .next: OrbitIcons.next
        case .previous: OrbitIcons.previous
        case .location: OrbitIcons.search
        case .commands: OrbitIcons.commands
        case .back: OrbitIcons.back
        case .forward: OrbitIcons.forward
        case .reload: OrbitIcons.reload
        case .find: OrbitIcons.find
        case .mute: OrbitIcons.mute
        case .site: OrbitIcons.siteSettings
        case .share: OrbitIcons.share
        case .print: OrbitIcons.print
        case .bookmark: OrbitIcons.bookmark
        case .library: OrbitIcons.library
        case .bookmarks: OrbitIcons.bookmarks
        case .history: OrbitIcons.history
        case .downloads: OrbitIcons.downloads
        case .sidebar: OrbitIcons.toSidebar
        case .compact: OrbitIcons.toCompact
        case .full: OrbitIcons.full
        case .settings: OrbitIcons.settings
        case .help: OrbitIcons.help
        }
    }

    var shortcut: KeyBinding? {
        switch self {
        case .new: KeyBinding("t")
        case .privateTab: KeyBinding("p", "⇧⌘")
        case .reopen: KeyBinding("t", "⇧⌘")
        case .sleep: KeyBinding("s", "⇧⌘")
        case .close: KeyBinding("w")
        case .next: KeyBinding("\t", "⌃")
        case .previous: KeyBinding("\t", "⌃⇧")
        case .location: KeyBinding("l")
        case .commands: KeyBinding("k")
        case .back: KeyBinding("[")
        case .forward: KeyBinding("]")
        case .reload: KeyBinding("r")
        case .find: KeyBinding("f")
        case .print: KeyBinding("p")
        case .bookmark: KeyBinding("d")
        case .library: KeyBinding("b", "⇧⌘")
        case .history: KeyBinding("y")
        case .downloads: KeyBinding("j", "⌥⌘")
        case .sidebar: KeyBinding("s", "⌃⌘")
        case .full: KeyBinding("f", "⇧⌘")
        case .settings: KeyBinding(",")
        default: nil
        }
    }
}

struct PageOptions: Codable, Equatable {
    var fontSize = 0
    var minimumSize = 0
    var remoteFonts = true
    var localStorage = true
    var webGL = true
    var tabToLinks = true
    var previewLinks = true
}

struct Preferences: Codable, Equatable {
    var provider: Provider = .duck
    var sidebar = false
    var sidebarWidth: Double = 250
    var showStart = true
    var restore = true
    var keepHistory = true
    var clearHistoryOnQuit = false
    var localSuggestions = true
    var backgroundLinks = true
    var showFullURL = false
    var zoom = 100
    var allowScripts = true
    var loadImages = true
    var allowSound = true
    var allowCookies = true
    var blockPopups = false
    // The optional backing value keeps earlier 0.4 profiles readable.
    private var pageOptions: PageOptions?
    var pages: PageOptions {
        get { pageOptions ?? PageOptions() }
        set { pageOptions = newValue }
    }
    var toolbar: [String]?
    var shortcuts: [String: KeyBinding] = [:]

    func binding(_ action: Action) -> KeyBinding? { shortcuts[action.rawValue] ?? action.shortcut }
    func conflict(for binding: KeyBinding, except action: Action) -> String? {
        if let other = Action.allCases.first(where: { $0 != action && self.binding($0) == binding }) {
            return other.title
        }
        if binding.modifiers == "⌘" && "0123456789qhmzxvacg=+-n".contains(binding.key)
            || binding.modifiers == "⇧⌘" && ["z", "g", "n", "w"].contains(binding.key)
            || binding == KeyBinding("f", "⌃⌘") || binding == KeyBinding("h", "⌥⌘") {
            return "a standard Mac shortcut"
        }
        return nil
    }
}

enum Destination: Equatable {
    case web(String), action(Action), tab(UUID), complete(String)

    static func resolve(_ input: String, provider: Provider) -> Destination? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("/") {
            return Action(rawValue: text.dropFirst().lowercased()).map(Destination.action)
        }
        if text.hasPrefix("!") {
            let parts = text.split(maxSplits: 1, whereSeparator: { $0.isWhitespace })
            guard let engine = Provider.allCases.first(where: { $0.bang == parts.first?.lowercased() }) else { return nil }
            let query = parts.count == 2 ? parts[1].trimmingCharacters(in: .whitespacesAndNewlines) : ""
            if query.isEmpty { return .complete(engine.bang + " ") }
            return engine.search(query).map { .web($0.absoluteString) }
        }
        return Address.resolve(text, provider: provider).map { .web($0.absoluteString) }
    }
}

struct Suggestion {
    let title: String
    let detail: String
    let symbol: String
    let target: Destination
}

struct TabSummary: Equatable {
    let id: UUID
    let title: String
    let url: String
    let pinned: Bool
    let isPrivate: Bool
    let sleeping: Bool
    let loading: Bool
    let muted: Bool
    var symbol: String {
        if isPrivate { return OrbitIcons.privateMode }
        if muted { return OrbitIcons.muted }
        if sleeping { return OrbitIcons.asleep }
        if pinned { return OrbitIcons.pinned }
        if loading { return OrbitIcons.loading }
        return url.isEmpty ? OrbitIcons.blank : OrbitIcons.website
    }

    // A system letter symbol distinguishes narrow tabs without requesting favicons.
    var compactSymbol: String {
        guard !isPrivate, !muted, !sleeping, !loading, !url.isEmpty,
              let initial = title.first(where: { $0.isLetter || $0.isNumber }), initial.isASCII
        else { return symbol }
        return initial.lowercased() + (pinned ? ".circle.fill" : ".circle")
    }
}

enum Suggestions {
    static let limit = 7

    static func matches(_ query: String, tabs: [TabSummary], selected: UUID?, privateMode: Bool,
                        bookmarks: [Site], history: [Site], preferences: Preferences) -> [Suggestion] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if term.hasPrefix("/") {
            let prefix = Action.allCases.filter { ("/" + $0.rawValue).hasPrefix(term) }
            let matches = prefix.isEmpty ? Action.allCases.filter {
                $0.title.lowercased().contains(term.dropFirst())
            } : prefix
            return matches.map {
                Suggestion(title: $0.title, detail: "/" + $0.rawValue, symbol: $0.symbol, target: .action($0))
            }
        }
        if term.hasPrefix("!") {
            return Provider.allCases.filter { $0.bang.hasPrefix(term) }.map {
                Suggestion(title: $0.rawValue, detail: $0.bang, symbol: OrbitIcons.search, target: .complete($0.bang + " "))
            }
        }
        guard preferences.localSuggestions, !term.isEmpty else { return [] }
        var results: [Suggestion] = []
        var seen = Set<String>()
        func match(_ title: String, _ url: String) -> Bool {
            title.localizedCaseInsensitiveContains(term) || url.localizedCaseInsensitiveContains(term)
        }
        for tab in tabs where tab.isPrivate == privateMode && tab.id != selected && match(tab.title, tab.url) {
            results.append(Suggestion(title: tab.title, detail: "Switch to Tab", symbol: tab.symbol, target: .tab(tab.id)))
            seen.insert(tab.url)
            if results.count == limit { return results }
        }
        if privateMode { return results }
        for (sites, symbol) in [(bookmarks, OrbitIcons.bookmark), (history, OrbitIcons.history)] {
            for site in sites where match(site.title, site.url) && seen.insert(site.url).inserted {
                results.append(Suggestion(title: site.label, detail: site.url, symbol: symbol, target: .web(site.url)))
                if results.count == limit { return results }
            }
        }
        return results
    }
}

// The active tab expands in place. Allocate a single strip in model order,
// then center the whole group as close to the window center as the toolbar allows.
struct StripPlan {
    struct Slot {
        let index: Int
        let x: Int
        let width: Int
    }
    let slots: [Slot]
    let overflowX: Int?

    init(count: Int, selected: Int, pins: Int, width: Int, center: Int) {
        precondition((0..<count).contains(selected) && (0...count).contains(pins))
        let gap = 4
        let icon = 32
        let step = icon + gap
        let minimum = 208
        let capacity = max(0, width - minimum) / step
        let overflow = count - 1 > capacity
        let visible = min(count, 1 + max(0, capacity - (overflow ? 1 : 0)))

        // Prefer pins, reserving the selected tab even if pins alone fill the strip.
        let pinCount = min(pins, visible - (selected < pins ? 0 : 1))
        let regularCount = visible - pinCount
        let firstPin = selected < pins ? max(0, min(selected - pinCount / 2, pins - pinCount)) : 0
        let firstRegular = max(pins, min(selected - regularCount / 2, count - regularCount))

        // Shrink the address progressively. Under pressure give it three shares
        // of the available width, while preserving a usable editor and hit targets.
        let pinnedButtons = pinCount - (selected < pins ? 1 : 0)
        let labels = visible - 1 - pinnedButtons
        let available = width - step * (pinnedButtons + (overflow ? 1 : 0))
        let preferred = min(480, max(320, width * 52 / 100)) - 18 * (visible - 1)
        let target = overflow ? minimum : max(minimum, min(preferred, available * 3 / (labels + 3)))
        let address = min(available - labels * step, target)
        let labelStep = min(124, (available - address) / max(1, labels))
        let total = width - available + address + labels * labelStep
        var x = min(width - total, max(0, center - total / 2))
        var result: [Slot] = []
        result.reserveCapacity(visible)
        for position in 0..<visible {
            let index = position < pinCount ? firstPin + position : firstRegular + position - pinCount
            let size = index == selected ? address : (index < pins ? icon : labelStep - gap)
            result.append(Slot(index: index, x: x, width: size))
            x += size + gap
        }
        slots = result
        overflowX = overflow ? x : nil
    }
}
