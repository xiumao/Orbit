@testable import Orbit

@main struct LanguageToolsTests {
    @MainActor static func main() {
        let pages = Set(Page.allCases.map(\.rawValue))
        let actions = Set(OrbitAction.allCases.map(\.rawValue))
        precondition(!pages.contains("input") && !pages.contains("spell"))
        precondition(!actions.contains("spellCheck"))
        precondition(pages.contains("translate") && actions.contains("translate"))
        precondition(actions.contains("cleanKeyboard"))
        print("PASS: Korean Input and spelling removed; translation and keyboard cleaning available")
    }
}
