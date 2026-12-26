import Foundation

// One copy of Engine/version.json ships with Orbit. GitHub publishes the same
// format, so we can compare the two without downloading a Chromium archive.
struct EngineVersion: Equatable {
    let cef: String
    let chromium: String

    init?(data: Data) {
        struct Pin: Decodable { let cef_version: String }
        guard let pin = try? JSONDecoder().decode(Pin.self, from: data) else { return nil }
        let parts = pin.cef_version.components(separatedBy: "+")
        guard parts.count == 3, parts[1].wholeMatch(of: #/g[0-9a-f]+/#) != nil,
              parts[2].hasPrefix("chromium-") else { return nil }
        cef = parts[0]
        chromium = String(parts[2].dropFirst("chromium-".count))
        guard cef.wholeMatch(of: #/[0-9]+\.[0-9]+\.[0-9]+/#) != nil,
              chromium.wholeMatch(of: #/[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+/#) != nil else { return nil }
    }

    func isNewer(than other: EngineVersion) -> Bool {
        let result = chromium.compare(other.chromium, options: .numeric)
        if result != .orderedSame { return result == .orderedDescending }
        return cef.compare(other.cef, options: .numeric) == .orderedDescending
    }
}
