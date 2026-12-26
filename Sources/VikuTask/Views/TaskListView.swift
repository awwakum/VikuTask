import SwiftUI
import VikunjaCore

/// Middle column showing the current section header, quick task creation, search/sort controls, and task rows.
struct TaskListView: View {
    @Bindable var store: AppStore
    @State private var quickTitle: String = ""
    @State private var quickDuePreset: QuickDuePreset = .none
    @State private var quickPriority: Int = 0
    @State private var taskToRename: VikunjaTask?
    @State private var taskToDelete: VikunjaTask?

    @FocusState private var focusedField: FocusTarget?

    private enum FocusTarget {
        case quickAdd
        case search
    }

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            if let error = store.errorBannerMessage {
                ErrorBannerView(message: error) {
                    store.errorBannerMessage = nil
                }
            }
            quickAddBar
            Divider()
            filterControlsBar
            Divider()
            listContent
        }
        .toolbar {
            ToolbarItem(placement: .navigation) {
                sectionHeader
            }
            .hideSharedBackgroundIfAvailable()
        }
        .onReceive(NotificationCenter.default.publisher(for: .vikunjaFocusNewTask)) { _ in
            focusedField = .quickAdd
        }
        .onReceive(NotificationCenter.default.publisher(for: .vikunjaFocusSearch)) { _ in
            focusedField = .search
        }
        .sheet(item: $taskToRename) { task in
            RenameTaskSheet(store: store, task: task)
        }
        .alert(
            L10n.string("tasks.delete_confirm_title"),
            isPresented: Binding(
                get: { taskToDelete != nil },
                set: { if !$0 { taskToDelete = nil } }
            ),
            presenting: taskToDelete
        ) { task in
            Button(L10n.string("common.delete"), role: .destructive) {
                Task { await store.deleteTask(id: task.id) }
            }
            Button(L10n.string("common.cancel"), role: .cancel) {}
        } message: { _ in
            Text(L10n.string("tasks.delete_confirm_message"))
        }
    }

    private var sectionHeader: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(VikunjaStyle.sectionTitle(for: store))
                .font(.headline.weight(.semibold))
                .lineLimit(1)
            Text(L10n.taskCountSubtitle(store.displayedTasks.count))
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 6)
    }

    private var quickAddBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "plus.circle.fill")
                .foregroundStyle(Color.accentColor)
                .font(.title3)

            TextField(L10n.string("tasks.quick_add_placeholder"), text: $quickTitle)
                .textFieldStyle(.plain)
                .focused($focusedField, equals: .quickAdd)
                .onSubmit {
                    submitQuickAdd()
                }

            Menu {
                Button(L10n.string("due.none")) { quickDuePreset = .none }
                Button(L10n.string("due.today")) { quickDuePreset = .today }
                Button(L10n.string("due.tomorrow")) { quickDuePreset = .tomorrow }
            } label: {
                Label(duePresetTitle, systemImage: "calendar")
                    .font(.caption)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            Menu {
                ForEach(0...5, id: \.self) { level in
                    Button(VikunjaStyle.priorityLabel(level)) {
                        quickPriority = level
                    }
                }
            } label: {
                Image(systemName: quickPriority > 0 ? "flag.fill" : "flag")
                    .foregroundStyle(quickPriority > 0 ? VikunjaStyle.priorityColor(quickPriority) : .secondary)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.6))
    }

    private var filterControlsBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField(L10n.string("tasks.search_placeholder"), text: $store.searchText)
                    .textFieldStyle(.plain)
                    .focused($focusedField, equals: .search)
                if !store.searchText.isEmpty {
                    Button {
                        store.searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Color.secondary.opacity(0.1), in: RoundedRectangle(cornerRadius: 6))

            Picker(L10n.string("sort.label"), selection: $store.sortOption) {
                Text(L10n.string("sort.smart")).tag(TaskSortOption.smart)
                Text(L10n.string("sort.due_date")).tag(TaskSortOption.dueDate)
                Text(L10n.string("sort.priority")).tag(TaskSortOption.priority)
                Text(L10n.string("sort.title")).tag(TaskSortOption.title)
                Text(L10n.string("sort.updated")).tag(TaskSortOption.updated)
            }
            .labelsHidden()
            .frame(width: 130)

            Toggle(isOn: $store.showCompleted) {
                Image(systemName: store.showCompleted ? "eye.fill" : "eye.slash")
            }
            .toggleStyle(.button)
            .help(L10n.string("tasks.show_completed"))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private var listContent: some View {
        let tasks = store.displayedTasks
        if tasks.isEmpty {
            ContentUnavailableView(
                L10n.string("tasks.empty_title"),
                systemImage: "tray",
                description: Text(L10n.string("tasks.empty_subtitle"))
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List(tasks, selection: $store.selectedTaskId) { task in
                TaskRowView(
                    task: task,
                    project: store.projectsById[task.projectId],
                    showProjectBadge: shouldShowProjectBadge,
                    fontSize: store.taskListFontSize,
                    onToggleDone: {
                        Task { await store.toggleTaskDone(task) }
                    }
                )
                .tag(task.id)
                .contextMenu {
                    Button(task.done ? L10n.string("tasks.mark_undone") : L10n.string("tasks.mark_done")) {
                        Task { await store.toggleTaskDone(task) }
                    }
                    Button(L10n.string("smart.favorites")) {
                        Task { await store.toggleTaskFavorite(task) }
                    }
                    Button(L10n.string("tasks.rename")) {
                        taskToRename = task
                    }
                    Menu(L10n.string("tasks.move_to_project")) {
                        ForEach(store.flattenedProjects) { option in
                            Button(option.project.title) {
                                Task {
                                    await store.updateTaskDetails(
                                        taskId: task.id,
                                        projectId: .value(option.project.id)
                                    )
                                }
                            }
                        }
                    }
                    Divider()
                    Button(L10n.string("tasks.delete"), role: .destructive) {
                        taskToDelete = task
                    }
                }
            }
            .listStyle(.inset)
        }
    }

    private var shouldShowProjectBadge: Bool {
        if case .project = store.selection { return false }
        return true
    }

    private var duePresetTitle: String {
        switch quickDuePreset {
        case .none: return L10n.string("due.none")
        case .today: return L10n.string("due.today")
        case .tomorrow: return L10n.string("due.tomorrow")
        }
    }

    private func submitQuickAdd() {
        let title = quickTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        let fallbackToday: Date? = {
            if quickDuePreset != .none {
                return quickDuePreset.resolvedDate()
            }
            if case .smart(.today) = store.selection {
                return QuickDuePreset.today.resolvedDate()
            }
            return nil
        }()
        let chosenPriority = quickPriority
        quickTitle = ""
        quickDuePreset = .none
        quickPriority = 0

        Task {
            await store.createTask(
                title: title,
                projectId: nil,
                dueDate: fallbackToday,
                priority: chosenPriority
            )
        }
    }
}

private struct TaskRowView: View {
    let task: VikunjaTask
    let project: VikunjaProject?
    let showProjectBadge: Bool
    let fontSize: Double
    let onToggleDone: () -> Void

    var body: some View {
        let metaSize = max(10, fontSize - 2)
        let chipSize = max(9, fontSize - 3)
        let checkboxSize = max(14, round(fontSize + 4))
        let dotSize = max(6, round(metaSize * 0.65))

        HStack(alignment: .top, spacing: 10) {
            TaskCheckboxButton(
                isDone: task.done,
                priority: task.priority,
                size: checkboxSize,
                action: onToggleDone
            )
            .padding(.top, 2)

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(task.title)
                        .font(.system(size: fontSize))
                        .strikethrough(task.done)
                        .foregroundStyle(task.done ? .secondary : .primary)
                        .lineLimit(2)

                    Spacer(minLength: 4)

                    if task.isFavorite {
                        Image(systemName: "star.fill")
                            .font(.system(size: metaSize))
                            .foregroundStyle(.yellow)
                    }
                }

                if hasMetadataRow {
                    HStack(spacing: 8) {
                        if showProjectBadge, let project {
                            HStack(spacing: 4) {
                                Circle()
                                    .fill(Color(vikunjaHex: project.hexColor, fallback: .accentColor))
                                    .frame(width: dotSize, height: dotSize)
                                Text(project.title)
                            }
                            .font(.system(size: metaSize))
                            .foregroundStyle(.secondary)
                        }

                        if let dueDate = task.dueDate {
                            let overdue = TaskQueryEngine.isOverdue(task)
                            Label(
                                VikunjaStyle.dueDateLabel(dueDate, isOverdue: overdue),
                                systemImage: "calendar"
                            )
                            .font(.system(size: metaSize))
                            .foregroundStyle(overdue ? .red : .secondary)
                        }

                        if !task.reminders.isEmpty {
                            Label("\(task.reminders.count)", systemImage: "bell.fill")
                                .font(.system(size: metaSize))
                                .foregroundStyle(.secondary)
                        }

                        if task.totalRelationCount > 0 {
                            Label("\(task.totalRelationCount)", systemImage: "link")
                                .font(.system(size: metaSize))
                                .foregroundStyle(.secondary)
                        }

                        ForEach(task.labels.prefix(3)) { label in
                            Text(label.title)
                                .font(.system(size: chipSize, weight: .medium))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(
                                    Color(vikunjaHex: label.hexColor, fallback: .accentColor).opacity(0.2),
                                    in: Capsule()
                                )
                        }
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }

    private var hasMetadataRow: Bool {
        (showProjectBadge && project != nil)
            || task.dueDate != nil
            || !task.reminders.isEmpty
            || task.totalRelationCount > 0
            || !task.labels.isEmpty
    }
}
