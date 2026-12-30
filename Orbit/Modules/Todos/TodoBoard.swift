import SwiftUI
import UniformTypeIdentifiers

extension TodoCardRef: Transferable {
    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: UTType(exportedAs: "dev.3xhaust.orbit.todo-card", conformingTo: .data))
            .visibility(.ownProcess)
    }
}

struct TodoBoard: View {
    static let accent = Color(red: 0.39, green: 0.34, blue: 0.94)
    @Binding var projectID: String?
    let search: String
    let now: Date
    @Binding var editor: TodoDraft?
    @Binding var deletion: TodoDraft?
    @Binding var failure: String?
    @State private var target: String?
    @State private var selectedDate: Date?
    @State private var allDates = false
    @State private var importantOnly = false
    @State private var showAllColumns = false
    @Environment(\.colorScheme) private var scheme
    private let store = TodoStore.shared

    private var week: TodoWeek { TodoWeek(containing: selectedDate ?? now) }
    private var archived: Bool { projectID.map { store.project($0).archived } == true }
    private var filtered: Bool { projectID != nil || importantOnly }

    var body: some View {
        let columns = store.board(projectID: projectID, query: search, week: allDates ? nil : week, importantOnly: importantOnly)
            .filter { showAllColumns || $0.primary || !$0.items.isEmpty }
        GeometryReader { bounds in
            let compact = bounds.size.width < 760
            ScrollViewReader { proxy in
                VStack(alignment: .leading, spacing: compact ? 12 : 16) {
                    heading
                    HStack(spacing: 8) {
                        dates
                        Spacer(minLength: 0)
                        progress(columns, compact: compact)
                        filters(columns, proxy: proxy)
                    }
                    if archived {
                        Label("Archived project", systemImage: "archivebox").font(.orbitCaption).foregroundStyle(.secondary)
                    } else if !search.isEmpty && columns.allSatisfy({ $0.items.isEmpty }) {
                        Text("No matching to-dos").font(.orbitCaption).foregroundStyle(.secondary)
                    }
                    lanes(columns, compact: compact)
                }
                .padding(compact ? 12 : 20)
            }
        }
        .background(Self.accent.opacity(scheme == .dark ? 0.06 : 0.035))
    }

    private var heading: some View {
        HStack(spacing: 10) {
            Text(allDates ? "All To-Dos".loc : "Weekly board".loc)
                .font(.system(size: 22, weight: .bold)).foregroundStyle(Palette.ink)
            if let projectID {
                let project = store.project(projectID)
                Button { self.projectID = nil } label: {
                    HStack(spacing: 4) { Text(project.name).lineLimit(1); Image(systemName: "xmark") }
                        .font(.orbitCaption).foregroundStyle(project.tint)
                        .padding(.horizontal, 8).padding(.vertical, 4).background(project.tint.opacity(0.1), in: Capsule())
                }.buttonStyle(.plain).help("All Projects".loc)
            }
            if importantOnly {
                Button { importantOnly = false } label: { Image(systemName: "flag.fill").foregroundStyle(.orange) }
                    .buttonStyle(.plain).help("Important".loc)
            }
            Spacer()
            Button { create() } label: {
                Label("New To-Do", systemImage: "plus").font(.orbitBodyEmphasized).foregroundStyle(.white)
                    .padding(.horizontal, 14).frame(height: 34)
                    .background(Self.accent, in: RoundedRectangle(cornerRadius: 9))
            }.buttonStyle(.plain).disabled(archived).opacity(archived ? 0.5 : 1)
        }
    }

    private var dates: some View {
        HStack(spacing: 6) {
            HStack(spacing: 0) {
                Button { changeWeek(-1) } label: {
                    Image(systemName: "chevron.left").frame(width: 26, height: 30).contentShape(Rectangle())
                }.help("Previous week".loc)
                Label((week.start..<week.end.addingTimeInterval(-1)).formatted(.interval.year().month(.abbreviated).day()), systemImage: "calendar")
                    .lineLimit(1).minimumScaleFactor(0.8).foregroundStyle(allDates ? Palette.inkSecondary : Palette.ink)
                Button { changeWeek(1) } label: {
                    Image(systemName: "chevron.right").frame(width: 26, height: 30).contentShape(Rectangle())
                }.help("Next week".loc)
            }.boardControl()
            Button { selectedDate = nil; allDates = false } label: {
                Text("This week").padding(.horizontal, 9).boardControl(selected: !allDates && week.contains(now))
            }
            Button { allDates = true } label: {
                Text("All dates").padding(.horizontal, 9).boardControl(selected: allDates)
            }
        }.buttonStyle(.plain).font(.orbitCaption.weight(.medium))
    }

    private func changeWeek(_ direction: Int) {
        selectedDate = Calendar.current.date(byAdding: .weekOfYear, value: direction, to: week.start)
        allDates = false
    }

    private func progress(_ columns: [TodoColumn], compact: Bool) -> some View {
        let done = columns.first { $0.id == TodoOption.done.id }?.items.count ?? 0
        let total = columns.reduce(0) { $0 + ($1.id == TodoOption.cancelled.id ? 0 : $1.items.count) }
        return HStack(spacing: 8) {
            if !compact { Text("Completion progress").foregroundStyle(.secondary) }
            ProgressView(value: Double(done), total: Double(max(1, total)))
                .progressViewStyle(.linear).tint(Self.accent).frame(width: compact ? 46 : 86)
            Text(verbatim: "\(done) / \(total)").monospacedDigit()
        }
        .font(.orbitCaption.weight(.medium)).fixedSize().accessibilityElement(children: .combine)
        .help("Completion progress".loc)
    }

    private func filters(_ columns: [TodoColumn], proxy: ScrollViewProxy) -> some View {
        Menu {
            Picker("Project", selection: $projectID) {
                Text("All Projects").tag(String?.none)
                ForEach(store.projects) { project in
                    Label(project.name, systemImage: project.archived ? "archivebox" : project.symbol).tag(Optional(project.id))
                }
            }
            Toggle("Important", isOn: $importantOnly)
            Divider()
            Toggle("Show all statuses", isOn: $showAllColumns)
            Menu("Jump to column") {
                ForEach(columns) { column in
                    Button { withAnimation { proxy.scrollTo(column.id, anchor: .leading) } } label: {
                        Label(column.status.name, systemImage: column.status.symbol)
                    }
                }
            }
        } label: { Label("Filter", systemImage: "line.3.horizontal.decrease") }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .padding(.horizontal, 9).boardControl(selected: filtered)
    }

    private func lanes(_ columns: [TodoColumn], compact: Bool) -> some View {
        GeometryReader { space in
            let gap: CGFloat = compact ? 8 : 14
            let minWidth: CGFloat = compact ? 142 : 168
            let count = min(columns.count, max(1, Int((space.size.width + gap) / (minWidth + gap))))
            let width = (space.size.width + gap) / CGFloat(count) - gap
            ScrollView(.horizontal) {
                HStack(spacing: gap) {
                    ForEach(columns) { column in
                        lane(column, compact: width < 185)
                            .frame(width: width, height: space.size.height).id(column.id)
                    }
                }
            }.scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        }
    }

    private func lane(_ column: TodoColumn, compact: Bool) -> some View {
        let status = column.status
        let highlighted = target == column.id
        let color = tint(status)
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return VStack(spacing: 0) {
            HStack(spacing: compact ? 4 : 7) {
                Image(systemName: status.symbol).foregroundStyle(color)
                Text(status.name).font(.orbitBody.bold()).lineLimit(1).minimumScaleFactor(0.8).help(status.name)
                Text(column.items.count.formatted()).font(.orbitMicro.bold().monospacedDigit()).foregroundStyle(color)
                    .padding(.horizontal, 6).padding(.vertical, 3).background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 5))
                Spacer(minLength: 0)
                Button { create(status.id) } label: {
                    Image(systemName: "plus").foregroundStyle(.secondary).frame(width: 22, height: 26).contentShape(Rectangle())
                }.buttonStyle(.plain).help("New To-Do".loc).accessibilityLabel("New To-Do").disabled(archived)
            }.padding(.horizontal, compact ? 8 : 12).frame(height: 46)
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(column.items) { item in card(item, compact: compact) }
                    Button { create(status.id) } label: {
                        Label("Add To-Do", systemImage: "plus").font(.orbitCaption.weight(.medium))
                            .frame(maxWidth: .infinity, minHeight: 32).contentShape(Rectangle())
                            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(color.opacity(0.28), style: StrokeStyle(dash: [4, 3])))
                    }.buttonStyle(.plain).foregroundStyle(.secondary).disabled(archived)
                }.padding(.horizontal, compact ? 6 : 10).padding(.bottom, 12)
            }.scrollBounceBehavior(.basedOnSize)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(color.opacity(highlighted ? 0.20 : scheme == .dark ? 0.13 : 0.075), in: shape)
        .overlay(shape.strokeBorder(highlighted ? color : .clear, lineWidth: 2))
        .contentShape(Rectangle())
        .dropDestination(for: TodoCardRef.self) { cards, _ in
            guard cards.count == 1, let card = cards.first else { return false }
            return move(card, to: column.id)
        } isTargeted: { active in
            if active { target = column.id } else if target == column.id { target = nil }
        }
    }

    private func tint(_ status: TodoOption) -> Color {
        switch status.id {
        case "active": Self.accent
        case "blocked": .orange
        case "done": Color(red: 0.08, green: 0.68, blue: 0.49)
        default: status.tint
        }
    }

    private func create(_ status: String = TodoOption.pending.id) {
        var draft = TodoDraft(projectID: projectID ?? TodoOption.inbox.id, statusID: status)
        if !allDates { draft.due = week.defaultDue(now: now) }
        if importantOnly { draft.priority = 1 }
        editor = draft
    }

    private func card(_ item: TodoItem, compact: Bool) -> some View {
        let project = store.project(item.projectID)
        let reference = TodoCardRef(item)
        let priority: Color = item.important ? .red : item.priority == 2 ? .orange : .blue
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 5) {
                Text(project.name).font(.orbitMicro.bold()).foregroundStyle(project.tint).lineLimit(1)
                    .padding(.horizontal, 6).padding(.vertical, 4).background(project.tint.opacity(0.1), in: RoundedRectangle(cornerRadius: 5))
                    .help(project.name)
                Spacer(minLength: 0)
                HStack(spacing: 3) {
                    Image(systemName: "flag.fill")
                    Text(verbatim: "P\(item.priority)")
                }.font(.orbitMicro.bold()).foregroundStyle(priority).fixedSize()
            }
            Text(item.title).font(.orbitBodyEmphasized).foregroundStyle(item.closed ? Palette.inkSecondary : Palette.ink)
                .strikethrough(item.closed).lineLimit(3).fixedSize(horizontal: false, vertical: true)
            if let checklist = TodoChecklist(item.notes) {
                HStack(spacing: 6) {
                    Image(systemName: "checklist")
                    Text(verbatim: "\(checklist.completed)/\(checklist.total)").monospacedDigit()
                    ProgressView(value: Double(checklist.completed), total: Double(checklist.total))
                        .progressViewStyle(.linear).tint(checklist.completed == checklist.total ? tint(.done) : Self.accent)
                }.font(.orbitCaption).foregroundStyle(.secondary).help(item.notes)
            } else if !item.notes.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    if item.statusID == "blocked" { Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange) }
                    Text(item.notes).lineLimit(2)
                }.font(.orbitCaption).foregroundStyle(.secondary)
            }
            HStack(spacing: 5) {
                if let due = item.due {
                    Image(systemName: item.notify && due.date > now ? "bell" : "calendar")
                    Text(dateLabel(due)).lineLimit(1).minimumScaleFactor(0.8)
                        .foregroundStyle(!item.closed && due.isOverdue(now: now, calendar: .current) ? Color.red : Palette.inkSecondary)
                        .help(due.label)
                }
                Spacer(minLength: 0)
                if item.completed { Image(systemName: "checkmark.circle").foregroundStyle(tint(.done)) }
                else if item.kind != .task { Image(systemName: item.kind.symbol).help(item.kind.title.loc) }
                Menu { actions(item, reference: reference) } label: { Image(systemName: "ellipsis") }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("More actions")
            }.font(.orbitMicro).foregroundStyle(.secondary)
        }
        .padding(compact ? 9 : 13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(scheme == .dark ? Palette.raised : Palette.canvas, in: RoundedRectangle(cornerRadius: 11))
        .shadow(color: .black.opacity(0.045), radius: 2, y: 1)
        .contentShape(Rectangle())
        .onTapGesture { editor = TodoDraft(item: item) }
        .accessibilityAction { editor = TodoDraft(item: item) }
        .draggable(reference)
        .contextMenu { actions(item, reference: reference) }
    }

    private func dateLabel(_ due: TodoDue) -> String {
        if allDates || Calendar.current.isDateInToday(due.date) || Calendar.current.isDateInTomorrow(due.date) { return due.label }
        let day = due.date.formatted(.dateTime.month(.abbreviated).day())
        return due.timed ? day + " " + due.date.formatted(date: .omitted, time: .shortened) : day
    }

    @ViewBuilder private func actions(_ item: TodoItem, reference: TodoCardRef) -> some View {
        Button("Edit To-Do") { editor = TodoDraft(item: item) }
        Menu("Move to status") {
            ForEach(store.statuses) { status in
                Button { move(reference, to: status.id) } label: {
                    Label(status.name, systemImage: status.symbol)
                }.disabled(status.id == item.statusID)
            }
        }
        Button("Delete", role: .destructive) { deletion = TodoDraft(item: item) }
    }

    @discardableResult private func move(_ card: TodoCardRef, to id: String) -> Bool {
        do {
            try store.move(card, to: id)
            return true
        } catch {
            failure = error.localizedDescription
            return false
        }
    }
}

private extension View {
    func boardControl(selected: Bool = false) -> some View {
        frame(height: 30)
            .contentShape(Rectangle())
            .foregroundStyle(selected ? TodoBoard.accent : Palette.ink)
            .background(selected ? TodoBoard.accent.opacity(0.1) : Palette.page, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(selected ? TodoBoard.accent.opacity(0.3) : Palette.hairline))
    }
}
