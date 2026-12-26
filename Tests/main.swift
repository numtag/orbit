import Foundation

let cases: [(String, String?)] = [
    (" example.org/path?q=one ", "https://example.org/path?q=one"),
    ("localhost:4000", "http://localhost:4000"),
    ("127.0.0.1:3000/test", "http://127.0.0.1:3000/test"),
    ("[::1]:8000", "http://[::1]:8000"),
    ("http://example.org", "http://example.org"),
    ("example.org:8443", "https://example.org:8443"),
    ("https://a.test/a b", "https://a.test/a%20b"),
    ("", nil), ("  ", nil), ("https://", nil), ("file:///tmp/a", nil),
    ("javascript:alert(1)", nil), ("data:text/html,test", nil),
    ("https://name:password@example.org", nil), ("https://a.test:65536", nil)
]
for (input, expected) in cases {
    let actual = Address.resolve(input)?.absoluteString
    precondition(actual == expected, "Failed \(input) -> \(String(describing: actual))")
}
for input in ["orbit", "C++ & Swift #1", "what is a .zip?", "月"] {
    let url = Address.resolve(input)!
    precondition(url.host == "duckduckgo.com")
    precondition(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first?.value == input)
    precondition(!url.absoluteString.contains("+"))
}
print("Passed \(cases.count + 4) address and search checks")

let files = FileManager.default
let scratch = URL(fileURLWithPath: files.currentDirectoryPath)
    .appendingPathComponent("build/test-\(UUID().uuidString)")
defer { try? files.removeItem(at: scratch) }
let root = scratch.appendingPathComponent("Profile")
let downloads = scratch.appendingPathComponent("Downloads")
try files.createDirectory(at: downloads, withIntermediateDirectories: true)
let keptFile = downloads.appendingPathComponent("keep.txt")
try Data("keep".utf8).write(to: keptFile)

@MainActor func openLibrary() throws -> Library {
    try Library(profile: OrbitProfile(root: root)) { fatalError("Unexpected storage error: \($0)") }
}
let oldData = root.appendingPathComponent("Chromium/Default")
try files.createDirectory(at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
try files.createDirectory(at: oldData, withIntermediateDirectories: true)
let oldCookies = oldData.appendingPathComponent("Cookies")
try Data("legacy".utf8).write(to: oldCookies)
let library = try openLibrary()
precondition(library.profile.chromium.lastPathComponent == "WebData")
let retained = try Data(contentsOf: oldCookies)
precondition(retained == Data("legacy".utf8))
library.setAppearance(2)
for i in 0...210 { library.visit(Site(url: "https://example.org/\(i)", title: String(i))) }
let favorite = library.history[3]
library.visit(favorite)
library.toggle(favorite)
library.save([favorite, library.history[1]], selected: 1)
let reopened = try openLibrary()
precondition(reopened.appearance == 2)
precondition(reopened.history.count == 200 && reopened.history.first == favorite)
precondition(reopened.bookmarks == [favorite] && reopened.session?.selected == 1)
precondition(reopened.session?.tabs.first == favorite)
reopened.clearHistory()
reopened.toggle(favorite)
let cleared = try openLibrary()
precondition(cleared.history.isEmpty && cleared.bookmarks.isEmpty)
let stateFiles = try files.contentsOfDirectory(atPath: cleared.profile.state.path)
precondition(Set(stateFiles) == ["appearance.json", "history.json", "bookmarks.json", "session.json"])
let contents = try files.contentsOfDirectory(atPath: scratch.path)
precondition(Set(contents) == ["Downloads", "Profile"])
let permissions = try files.attributesOfItem(atPath: root.path)[.posixPermissions] as? NSNumber
precondition(permissions?.intValue == 0o700)

let corrupt = cleared.profile.state.appendingPathComponent("bookmarks.json")
try Data("bad".utf8).write(to: corrupt)
do {
    _ = try openLibrary()
    fatalError("A broken library must not silently reset")
} catch CocoaError.fileReadCorruptFile {}
let original = try Data(contentsOf: corrupt)
precondition(original == Data("bad".utf8))

// Moving the single profile away must reset every setting without touching downloads.
try files.moveItem(at: root, to: scratch.appendingPathComponent("Retired"))
let reset = try openLibrary()
precondition(reset.bookmarks.isEmpty && reset.history.isEmpty && reset.session == nil && reset.appearance == 0)
precondition(files.fileExists(atPath: keptFile.path))
let link = scratch.appendingPathComponent("Linked")
try files.createSymbolicLink(at: link, withDestinationURL: downloads)
do {
    _ = try OrbitProfile(root: link)
    fatalError("A symlink must not redirect the profile")
} catch {}
precondition(!files.fileExists(atPath: downloads.appendingPathComponent("State").path))
print("Profile isolation, persistence, cleanup and download preservation checks passed")

// Xcode's Run scheme writes beside the source, even when the path has spaces.
// This fixture stands in for a checkout. Never open a real development profile.
let checkout = scratch.appendingPathComponent("Orbit checkout", isDirectory: true)
let development = ["ORBIT_DEVELOPMENT_ROOT": checkout.path]
for file in ["Orbit/main.swift", "Engine/version.json", "CMakeLists.txt"] {
    let url = checkout.appendingPathComponent(file)
    try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data().write(to: url)
}
let dev = try OrbitProfile(environment: development)
precondition(dev.root.path == checkout.appendingPathComponent(".orbit-development").path)
precondition(dev.isDevelopment && dev.smokePort == nil && dev.root != OrbitProfile.standardRoot)
precondition(dev.keychainService == "Orbit Development Safe Storage")
precondition(reset.profile.keychainService == "Orbit Safe Storage")
let devLibrary = try Library(profile: dev) { fatalError("Development profile error: \($0)") }
devLibrary.toggle(favorite)
let devAgain = try Library(profile: OrbitProfile(environment: development)) { fatalError("\($0)") }
precondition(devAgain.bookmarks == [favorite] && reset.bookmarks.isEmpty)
var testLaunch = development
testLaunch["ORBIT_SMOKE_PORT"] = "18080"
testLaunch["ORBIT_SMOKE_ROOT"] = scratch.appendingPathComponent("Test").path
let testProfile = try OrbitProfile(environment: testLaunch)
precondition(!testProfile.isDevelopment && testProfile.smokePort == 18080)
precondition(testProfile.root != dev.root && testProfile.keychainService.hasPrefix("Orbit UI Test "))
for invalid in [testLaunch, ["ORBIT_SMOKE_PORT": "80"], ["ORBIT_CAPTURE_MODE": "light"],
                ["ORBIT_DEVELOPMENT_ROOT": ""], ["ORBIT_DEVELOPMENT_ROOT": scratch.path],
                ["ORBIT_SMOKE_ROOT": checkout.path], ["ORBIT_DEVELOPMENT_ROOT": "."]] {
    do {
        _ = try OrbitProfile(environment: invalid)
        fatalError("Unsafe profile fallback for \(invalid)")
    } catch is OrbitProfile.LaunchError {}
}
try files.moveItem(at: dev.root, to: scratch.appendingPathComponent("RetiredDev"))
try files.createSymbolicLink(at: dev.root, withDestinationURL: downloads)
do {
    _ = try OrbitProfile(environment: development)
    fatalError("A symlink must not redirect an Xcode launch")
} catch {}
precondition(!files.fileExists(atPath: downloads.appendingPathComponent("State").path))
print("Verified Xcode profile separation, disposable test precedence and invalid launch handling")

for provider in Provider.allCases {
    let query = "C++ Swift & 西 #1"
    guard case .web(let value) = Destination.resolve(provider.bang.uppercased() + "   " + query, provider: .duck),
          let parts = URLComponents(string: value) else { fatalError("Missing bang \(provider.bang)") }
    precondition(parts.scheme == "https" && parts.queryItems?.first?.value == query)
    precondition(!value.contains("+"))
    precondition(Destination.resolve(provider.bang, provider: .duck) == .complete(provider.bang + " "))
    precondition(Address.resolve("ordinary search", provider: provider) == provider.search("ordinary search"))
}
let prefs = Preferences()
for command in Action.allCases {
    precondition(Destination.resolve("/" + command.rawValue, provider: .brave) == .action(command))
    if let binding = command.shortcut {
        precondition(prefs.conflict(for: binding, except: command) == nil, "Conflicting \(command.title)")
    }
}
for unsafe in ["/not-an-action", "/private/foo", "!unknown do not submit", "/etc/passwd", "javascript:alert(1)", "file:///tmp/file"] {
    precondition(Destination.resolve(unsafe, provider: .google) == nil)
}
precondition(prefs.conflict(for: KeyBinding("q"), except: .new) != nil)
precondition(prefs.conflict(for: KeyBinding("t"), except: .sidebar) == Action.new.title)
precondition(Address.display("https://example.org:8443/path", full: false) == "example.org:8443")
precondition(Address.display("http://example.org/path", full: false) == "http://example.org")
precondition(Address.display("https://example.org/path?q=x", full: true) == "https://example.org/path?q=x")
print("Verified \(Provider.allCases.count) bangs, \(Action.allCases.count) actions, shortcuts and address presentation")

let regular = TabSummary(id: UUID(), title: "Orbit regular", url: "https://regular.example", pinned: true,
                         isPrivate: false, sleeping: false, loading: false, muted: false)
let secret = TabSummary(id: UUID(), title: "Orbit private", url: "https://secret.example", pinned: false,
                        isPrivate: true, sleeping: false, loading: false, muted: false)
precondition(regular.compactSymbol == "o.circle.fill" && secret.compactSymbol == "hand.raised.fill")
precondition(prefs.conflict(for: KeyBinding("h", "⌥⌘"), except: .pin) != nil)
let saved = Site(url: "https://docs.example", title: "Orbit docs")
func matches(_ term: String, privateMode: Bool = false, settings: Preferences = Preferences()) -> [Destination] {
    Suggestions.matches(term, tabs: [regular, secret], selected: nil, privateMode: privateMode,
                        bookmarks: [saved], history: [saved], preferences: settings).map(\.target)
}
precondition(matches("orbit") == [.tab(regular.id), .web(saved.url)])
precondition(matches("orbit", privateMode: true) == [.tab(secret.id)])
for action in Action.allCases { precondition(matches("/" + action.rawValue).first == .action(action)) }
precondition(matches("/sett") == [.action(.settings)])
precondition(matches("!gh") == [.complete("!gh ")])
var noHistory = prefs
noHistory.localSuggestions = false
precondition(matches("orbit", settings: noHistory).isEmpty)
precondition(!matches("/pin", settings: noHistory).isEmpty)
reset.change {
    $0.provider = .brave
    $0.pages.fontSize = 20
    $0.pages.webGL = false
    $0.keepHistory = false
    $0.sidebar = true
    $0.toolbar = ["sidebar", "Orbit.Tabs", "new"]
    $0.shortcuts["pin"] = KeyBinding("i", "⌥⌘")
}
reset.visit(saved)
reset.mergeBookmarks([saved, saved, Site(url: "file:///bad", title: "")])
var pinned = saved
pinned.pinned = true
pinned.windowIndex = 1
pinned.selected = true
reset.save([pinned], selected: 0)
let verified = try openLibrary()
precondition(verified.history.isEmpty && verified.bookmarks == [saved])
precondition(verified.session?.tabs == [pinned])
precondition(verified.preferences == reset.preferences)
precondition(verified.preferences.pages.fontSize == 20 && !verified.preferences.pages.webGL)
precondition(verified.preferences.binding(.pin) == KeyBinding("i", "⌥⌘"))
let legacy = try JSONDecoder().decode(Site.self, from: Data(#"{"url":"https://example.org/","title":"Old","sleeping":true}"#.utf8))
precondition(legacy.pinned == nil && legacy.sleeping)
print("Verified local suggestion isolation, bookmark merge, window groups, pinning and preference persistence")

// The address is an in-order slot, including when the active tab is pinned.
// Exercise toolbar asymmetry, both ends of the list and exact overflow thresholds.
for count in 1...32 {
    for selected in 0..<count {
        for pins in Set([0, 1, selected, selected + 1, count / 2, count]) {
            for width in [260, 279, 280, 316, 407, 504, 720, 808, 1024, 1460] {
                let center = width / 2 + [0, 90, -95][selected % 3]
                let plan = StripPlan(count: count, selected: selected, pins: pins, width: width, center: center)
                let indices = plan.slots.map(\.index)
                let capacity = (width - 208) / 36
                let overflow = count - 1 > capacity
                precondition((plan.overflowX != nil) == overflow)
                precondition(indices.count == (overflow ? capacity : count))
                precondition(indices == Set(indices).sorted() && indices.contains(selected))
                precondition(indices.allSatisfy { (0..<count).contains($0) })
                if !overflow { precondition(indices == Array(0..<count)) }
                let start = plan.slots.first!.x
                var end = start - 4
                for slot in plan.slots {
                    precondition(slot.x == end + 4)
                    precondition(slot.width >= 32)
                    if slot.index == selected { precondition((208...480).contains(slot.width)) }
                    else if slot.index < pins { precondition(slot.width == 32) }
                    end = slot.x + slot.width
                }
                if let x = plan.overflowX {
                    precondition(x == end + 4)
                    end = x + 32
                }
                precondition(start >= 0 && end <= width)
                let mid = (start + end) / 2
                precondition(mid == center || (mid > center && start == 0) || (mid < center && end == width))
            }
        }
    }
}
for width in [260, 504, 808, 1200] {
    var previous = width
    for count in 1...60 {
        let plan = StripPlan(count: count, selected: 0, pins: 0, width: width, center: width / 2)
        let address = plan.slots[0].width
        precondition(address <= previous)
        previous = address
    }
}
let many = StripPlan(count: 10_000, selected: 8_000, pins: 2, width: 808, center: 404)
precondition(many.slots.count < 20 && many.slots.prefix(2).map(\.index) == [0, 1])
precondition([7999, 8000, 8001].allSatisfy(many.slots.map(\.index).contains))
print("Verified centered tab groups, in-place selection, adaptive address width and overflow")

// Keep the About comparison in step with Scripts/cef.py. A new Chromium
// patch wins even when CEF's patch number starts over at zero.
func engine(_ version: String) -> EngineVersion? {
    EngineVersion(data: Data(#"{"cef_version":"\#(version)"}"#.utf8))
}
let enginePin = try Data(contentsOf: URL(fileURLWithPath: "Engine/version.json"))
precondition(EngineVersion(data: enginePin) != nil)
let installed = engine("158.0.9+gabcdef0+chromium-158.0.8127.9")!
let newCEF = engine("158.0.10+g1234567+chromium-158.0.8127.9")!
let newChromium = engine("158.0.0+g1234567+chromium-158.0.8127.10")!
precondition(newCEF.isNewer(than: installed) && newChromium.isNewer(than: newCEF))
precondition(!installed.isNewer(than: installed) && !newCEF.isNewer(than: newChromium))
precondition(EngineVersion(data: Data("not JSON".utf8)) == nil)
for invalid in ["", "158.1.0", "1.2.3+gnonsense+chromium-158.0.8127.10",
                "1.2.3+g123abcd+chromium-158.0.1", "1.2.3+g123abcd+chromium-158.0.1.0-beta"] {
    precondition(engine(invalid) == nil)
}
print("Verified About engine metadata, numeric upgrades, downgrades and invalid responses")
