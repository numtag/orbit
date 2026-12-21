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
let library = try openLibrary()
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
