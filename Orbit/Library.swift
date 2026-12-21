import Foundation

struct Site: Codable, Equatable {
    let url: String
    let title: String
    var sleeping = false
    var label: String { title.isEmpty ? url : title }
}

struct Library {
    private let defaults: UserDefaults?
    private(set) var bookmarks: [Site]
    private(set) var history: [Site]
    struct Session: Codable {
        let tabs: [Site]
        let selected: Int
    }

    init(_ defaults: UserDefaults?) {
        self.defaults = defaults
        func read(_ key: String) -> [Site] {
            guard let data = defaults?.data(forKey: key) else { return [] }
            return (try? JSONDecoder().decode([Site].self, from: data)) ?? []
        }
        bookmarks = read("bookmarks")
        history = read("history")
    }

    mutating func toggle(_ site: Site) {
        if let index = bookmarks.firstIndex(where: { $0.url == site.url }) {
            bookmarks.remove(at: index)
        } else {
            bookmarks.insert(site, at: 0)
        }
        defaults?.set(try? JSONEncoder().encode(bookmarks), forKey: "bookmarks")
    }

    mutating func visit(_ site: Site) {
        guard history.first != site else { return }
        history.removeAll { $0.url == site.url }
        history.insert(site, at: 0)
        history = Array(history.prefix(200))
        defaults?.set(try? JSONEncoder().encode(history), forKey: "history")
    }

    mutating func clearHistory() {
        history.removeAll()
        defaults?.removeObject(forKey: "history")
    }

    var session: Session? {
        guard let data = defaults?.data(forKey: "session") else { return nil }
        return try? JSONDecoder().decode(Session.self, from: data)
    }

    func save(_ tabs: [Site], selected: Int) {
        let snapshot = Session(tabs: tabs, selected: selected)
        defaults?.set(try? JSONEncoder().encode(snapshot), forKey: "session")
    }
}
