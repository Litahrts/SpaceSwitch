
struct WindowHistoryTests {
    private let first = WindowIdentity(processID: 10, windowID: 1)
    private let second = WindowIdentity(processID: 10, windowID: 2)
    private let third = WindowIdentity(processID: 20, windowID: 1)
    private let fourth = WindowIdentity(processID: 20, windowID: 2)

    func testFocusRanksAreScopedToProcessAndWindow() {
        var history = WindowHistory()
        history.record(first)
        history.record(second)
        history.record(first)

        let windowServerOrder = [fourth, third, second, first]
        expectEqual(history.ordered(windowServerOrder, by: \.self), [first, second, fourth, third])
    }

    func testClosingWindowsAndTerminatingAppsRemoveTheirRanks() {
        var history = WindowHistory()
        history.record(first)
        history.record(second)
        history.record(third)
        history.removeClosedWindows(existing: [10: [1], 20: [1]])
        history.removeWindows(for: 20)

        let windowServerOrder = [second, third, first]
        expectEqual(history.ordered(windowServerOrder, by: \.self), [first, second, third])
    }

    func testEmptyWindowServerResultRetainsRanks() {
        var history = WindowHistory()
        history.record(second)
        history.removeClosedWindows(existing: [:])
        expectEqual(history.ordered([first, second], by: \.self), [second, first])
    }
}
