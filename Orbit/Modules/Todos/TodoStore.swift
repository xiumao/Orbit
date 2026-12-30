import Foundation
import Observation
import SwiftData
import UserNotifications

@Model final class TodoCategory {
    @Attribute(.unique) var id: String
    var name: String
    var color: Int
    var isStatus: Bool
    var archived: Bool
    var created: Date

    init(option: TodoOption, isStatus: Bool) {
        id = option.id
        name = option.name
        color = option.color
        self.isStatus = isStatus
        archived = false
        created = Date()
    }

    var option: TodoOption {
        TodoOption(id: id, name: name, symbol: isStatus ? "circle.fill" : "folder.fill", color: color, archived: archived)
    }
}

enum TodoError: String, LocalizedError {
    case unavailable = "Could not open the local task database."
    case changed = "This to-do changed. Reopen it to see the latest version."
    case invalid = "Check the title, project and status."
    case duplicate = "Choose a unique, nonempty name."
    case inUse = "Move all to-dos out of this status first."
    case denied = "Allow notifications for Orbit or turn off the alert."
    case past = "Choose a future time or turn off the alert."

    var errorDescription: String? { rawValue.loc }
}

@MainActor @Observable
final class TodoStore {
    static let shared = TodoStore(url: Storage.dir("Todo").appendingPathComponent("Todo.store"), notifications: true)
    @ObservationIgnored private var context: ModelContext?
    @ObservationIgnored private var categories: [TodoCategory] = []
    private let notifications: Bool
    private(set) var items: [TodoItem] = []
    private(set) var projects = [TodoOption.inbox]
    private(set) var statuses = TodoOption.defaults
    private(set) var error: String?
    var alertError: String?

    init(url: URL, notifications: Bool = false) {
        self.notifications = notifications
        do {
            let schema = Schema([TodoItem.self, TodoCategory.self])
            let config = ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)
            let container = try ModelContainer(for: schema, configurations: [config])
            let context = ModelContext(container)
            context.autosaveEnabled = false
            categories = try context.fetch(FetchDescriptor<TodoCategory>(sortBy: [SortDescriptor(\.created)]))
            items = try context.fetch(FetchDescriptor<TodoItem>()).sorted(by: TodoItem.ordered)
            self.context = context
            refreshOptions()
        } catch {
            self.error = TodoError.unavailable.localizedDescription + " " + error.localizedDescription
        }
    }

    private func refreshOptions() {
        projects = [.inbox] + categories.filter { !$0.isStatus }.map(\.option)
        statuses = TodoOption.defaults + categories.filter(\.isStatus).map(\.option)
    }

    private func commit(_ context: ModelContext) throws {
        do { try context.save() }
        catch { context.rollback(); throw error }
    }

    func saveOption(_ option: TodoOption, isStatus: Bool) throws {
        guard let context else { throw TodoError.unavailable }
        let name = option.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let options = isStatus ? statuses : projects
        guard !name.isEmpty, !options.contains(where: { $0.id != option.id && $0.name.caseInsensitiveCompare(name) == .orderedSame }) else {
            throw TodoError.duplicate
        }
        if let existing = categories.first(where: { $0.id == option.id && $0.isStatus == isStatus }) {
            existing.name = name
            existing.color = option.color
            existing.archived = !isStatus && option.archived
            try commit(context)
        } else {
            guard !projects.contains(where: { $0.id == option.id }), !statuses.contains(where: { $0.id == option.id }) else { throw TodoError.invalid }
            let category = TodoCategory(option: option, isStatus: isStatus)
            category.name = name
            context.insert(category)
            try commit(context)
            categories.append(category)
        }
        refreshOptions()
    }

    func removeStatus(_ id: String) throws {
        guard let context, let category = categories.first(where: { $0.id == id && $0.isStatus }) else { throw TodoError.invalid }
        guard !items.contains(where: { $0.statusID == id }) else { throw TodoError.inUse }
        context.delete(category)
        try commit(context)
        categories.removeAll { $0 === category }
        refreshOptions()
    }

    func project(_ id: String) -> TodoOption { projects.first { $0.id == id } ?? .inbox }
    func status(_ id: String) -> TodoOption { statuses.first { $0.id == id } ?? .pending }

    func save(_ draft: TodoDraft) throws {
        guard let context else { throw TodoError.unavailable }
        let existing = items.first { $0.id == draft.id }
        guard existing?.revision == draft.revision else { throw TodoError.changed }
        guard !draft.cleanTitle.isEmpty, (0...3).contains(draft.priority),
              statuses.contains(where: { $0.id == draft.statusID }),
              projects.contains(where: { $0.id == draft.projectID && (!$0.archived || existing?.projectID == $0.id) }) else {
            throw TodoError.invalid
        }
        let item = existing ?? TodoItem(id: draft.id, title: draft.cleanTitle)
        let hadAlert = item.notify
        let oldStatus = item.statusID
        let wasClosed = item.closed
        if existing == nil { context.insert(item) }
        item.title = draft.cleanTitle
        item.notes = draft.notes
        item.projectID = draft.projectID
        item.statusID = draft.statusID
        if !wasClosed && item.closed { item.previousStatus = oldStatus }
        item.priority = draft.priority
        item.kindName = draft.kind.rawValue
        item.timed = draft.due?.timed == true
        item.dueDate = draft.due.map { $0.timed ? $0.date : Calendar.current.startOfDay(for: $0.date) }
        item.notify = draft.scheduledAlarm && !item.closed && (item.dueDate ?? .distantPast) > Date()
        item.revision += 1
        item.modified = Date()
        try commit(context)
        if existing == nil { items.append(item) }
        items.sort(by: TodoItem.ordered)
        if notifications && (hadAlert || item.notify) { updateAlert(item) }
    }

    func board(projectID: String? = nil, query: String = "", week: TodoWeek? = nil, importantOnly: Bool = false) -> [TodoColumn] {
        let visible = results(projectID: projectID, query: query).filter { item in
            if importantOnly && !item.important { return false }
            guard let week else { return true }
            return item.dueDate.map(week.contains) ?? false
        }
        let grouped = Dictionary(grouping: visible, by: \.statusID)
        let closed = [TodoOption.done, .cancelled]
        let ordered = statuses.filter { !closed.contains($0) } + closed
        return ordered.map { TodoColumn(status: $0, items: grouped[$0.id] ?? []) }
    }

    func move(_ card: TodoCardRef, to statusID: String) throws {
        guard let item = items.first(where: { $0.id == card.id }), item.revision == card.revision else { throw TodoError.changed }
        guard item.statusID != statusID else { return }
        try setStatus(item, to: statusID)
    }

    func setStatus(_ item: TodoItem, to id: String) throws {
        var draft = TodoDraft(item: item)
        draft.statusID = id
        try save(draft)
    }

    func toggle(_ item: TodoItem) throws {
        try setStatus(item, to: item.closed ? status(item.previousStatus).id : TodoOption.done.id)
    }

    func delete(_ draft: TodoDraft) throws {
        guard let context, let item = items.first(where: { $0.id == draft.id }), item.revision == draft.revision else { throw TodoError.changed }
        let notify = item.notify
        context.delete(item)
        try commit(context)
        items.removeAll { $0 === item }
        if notifications && notify { UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [draft.id]) }
    }

    func results(_ filter: TodoFilter? = nil, projectID: String? = nil, statusID: String? = nil,
                 query: String = "", now: Date = Date(), limit: Int = .max) -> [TodoItem] {
        let terms = query.split(whereSeparator: \.isWhitespace).map(String.init)
        let archived = Set(projects.filter(\.archived).map(\.id))
        var matches: [TodoItem] = []
        for item in items {
            guard projectID.map({ $0 == item.projectID }) ?? !archived.contains(item.projectID) else { continue }
            if let statusID {
                guard item.statusID == statusID else { continue }
            } else if let filter, !filter.matches(item, now: now, calendar: .current) { continue }
            if !terms.isEmpty {
                let fields = [item.title, item.notes, project(item.projectID).name, status(item.statusID).name,
                              item.kind.title.loc, item.kind.rawValue, "P\(item.priority)"]
                guard terms.allSatisfy({ term in fields.contains { $0.localizedCaseInsensitiveContains(term) } }) else { continue }
            }
            matches.append(item)
            if matches.count == limit { break }
        }
        return matches
    }

    private func updateAlert(_ item: TodoItem) {
        let center = UNUserNotificationCenter.current()
        let id = item.id
        let revision = item.revision
        center.removePendingNotificationRequests(withIdentifiers: [id])
        guard item.notify, let date = item.dueDate else { return }
        let content = UNMutableNotificationContent()
        content.title = item.title
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, date.timeIntervalSinceNow), repeats: false)
        center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger)) { [weak self] error in
            guard let error else { return }
            Task { @MainActor in
                guard let self, let current = self.items.first(where: { $0.id == id && $0.revision == revision }) else { return }
                var draft = TodoDraft(item: current)
                draft.notify = false
                do { try self.save(draft); self.alertError = error.localizedDescription }
                catch { self.alertError = error.localizedDescription }
            }
        }
    }
}
