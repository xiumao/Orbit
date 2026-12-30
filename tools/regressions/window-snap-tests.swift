import AppKit
@testable import Orbit

private final class SnapWindow: NSWindow {
    var droppedMoves = 0
    var delayResize = false
    private var pendingExpansion: DispatchWorkItem?

    private func expand(to target: NSRect) {
        super.setFrame(target, display: false)
    }

    override func setFrame(_ target: NSRect, display flag: Bool) {
        pendingExpansion?.cancel()
        if isVisible && target.width > frame.width + 5 {
            let expansion = DispatchWorkItem { [weak self] in self?.expand(to: target) }
            pendingExpansion = expansion
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.03, execute: expansion)
            return
        }
        if droppedMoves > 0 && abs(target.minX - frame.minX) > 5 {
            droppedMoves -= 1
            return
        }
        if delayResize && abs(target.width - frame.width) > 5 {
            delayResize = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { self.setFrame(target, display: flag) }
            return
        }
        super.setFrame(target, display: flag)
    }
}

@main struct WindowSnapTests {
    @MainActor static func main() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        if CommandLine.arguments.contains("--window") {
            let enhanced = CommandLine.arguments.contains("--enhanced")
            let window: NSWindow = enhanced
                ? NSWindow(contentRect: .zero, styleMask: [.titled, .resizable], backing: .buffered, defer: false)
                : SnapWindow(contentRect: .zero, styleMask: [.titled, .resizable], backing: .buffered, defer: false)
            window.title = "Orbit snap test \(getpid())"
            window.ignoresMouseEvents = true
            window.alphaValue = 0.01
            window.hasShadow = false
            window.setFrame(NSScreen.screens[0].visibleFrame, display: false)
            window.orderBack(nil)
            if let test = window as? SnapWindow {
                test.delayResize = !CommandLine.arguments.contains("--manual")
                test.droppedMoves = test.delayResize ? 2 : 1
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 15) { exit(0) }
            app.run()
            return
        }
        guard AXIsProcessTrusted() else { print("Accessibility permission required for this integration test"); exit(2) }
        let enhanced = try run(manual: false, enhanced: true)
        let layouts = try run(manual: false)
        let manual = try run(manual: true)
        if !enhanced || !layouts || !manual { exit(1) }
    }

    @MainActor static func run(manual: Bool, enhanced: Bool = false) throws -> Bool {
        let helper = Process()
        helper.executableURL = Bundle.main.executableURL!
        helper.arguments = manual ? ["--window", "--manual"] : ["--window"]
        if enhanced { helper.arguments = ["--window", "--enhanced"] }
        try helper.run()
        defer { if helper.isRunning { helper.terminate() }; helper.waitUntilExit() }
        let element = AXUIElementCreateApplication(helper.processIdentifier)
        func pause(_ delay: Double) { RunLoop.main.run(until: Date().addingTimeInterval(delay)) }
        func testWindow() -> AXUIElement? {
            var list: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, kAXWindowsAttribute as CFString, &list) == .success,
                  let windows = list as? [AXUIElement] else { return nil }
            return windows.first { candidate in
                var title: CFTypeRef?
                AXUIElementCopyAttributeValue(candidate, kAXTitleAttribute as CFString, &title)
                return title as? String == "Orbit snap test \(helper.processIdentifier)"
            }
        }
        for _ in 0..<40 {
            pause(0.05)
            if testWindow() != nil { break }
        }
        guard let window = testWindow() else { print("FAIL: missing helper window"); return false }
        let manager = WindowManager.shared
        let initial = manager.frame(of: window)!
        var failures = 0
        func snap(_ layout: WindowManager.Layout) -> CGRect {
            manager.apply(layout, to: window)
            pause(0.36)
            return manager.frame(of: window)!
        }
        func check(_ ok: Bool, _ name: String) {
            if !ok { failures += 1 }
            print(ok ? "PASS" : "FAIL", name, manager.frame(of: window)!)
        }
        if enhanced {
            let attribute = "AXEnhancedUserInterface" as CFString
            let right = snap(.right)
            AXUIElementSetAttributeValue(element, attribute, kCFBooleanTrue)
            var value: CFTypeRef?
            AXUIElementCopyAttributeValue(element, attribute, &value)
            guard value as? Bool == true else {
                print("FAIL: could not enable enhanced accessibility in the test app")
                return false
            }
            pause(0.1)
            check(abs(right.minX - initial.midX) < 20, "Start on right half")
            func checkMaximize(_ name: String) {
                manager.apply(.maximize, to: window)
                pause(0.08)
                let first = manager.frame(of: window)!
                pause(0.35)
                let final = manager.frame(of: window)!
                let matches = [first, final].allSatisfy { frame in
                    abs(frame.minX - initial.minX) < 3 && abs(frame.minY - initial.minY) < 3 &&
                    abs(frame.width - initial.width) < 3 && abs(frame.height - initial.height) < 3
                }
                check(matches, name)
            }
            checkMaximize("One press from right half with enhanced accessibility")
            _ = snap(.left)
            checkMaximize("One press from left half with enhanced accessibility")
            let corner = snap(.bottomRight)
            check(abs(corner.minX - initial.midX) < 3 && abs(corner.minY - initial.midY) < 3 && abs(corner.height - initial.height / 2) < 3, "Place lower-right quarter")
            checkMaximize("One press from lower right with enhanced accessibility")
            manager.apply(.right, to: window)
            pause(0.1)
            checkMaximize("Maximize while previous layout is still animating")
            if NSScreen.screens.count > 1 {
                let other = snap(.nextDisplay)
                let half = snap(.right)
                let large = snap(.maximize)
                check(abs(half.minX - other.midX) < 3 && abs(large.width - other.width) < 3 && abs(large.minX - other.minX) < 3, "One press on second display with enhanced accessibility")
                _ = snap(.previousDisplay)
                checkMaximize("One press after moving between displays with enhanced accessibility")
            }
            value = nil
            AXUIElementCopyAttributeValue(element, attribute, &value)
            check(value as? Bool == true, "Retain enhanced accessibility")
            return failures == 0
        }
        if manual {
            manager.apply(.right, to: window)
            var custom = CGPoint(x: initial.minX + 100, y: initial.minY)
            let position = AXValueCreate(.cgPoint, &custom)!
            AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, position)
            pause(0.36)
            check(abs(manager.frame(of: window)!.minX - custom.x) < 3, "Do not override manual movement")
            return failures == 0
        }
        let half = snap(.right)
        check(abs(half.minX - initial.midX) < 20 && abs(half.maxX - initial.maxX) < 20, "Delayed resize and two lost moves")
        let wide = snap(.right)
        let narrow = snap(.right)
        check(wide.width > half.width && narrow.width < half.width && abs(wide.maxX - half.maxX) < 3 && abs(narrow.maxX - half.maxX) < 3, "Cycle stays right-aligned")
        let full = snap(.maximize)
        check(abs(full.width - initial.width) < 20 && abs(full.minX - initial.minX) < 20, "Maximize from right third")
        let repeated = snap(.maximize)
        check(repeated == full, "Repeated maximize stays in place")
        manager.apply(.right, to: window)
        let left = snap(.left)
        check(abs(left.minX - full.minX) < 3 && abs(left.width - half.width) < 3, "Most recent command wins")
        if NSScreen.screens.count > 1 {
            let other = snap(.nextDisplay)
            let otherFull = snap(.maximize)
            let screen = NSScreen.screens[1].visibleFrame
            check(abs(otherFull.width - screen.width) < 20 && abs(otherFull.height - screen.height) < 20, "Fill the second display")
            let otherRight = snap(.right)
            check(!full.contains(CGPoint(x: other.midX, y: other.midY)) && abs(otherRight.minX - otherFull.midX) < 3, "Second display right half")
            check(snap(.maximize) == otherFull, "Maximize from right half in one press")
            _ = snap(.previousDisplay)
            check(snap(.maximize) == full, "Expand a smaller display's maximized window on the first display")
            _ = snap(.nextDisplay)
            _ = snap(.right)
            _ = snap(.previousDisplay)
            let right = snap(.right)
            check(abs(right.minX - half.minX) < 3, "Previous display resets cycle")
            check(snap(.maximize) == full, "Maximize after returning to larger display")
        }
        let restored = snap(.restore)
        check(abs(restored.minX - initial.minX) < 3 && abs(restored.width - initial.width) < 3, "Restore original window")
        return failures == 0
    }
}
