import Foundation

/// Built-in cross-project smart views.
public enum SmartFilter: String, CaseIterable, Hashable, Sendable {
    case today
    case overdue
    case upcoming
    case all
    case favorites
}

/// Active sidebar selection determining which task collection is displayed.
public enum SidebarSelection: Hashable, Sendable {
    case smart(SmartFilter)
    case project(Int)
    case savedFilter(Int)
}

/// Sort modes available in the task list toolbar.
public enum TaskSortOption: String, CaseIterable, Hashable, Sendable {
    case smart
    case dueDate
    case priority
    case title
    case updated
}

/// Tree node representing a project and its nested child projects.
public struct ProjectNode: Identifiable, Hashable, Sendable {
    public let project: VikunjaProject
    public let children: [ProjectNode]
    public let depth: Int

    public var id: Int { project.id }
}

/// Flattened project entry with depth for pickers.
public struct FlattenedProjectOption: Identifiable, Hashable, Sendable {
    public let project: VikunjaProject
    public let depth: Int

    public var id: Int { project.id }
}

/// Badge counters computed for the sidebar and menu bar.
public struct SidebarCounts: Equatable, Sendable {
    public let today: Int
    public let overdue: Int
    public let upcoming: Int
    public let allOpen: Int
    public let favorites: Int
    public let byProject: [Int: Int]
}

/// Pure, deterministic task filtering, tree construction, and sorting helpers.
public enum TaskQueryEngine {
    /// Checks whether a date has a non-midnight local or UTC time component.
    public static func hasExplicitTime(_ date: Date, calendar: Calendar = .current) -> Bool {
        let localComponents = calendar.dateComponents([.hour, .minute, .second], from: date)
        let localNonZero = (localComponents.hour ?? 0) != 0
            || (localComponents.minute ?? 0) != 0
            || (localComponents.second ?? 0) != 0
        if !localNonZero {
            return false
        }
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        let utcComponents = utc.dateComponents([.hour, .minute, .second], from: date)
        let utcMidnight = (utcComponents.hour ?? 0) == 0
            && (utcComponents.minute ?? 0) == 0
            && (utcComponents.second ?? 0) == 0
        return !utcMidnight
    }

    /// Returns `true` when an open task's due date is strictly in the past (respecting date-only midnight values).
    public static func isOverdue(
        _ task: VikunjaTask,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> Bool {
        guard !task.done, let dueDate = task.dueDate else { return false }
        let startOfToday = calendar.startOfDay(for: now)
        if dueDate < startOfToday {
            return true
        }
        if calendar.isDate(dueDate, inSameDayAs: now) && hasExplicitTime(dueDate, calendar: calendar) {
            return dueDate < now
        }
        return false
    }

    /// Returns `true` when a task's due date falls on the current calendar day.
    public static func isDueToday(
        _ task: VikunjaTask,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> Bool {
        guard let dueDate = task.dueDate else { return false }
        return calendar.isDate(dueDate, inSameDayAs: now)
    }

    /// Returns `true` when an open task is scheduled for a future calendar day (tomorrow or later).
    public static func isUpcoming(
        _ task: VikunjaTask,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> Bool {
        guard !task.done, let dueDate = task.dueDate else { return false }
        let startOfToday = calendar.startOfDay(for: now)
        guard let startOfTomorrow = calendar.date(byAdding: .day, value: 1, to: startOfToday) else {
            return false
        }
        return dueDate >= startOfTomorrow
    }

    /// Builds a nested tree of active projects, guarding against parent cycles and pseudo-projects (`id < 0`).
    public static func buildProjectTree(
        from projects: [VikunjaProject],
        includeArchived: Bool = false
    ) -> [ProjectNode] {
        let validProjects = projects
            .filter { !$0.isSavedFilterPseudoProject && (includeArchived || !$0.isArchived) }
            .sorted {
                if $0.position != $1.position { return $0.position < $1.position }
                return $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
            }

        let validIDs = Set(validProjects.map(\.id))
        var childrenByParent: [Int?: [VikunjaProject]] = [:]

        for project in validProjects {
            let parentId = project.effectiveParentId.flatMap { validIDs.contains($0) ? $0 : nil }
            childrenByParent[parentId, default: []].append(project)
        }

        func makeNodes(parentId: Int?, depth: Int, visited: Set<Int>) -> [ProjectNode] {
            let list = childrenByParent[parentId] ?? []
            return list.compactMap { project in
                guard !visited.contains(project.id) else { return nil }
                var nextVisited = visited
                nextVisited.insert(project.id)
                let children = makeNodes(parentId: project.id, depth: depth + 1, visited: nextVisited)
                return ProjectNode(project: project, children: children, depth: depth)
            }
        }

        var roots = makeNodes(parentId: nil, depth: 0, visited: [])
        let attachedIDs = Set(flatten(roots).map(\.project.id))
        // Recover any cycle orphans as root nodes so no project disappears from the sidebar.
        for project in validProjects where !attachedIDs.contains(project.id) {
            roots.append(ProjectNode(project: project, children: [], depth: 0))
        }
        return roots
    }

    /// Flattens a project tree into an indented list suitable for picker menus.
    public static func flatten(_ nodes: [ProjectNode]) -> [FlattenedProjectOption] {
        var output: [FlattenedProjectOption] = []
        for node in nodes {
            output.append(FlattenedProjectOption(project: node.project, depth: node.depth))
            output.append(contentsOf: flatten(node.children))
        }
        return output
    }

    /// Computes open task counts for all smart views and projects.
    public static func computeCounts(
        tasks: [VikunjaTask],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> SidebarCounts {
        var today = 0
        var overdue = 0
        var upcoming = 0
        var allOpen = 0
        var favorites = 0
        var byProject: [Int: Int] = [:]

        for task in tasks {
            if !task.done {
                allOpen += 1
                byProject[task.projectId, default: 0] += 1
                if isDueToday(task, now: now, calendar: calendar) {
                    today += 1
                }
                if isOverdue(task, now: now, calendar: calendar) {
                    overdue += 1
                }
                if isUpcoming(task, now: now, calendar: calendar) {
                    upcoming += 1
                }
            }
            if task.isFavorite && !task.done {
                favorites += 1
            }
        }

        return SidebarCounts(
            today: today,
            overdue: overdue,
            upcoming: upcoming,
            allOpen: allOpen,
            favorites: favorites,
            byProject: byProject
        )
    }

    /// Filters and sorts tasks for the selected sidebar item, search string, and completion toggle.
    public static func filterTasks(
        tasks: [VikunjaTask],
        selection: SidebarSelection,
        savedFilterTaskIDs: Set<Int>?,
        searchText: String,
        showCompleted: Bool,
        sortOption: TaskSortOption,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [VikunjaTask] {
        let base: [VikunjaTask]
        switch selection {
        case .smart(let smart):
            base = tasks.filter { task in
                switch smart {
                case .today:
                    return isDueToday(task, now: now, calendar: calendar) && (showCompleted || !task.done)
                case .overdue:
                    return isOverdue(task, now: now, calendar: calendar)
                case .upcoming:
                    return isUpcoming(task, now: now, calendar: calendar)
                case .all:
                    return showCompleted || !task.done
                case .favorites:
                    return task.isFavorite && (showCompleted || !task.done)
                }
            }
        case .project(let projectId):
            base = tasks.filter { $0.projectId == projectId && (showCompleted || !$0.done) }
        case .savedFilter:
            if let savedFilterTaskIDs {
                base = tasks.filter { savedFilterTaskIDs.contains($0.id) && (showCompleted || !$0.done) }
            } else {
                base = []
            }
        }

        let trimmedSearch = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let searched: [VikunjaTask]
        if trimmedSearch.isEmpty {
            searched = base
        } else {
            searched = base.filter { task in
                task.title.localizedCaseInsensitiveContains(trimmedSearch)
                    || task.description.localizedCaseInsensitiveContains(trimmedSearch)
                    || task.labels.contains { $0.title.localizedCaseInsensitiveContains(trimmedSearch) }
                    || task.identifier.localizedCaseInsensitiveContains(trimmedSearch)
            }
        }

        return sortTasks(searched, by: sortOption, now: now, calendar: calendar)
    }

    /// Returns deduplicated overdue and today tasks for the Menu Bar popover.
    public static func menuBarSections(
        tasks: [VikunjaTask],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> (overdue: [VikunjaTask], today: [VikunjaTask]) {
        let overdue = sortTasks(
            tasks.filter { isOverdue($0, now: now, calendar: calendar) },
            by: .smart,
            now: now,
            calendar: calendar
        )
        let overdueIDs = Set(overdue.map(\.id))
        let today = sortTasks(
            tasks.filter { !$0.done && !overdueIDs.contains($0.id) && isDueToday($0, now: now, calendar: calendar) },
            by: .smart,
            now: now,
            calendar: calendar
        )
        return (overdue, today)
    }

    /// Sorts tasks using the requested `TaskSortOption`, placing completed tasks after open ones in smart mode.
    public static func sortTasks(
        _ tasks: [VikunjaTask],
        by sortOption: TaskSortOption,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [VikunjaTask] {
        tasks.sorted { lhs, rhs in
            if lhs.done != rhs.done {
                return !lhs.done && rhs.done
            }

            switch sortOption {
            case .smart:
                let lhsOverdue = isOverdue(lhs, now: now, calendar: calendar)
                let rhsOverdue = isOverdue(rhs, now: now, calendar: calendar)
                if lhsOverdue != rhsOverdue {
                    return lhsOverdue && !rhsOverdue
                }
                if let lDue = lhs.dueDate, let rDue = rhs.dueDate, lDue != rDue {
                    return lDue < rDue
                }
                if (lhs.dueDate != nil) != (rhs.dueDate != nil) {
                    return lhs.dueDate != nil
                }
                if lhs.priority != rhs.priority {
                    return lhs.priority > rhs.priority
                }
                if lhs.position != rhs.position {
                    return lhs.position < rhs.position
                }
                return lhs.id < rhs.id

            case .dueDate:
                if let lDue = lhs.dueDate, let rDue = rhs.dueDate, lDue != rDue {
                    return lDue < rDue
                }
                if (lhs.dueDate != nil) != (rhs.dueDate != nil) {
                    return lhs.dueDate != nil
                }
                return lhs.priority > rhs.priority

            case .priority:
                if lhs.priority != rhs.priority {
                    return lhs.priority > rhs.priority
                }
                return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending

            case .title:
                return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending

            case .updated:
                let lDate = lhs.updated ?? lhs.created ?? .distantPast
                let rDate = rhs.updated ?? rhs.created ?? .distantPast
                if lDate != rDate {
                    return lDate > rDate
                }
                return lhs.id > rhs.id
            }
        }
    }
}
