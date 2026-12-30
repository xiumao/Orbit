import SwiftUI

struct TodoPage: View {
    @Binding var board: Bool
    private let store = TodoStore.shared
    @State private var filter = TodoFilter.all
    @State private var projectID: String?
    @State private var statusID: String?
    private enum Management: Identifiable {
        case projects, statuses, shortcuts
        var id: Self { self }
    }
    @State private var managing: Management?
    @State private var search = ""
    @State private var editor: TodoDraft?
    @State private var deletion: TodoDraft?
    @State private var failure: String?

    var body: some View {
        VStack(spacing: 0) {
            if let error = store.error {
                Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
            } else {
                toolbar
                if let error = store.alertError {
                    HStack {
                        Text(error).foregroundStyle(.red)
                        Button("OK") { store.alertError = nil }
                    }.padding(8)
                }
                if board {
                    TimelineView(.everyMinute) { context in
                        TodoBoard(projectID: $projectID, search: search, now: context.date,
                                  editor: $editor, deletion: $deletion, failure: $failure)
                    }
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: Space.group) {
                            PageHeader(title: "To-Dos", subtitle: "Projects and tasks stored on this Mac.") {
                                Button {
                                    editor = TodoDraft(projectID: projectID ?? TodoOption.inbox.id)
                                } label: { Label("New To-Do", systemImage: "plus") }
                                .buttonStyle(PillButtonStyle()).disabled(projectID.map { store.project($0).archived } == true)
                            }
                            controls
                            TimelineView(.everyMinute) { context in results(now: context.date) }
                            PageShortcuts(page: .todos)
                        }.padding(24)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onChange(of: projectID) { if projectID != nil && filter == .inbox { filter = .all } }
        .onChange(of: store.statuses) {
            if let statusID, !store.statuses.contains(where: { $0.id == statusID }) { self.statusID = nil }
        }
        .sheet(item: $managing) { section in
            if section == .shortcuts {
                VStack {
                    PageShortcuts(page: .todos)
                    Button("OK") { managing = nil }.keyboardShortcut(.defaultAction)
                }.padding(20).frame(width: 460)
            } else { TodoOptions(isStatus: section == .statuses) }
        }
        .sheet(item: $editor) { draft in
            TodoEditor(draft: draft) { editor = nil }
                .padding(24).frame(width: 480)
        }
        .alert("Delete To-Do?", isPresented: .init(get: { deletion != nil }, set: { if !$0 { deletion = nil } }), presenting: deletion) { item in
            Button("Delete", role: .destructive) { perform { try store.delete(item) } }
            Button("Cancel", role: .cancel) {}
        } message: { item in
            Text("Permanently delete “%@”?".loc(item.title))
        }
        .alert("Could not update to-do", isPresented: .init(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK") {}
        } message: { Text(failure ?? "") }
    }

    private func perform(_ operation: () throws -> Void) {
        do { try operation() } catch { failure = error.localizedDescription }
    }

    private var toolbar: some View {
        HStack(spacing: 16) {
            ForEach([true, false], id: \.self) { isBoard in
                Button { board = isBoard } label: {
                    Label(isBoard ? "Board".loc : "List".loc, systemImage: isBoard ? "rectangle.split.3x1" : "list.bullet")
                        .font(.orbitBodyEmphasized).foregroundStyle(board == isBoard ? TodoBoard.accent : Palette.inkSecondary)
                        .frame(height: 48).padding(.horizontal, 4).contentShape(Rectangle())
                        .overlay(alignment: .bottom) { if board == isBoard { Capsule().fill(TodoBoard.accent).frame(height: 3) } }
                }.accessibilityAddTraits(board == isBoard ? .isSelected : [])
            }
            Spacer(minLength: 0)
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                TextField("Search to-dos", text: $search).textFieldStyle(.plain)
                if !search.isEmpty {
                    Button { search = "" } label: { Image(systemName: "xmark.circle.fill") }.help("Clear".loc)
                }
            }
            .foregroundStyle(Palette.inkSecondary).padding(.horizontal, 10).frame(maxWidth: 210, minHeight: 30)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 8))
            Button { TodoPanel.shared.toggle(.list) } label: { Image(systemName: "rectangle.on.rectangle") }
                .help("Show To-Dos".loc)
            Menu {
                Button("Manage Projects") { managing = .projects }
                Button("Manage Statuses") { managing = .statuses }
                Button("Shortcuts") { managing = .shortcuts }
            } label: { Image(systemName: "ellipsis.circle") }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("More actions")
        }
        .buttonStyle(.plain).padding(.horizontal, 22).padding(.top, 22)
        .background(Palette.page).overlay(alignment: .bottom) { Divider() }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Picker("Project", selection: $projectID) {
                    Text("All Projects").tag(String?.none)
                    ForEach(store.projects) { option in
                        Label(option.name, systemImage: option.archived ? "archivebox" : option.symbol).tag(Optional(option.id))
                    }
                }.labelsHidden().frame(maxWidth: 180)
                Spacer()
                Picker("Status", selection: $statusID) {
                    Text("Smart List").tag(String?.none)
                    ForEach(store.statuses) { option in
                        Label(option.name, systemImage: option.symbol).tag(Optional(option.id))
                    }
                }.labelsHidden().frame(width: 150)
            }
            smartLists
            if let projectID, store.project(projectID).archived {
                Label("Archived project", systemImage: "archivebox").font(.orbitCaption).foregroundStyle(.secondary)
            } else if statusID == nil && filter == .today {
                Text("Includes overdue to-dos.").font(.orbitCaption).foregroundStyle(.secondary)
            }
        }
    }

    private var smartLists: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
            ForEach(TodoFilter.allCases, id: \.self) { choice in
                let selected = choice == filter && statusID == nil
                Button {
                    filter = choice
                    statusID = nil
                    if choice == .inbox { projectID = nil }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: choice.symbol).frame(width: 18)
                            .foregroundStyle(selected ? Palette.canvas : Palette.accent)
                        Text(choice.title.loc).font(.orbitBodyEmphasized).lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(selected ? Palette.canvas : Palette.ink)
                    .padding(.horizontal, 12).frame(height: 40)
                    .background(selected ? Palette.ink : Palette.surface, in: RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    @ViewBuilder private func results(now: Date) -> some View {
        let results = store.results(filter, projectID: projectID, statusID: statusID, query: search, now: now)
        if results.isEmpty {
            TodoEmpty(searching: !search.isEmpty)
        } else {
            LazyVStack(spacing: 0) {
                ForEach(results) { item in
                    HStack(spacing: 10) {
                        TodoRow(item: item, now: now,
                                changeStatus: { id in perform { try store.setStatus(item, to: id) } },
                                toggle: { perform { try store.toggle(item) } },
                                open: { editor = TodoDraft(item: item) })
                        Menu {
                            Button("Edit To-Do") { editor = TodoDraft(item: item) }
                            Button("Delete", role: .destructive) { deletion = TodoDraft(item: item) }
                        } label: { Image(systemName: "ellipsis.circle") }
                        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                        .accessibilityLabel("More actions")
                    }
                    .padding(.horizontal, 14)
                    if item.id != results.last?.id { RowDivider() }
                }
            }
            .card()
        }
    }
}

extension TodoOption {
    static let colors: [Color] = [.secondary, .blue, Palette.deepGreen, .orange, .red, .purple, .pink, .teal]
    var tint: Color { Self.colors.indices.contains(color) ? Self.colors[color] : .secondary }
}

private struct TodoOptions: View {
    let isStatus: Bool
    private let store = TodoStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var editing: TodoOption?
    @State private var name = ""
    @State private var color = 1
    @State private var failure: String?
    @State private var removing: TodoOption?

    private var options: [TodoOption] { isStatus ? store.statuses : store.projects }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(isStatus ? "Manage Statuses".loc : "Manage Projects".loc).font(.orbitTitle)
                Spacer()
                Button("Done") { dismiss() }.buttonStyle(PillButtonStyle(prominent: false))
            }
            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(options) { option in
                        HStack {
                            Image(systemName: option.symbol).foregroundStyle(option.tint).frame(width: 20)
                            Text(option.name).lineLimit(1).help(option.name)
                            Spacer()
                            if option.archived { Text("Archived").foregroundStyle(.secondary) }
                            if option != .inbox && !TodoOption.defaults.contains(option) {
                                Button { select(option) } label: { Image(systemName: "pencil") }.help("Edit".loc)
                                if isStatus {
                                    Button { removing = option } label: { Image(systemName: "trash") }.help("Delete".loc)
                                } else {
                                    Button(option.archived ? "Restore Project".loc : "Archive Project".loc) {
                                        var changed = option
                                        changed.archived.toggle()
                                        save(changed)
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 10).frame(height: 32)
                        .background(editing?.id == option.id ? Palette.accent.opacity(0.1) : Color.clear, in: RoundedRectangle(cornerRadius: 8))
                    }
                }
            }.frame(height: 235).padding(6).card()
            TextField(isStatus ? "Status name".loc : "Project name".loc, text: $name)
                .textFieldStyle(.roundedBorder).onSubmit { submit() }
            HStack(spacing: 8) {
                ForEach(TodoOption.colors.indices, id: \.self) { index in
                    Button { color = index } label: {
                        Circle().fill(TodoOption.colors[index]).frame(width: 19, height: 19)
                            .overlay { if color == index { Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.white) } }
                    }.buttonStyle(.plain).accessibilityLabel("Color".loc + " \(index + 1)")
                }
                Spacer()
                if editing != nil { Button("Cancel") { select(nil) } }
                Button(editing == nil ? "Add".loc : "Save".loc) { submit() }
                    .buttonStyle(PillButtonStyle()).disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            if let failure { Text(failure).font(.orbitCaption).foregroundStyle(.red) }
        }
        .padding(24).frame(width: 480)
        .alert("Delete status?", isPresented: .init(get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing) { option in
            Button("Delete", role: .destructive) {
                do { try store.removeStatus(option.id); select(nil) }
                catch { failure = error.localizedDescription }
            }
            Button("Cancel", role: .cancel) {}
        } message: { option in Text(option.name) }
    }

    private func select(_ option: TodoOption?) {
        editing = option
        name = option?.name ?? ""
        color = option?.color ?? 1
        failure = nil
    }

    private func submit() {
        var option = editing ?? TodoOption(id: UUID().uuidString, name: name, symbol: "", color: color)
        option.name = name
        option.color = color
        save(option)
    }

    private func save(_ option: TodoOption) {
        do { try store.saveOption(option, isStatus: isStatus); select(nil) }
        catch { failure = error.localizedDescription }
    }
}

struct TodoEmpty: View {
    let searching: Bool
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: searching ? "magnifyingglass" : "checkmark.circle")
                .font(.system(size: 26, weight: .light)).foregroundStyle(Palette.accent)
            Text(searching ? "No matching to-dos".loc : "No to-dos in this view".loc)
                .font(.orbitBody).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 120)
    }
}

struct TodoRow: View {
    let item: TodoItem
    private let store = TodoStore.shared
    let now: Date
    let changeStatus: (String) -> Void
    let toggle: () -> Void
    let open: () -> Void

    var body: some View {
        let project = store.project(item.projectID)
        let status = store.status(item.statusID)
        HStack(spacing: 10) {
            Button(action: toggle) {
                Image(systemName: item.closed ? status.symbol : "circle")
                    .font(.system(size: 18, weight: .light))
                    .foregroundStyle(item.completed ? Palette.deepGreen : Palette.inkSecondary)
                    .frame(width: 24, height: 30).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(item.closed ? "Mark Incomplete".loc : "Complete To-Do".loc)
            Button(action: open) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 5) {
                        Text(verbatim: "P\(item.priority)").font(.orbitMicro.bold())
                            .foregroundStyle(item.priority == 0 ? Color.red : item.important ? .orange : .secondary)
                        Text(item.title).strikethrough(item.closed).lineLimit(1).font(.orbitBodyEmphasized)
                        if !item.notes.isEmpty { Image(systemName: "note.text").foregroundStyle(.secondary) }
                    }
                    HStack(spacing: 6) {
                        Label(project.name, systemImage: project.symbol).foregroundStyle(project.tint).lineLimit(1)
                        Label(item.kind.title.loc, systemImage: item.kind.symbol).lineLimit(1)
                        if let due = item.due {
                            Text(due.label).foregroundStyle(!item.closed && due.isOverdue(now: now, calendar: .current) ? Color.red : Palette.inkSecondary)
                        }
                        if item.notify, let date = item.dueDate, date > now { Image(systemName: "bell") }
                    }
                    .font(.orbitMicro).foregroundStyle(.secondary).lineLimit(1)
                }
                .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Menu {
                ForEach(store.statuses) { option in
                    Button { changeStatus(option.id) } label: {
                        Label(option.name, systemImage: status.id == option.id ? "checkmark" : option.symbol)
                    }
                }
            } label: {
                Text(status.name).font(.orbitCaption).foregroundStyle(status.tint).lineLimit(1)
            }
            .menuStyle(.borderlessButton).frame(width: 100).help(status.name)
        }
    }
}

extension TodoDue {
    var label: String {
        let calendar = Calendar.current
        let day: String
        if calendar.isDateInToday(date) { day = "Today".loc }
        else if calendar.isDateInTomorrow(date) { day = "Tomorrow".loc }
        else { day = date.formatted(date: .abbreviated, time: .omitted) }
        return timed ? day + " " + date.formatted(date: .omitted, time: .shortened) : day
    }
}
