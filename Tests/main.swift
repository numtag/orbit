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
