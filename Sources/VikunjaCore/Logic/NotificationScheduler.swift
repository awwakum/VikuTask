import Foundation
@preconcurrency import UserNotifications

/// Descriptor for a local notification derived from a task reminder or timed due date.
public struct ScheduledNotificationItem: Equatable, Sendable {
    public let identifier: String
    public let taskId: Int
    public let title: String
    public let body: String
    public let fireDate: Date
}

/// Protocol wrapping `UNUserNotificationCenter` so notification planning can be unit-tested without an `.app` bundle.
public protocol NotificationCenterManaging: Sendable {
    func requestAuthorization() async -> Bool
    func pendingIdentifiersWithPrefix(_ prefix: String) async -> [String]
    func removePending(identifiers: [String])
    func schedule(_ item: ScheduledNotificationItem) async throws
    func scheduleImmediateTest(title: String, body: String) async throws -> Bool
}

/// Real `UNUserNotificationCenter` implementation guarded against unbundled CLI invocations.
public final class SystemNotificationCenter: NotificationCenterManaging, @unchecked Sendable {
    private var isBundledApp: Bool {
        Bundle.main.bundleURL.pathExtension == "app"
    }

    public init() {}

    public func requestAuthorization() async -> Bool {
        guard isBundledApp else { return false }
        let center = UNUserNotificationCenter.current()
        return (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    public func pendingIdentifiersWithPrefix(_ prefix: String) async -> [String] {
        guard isBundledApp else { return [] }
        let center = UNUserNotificationCenter.current()
        let requests = await center.pendingNotificationRequests()
        return requests.map(\.identifier).filter { $0.hasPrefix(prefix) }
    }

    public func removePending(identifiers: [String]) {
        guard isBundledApp, !identifiers.isEmpty else { return }
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: identifiers)
    }

    public func schedule(_ item: ScheduledNotificationItem) async throws {
        guard isBundledApp else { return }
        let content = UNMutableNotificationContent()
        content.title = item.title
        content.body = item.body
        content.sound = .default
        content.userInfo = ["taskId": item.taskId]

        let components = Calendar.current.dateComponents(
            [.year, .month, .day, .hour, .minute, .second],
            from: item.fireDate
        )
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        let request = UNNotificationRequest(identifier: item.identifier, content: content, trigger: trigger)
        try await UNUserNotificationCenter.current().add(request)
    }

    public func scheduleImmediateTest(title: String, body: String) async throws -> Bool {
        guard isBundledApp else { return false }
        let granted = await requestAuthorization()
        guard granted else { return false }

        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
        let request = UNNotificationRequest(
            identifier: "vikutask-test-\(UUID().uuidString)",
            content: content,
            trigger: trigger
        )
        try await UNUserNotificationCenter.current().add(request)
        return true
    }
}

/// Reconciles pending macOS local notifications with active Vikunja task reminders and timed due dates.
public actor NotificationScheduler {
    public static let identifierPrefix = "vikutask-"
    private let center: NotificationCenterManaging
    private let maxScheduledCount: Int

    public init(
        center: NotificationCenterManaging = SystemNotificationCenter(),
        maxScheduledCount: Int = 60
    ) {
        self.center = center
        self.maxScheduledCount = maxScheduledCount
    }

    public func requestPermission() async -> Bool {
        await center.requestAuthorization()
    }

    public func sendTestNotification(title: String, body: String) async throws -> Bool {
        try await center.scheduleImmediateTest(title: title, body: body)
    }

    /// Computes upcoming notifications within a 7-day window from explicit reminders and timed due dates.
    public static func buildScheduleItems(
        tasks: [VikunjaTask],
        projectsById: [Int: VikunjaProject],
        now: Date = Date(),
        horizonDays: Int = 7,
        maxCount: Int = 60,
        notifyOnDueDate: Bool = true
    ) -> [ScheduledNotificationItem] {
        let horizon = now.addingTimeInterval(TimeInterval(horizonDays * 24 * 3600))
        var candidates: [ScheduledNotificationItem] = []

        for task in tasks where !task.done {
            let projectName = projectsById[task.projectId]?.title ?? "VikuTask"
            let title = task.title.isEmpty ? "VikuTask" : task.title
            var scheduledDatesForTask: [Date] = []

            for (index, reminder) in task.reminders.enumerated() {
                guard let fireDate = reminder.effectiveDate(
                    dueDate: task.dueDate,
                    startDate: task.startDate,
                    endDate: task.endDate
                ) else { continue }
                guard fireDate > now && fireDate <= horizon else { continue }

                scheduledDatesForTask.append(fireDate)
                let identifier = "\(identifierPrefix)\(task.id)-rem-\(reminder.id ?? index)-\(Int(fireDate.timeIntervalSince1970))"
                candidates.append(
                    ScheduledNotificationItem(
                        identifier: identifier,
                        taskId: task.id,
                        title: title,
                        body: projectName,
                        fireDate: fireDate
                    )
                )
            }

            if notifyOnDueDate,
               let dueDate = task.dueDate,
               TaskQueryEngine.hasExplicitTime(dueDate),
               dueDate > now && dueDate <= horizon,
               !scheduledDatesForTask.contains(where: { abs($0.timeIntervalSince(dueDate)) < 60 }) {
                let identifier = "\(identifierPrefix)\(task.id)-due-\(Int(dueDate.timeIntervalSince1970))"
                candidates.append(
                    ScheduledNotificationItem(
                        identifier: identifier,
                        taskId: task.id,
                        title: title,
                        body: projectName,
                        fireDate: dueDate
                    )
                )
            }
        }

        return Array(candidates.sorted { $0.fireDate < $1.fireDate }.prefix(maxCount))
    }

    /// Synchronizes local pending notifications with the latest task list.
    public func syncNotifications(
        tasks: [VikunjaTask],
        projectsById: [Int: VikunjaProject],
        enabled: Bool,
        notifyOnDueDate: Bool = true,
        now: Date = Date()
    ) async {
        let existing = Set(await center.pendingIdentifiersWithPrefix(Self.identifierPrefix))
        guard enabled else {
            if !existing.isEmpty {
                center.removePending(identifiers: Array(existing))
            }
            return
        }

        let desired = Self.buildScheduleItems(
            tasks: tasks,
            projectsById: projectsById,
            now: now,
            maxCount: maxScheduledCount,
            notifyOnDueDate: notifyOnDueDate
        )
        let desiredIDs = Set(desired.map(\.identifier))

        let toRemove = Array(existing.subtracting(desiredIDs))
        if !toRemove.isEmpty {
            center.removePending(identifiers: toRemove)
        }

        for item in desired where !existing.contains(item.identifier) {
            try? await center.schedule(item)
        }
    }
}
