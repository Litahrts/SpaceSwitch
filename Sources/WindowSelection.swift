struct WindowSelection {
    enum Direction {
        case next
        case previous
    }

    struct Entry {
        let window: SwitchableWindow
        let label: String
    }

    private struct LabelKey: Hashable {
        let appName: String
        let title: String
    }

    let entries: [Entry]
    private(set) var index: Int

    var selected: Entry { entries[index] }

    init?(windows: [SwitchableWindow], initially direction: Direction) {
        guard !windows.isEmpty else { return nil }
        let keys = windows.map { LabelKey(appName: $0.appName, title: $0.title) }
        let counts = keys.reduce(into: [:]) { $0[$1, default: 0] += 1 }
        var occurrences: [LabelKey: Int] = [:]
        entries = zip(windows, keys).map { window, key in
            let label = "\(key.appName) — \(key.title)"
            guard counts[key, default: 0] > 1 else { return Entry(window: window, label: label) }
            occurrences[key, default: 0] += 1
            return Entry(window: window, label: "\(label) (\(occurrences[key, default: 0]))")
        }
        // The first window is the most recently focused window.
        index = direction == .previous ? windows.count - 1 : min(1, windows.count - 1)
    }

    mutating func move(_ direction: Direction) {
        switch direction {
        case .next: index = index + 1 == entries.count ? 0 : index + 1
        case .previous: index = index == 0 ? entries.count - 1 : index - 1
        }
    }

    @discardableResult
    mutating func select(_ index: Int) -> Bool {
        guard entries.indices.contains(index), self.index != index else { return false }
        self.index = index
        return true
    }
}
