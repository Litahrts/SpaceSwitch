import AppKit

struct WindowSelectionTests {
    func testOpeningWithoutWindowsDoesNotStartSelection() {
        expectNil(WindowSelection(windows: [], initially: .next))
        expectNil(WindowSelection(windows: [], initially: .previous))
    }

    func testInitialSelectionSkipsMostRecentAndWrapsInBothDirections() throws {
        let windows = [window(1), window(2), window(3)]
        var forward = try requireValue(WindowSelection(windows: windows, initially: .next))
        var backward = try requireValue(WindowSelection(windows: windows, initially: .previous))

        expectEqual(forward.selected.window.id, 2)
        expectEqual(backward.selected.window.id, 3)
        forward.move(.previous)
        forward.move(.previous)
        expectEqual(forward.selected.window.id, 3)
        backward.move(.next)
        expectEqual(backward.selected.window.id, 1)
    }

    func testSingleWindowStaysSelectedAndRejectsInvalidIndices() throws {
        var selection = try requireValue(WindowSelection(windows: [window(1)], initially: .previous))
        selection.move(.next)
        selection.move(.previous)
        expect(!selection.select(-1))
        expect(!selection.select(1))
        expect(!selection.select(0))
        expectEqual(selection.selected.window.id, 1)
    }

    func testDuplicateLabelsKeepDistinctWindowsInOriginalOrder() throws {
        let windows = [
            window(1, app: "Editor", title: "Untitled"),
            window(2, app: "Browser", title: "Untitled"),
            window(3, app: "Editor", title: "Untitled"),
            window(4, app: "Editor", title: "Notes")
        ]
        var selection = try requireValue(WindowSelection(windows: windows, initially: .next))
        expectEqual(selection.entries.map(\.label), [
            "Editor — Untitled (1)", "Browser — Untitled", "Editor — Untitled (2)", "Editor — Notes"
        ])
        expect(selection.select(2))
        expectEqual(selection.selected.window.id, 3)
    }

    private func window(_ id: CGWindowID, app: String = "Editor", title: String = "Untitled") -> SwitchableWindow {
        SwitchableWindow(id: id, application: .current, appName: app, title: title,
                         icon: NSImage(size: .zero), accessibilityElement: nil)
    }
}
