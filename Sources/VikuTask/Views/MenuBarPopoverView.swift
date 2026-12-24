import AppKit
import SwiftUI
import VikunjaCore

/// Popover UI hosted inside the persistent Menu Bar item: Quick Add + Overdue & Today checklist.
struct MenuBarPopoverView: View {
    @Bindable var store: AppStore
    let onOpenMainWindow: () -> Void
    let onOpenSettings: () -> Void

    @State private var quickTitle: String = ""
    @State private var selectedProjectId: Int?
    @State private var duePreset: QuickDuePreset = .today
    @State private var priority: Int = 0
    @FocusState private var isQuickAddFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            if !store.isConfigured {
                unconfiguredContent
            } else {
                quickAddSection
                Divider()
                tasksListSection
            }

            Divider()
            footerBar
        }
        .frame(width: 380, height: 480)
        .id(store.language)
        .onAppear {
            if selectedProjectId == nil {
                selectedProjectId = store.defaultCreationProjectId
            }
            if store.shouldFocusQuickAddInPopover {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                    isQuickAddFocused = true
                    store.shouldFocusQuickAddInPopover = false
                }
            }
        }
        .onChange(of: store.shouldFocusQuickAddInPopover) { _, shouldFocus in
            if shouldFocus {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                    isQuickAddFocused = true
                    store.shouldFocusQuickAddInPopover = false
                }
            }
        }
    }

    private var unconfiguredContent: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: "person.crop.circle.badge.exclamationmark")
                .font(.system(size: 36))
                .foregroundStyle(.secondary)
            Text(L10n.string("onboarding.title"))
                .font(.headline)
            Button(L10n.string("menubar.open_main")) {
                onOpenMainWindow()
            }
            .buttonStyle(.borderedProminent)
            Spacer()
        }
        .padding()
    }

    private var quickAddSection: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                TextField(L10n.string("menubar.quick_add_placeholder"), text: $quickTitle)
                    .textFieldStyle(.roundedBorder)
                    .focused($isQuickAddFocused)
                    .onSubmit {
                        submitQuickTask()
                    }

                Button(L10n.string("menubar.add_button")) {
                    submitQuickTask()
                }
                .buttonStyle(.borderedProminent)
                .disabled(quickTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            HStack(spacing: 8) {
                ProjectHierarchyPicker(
                    projects: store.flattenedProjects,
                    selection: $selectedProjectId
                )
                .frame(maxWidth: 165)

                Picker("", selection: $duePreset) {
                    Text(L10n.string("due.today")).tag(QuickDuePreset.today)
                    Text(L10n.string("due.tomorrow")).tag(QuickDuePreset.tomorrow)
                    Text(L10n.string("due.none")).tag(QuickDuePreset.none)
                }
                .labelsHidden()
                .frame(width: 105)

                Picker("", selection: $priority) {
                    ForEach(0...5, id: \.self) { level in
                        Text(level == 0 ? "P0" : "P\(level)").tag(level)
                    }
                }
                .labelsHidden()
                .frame(width: 65)
            }
        }
        .padding(12)
    }

    @ViewBuilder
    private var tasksListSection: some View {
        let sections = store.menuBarSections
        if sections.overdue.isEmpty && sections.today.isEmpty {
            VStack(spacing: 10) {
                Spacer()
                Image(systemName: "checkmark.seal.fill")
                    .font(.system(size: 34))
                    .foregroundStyle(.green)
                Text(L10n.string("menubar.empty_title"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .frame(maxWidth: .infinity)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    if !sections.overdue.isEmpty {
                        sectionHeader(title: L10n.string("smart.overdue"), color: .red, count: sections.overdue.count)
                        ForEach(sections.overdue) { task in
                            popoverTaskRow(task, isOverdue: true)
                        }
                    }

                    if !sections.today.isEmpty {
                        sectionHeader(title: L10n.string("smart.today"), color: .orange, count: sections.today.count)
                        ForEach(sections.today) { task in
                            popoverTaskRow(task, isOverdue: false)
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
        }
    }

    private func sectionHeader(title: String, color: Color, count: Int) -> some View {
        HStack {
            Text(title)
                .font(.caption.bold())
                .foregroundStyle(color)
            Spacer()
            Text("\(count)")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(color)
        }
        .padding(.top, 4)
    }

    private func popoverTaskRow(_ task: VikunjaTask, isOverdue: Bool) -> some View {
        HStack(alignment: .top, spacing: 8) {
            TaskCheckboxButton(isDone: task.done, priority: task.priority) {
                Task { await store.toggleTaskDone(task) }
            }
            .padding(.top, 2)

            Button {
                onOpenMainWindow()
                store.openTaskInMainWindow(task)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(task.title)
                        .font(.callout)
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    HStack(spacing: 6) {
                        if let project = store.projectsById[task.projectId] {
                            Text(project.title)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        if let due = task.dueDate {
                            Text(VikunjaStyle.dueDateLabel(due, isOverdue: isOverdue))
                                .font(.caption2)
                                .foregroundStyle(isOverdue ? .red : .secondary)
                        }
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 6)
        .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
    }

    private var footerBar: some View {
        HStack(spacing: 10) {
            Button(L10n.string("menubar.open_main")) {
                onOpenMainWindow()
            }
            .buttonStyle(.borderless)

            Spacer()

            Button {
                Task { await store.refreshAll() }
            } label: {
                if store.isSyncing {
                    ProgressView().controlSize(.mini)
                } else {
                    Image(systemName: "arrow.clockwise")
                }
            }
            .buttonStyle(.borderless)
            .disabled(store.isSyncing)

            Button {
                onOpenSettings()
            } label: {
                Image(systemName: "gearshape")
            }
            .buttonStyle(.borderless)

            Button {
                NSApp.terminate(nil)
            } label: {
                Image(systemName: "power")
            }
            .buttonStyle(.borderless)
            .help(L10n.string("menubar.quit"))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private func submitQuickTask() {
        let title = quickTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        let targetProject = selectedProjectId ?? store.defaultCreationProjectId
        let due = duePreset.resolvedDate()
        let chosenPriority = priority

        quickTitle = ""
        priority = 0

        Task {
            await store.createTask(
                title: title,
                projectId: targetProject,
                dueDate: due,
                priority: chosenPriority
            )
        }
    }
}
