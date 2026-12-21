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

let suite = UUID().uuidString
let preferences = UserDefaults(suiteName: suite)!
defer { preferences.removePersistentDomain(forName: suite) }
var library = Library(preferences)
for i in 0...210 { library.visit(Site(url: "https://example.org/\(i)", title: String(i))) }
let favorite = library.history[3]
library.visit(favorite)
library.toggle(favorite)
library.save([favorite, library.history[1]], selected: 1)
var reopened = Library(preferences)
precondition(reopened.history.count == 200 && reopened.history.first == favorite)
precondition(reopened.bookmarks == [favorite] && reopened.session?.selected == 1)
precondition(reopened.session?.tabs.first == favorite)
reopened.clearHistory()
reopened.toggle(favorite)
precondition(Library(preferences).history.isEmpty && Library(preferences).bookmarks.isEmpty)
print("Library persistence checks passed")
