import Foundation

struct Site: Codable, Equatable {
    let url: String
    let title: String
    var sleeping = false
    var pinned: Bool?
    var windowIndex: Int?
    var selected: Bool?
    var label: String { title.isEmpty ? url : title }
}

struct OrbitProfile {
    let root: URL
    let isDevelopment: Bool
    let smokePort: UInt16?
    let keychainService: String
    // Never open 0.4's encrypted stores with the new Orbit key.
    var chromium: URL { root.appendingPathComponent("WebData", isDirectory: true) }
    var state: URL { root.appendingPathComponent("State", isDirectory: true) }

    // Chromium mirrors profiles under Application Support into ~/Library/Caches.
    // A sibling directory keeps both its profile and its caches in the same tree.
    static var standardRoot: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/com.numtag.orbit", isDirectory: true)
    }

    enum LaunchError: LocalizedError {
        case invalidTest, invalidCheckout

        var errorDescription: String? {
            switch self {
            case .invalidTest: "Orbit needs an unused, disposable profile and a valid test port."
            case .invalidCheckout: "Orbit couldn’t locate the development checkout. Run Scripts/build.sh and reopen the generated Xcode project."
            }
        }
    }

    init(environment: [String: String]) throws {
        // An incomplete test or Xcode launch must never fall back to the real profile.
        if environment.keys.contains(where: { $0.hasPrefix("ORBIT_SMOKE_") || $0.hasPrefix("ORBIT_CAPTURE_") || $0 == "ORBIT_CI_CAPTURE" }) {
            guard let port = environment["ORBIT_SMOKE_PORT"].flatMap(UInt16.init), port > 0,
                  let path = environment["ORBIT_SMOKE_ROOT"], path.hasPrefix("/"),
                  !FileManager.default.fileExists(atPath: path) else { throw LaunchError.invalidTest }
            try self.init(root: URL(fileURLWithPath: path, isDirectory: true), smokePort: port)
        } else if let path = environment["ORBIT_DEVELOPMENT_ROOT"] {
            let checkout = URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL
            guard path.hasPrefix("/"), ["CMakeLists.txt", "Orbit/main.swift", "Engine/version.json"].allSatisfy({
                FileManager.default.fileExists(atPath: checkout.appendingPathComponent($0).path)
            }) else { throw LaunchError.invalidCheckout }
            try self.init(root: checkout.appendingPathComponent(".orbit-development", isDirectory: true),
                          isDevelopment: true)
        } else {
            try self.init(root: Self.standardRoot)
        }
    }

    init(root: URL, isDevelopment: Bool = false, smokePort: UInt16? = nil) throws {
        self.root = root
        self.isDevelopment = isDevelopment
        self.smokePort = smokePort
        if smokePort != nil { keychainService = "Orbit UI Test " + UUID().uuidString }
        else { keychainService = isDevelopment ? "Orbit Development Safe Storage" : "Orbit Safe Storage" }
        for directory in [root, state, chromium, chromium.appendingPathComponent("Default")] {
            let manager = FileManager.default
            try manager.createDirectory(at: directory, withIntermediateDirectories: true,
                                        attributes: [.posixPermissions: 0o700])
            let attributes = try manager.attributesOfItem(atPath: directory.path)
            guard attributes[.type] as? FileAttributeType == .typeDirectory else {
                throw CocoaError(.fileWriteInvalidFileName, userInfo: [NSFilePathErrorKey: directory.path])
            }
        }
    }
}

@MainActor
final class Library {
    let profile: OrbitProfile
    private let reportError: (Error) -> Void
    private(set) var bookmarks: [Site]
    private(set) var history: [Site]
    private(set) var session: Session?
    private(set) var appearance: Int
    private(set) var preferences: Preferences
    struct Session: Codable {
        let tabs: [Site]
        let selected: Int
    }

    init(profile: OrbitProfile, reportError: @escaping (Error) -> Void) throws {
        self.profile = profile
        self.reportError = reportError
        func read<T: Decodable>(_ name: String) throws -> T? {
            let file = profile.state.appendingPathComponent(name)
            do {
                return try JSONDecoder().decode(T.self, from: Data(contentsOf: file))
            } catch CocoaError.fileReadNoSuchFile {
                return nil
            } catch {
                // Preserve a damaged file instead of overwriting it with an empty library.
                throw CocoaError(.fileReadCorruptFile, userInfo: [NSFilePathErrorKey: file.path,
                                                                 NSUnderlyingErrorKey: error])
            }
        }
        bookmarks = try read("bookmarks.json") ?? []
        history = try read("history.json") ?? []
        session = try read("session.json")
        appearance = try read("appearance.json") ?? 0
        preferences = try read("preferences.json") ?? Preferences()
    }

    private func write<T: Encodable>(_ value: T, to name: String) -> Bool {
        do {
            try JSONEncoder().encode(value).write(to: profile.state.appendingPathComponent(name), options: .atomic)
            return true
        } catch {
            reportError(error)
            return false
        }
    }

    func change(_ edit: (inout Preferences) -> Void) {
        var updated = preferences
        edit(&updated)
        if updated != preferences && write(updated, to: "preferences.json") { preferences = updated }
    }

    func setAppearance(_ mode: Int) {
        if write(mode, to: "appearance.json") { appearance = mode }
    }

    func toggle(_ site: Site) {
        var updated = bookmarks
        if let index = updated.firstIndex(where: { $0.url == site.url }) {
            updated.remove(at: index)
        } else {
            updated.insert(site, at: 0)
        }
        if write(updated, to: "bookmarks.json") { bookmarks = updated }
    }

    func mergeBookmarks(_ incoming: [Site]) {
        var seen = Set(bookmarks.map(\.url))
        var updated = bookmarks
        for site in incoming {
            guard let url = Address.webURL(site.url), seen.insert(url.absoluteString).inserted else { continue }
            updated.append(Site(url: url.absoluteString, title: String(site.title.prefix(160))))
        }
        if write(updated, to: "bookmarks.json") { bookmarks = updated }
    }

    func visit(_ site: Site) {
        guard preferences.keepHistory, history.first != site else { return }
        var updated = history.filter { $0.url != site.url }
        updated.insert(site, at: 0)
        if updated.count > 200 { updated.removeLast(updated.count - 200) }
        if write(updated, to: "history.json") { history = updated }
    }

    @discardableResult
    func clearHistory() -> Bool {
        guard write([Site](), to: "history.json") else { return false }
        history = []
        return true
    }

    func save(_ tabs: [Site], selected: Int) {
        let snapshot = Session(tabs: tabs, selected: selected)
        if write(snapshot, to: "session.json") { session = snapshot }
    }
}
