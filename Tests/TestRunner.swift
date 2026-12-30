import Foundation

private var failures = 0

func expect(_ result: Bool, _ message: String = "Unexpected result", file: StaticString = #fileID, line: UInt = #line) {
    guard !result else { return }
    failures += 1
    print("\(file):\(line): \(message)")
}

func expectEqual<T: Equatable>(_ actual: T, _ expected: T, file: StaticString = #fileID, line: UInt = #line) {
    expect(actual == expected, "Expected \(expected), got \(actual)", file: file, line: line)
}

func expectNil<T>(_ value: T?, file: StaticString = #fileID, line: UInt = #line) {
    expect(value == nil, "Expected nil, got \(String(describing: value))", file: file, line: line)
}

private struct MissingValue: Error, CustomStringConvertible {
    let file: StaticString
    let line: UInt
    var description: String { "\(file):\(line): Expected a value" }
}

func requireValue<T>(_ value: T?, file: StaticString = #fileID, line: UInt = #line) throws -> T {
    guard let value else { throw MissingValue(file: file, line: line) }
    return value
}

@main
struct TestRunner {
    static func main() {
        let selection = WindowSelectionTests()
        let history = WindowHistoryTests()
        let tests: [(String, () throws -> Void)] = [
            ("No selection for an empty window list", selection.testOpeningWithoutWindowsDoesNotStartSelection),
            ("Initial choice and navigation wrapping", selection.testInitialSelectionSkipsMostRecentAndWrapsInBothDirections),
            ("Single-window selection", selection.testSingleWindowStaysSelectedAndRejectsInvalidIndices),
            ("Distinct identities for duplicate window labels", selection.testDuplicateLabelsKeepDistinctWindowsInOriginalOrder),
            ("Recency scoped to process and window", history.testFocusRanksAreScopedToProcessAndWindow),
            ("Rank removal for closed windows and terminated apps", history.testClosingWindowsAndTerminatingAppsRemoveTheirRanks),
            ("Rank preservation after an empty WindowServer result", history.testEmptyWindowServerResultRetainsRanks)
        ]
        for (name, test) in tests {
            let previousFailures = failures
            do {
                try test()
            } catch {
                failures += 1
                print(error)
            }
            print("\(previousFailures == failures ? "PASS" : "FAIL") \(name)")
        }
        print("Ran \(tests.count) tests with \(failures) failures.")
        if failures > 0 { exit(EXIT_FAILURE) }
    }
}
