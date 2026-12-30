import AppKit
import SwiftUI
@testable import Orbit

@main struct SnippetDragTests {
    @MainActor static func main() async throws {
        guard let home = ProcessInfo.processInfo.environment["CFFIXED_USER_HOME"],
              Storage.root.resolvingSymlinksInPath().path.hasPrefix(URL(fileURLWithPath: home).resolvingSymlinksInPath().path + "/")
        else { fatalError("Use an isolated temporary home") }
        let samples = ["First", "Second", "Third"].map { Snippet(name: $0, keyword: "", content: $0) }
        try JSONEncoder().encode(samples).write(to: Storage.root.appendingPathComponent("snippets.json"), options: .withoutOverwriting)
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        let store = SnippetStore.shared
        store.sortOrder = .manual
        let window = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 880, height: 680),
                              styleMask: [.titled, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.alphaValue = 0.01
        window.ignoresMouseEvents = true
        let host = NSHostingView(rootView: ScrollView { SnippetsPage().padding(48) })
        host.sizingOptions = []
        host.safeAreaRegions = []
        window.contentView = FloatingPanel.container(for: host)
        window.orderBack(nil)
        defer { window.orderOut(nil) }
        try await Task.sleep(for: .milliseconds(300))
        let frame = window.frame
        var failures = 0
        func check(_ result: Bool, _ label: String) {
            if !result { failures += 1 }
            print(result ? "PASS \(label)" : "FAIL \(label)")
        }
        func rows(in view: NSView) -> [SnippetDragRow.RowView] {
            if let row = view as? SnippetDragRow.RowView { return [row] }
            return view.subviews.flatMap { rows(in: $0) }
        }
        let views = rows(in: host).sorted { $0.convert($0.bounds, to: nil).midY > $1.convert($1.bounds, to: nil).midY }
        guard views.count == samples.count else { print("FAIL: expected three manual rows, got \(views.count)"); exit(1) }
        let frames = views.map { $0.convert($0.bounds, to: nil) }
        let handle = NSPoint(x: frames[0].minX + 18, y: frames[0].midY)
        let bottom = NSPoint(x: frames[2].midX, y: frames[2].midY)
        let top = NSPoint(x: frames[0].midX, y: frames[0].midY)
        let middle = NSPoint(x: frames[1].midX, y: frames[1].midY)
        check(views.allSatisfy { !$0.mouseDownCanMoveWindow }, "rows exclude window dragging")
        func mouse(_ type: NSEvent.EventType, _ point: NSPoint) {
            let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                          windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
            window.sendEvent(event)
        }
        mouse(.leftMouseDown, middle)
        mouse(.leftMouseUp, middle)
        check(SnippetsPageModel.shared.selection == samples[1].id && store.snippets == samples, "click selects without moving")
        mouse(.leftMouseDown, handle)
        mouse(.leftMouseDragged, middle)
        try await Task.sleep(for: .milliseconds(80))
        check(views[0].row?.dropTarget == samples[1].id, "drag highlights the hovered row")
        mouse(.leftMouseDragged, bottom)
        check(window.frame == frame && store.snippets == samples, "drag keeps window and order stable before release")
        mouse(.leftMouseUp, bottom)
        check(store.snippets == [samples[1], samples[2], samples[0]], "drag handle down two rows")
        check(SnippetsPageModel.shared.selection == samples[0].id, "selection follows dragged snippet")
        try await Task.sleep(for: .milliseconds(350))
        mouse(.leftMouseDown, bottom)
        mouse(.leftMouseDragged, top)
        mouse(.leftMouseUp, top)
        check(store.snippets == samples, "drag row body back to top")
        try await Task.sleep(for: .milliseconds(350))
        mouse(.leftMouseDown, top)
        mouse(.leftMouseDragged, middle)
        mouse(.leftMouseUp, NSPoint(x: 650, y: middle.y))
        check(store.snippets == samples, "dropping outside the list cancels the move")
        check(views.allSatisfy { $0.row?.dropTarget == nil }, "release clears the drop highlight")
        check(window.frame == frame && window.isMovableByWindowBackground, "window stays put without disabling background dragging")
        if failures > 0 { exit(1) }
    }
}
