import Foundation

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
        case .new: "plus"
        case .privateTab: "hand.raised"
        case .reopen: "arrow.uturn.backward"
        case .pin: "pin"
        case .sleep: "moon"
        case .duplicate: "plus.square.on.square"
        case .close: "xmark"
        case .tabs: "square.on.square"
        case .next: "chevron.right.square"
        case .previous: "chevron.left.square"
        case .location: "magnifyingglass"
        case .commands: "command"
        case .back: "chevron.left"
        case .forward: "chevron.right"
        case .reload: "arrow.clockwise"
        case .find: "text.magnifyingglass"
        case .mute: "speaker.slash"
        case .site: "slider.horizontal.3"
        case .share: "square.and.arrow.up"
        case .print: "printer"
        case .bookmark: "bookmark"
        case .library: "books.vertical"
        case .bookmarks: "book"
        case .history: "clock"
        case .downloads: "arrow.down.circle"
        case .sidebar: "sidebar.left"
        case .compact: "rectangle.topthird.inset.filled"
        case .full: "rectangle.inset.filled"
        case .settings: "gearshape"
        case .help: "questionmark.circle"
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
        if isPrivate { return "hand.raised.fill" }
        if muted { return "speaker.slash.fill" }
        if sleeping { return "moon.zzz" }
        if pinned { return "pin.fill" }
        if loading { return "hourglass" }
        return url.isEmpty ? "plus.square" : "globe"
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
                Suggestion(title: $0.rawValue, detail: $0.bang, symbol: "magnifyingglass", target: .complete($0.bang + " "))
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
            if results.count == 7 { return results }
        }
        if privateMode { return results }
        for (sites, symbol) in [(bookmarks, "bookmark"), (history, "clock")] {
            for site in sites where match(site.title, site.url) && seen.insert(site.url).inserted {
                results.append(Suggestion(title: site.label, detail: site.url, symbol: symbol, target: .web(site.url)))
                if results.count == 7 { return results }
            }
        }
        return results
    }
}

// Tab order never changes when a window resizes. Fill spare space on either
// side of the selected address before spending a slot on the overflow menu.
struct StripPlan {
    let left: [Int]
    let right: [Int]
    let overflow: Bool

    init(count: Int, selected: Int, pins: Int, leftWidth: Int, rightWidth: Int) {
        let leading = max(0, leftWidth / 36)
        let trailing = max(0, rightWidth / 36)
        let hidden = count - 1 > leading + trailing
        let rightLimit = max(0, trailing - (hidden ? 1 : 0))
        let size = min(count - 1, leading + rightLimit)
        let pinned = min(size, pins - (selected < pins ? 1 : 0))
        let pinnedLeft = min(leading, pinned)
        let near = max(0, selected - pins)
        let regular = size - pinned
        let start = max(pins, min(selected - max(0, leading - pinnedLeft), count - regular -
            (selected >= pins ? 1 : 0)))
        var visible: [Int] = []
        for index in 0..<min(pins, pinned + 1) where index != selected && visible.count < pinned {
            visible.append(index)
        }
        var index = start
        while visible.count < size && index < count {
            if index != selected { visible.append(index) }
            index += 1
        }
        // Wrap before labels collapse to initials, as long as both sides have space.
        let spareLeft = max(0, leftWidth - pinnedLeft * 36)
        let spareRight = max(0, rightWidth - (hidden ? 36 : 0) - (pinned - pinnedLeft) * 36)
        let ideal = min(regular, max(0, near - (start - pins)))
        let readable = spareLeft / 76 + spareRight / 76 >= regular
        let before = readable ? min(spareLeft / 76, max(regular - spareRight / 76, ideal)) : ideal
        let split = min(leading, max(size - rightLimit, pinnedLeft + before))
        left = Array(visible.prefix(split))
        right = Array(visible.dropFirst(split))
        overflow = hidden
    }
}
