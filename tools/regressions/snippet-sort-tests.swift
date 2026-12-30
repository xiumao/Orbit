import Foundation
@testable import Orbit

@main struct SnippetSortTests {
    @MainActor static func main() async throws {
        guard let home = ProcessInfo.processInfo.environment["CFFIXED_USER_HOME"],
              Storage.root.resolvingSymlinksInPath().path.hasPrefix(URL(fileURLWithPath: home).resolvingSymlinksInPath().path + "/")
        else { fatalError("Use an isolated temporary home") }

        var passed = 0
        func check(_ condition: Bool, _ message: String) {
            guard condition else { fatalError(message) }
            passed += 1
            print("PASS \(message)")
        }
        let file = Storage.root.appendingPathComponent("snippets.json")
        if CommandLine.arguments.contains("--reload") {
            let restored = SnippetStore.shared
            check(restored.sortOrder == .manual, "manual mode survives restart")
            check(restored.search("").map(\.name) == ["Build", "Other", "Fix", "Ship"], "manual order survives restart")
            check(restored.search("").first?.used == 4, "latest usage survives restart")
            return
        }
        guard !FileManager.default.fileExists(atPath: file.path) else { fatalError("Expected a fresh temporary home") }
        let fix = Snippet(name: "Fix", keyword: ";fix", content: "repair", folder: "Work", used: 1)
        let other = Snippet(name: "Other", keyword: ";note", content: "note", used: 3)
        let build = Snippet(name: "Build", keyword: ";build", content: "fix", folder: "Work", used: 3)
        let ship = Snippet(name: "Ship", keyword: ";ship", content: "release", folder: "Work")
        let original = [fix, other, build, ship]
        try JSONEncoder().encode(original).write(to: file, options: .withoutOverwriting)
        let store = SnippetStore.shared
        let page = SnippetsPageModel.shared
        check(store.sortOrder == .usage, "usage is the default")
        check(page.visibleSnippets(in: store) == [other, build, fix, ship], "descending counts with stable ties")
        check(!store.move(ship.id, to: fix.id, within: original), "usage order rejects moves")
        page.query = "fix"
        check(page.visibleSnippets(in: store) == [build, fix], "settings filters retain usage order")
        check(store.search("fix") == [fix, build], "quick search still prioritizes exact matches")
        store.sortOrder = .manual
        check(store.search("") == original, "manual mode begins with stored order")
        page.folder = "Work"
        let visible = page.visibleSnippets(in: store)
        check(visible == [fix, build], "combined search and folder preserve manual order")
        check(!store.move(other.id, to: fix.id, within: visible), "hidden rows cannot be dragged")
        check(!store.move(fix.id, to: fix.id, within: visible), "self drop is ignored")
        check(store.move(fix.id, to: build.id, within: visible), "move down")
        check(store.snippets == [build, other, fix, ship], "hidden rows keep their positions")
        check(store.move(fix.id, to: build.id, within: store.snippets), "move up")
        check(store.snippets == [fix, build, other, ship], "moving across multiple rows shifts rather than swaps")
        check(store.move(build.id, to: fix.id, within: store.snippets), "place build first")
        check(store.move(other.id, to: fix.id, within: store.snippets), "restore hidden slot")
        store.markUsed(build.id)
        var draft = build
        draft.content = "edited"
        store.update(draft)
        check(store.snippet(id: build.id)?.used == 4, "edits cannot overwrite usage counts")
        let manual = store.snippets
        store.sortOrder = .usage
        store.markUsed(other.id)
        store.markUsed(other.id)
        check(store.search("").first?.id == other.id, "usage order responds to new uses")
        store.sortOrder = .manual
        check(store.search("").map(\.id) == manual.map(\.id), "switching back preserves manual order")
        let deadline = ContinuousClock.now.advanced(by: .seconds(3))
        while ContinuousClock.now < deadline {
            if Storage.load([Snippet].self, from: "snippets.json") == store.snippets { break }
            try await Task.sleep(for: .milliseconds(30))
        }
        check(Storage.load([Snippet].self, from: "snippets.json") == store.snippets, "manual order saved to disk")
        print("\(passed) snippet sort checks passed")
    }
}
