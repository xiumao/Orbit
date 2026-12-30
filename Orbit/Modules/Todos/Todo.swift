import CoreGraphics
import Foundation
import SwiftData

enum TodoPlacement {
    static func frame(near point: CGPoint, screen: CGRect, quick: Bool) -> CGRect {
        let bounds = screen.insetBy(dx: 8, dy: 8)
        let width = min(bounds.width, quick ? 520 : 460)
        let height = min(bounds.height, quick ? 324 : 540)
        let left = quick ? bounds.midX - width / 2 : point.x + 10
        let bottom = quick ? bounds.midY - height / 2 : point.y - height - 10
        return CGRect(x: min(max(left, bounds.minX), bounds.maxX - width),
                      y: min(max(bottom, bounds.minY), bounds.maxY - height), width: width, height: height)
    }
}

enum TodoKind: String, CaseIterable, Codable {
    case task, bug, feature, improvement, documentation, research, idea

    var title: String {
        switch self {
        case .task: "Task"
        case .bug: "Bug"
        case .feature: "Feature"
        case .improvement: "Improvement"
        case .documentation: "Documentation"
        case .research: "Research"
        case .idea: "Idea"
        }
    }

    var symbol: String {
        switch self {
        case .task: "checklist"
        case .bug: "ladybug"
        case .feature: "sparkles"
        case .improvement: "wrench.and.screwdriver"
        case .documentation: "doc.text"
        case .research: "magnifyingglass"
        case .idea: "lightbulb"
        }
    }

    static func token(_ text: String) -> Self? {
        switch text.lowercased() {
        case "/task", "/任务", "/작업": .task
        case "/bug", "/缺陷", "/버그": .bug
        case "/feature", "/需求", "/新需求", "/기능": .feature
        case "/opt", "/improvement", "/优化", "/개선": .improvement
        case "/docs", "/文档", "/문서": .documentation
        case "/research", "/调研", "/조사": .research
        case "/idea", "/灵感", "/아이디어": .idea
        default: nil
        }
    }
}

struct TodoOption: Identifiable, Equatable {
    let id: String
    var name: String
    var symbol: String
    var color: Int
    var archived = false

    static let inbox = Self(id: "inbox", name: "Inbox".loc, symbol: "tray", color: 1)
    static let pending = Self(id: "pending", name: "To Do".loc, symbol: "circle", color: 0)
    static let active = Self(id: "active", name: "In Progress".loc, symbol: "circle.lefthalf.filled", color: 1)
    static let done = Self(id: "done", name: "Completed".loc, symbol: "checkmark.circle.fill", color: 2)
    static let cancelled = Self(id: "cancelled", name: "Cancelled".loc, symbol: "xmark.circle", color: 0)
    static let defaults = [pending, active,
                           Self(id: "review", name: "To Verify".loc, symbol: "checkmark.seal", color: 3),
                           Self(id: "blocked", name: "Blocked".loc, symbol: "pause.circle.fill", color: 4), done, cancelled]
}

struct TodoDue: Equatable {
    var date: Date
    var timed: Bool

    static var today: Self { Self(date: Calendar.current.startOfDay(for: Date()), timed: false) }

    func isOverdue(now: Date, calendar: Calendar) -> Bool {
        date < (timed ? now : calendar.startOfDay(for: now))
    }
}

@Model final class TodoItem {
    @Attribute(.unique) var id: String
    var title: String
    var notes: String
    var projectID: String
    var statusID: String
    var kindName: String
    var priority: Int
    var dueDate: Date?
    var timed: Bool
    var notify: Bool
    var modified: Date
    var revision: Int
    var previousStatus: String

    init(id: String = UUID().uuidString, title: String, projectID: String = TodoOption.inbox.id) {
        self.id = id
        self.title = title
        self.projectID = projectID
        notes = ""
        statusID = TodoOption.pending.id
        previousStatus = TodoOption.pending.id
        kindName = TodoKind.task.rawValue
        priority = 2
        timed = false
        notify = false
        modified = Date()
        revision = 0
    }

    var kind: TodoKind { TodoKind(rawValue: kindName) ?? .task }
    var due: TodoDue? { dueDate.map { TodoDue(date: $0, timed: timed) } }
    var completed: Bool { statusID == TodoOption.done.id }
    var closed: Bool { completed || statusID == TodoOption.cancelled.id }
    var important: Bool { priority <= 1 }

    static func ordered(_ first: TodoItem, _ second: TodoItem) -> Bool {
        if first.closed != second.closed { return !first.closed }
        if first.closed { return first.modified > second.modified }
        if first.priority != second.priority { return first.priority < second.priority }
        let left = first.dueDate ?? .distantFuture
        let right = second.dueDate ?? .distantFuture
        if left != right { return left < right }
        return first.modified > second.modified
    }
}

enum TodoFilter: String, CaseIterable {
    case all, inbox, today, active, important, completed

    var title: String {
        switch self {
        case .all: "All To-Dos"
        case .inbox: "Inbox"
        case .today: "Today"
        case .active: "In Progress"
        case .important: "Important"
        case .completed: "Completed"
        }
    }

    var symbol: String {
        switch self {
        case .all: "checklist"
        case .inbox: "tray"
        case .today: "sun.max"
        case .active: "circle.lefthalf.filled"
        case .important: "flag"
        case .completed: "checkmark.circle"
        }
    }

    func matches(_ item: TodoItem, now: Date, calendar: Calendar) -> Bool {
        if self == .completed { return item.completed }
        guard !item.closed else { return false }
        switch self {
        case .all: return true
        case .inbox: return item.projectID == TodoOption.inbox.id
        case .today: return item.dueDate.map { calendar.compare($0, to: now, toGranularity: .day) != .orderedDescending } ?? false
        case .active: return item.statusID == TodoOption.active.id
        case .important: return item.important
        case .completed: return false
        }
    }
}

struct TodoCardRef: Codable, Equatable {
    let id: String
    let revision: Int

    init(_ item: TodoItem) {
        id = item.id
        revision = item.revision
    }
}

struct TodoChecklist {
    let completed: Int
    let total: Int

    init?(_ notes: String) {
        var count = 0
        var checked = 0
        for line in notes.split(whereSeparator: \.isNewline) {
            let text = line.drop(while: \.isWhitespace)
            if text.hasPrefix("- [x] ") || text.hasPrefix("- [X] ") {
                checked += 1
            } else if !text.hasPrefix("- [ ] ") { continue }
            count += 1
        }
        guard count > 0 else { return nil }
        completed = checked
        total = count
    }
}

struct TodoWeek {
    let start: Date
    let end: Date

    init(containing date: Date, calendar: Calendar = .current) {
        var monday = calendar
        monday.firstWeekday = 2
        let interval = monday.dateInterval(of: .weekOfYear, for: date)!
        start = interval.start
        end = interval.end
    }

    func contains(_ date: Date) -> Bool { start <= date && date < end }

    func defaultDue(now: Date, calendar: Calendar = .current) -> TodoDue {
        TodoDue(date: contains(now) ? calendar.startOfDay(for: now) : start, timed: false)
    }
}

struct TodoColumn: Identifiable {
    let status: TodoOption
    let items: [TodoItem]
    var id: String { status.id }

    var primary: Bool { ["pending", "active", "blocked", "done"].contains(id) }
}

struct TodoDraft: Identifiable {
    let id: String
    let revision: Int?
    var title: String
    var notes: String
    var projectID: String
    var statusID: String
    var priority: Int
    var kind: TodoKind
    var due: TodoDue?
    var notify: Bool

    init(item: TodoItem? = nil, projectID: String = TodoOption.inbox.id, statusID: String = TodoOption.pending.id) {
        id = item?.id ?? UUID().uuidString
        revision = item?.revision
        title = item?.title ?? ""
        notes = item?.notes ?? ""
        self.projectID = item?.projectID ?? projectID
        self.statusID = item?.statusID ?? statusID
        priority = item?.priority ?? 2
        kind = item?.kind ?? .task
        due = item == nil ? .today : item?.due
        notify = item?.notify == true && (item?.dueDate ?? .distantPast) > Date()
    }

    var cleanTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }
    var scheduledAlarm: Bool { notify && due?.timed == true }
}

struct TodoInput: Equatable {
    var title: String
    var due: TodoDue?
    var priority: Int?
    var kind: TodoKind?
    var projectID: String?

    private static let relative = try! NSRegularExpression(pattern: #"^([1-9][0-9]{0,3})\s*(分钟|小时)后\s*"#)
    private static let day = try! NSRegularExpression(pattern: #"^(今天|明天|后天|今晚|明晚|明早|今早|(?:下周|这周|周|星期)[一二三四五六日天])\s*"#)
    private static let clock = try! NSRegularExpression(pattern: #"^(凌晨|早上|上午|中午|下午|傍晚|晚上)?\s*([01]?[0-9]|2[0-3]|十[一二]?|[零一二两三四五六七八九])(?:[:：]([0-5][0-9])|点(?:([0-5]?[0-9])分?|半)?)(?![0-9分半:：])\s*"#)
    private static let hours = ["零", "一", "二", "三", "四", "五", "六", "七", "八", "九", "十", "十一", "十二"]

    static func parse(_ raw: String, projects: [TodoOption] = [], now: Date = Date(), calendar: Calendar = .current) -> Self {
        let original = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        var result = Self(title: original)
        while let border = result.title.lastIndex(where: { $0.isWhitespace }) {
            let token = String(result.title[result.title.index(after: border)...])
            if token.count == 2, token.first == "!", let priority = Int(token.dropFirst()), (0...3).contains(priority), result.priority == nil {
                result.priority = priority
            } else if let kind = TodoKind.token(token), result.kind == nil {
                result.kind = kind
            } else if result.projectID == nil, let marker = result.title.lastIndex(of: "#"),
                      marker != result.title.startIndex, result.title[result.title.index(before: marker)].isWhitespace,
                      let project = projects.first(where: {
                          !$0.archived && $0.name.caseInsensitiveCompare(String(result.title[result.title.index(after: marker)...])) == .orderedSame
                      }) {
                result.projectID = project.id
                result.title = String(result.title[..<marker]).trimmingCharacters(in: .whitespacesAndNewlines)
                continue
            } else { break }
            result.title = String(result.title[..<border]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        var rest = result.title
        func consume(_ pattern: NSRegularExpression) -> [String]? {
            guard let match = pattern.firstMatch(in: rest, range: NSRange(rest.startIndex..., in: rest)) else { return nil }
            let parts = (0..<match.numberOfRanges).map { index in
                Range(match.range(at: index), in: rest).map { String(rest[$0]) } ?? ""
            }
            rest.removeFirst(parts[0].count)
            return parts
        }
        var due: TodoDue?
        if let delta = consume(relative), let count = Int(delta[1]),
           let date = calendar.date(byAdding: delta[2] == "小时" ? .hour : .minute, value: count, to: now) {
            due = TodoDue(date: calendar.dateInterval(of: .minute, for: date)?.start ?? date, timed: true)
        } else {
            let when = consume(day)?[1] ?? ""
            var offset = 0
            if when.hasPrefix("明") { offset = 1 }
            if when == "后天" { offset = 2 }
            if let last = when.last, let weekday = Array("日一二三四五六天").firstIndex(of: last),
               when.contains("周") || when.contains("星期") {
                let today = (calendar.component(.weekday, from: now) + 5) % 7
                offset = (weekday + 6) % 7 - today
                if when.hasPrefix("下") || (offset < 0 && !when.hasPrefix("这")) { offset += 7 }
            }
            guard let date = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: now)) else { return result }
            if let time = consume(clock), var hour = Int(time[2]) ?? hours.firstIndex(of: time[2] == "两" ? "二" : time[2]) {
                let period = time[1].isEmpty && when.hasSuffix("晚") ? "晚上" : time[1]
                let minute = time[0].contains("半") ? 30 : Int(time[3] + time[4]) ?? 0
                if ["下午", "傍晚", "晚上"].contains(period), (1...11).contains(hour) { hour += 12 }
                if period == "中午", (1...5).contains(hour) { hour += 12 }
                if period == "凌晨", hour == 12 { hour = 0 }
                guard var target = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: date),
                      calendar.isDate(target, inSameDayAs: date), calendar.component(.hour, from: target) == hour else { return result }
                if when.isEmpty, target <= now, let tomorrow = calendar.date(byAdding: .day, value: 1, to: target) { target = tomorrow }
                due = TodoDue(date: target, timed: true)
            } else if !when.isEmpty {
                guard rest.range(of: #"^(凌晨|早上|上午|中午|下午|傍晚|晚上)?\s*\d+[:：点]"#, options: .regularExpression) == nil else { return result }
                due = TodoDue(date: date, timed: false)
            }
        }
        guard !rest.isEmpty, let due else { return result }
        result.title = rest
        result.due = due
        return result
    }
}
