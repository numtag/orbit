import Foundation

enum Address {
    static func webURL(_ text: String) -> URL? {
        guard let url = URL(string: text), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host, !host.isEmpty, !host.contains("%"),
              url.user == nil, url.password == nil,
              (url.port.map { (1...65535).contains($0) } ?? true)
        else { return nil }
        return url
    }

    static func resolve(_ input: String, provider: Provider = .duck) -> URL? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if text.lowercased().hasPrefix("http://") || text.lowercased().hasPrefix("https://") {
            return webURL(text)
        }

        let authority = String(text.prefix { !"/?#".contains($0) })
        let host = authority.split(separator: ":").first?.lowercased() ?? ""
        let local = host == "localhost" || host == "127.0.0.1" || authority.hasPrefix("[::1]")
        if !authority.contains(where: { $0.isWhitespace }),
           local || host.contains(".") || authority.hasPrefix("[") {
            return webURL((local ? "http://" : "https://") + text)
        }
        // Never interpret a pasted script or a local file path as a navigation.
        if text.hasPrefix("/") || (URLComponents(string: text)?.scheme != nil) { return nil }

        return provider.search(text)
    }

    static func display(_ url: String, full: Bool) -> String {
        guard !full, let value = webURL(url), let host = value.host else { return url }
        let port = value.port.map { ":\($0)" } ?? ""
        return (value.scheme?.lowercased() == "http" ? "http://" : "") + host + port
    }
}
