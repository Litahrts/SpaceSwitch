import CoreGraphics

struct WindowIdentity: Hashable {
    let processID: pid_t
    let windowID: CGWindowID
}

struct WindowHistory {
    private var ranks: [WindowIdentity: Int] = [:]
    private var nextRank = 0

    mutating func record(_ window: WindowIdentity) {
        nextRank += 1
        ranks[window] = nextRank
    }

    mutating func removeWindows(for processID: pid_t) {
        ranks = ranks.filter { $0.key.processID != processID }
    }

    mutating func removeClosedWindows(existing: [pid_t: [CGWindowID]]) {
        // An empty WindowServer result can also mean the query failed.
        guard !existing.isEmpty else { return }
        let openIDs = existing.mapValues(Set.init)
        ranks = ranks.filter { openIDs[$0.key.processID]?.contains($0.key.windowID) == true }
    }

    var isEmpty: Bool { ranks.isEmpty }

    func ordered<Window>(_ windows: [Window], by identity: KeyPath<Window, WindowIdentity>) -> [Window] {
        // Stable sorting preserves WindowServer order for windows without a recorded rank.
        windows.sorted { ranks[$0[keyPath: identity], default: 0] > ranks[$1[keyPath: identity], default: 0] }
    }
}
