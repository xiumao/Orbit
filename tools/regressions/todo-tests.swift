import CoreGraphics
import Foundation

enum Storage { static func dir(_ name: String) -> URL { fatalError("Tests require an isolated database") } }
extension String { var loc: String { self } }

@main struct TodoTests {
    @MainActor static func main() throws {
        var passed = 0
        func check(_ condition: Bool, _ message: String) {
            guard condition else { fatalError(message) }
            passed += 1
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        func date(_ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
        }
        let now = date(22, 10, 5)
        check(TodoChecklist("Normal notes [x]") == nil, "Ordinary notes remain text")
        let checklist = TodoChecklist("- [x] Implement\n- [ ] Test\n  - [X] Review\nNotes")
        check(checklist?.completed == 2 && checklist?.total == 3, "Markdown checklist progress")
        let week = TodoWeek(containing: date(29), calendar: calendar)
        check(week.start == date(28) && week.end == date(35), "Monday through Sunday across New Year")
        check(!week.contains(date(27, 23, 59)) && week.contains(date(28)), "Monday included")
        check(week.contains(date(34, 23, 59)) && !week.contains(date(35)), "Next Monday excluded")
        check(week.defaultDue(now: date(30, 18), calendar: calendar).date == date(30), "Current week keeps today")
        check(week.defaultDue(now: now, calendar: calendar).date == date(28), "Other week creates on its Monday")
        var pacific = calendar
        pacific.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        let spring = pacific.date(from: DateComponents(year: 2026, month: 3, day: 8, hour: 14))!
        let daylightWeek = TodoWeek(containing: spring, calendar: pacific)
        check(daylightWeek.end.timeIntervalSince(daylightWeek.start) == 167 * 3600, "Week handles spring daylight saving")
        func parse(_ text: String, _ title: String, _ due: Date?, timed: Bool = true, priority: Int? = nil) {
            let value = TodoInput.parse(text, now: now, calendar: calendar)
            check(value == TodoInput(title: title, due: due.map { TodoDue(date: $0, timed: timed) }, priority: priority), text)
        }
        parse(" 明天下午3点开会 ", "开会", date(23, 15))
        parse("明天早上9点半开会", "开会", date(23, 9, 30))
        parse("今天下午三点开会 !1", "开会", date(22, 15), priority: 1)
        parse("今天提交代码", "提交代码", date(22), timed: false)
        parse("后天18：20 寄件", "寄件", date(24, 18, 20))
        parse("今晚8点跑步", "跑步", date(22, 20))
        parse("明早八点出发", "出发", date(23, 8))
        parse("30分钟后拿快递", "拿快递", date(22, 10, 35))
        parse("24小时后打电话", "打电话", date(23, 10, 5))
        parse("下周一提交需求 #工作", "提交需求 #工作", date(28), timed: false)
        parse("周五下午两点写周报", "写周报", date(25, 14))
        parse("星期天做饭", "做饭", date(27), timed: false)
        parse("下周三上午10点15分去机场", "去机场", date(30, 10, 15))
        parse("09:00 取书", "取书", date(23, 9))
        parse("今天9点取书", "取书", date(22, 9))
        parse("吃早餐 !1", "吃早餐", nil, priority: 1)
        for literal in ["明天", "明天下午3点", "明天25:30开会", "今天9点75分起床", "买 3 点心", "每周五下午3点写周报", "读《明天》", "👩🏻‍💻 发布新版", ""] {
            parse(literal, literal, nil)
        }
        let allDay = TodoDue(date: date(22), timed: false)
        let scheduled = TodoDue(date: date(22, 9), timed: true)
        check(!allDay.isOverdue(now: now, calendar: calendar), "All-day still current")
        check(scheduled.isOverdue(now: now, calendar: calendar), "Timed task overdue")
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("Todo.store")
        let weekly = TodoStore(url: directory.appendingPathComponent("Weekly.store"))
        for (index, due) in [date(28), date(34, 23, 59), date(35), nil].enumerated() {
            var draft = TodoDraft(statusID: ["pending", "done", "review", "cancelled"][index])
            draft.title = "Week task \(index)"
            draft.priority = index
            draft.due = due.map { TodoDue(date: $0, timed: true) }
            try weekly.save(draft)
        }
        let visible = weekly.board(week: week)
        check(visible.filter(\.primary).map(\.id) == ["pending", "active", "blocked", "done"], "Four primary lanes")
        check(visible.flatMap(\.items).map(\.statusID) == ["pending", "done"], "Week includes completed tasks by due date")
        check(weekly.board(query: "task 1", week: week, importantOnly: true).flatMap(\.items).count == 1, "Search, week and priority combine")
        check(weekly.board(importantOnly: true).flatMap(\.items).count == 2, "Priority filter excludes P2 and P3")
        check(weekly.board().flatMap(\.items).count == 4, "All dates includes undated and future tasks")
        var store = TodoStore(url: url)
        check(store.error == nil && store.items.isEmpty, store.error ?? "Fresh database")
        func rejects(_ expected: TodoError, _ action: () throws -> Void) throws {
            do { try action(); fatalError("Expected \(expected)") }
            catch let error as TodoError { check(error == expected, error.localizedDescription) }
        }
        var project = TodoOption(id: "work", name: "Orbit", symbol: "folder.fill", color: 3)
        let status = TodoOption(id: "qa", name: "Testing", symbol: "circle.fill", color: 1)
        try store.saveOption(project, isStatus: false)
        try store.saveOption(status, isStatus: true)
        try rejects(.duplicate) { try store.saveOption(TodoOption(id: "other", name: " orbit ", symbol: "", color: 0), isStatus: false) }
        let parsed = TodoInput.parse("明天下午3点修复登录异常 #Orbit !0 /bug", projects: store.projects, now: now, calendar: calendar)
        check(parsed.title == "修复登录异常" && parsed.priority == 0 && parsed.kind == .bug && parsed.projectID == project.id && parsed.due?.date == date(23, 15), "Developer shorthand")
        let multiword = TodoOption(id: "two", name: "Orbit Tools", symbol: "folder.fill", color: 2)
        let withSpace = TodoInput.parse("Fix #123 /bug #orbit tools !1", projects: [project, multiword])
        check(withSpace.title == "Fix #123" && withSpace.projectID == multiword.id && withSpace.kind == .bug && withSpace.priority == 1, "Project with spaces, preserve issue number")
        check(TodoInput.parse("Fix #Orbit /unknown", projects: [project]).title == "Fix #Orbit /unknown", "Unknown suffix stays literal")
        check(TodoInput.parse("Fix#Orbit", projects: [project]).projectID == nil, "Require project separator")
        parse("Fix #123 !3", "Fix #123", nil, priority: 3)
        parse("Fix !4", "Fix !4", nil)
        check(TodoInput.parse("UI /需求").kind == .feature && TodoInput.parse("UI /개선").kind == .improvement, "Localized type")
        var draft = TodoDraft(projectID: project.id)
        let today = TodoDue(date: Calendar.current.startOfDay(for: Date()), timed: false)
        check(draft.due == today && !draft.notify, "New project task defaults to today without an alert")
        try rejects(.invalid) { try store.save(draft) }
        draft.title = " Login "
        draft.notes = "Handle OAuth callback"
        draft.kind = .bug
        draft.statusID = status.id
        draft.priority = 0
        draft.due = scheduled
        check(!draft.scheduledAlarm, "Alerts are opt-in")
        draft.notify = true
        check(draft.scheduledAlarm, "Timed alert")
        draft.notify = false
        try store.save(draft)
        try rejects(.changed) { try store.save(draft) }
        try rejects(.inUse) { try store.removeStatus(status.id) }
        var second = TodoDraft()
        check(second.due == today, "Quick entry defaults to today")
        second.title = "Inbox task"
        try store.save(second)
        store = TodoStore(url: url)
        check(store.items.count == 2 && store.project(project.id) == project && store.status(status.id) == status, "Persisted options")
        let item = store.items[0]
        check(item.title == "Login" && item.due == scheduled && item.kind == .bug, "Priority ordering and persistence")
        check(store.results(query: "orbit callback bug testing p0").count == 1, "Multi-field search")
        check(store.results(.important).count == 1 && store.results(.inbox).first?.id == second.id, "Smart lists")
        check(store.results(.today).contains { $0.id == second.id && $0.due == today }, "Saved task appears in Today after reopening")
        check(TodoDraft(item: item).due == scheduled, "Editing preserves an existing date and time")
        check(TodoFilter.today.matches(item, now: now, calendar: calendar), "Due today")
        let columns = store.board()
        check(columns.map(\.id) == ["pending", "active", "review", "blocked", "qa", "done", "cancelled"], "Board includes empty and custom statuses before closed columns")
        check(columns.flatMap(\.items).count == 2 && columns.first(where: { $0.id == status.id })?.items.first == item, "Cards grouped by status")
        check(store.board(projectID: project.id, query: "OAuth P0").flatMap(\.items) == [item], "Project and text filters combine on the board")
        check(store.board(query: "no match").allSatisfy { $0.items.isEmpty }, "Empty search keeps drop targets")
        let originalCard = TodoCardRef(item)
        try store.move(originalCard, to: status.id)
        check(item.revision == originalCard.revision, "Drop on current column is a no-op")
        try rejects(.invalid) { try store.move(originalCard, to: "missing") }
        try store.move(originalCard, to: TodoOption.done.id)
        check(store.board().first(where: { $0.id == "done" })?.items == [item] && store.results(.completed) == [item], "Drop updates both board and list")
        try rejects(.changed) { try store.move(originalCard, to: "blocked") }
        try store.move(TodoCardRef(item), to: TodoOption.cancelled.id)
        check(store.board().last?.items == [item], "Cancelled tasks remain visible")
        try store.toggle(item)
        check(item.statusID == status.id && item.notes == draft.notes && item.projectID == project.id, "Reopen preserves custom status and task data")
        let stale = TodoDraft(item: item)
        try store.toggle(item)
        try rejects(.changed) { try store.save(stale) }
        try rejects(.changed) { try store.delete(stale) }
        check(store.results(.completed).count == 1 && store.results(.all).count == 1, "Completed only")
        try store.toggle(item)
        check(item.statusID == status.id, "Reopen in previous status")
        try store.setStatus(item, to: TodoOption.cancelled.id)
        check(store.results(.all).count == 1 && store.results(statusID: TodoOption.cancelled.id).count == 1, "Cancelled filter")
        try store.setStatus(item, to: TodoOption.active.id)
        check(store.results(.active).count == 1, "Active filter")
        var alarm = TodoDraft(item: item)
        alarm.notify = true
        alarm.due = TodoDue(date: Date().addingTimeInterval(3600), timed: true)
        try store.save(alarm)
        check(item.notify, "Opted-in future task stores notification preference")
        try store.toggle(item)
        check(!item.notify, "Completing task clears pending notification")
        try store.toggle(item)
        check(!item.notify && item.statusID == TodoOption.active.id, "Reopening does not restore alarm silently")
        var updated = TodoDraft(item: item)
        updated.title = "New title"
        updated.due = nil
        updated.notes = "New note"
        updated.priority = 3
        updated.kind = .documentation
        try store.save(updated)
        check(store.items.last?.id == item.id && item.title == "New title" && item.notes == "New note" && item.due == nil, "Edit updates priority ordering and content")
        check(TodoDraft(item: item).due == nil, "Editing an undated task does not assign today")
        check(store.results(query: "new note P3 documentation").count == 1, "Search after edit")
        try store.removeStatus(status.id)
        project.archived = true
        try store.saveOption(project, isStatus: false)
        check(store.results().count == 1 && store.results(projectID: project.id).count == 1, "Archived tasks retained")
        check(store.board().flatMap(\.items).count == 1 && store.board(projectID: project.id).flatMap(\.items) == [item], "Archived project explicitly selectable")
        var invalid = TodoDraft(projectID: project.id)
        invalid.title = "New"
        try rejects(.invalid) { try store.save(invalid) }
        invalid.projectID = TodoOption.inbox.id
        invalid.statusID = "unknown"
        try rejects(.invalid) { try store.save(invalid) }
        check(store.results(query: "New").isEmpty, "No archived results in Launcher")
        check(TodoInput.parse("Fix #Orbit", projects: store.projects).projectID == nil, "Archived project ignored")
        project.name = "Renamed"
        project.archived = false
        try store.saveOption(project, isStatus: false)
        check(store.results(query: "renamed").count == 1, "Restore project")
        let final = TodoDraft(item: item)
        let deletedCard = TodoCardRef(item)
        try store.delete(final)
        try rejects(.changed) { try store.move(deletedCard, to: "pending") }
        try rejects(.changed) { try store.save(final) }
        store = TodoStore(url: url)
        check(store.items.count == 1 && store.statuses == TodoOption.defaults, "Persistent deletion")
        var moved = TodoDraft(item: store.items[0])
        moved.projectID = project.id
        try store.save(moved)
        check(store.results(.inbox).isEmpty && store.results(projectID: project.id).count == 1, "Move to another project")
        var newCard = TodoDraft(projectID: project.id, statusID: "blocked")
        newCard.title = "Board task"
        try store.save(newCard)
        let blocked = store.board().first(where: { $0.id == "blocked" })!.items[0]
        check(blocked.projectID == project.id && blocked.due == .today, "Column creation keeps project and today")
        try store.move(TodoCardRef(blocked), to: "review")
        store = TodoStore(url: url)
        check(store.board().first(where: { $0.id == "review" })?.items.first?.id == newCard.id, "Moved card persists after reopening")
        for screen in [CGRect(x: -1680, y: 120, width: 1680, height: 1050), CGRect(x: 0, y: 40, width: 360, height: 400)] {
            for quick in [true, false] {
                for point in [CGPoint(x: screen.minX, y: screen.minY), CGPoint(x: screen.maxX, y: screen.maxY)] {
                    let frame = TodoPlacement.frame(near: point, screen: screen, quick: quick)
                    check(screen.contains(frame), "Panel must fit on the active display")
                }
            }
        }
        print("PASS: \(passed) to-do checks")
    }
}
