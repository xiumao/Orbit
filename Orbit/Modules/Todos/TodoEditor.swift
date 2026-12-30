import SwiftUI
import UserNotifications

struct TodoEditor: View {
    @State var draft: TodoDraft
    var compact = false
    let close: () -> Void
    private let store = TodoStore.shared
    @State private var input: String
    private let initialProject: String
    private let initialDue: TodoDue?
    private let initialPriority: Int
    @State private var manualProject = false
    @State private var manualKind = false
    @State private var detected: TodoInput?
    @State private var manualDate = false
    @State private var manualPriority = false
    @State private var automatic = true
    @State private var failure: String?
    @State private var saving = false
    @State private var saveTask: Task<Void, Never>?
    @FocusState private var focused: Bool

    init(draft: TodoDraft, compact: Bool = false, close: @escaping () -> Void) {
        _draft = State(initialValue: draft)
        _input = State(initialValue: draft.title)
        initialProject = draft.projectID
        initialDue = draft.due
        initialPriority = draft.priority
        self.compact = compact
        self.close = close
    }

    private var editing: Bool { draft.revision != nil }
    private var canSave: Bool { !saving && !draft.cleanTitle.isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label(editing ? "Edit To-Do".loc : "New To-Do".loc, systemImage: "checklist")
                    .font(.orbitSection).foregroundStyle(Palette.accent)
                Spacer()
                if !editing {
                    Toggle("Smart input", isOn: $automatic)
                        .toggleStyle(.switch).controlSize(.small).font(.orbitCaption)
                        .onChange(of: automatic) { parse() }
                }
            }
            HStack {
                TextField("What needs doing?", text: $input)
                    .textFieldStyle(.plain).font(.orbitSearch).focused($focused)
                    .onChange(of: input) { parse() }
                    .onSubmit { save() }
                Picker("Priority", selection: Binding(get: { draft.priority }, set: { value in
                    manualPriority = true
                    draft.priority = value
                })) {
                    ForEach(0...3, id: \.self) { value in Text(verbatim: "P\(value)").tag(value) }
                }.labelsHidden().frame(width: 65)
            }
            .padding(.horizontal, 12).frame(height: 44).card()
            if let detected, detected.title != input.trimmingCharacters(in: .whitespacesAndNewlines) {
                Label(detected.title, systemImage: "text.badge.checkmark").font(.orbitCaption)
                    .foregroundStyle(.secondary).lineLimit(1)
            }
            if !compact {
                TextField("Notes", text: $draft.notes, axis: .vertical)
                    .lineLimit(2...5).textFieldStyle(.plain).padding(12).card()
            }
            HStack(spacing: 8) {
                Picker("Project", selection: Binding(get: { draft.projectID }, set: { value in
                    manualProject = true
                    draft.projectID = value
                })) {
                    ForEach(store.projects.filter { !$0.archived || $0.id == draft.projectID }) { option in
                        Label(option.name, systemImage: option.symbol).tag(option.id)
                    }
                }
                Picker("Task type", selection: Binding(get: { draft.kind }, set: { value in
                    manualKind = true
                    draft.kind = value
                })) {
                    ForEach(TodoKind.allCases, id: \.self) { kind in
                        Label(kind.title.loc, systemImage: kind.symbol).tag(kind)
                    }
                }
                Picker("Status", selection: $draft.statusID) {
                    ForEach(store.statuses) { option in Label(option.name, systemImage: option.symbol).tag(option.id) }
                }
            }.labelsHidden().lineLimit(1)
            if !editing && automatic {
                Text("Example: Fix login #Orbit !0 /bug").font(.orbitMicro).foregroundStyle(.secondary)
            }
            schedule
            if let failure {
                Text(failure).font(.orbitCaption).foregroundStyle(.red).lineLimit(compact ? 2 : nil).help(failure)
            }
            HStack {
                if compact {
                    Text("Return to add · Esc to cancel").font(.orbitMicro).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Cancel", action: close).buttonStyle(PillButtonStyle(prominent: false)).keyboardShortcut(.cancelAction)
                Button(editing ? "Save".loc : "Add To-Do".loc, action: save)
                    .buttonStyle(PillButtonStyle()).keyboardShortcut(.defaultAction).disabled(!canSave)
            }
        }
        .disabled(saving)
        .onDisappear { saveTask?.cancel() }
        .defaultFocus($focused, true)
        .task(id: draft.id) {
            await Task.yield()
            guard !Task.isCancelled else { return }
            focused = true
        }
    }

    @ViewBuilder private var schedule: some View {
        HStack(spacing: 10) {
            if let due = draft.due {
                DatePicker("Due date", selection: Binding(get: { due.date }, set: { date in
                    manualDate = true
                    draft.due?.date = date
                }), displayedComponents: due.timed ? [.date, .hourAndMinute] : [.date])
                .labelsHidden().datePickerStyle(.field)
                Toggle("Time", isOn: Binding(get: { due.timed }, set: { timed in
                    manualDate = true
                    draft.due?.timed = timed
                    if timed && Calendar.current.startOfDay(for: due.date) == due.date {
                        draft.due?.date = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: due.date) ?? due.date
                    }
                }))
                if due.timed && !closed { Toggle("Alert", isOn: $draft.notify) }
                Spacer(minLength: 0)
                Button { manualDate = true; draft.due = nil; draft.notify = false } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain).help("Remove date".loc).accessibilityLabel("Remove date")
            } else {
                Button { chooseDay(0) } label: { Label("Today", systemImage: "sun.max") }
                Button { chooseDay(1) } label: { Label("Tomorrow", systemImage: "sunrise") }
                Button { chooseDay(0, timed: true) } label: { Label("Time", systemImage: "clock") }
            }
        }
        .controlSize(.small).font(.orbitCaption)
    }

    private func chooseDay(_ days: Int, timed: Bool = false) {
        manualDate = true
        let calendar = Calendar.current
        let now = Date()
        let date = timed ? calendar.nextDate(after: now, matching: DateComponents(minute: 0), matchingPolicy: .nextTime)
                         : calendar.date(byAdding: .day, value: days, to: calendar.startOfDay(for: now))
        draft.due = TodoDue(date: date ?? now, timed: timed)
        draft.notify = false
    }

    private func parse() {
        let parsed = !editing && automatic ? TodoInput.parse(input, projects: store.projects) : TodoInput(title: input)
        detected = parsed
        draft.title = parsed.title
        if !editing {
            if !manualDate { draft.due = parsed.due ?? initialDue }
            if !manualPriority { draft.priority = parsed.priority ?? initialPriority }
            if !manualKind { draft.kind = parsed.kind ?? .task }
            if !manualProject { draft.projectID = parsed.projectID ?? initialProject }
        }
    }

    private var closed: Bool { draft.statusID == TodoOption.done.id || draft.statusID == TodoOption.cancelled.id }

    private func save() {
        guard canSave else { return }
        saving = true
        saveTask = Task { @MainActor in
            do {
                if draft.scheduledAlarm && !closed {
                    guard let due = draft.due, due.date > Date() else { throw TodoError.past }
                    guard try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) else {
                        throw TodoError.denied
                    }
                }
                try Task.checkCancellation()
                try store.save(draft)
                close()
                if !editing { Toast.show("To-Do added") }
            } catch {
                failure = error.localizedDescription
                saving = false
            }
        }
    }
}
