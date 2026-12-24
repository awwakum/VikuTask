import Foundation
import Testing
@testable import VikunjaCore

private actor MockNotificationCenter: NotificationCenterManaging {
    private(set) var pending: [String] = []
    private(set) var removed: [String] = []
    private(set) var scheduled: [ScheduledNotificationItem] = []

    func seedPending(_ ids: [String]) {
        pending = ids
    }

    func requestAuthorization() async -> Bool { true }

    func pendingIdentifiersWithPrefix(_ prefix: String) async -> [String] {
        pending.filter { $0.hasPrefix(prefix) }
    }

    nonisolated func removePending(identifiers: [String]) {
        Task { await recordRemove(identifiers) }
    }

    private func recordRemove(_ identifiers: [String]) {
        removed.append(contentsOf: identifiers)
    }

    func schedule(_ item: ScheduledNotificationItem) async throws {
        scheduled.append(item)
    }

    func scheduleImmediateTest(title: String, body: String) async throws -> Bool {
        true
    }
}

@Suite("TaskQueryEngine and NotificationScheduler")
struct TaskQueryEngineTests {
    private static let utcCalendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        return cal
    }()

    private func makeDate(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        Self.utcCalendar.date(from: DateComponents(
            timeZone: TimeZone(secondsFromGMT: 0),
            year: year,
            month: month,
            day: day,
            hour: hour,
            minute: minute
        ))!
    }

    @Test("Smart views distinguish overdue, date-only today, timed today, and upcoming tasks")
    func smartFiltersBehavior() {
        let now = makeDate(2026, 12, 3, 14, 0)
        let yesterday = VikunjaTask(id: 1, title: "Yesterday", dueDate: makeDate(2026, 12, 2, 12, 0), projectId: 1)
        let todayMidnight = VikunjaTask(id: 2, title: "Today Date Only", dueDate: makeDate(2026, 12, 3, 0, 0), projectId: 1)
        let todayEarlierTimed = VikunjaTask(id: 3, title: "Today 09:00", dueDate: makeDate(2026, 12, 3, 9, 0), projectId: 1)
        let todayLaterTimed = VikunjaTask(id: 4, title: "Today 18:00", dueDate: makeDate(2026, 12, 3, 18, 0), projectId: 1)
        let tomorrow = VikunjaTask(id: 5, title: "Tomorrow", dueDate: makeDate(2026, 12, 4, 10, 0), projectId: 1)
        let completedToday = VikunjaTask(id: 6, title: "Done Today", done: true, dueDate: makeDate(2026, 12, 3, 10, 0), projectId: 1)

        let all = [yesterday, todayMidnight, todayEarlierTimed, todayLaterTimed, tomorrow, completedToday]

        #expect(TaskQueryEngine.isOverdue(yesterday, now: now, calendar: Self.utcCalendar) == true)
        #expect(TaskQueryEngine.isOverdue(todayMidnight, now: now, calendar: Self.utcCalendar) == false)
        #expect(TaskQueryEngine.isOverdue(todayEarlierTimed, now: now, calendar: Self.utcCalendar) == true)
        #expect(TaskQueryEngine.isOverdue(todayLaterTimed, now: now, calendar: Self.utcCalendar) == false)

        let overdue = TaskQueryEngine.filterTasks(
            tasks: all,
            selection: .smart(.overdue),
            savedFilterTaskIDs: nil,
            searchText: "",
            showCompleted: false,
            sortOption: .smart,
            now: now,
            calendar: Self.utcCalendar
        )
        #expect(Set(overdue.map(\.id)) == [1, 3])

        let today = TaskQueryEngine.filterTasks(
            tasks: all,
            selection: .smart(.today),
            savedFilterTaskIDs: nil,
            searchText: "",
            showCompleted: false,
            sortOption: .smart,
            now: now,
            calendar: Self.utcCalendar
        )
        #expect(Set(today.map(\.id)) == [2, 3, 4])

        let upcoming = TaskQueryEngine.filterTasks(
            tasks: all,
            selection: .smart(.upcoming),
            savedFilterTaskIDs: nil,
            searchText: "",
            showCompleted: false,
            sortOption: .smart,
            now: now,
            calendar: Self.utcCalendar
        )
        #expect(upcoming.map(\.id) == [5])

        let menuBar = TaskQueryEngine.menuBarSections(tasks: all, now: now, calendar: Self.utcCalendar)
        #expect(Set(menuBar.overdue.map(\.id)) == [1, 3])
        #expect(Set(menuBar.today.map(\.id)) == [2, 4]) // task 3 not duplicated!
    }

    @Test("Builds nested project tree while excluding archived/negative entries and recovering parent cycles")
    func projectTreeWithCycles() {
        let root = VikunjaProject(id: 1, title: "Work", parentProjectId: 0)
        let child = VikunjaProject(id: 2, title: "Backend", parentProjectId: 1)
        let archived = VikunjaProject(id: 3, title: "Old", parentProjectId: 0, isArchived: true)
        let pseudo = VikunjaProject(id: -4, title: "Saved Filter", parentProjectId: 0)
        let cycleA = VikunjaProject(id: 10, title: "Cycle A", parentProjectId: 11)
        let cycleB = VikunjaProject(id: 11, title: "Cycle B", parentProjectId: 10)

        let tree = TaskQueryEngine.buildProjectTree(from: [root, child, archived, pseudo, cycleA, cycleB])
        let flattened = TaskQueryEngine.flatten(tree)

        #expect(tree.first?.id == 1)
        #expect(tree.first?.children.map(\.id) == [2])
        #expect(flattened.contains(where: { $0.project.id == 3 }) == false)
        #expect(flattened.contains(where: { $0.project.id == -4 }) == false)
        #expect(Set(flattened.map(\.project.id)) == [1, 2, 10, 11])
    }

    @Test("Builds notification items for absolute and relative reminders within horizon")
    func notificationScheduling() async {
        let now = makeDate(2026, 12, 3, 10, 0)
        let due = makeDate(2026, 12, 3, 12, 0)

        let openTask = VikunjaTask(
            id: 20,
            title: "Submit report",
            dueDate: due,
            reminders: [
                VikunjaReminder(id: 1, reminder: nil, relativePeriod: -1800, relativeTo: "due_date"),
                VikunjaReminder(id: 2, reminder: makeDate(2026, 12, 1, 8, 0)) // past -> ignored
            ],
            projectId: 1
        )
        let doneTask = VikunjaTask(
            id: 21,
            title: "Done task",
            done: true,
            reminders: [VikunjaReminder(id: 3, reminder: makeDate(2026, 12, 3, 13, 0))],
            projectId: 1
        )

        let items = NotificationScheduler.buildScheduleItems(
            tasks: [openTask, doneTask],
            projectsById: [1: VikunjaProject(id: 1, title: "Work")],
            now: now
        )
        #expect(items.count == 2)
        #expect(items.first?.taskId == 20)
        #expect(items.map(\.fireDate) == [makeDate(2026, 12, 3, 11, 30), due])

        let mockCenter = MockNotificationCenter()
        await mockCenter.seedPending(["vikutask-999-stale"])
        let scheduler = NotificationScheduler(center: mockCenter)
        await scheduler.syncNotifications(
            tasks: [openTask, doneTask],
            projectsById: [1: VikunjaProject(id: 1, title: "Work")],
            enabled: true,
            now: now
        )

        try? await Task.sleep(for: .milliseconds(50))
        let scheduled = await mockCenter.scheduled
        let removed = await mockCenter.removed
        #expect(scheduled.count == 2) // 1 reminder + 1 timed due date
        #expect(removed == ["vikutask-999-stale"])
    }

    @Test("Schedules timed due dates without reminders, skips date-only midnight, and deduplicates matching reminders")
    func dueDateNotificationSchedulingAndDedup() {
        let calendar = Calendar.current
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 4, hour: 10, minute: 0))!
        let timedDue = calendar.date(from: DateComponents(year: 2026, month: 12, day: 4, hour: 14, minute: 0, second: 1))!
        let dateOnlyDue = calendar.date(from: DateComponents(year: 2026, month: 12, day: 5, hour: 0, minute: 0, second: 0))!
        let dedupDue = calendar.date(from: DateComponents(year: 2026, month: 12, day: 4, hour: 17, minute: 0))!

        let timedOnly = VikunjaTask(id: 101, title: "Timed Only", dueDate: timedDue, projectId: 1)
        let dateOnly = VikunjaTask(id: 102, title: "Date Only", dueDate: dateOnlyDue, projectId: 1)
        let withMatchingReminder = VikunjaTask(
            id: 103,
            title: "Dedup",
            dueDate: dedupDue,
            reminders: [VikunjaReminder(id: 9, relativePeriod: 0, relativeTo: "due_date")],
            projectId: 1
        )

        let items = NotificationScheduler.buildScheduleItems(
            tasks: [timedOnly, dateOnly, withMatchingReminder],
            projectsById: [1: VikunjaProject(id: 1, title: "Inbox")],
            now: now
        )
        #expect(items.count == 2)
        #expect(items.map(\.taskId) == [101, 103])
    }
}
