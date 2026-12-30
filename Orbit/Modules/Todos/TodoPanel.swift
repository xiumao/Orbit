import SwiftUI

@MainActor @Observable
final class TodoPanel {
    enum Mode { case add, list }
    static let shared = TodoPanel()
    private let store = TodoStore.shared
    @ObservationIgnored private let panel = FloatingPanel(contentRect: .zero)
    @ObservationIgnored private let router = KeyRouter()
    private(set) var mode = Mode.list
    var pinned = false
    var editor: TodoDraft?
    var search = ""
    var today = false
    var projectID: String?
    var selection: String?
    var failure: String?

    private init() {
        panel.onResignKey = { [weak self] in
            guard let self, !self.pinned, self.editor == nil, self.panel.isVisible else { return }
            self.hide()
        }
        panel.onEscape = { [weak self] in self?.hide(); return true }
    }

    func toggle(_ requested: Mode) {
        if panel.isVisible, editor != nil { panel.makeKeyAndOrderFront(nil); return }
        if panel.isVisible, mode == requested { hide(); return }
        present(requested, draft: requested == .add ? TodoDraft() : nil)
    }

    func edit(id: String) {
        guard let item = store.items.first(where: { $0.id == id }) else { return }
        if panel.isVisible, editor != nil { panel.makeKeyAndOrderFront(nil); return }
        if panel.isVisible { editor = TodoDraft(item: item); panel.makeKeyAndOrderFront(nil); return }
        present(.list, draft: TodoDraft(item: item))
    }

    private func present(_ requested: Mode, draft: TodoDraft?) {
        guard store.error == nil else { MainWindow.show(.todos); return }
        mode = requested
        projectID = nil
        pinned = false
        search = ""
        today = false
        selection = nil
        failure = nil
        editor = draft
        let screen = NSScreen.active.visibleFrame
        let frame = TodoPlacement.frame(near: NSEvent.mouseLocation, screen: screen, quick: requested == .add)
        panel.setFrame(frame, display: false)
        panel.setContent(TodoPanelView(controller: self))
        panel.present(at: frame)
        router.install(on: panel) { [weak self] key in self?.handle(key) ?? false }
    }

    func complete(_ item: TodoItem) {
        do { try store.toggle(item); failure = nil }
        catch { failure = error.localizedDescription }
    }

    private func handle(_ key: KeyRouter.Key) -> Bool {
        guard (panel.firstResponder as? NSTextView)?.hasMarkedText() != true else { return false }
        if case .escape = key {
            if mode == .list && editor != nil { editor = nil } else { hide() }
            return true
        }
        guard mode == .list, editor == nil else { return false }
        let items = store.results(today ? .today : .all, projectID: projectID, query: search, now: Date())
        guard !items.isEmpty else { return false }
        let index = items.firstIndex { $0.id == selection } ?? 0
        switch key {
        case .up: selection = items[max(0, index - 1)].id
        case .down: selection = items[min(items.count - 1, index + 1)].id
        case .enter(_, let command):
            let item = items[index]
            if command { complete(item) }
            else { editor = TodoDraft(item: item) }
        default: return false
        }
        return true
    }

    func hide() {
        router.remove()
        panel.orderOut(nil)
        panel.contentView = nil
        search = ""
        selection = nil
        editor = nil
        pinned = false
    }
}

private struct TodoPanelView: View {
    @Bindable var controller: TodoPanel
    private let store = TodoStore.shared
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            if let draft = controller.editor {
                ScrollView {
                    TodoEditor(draft: draft, compact: controller.mode == .add) {
                        if controller.mode == .add { controller.hide() }
                        else { controller.editor = nil }
                    }
                    .id(draft.id).padding(20)
                }
            } else {
                header
                Divider()
                TimelineView(.everyMinute) { context in list(now: context.date) }
                Divider()
                footer
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .panelShell()
        .onChange(of: store.projects) {
            if let id = controller.projectID, store.project(id).archived { controller.projectID = nil }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "checklist").foregroundStyle(Palette.accent)
            Text("To-Dos").font(.orbitSection)
            Spacer()
            Picker("To-Dos", selection: $controller.today) {
                Text("All").tag(false)
                Text("Today").tag(true)
            }.labelsHidden().pickerStyle(.segmented).fixedSize()
            Button { controller.pinned.toggle() } label: {
                Image(systemName: controller.pinned ? "pin.fill" : "pin")
                    .foregroundStyle(controller.pinned ? Palette.accent : Palette.inkSecondary)
            }.help("Keep To-Dos on Top".loc)
            Button { controller.hide() } label: { Image(systemName: "xmark") }.help("Close".loc)
        }
        .buttonStyle(.plain).padding(.horizontal, 16).frame(height: 48).background(WindowDragArea())
    }

    private func list(now: Date) -> some View {
        let items = store.results(controller.today ? .today : .all, projectID: controller.projectID, query: controller.search, now: now)
        let selected = items.first { $0.id == controller.selection } ?? items.first
        return VStack(spacing: 0) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search to-dos", text: $controller.search).textFieldStyle(.plain).focused($focused)
                    .onAppear { focused = true }
                    .onChange(of: controller.search) { controller.selection = nil }
                    .onChange(of: controller.today) { controller.selection = nil }
                Picker("Project", selection: $controller.projectID) {
                    Text("All Projects").tag(String?.none)
                    ForEach(store.projects.filter { !$0.archived }) { project in
                        Text(project.name).tag(Optional(project.id))
                    }
                }.labelsHidden().frame(width: 128).onChange(of: controller.projectID) { controller.selection = nil }
                Text(items.count.formatted()).font(.orbitCaption).foregroundStyle(.secondary)
            }.padding(.horizontal, 16).frame(height: 40)
            if let error = controller.failure ?? store.alertError {
                Text(error).font(.orbitCaption).foregroundStyle(.red).padding(.horizontal, 16)
            }
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 2) {
                        if items.isEmpty { TodoEmpty(searching: !controller.search.isEmpty) }
                        ForEach(items) { item in
                            TodoRow(item: item, now: now, changeStatus: { id in
                                do { try store.setStatus(item, to: id); controller.failure = nil }
                                catch { controller.failure = error.localizedDescription }
                            }, toggle: { controller.complete(item) }, open: {
                                controller.selection = item.id
                                controller.editor = TodoDraft(item: item)
                            })
                            .padding(.horizontal, 8)
                            .background(item.id == selected?.id ? Palette.accent.opacity(0.11) : Color.clear,
                                        in: RoundedRectangle(cornerRadius: 9))
                            .id(item.id)
                        }
                    }.padding(.horizontal, 8)
                }
                .onChange(of: selected?.id) { if let selected { proxy.scrollTo(selected.id) } }
            }
        }
    }

    private var footer: some View {
        HStack {
            Button { openPage() } label: { Label("Open Orbit", systemImage: "arrow.up.right.square") }
                .buttonStyle(.plain).foregroundStyle(.secondary)
            Spacer()
            Text("⌘↩").foregroundStyle(.secondary).help("Complete To-Do".loc)
            Button {
                controller.editor = TodoDraft(projectID: controller.projectID ?? TodoOption.inbox.id)
            } label: { Label("New To-Do", systemImage: "plus") }
            .buttonStyle(PillButtonStyle())
        }.padding(.horizontal, 16).frame(height: 48)
    }

    private func openPage() {
        controller.hide()
        MainWindow.show(.todos)
    }
}
