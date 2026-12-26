import SwiftUI
import VikunjaCore

/// Right-hand inspector editing all task fields, labels, reminders, subtasks/relations, and Markdown description.
struct TaskInspectorView: View {
    @Bindable var store: AppStore
    let task: VikunjaTask

    @State private var descriptionDraft: String
    @State private var dueDateDraft: Date
    @State private var dueDateCommitTask: Task<Void, Never>?
    @State private var hasPendingDueDateCommit: Bool = false
    @State private var isEditingDescription: Bool = false
    @State private var newReminderDate: Date = Date().addingTimeInterval(3600)
    @State private var newSubtaskTitle: String = ""
    @State private var showNewLabelSheet: Bool = false
    @State private var newLabelTitle: String = ""
    @State private var newLabelHex: String = VikunjaStyle.presetHexColors[0]
    @State private var showLinkSheet: Bool = false
    @State private var linkSearchQuery: String = ""
    @State private var selectedRelationKind: RelationKind = .related
    @State private var showRenameSheet: Bool = false
    @State private var isTitleHovered: Bool = false
    @State private var showDeleteConfirmation: Bool = false

    init(store: AppStore, task: VikunjaTask) {
        self.store = store
        self.task = task
        self._descriptionDraft = State(initialValue: task.description)
        self._dueDateDraft = State(initialValue: task.dueDate ?? Date())
    }

    var body: some View {
        VStack(spacing: 0) {
            headerRow
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 10)
                .frame(minHeight: 52)
            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    coreMetadataSection
                    Divider()
                    labelsSection
                    Divider()
                    remindersSection
                    Divider()
                    subtasksAndRelationsSection
                    Divider()
                    descriptionSection
                }
                .padding(20)
            }
        }
        .ignoresSafeArea(.container, edges: .top)
        .onChange(of: task.dueDate) { _, newValue in
            if let newValue {
                dueDateDraft = newValue
            }
        }
        .onChange(of: task.description) { _, newValue in
            if !isEditingDescription {
                descriptionDraft = newValue
            }
        }
        .onDisappear {
            flushPendingDueDateIfNeeded()
        }
        .sheet(isPresented: $showRenameSheet) {
            RenameTaskSheet(store: store, task: task)
        }
        .alert(L10n.string("tasks.delete_confirm_title"), isPresented: $showDeleteConfirmation) {
            Button(L10n.string("common.delete"), role: .destructive) {
                Task { await store.deleteTask(id: task.id) }
            }
            Button(L10n.string("common.cancel"), role: .cancel) {}
        } message: {
            Text(L10n.string("tasks.delete_confirm_message"))
        }
    }

    // MARK: - Header

    private var headerRow: some View {
        HStack(alignment: .center, spacing: 10) {
            TaskCheckboxButton(isDone: task.done, priority: task.priority) {
                Task { await store.toggleTaskDone(task) }
            }

            Text(task.title)
                .font(.title3.weight(.semibold))
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(
                    isTitleHovered ? Color.secondary.opacity(0.12) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 6)
                )
                .contentShape(Rectangle())
                .onHover { isTitleHovered = $0 }
                .onTapGesture {
                    showRenameSheet = true
                }
                .help(L10n.string("tasks.rename"))

            Button {
                showRenameSheet = true
            } label: {
                Image(systemName: "pencil")
                    .foregroundStyle(.secondary)
                    .font(.body)
            }
            .buttonStyle(.plain)
            .help(L10n.string("tasks.rename"))

            Button {
                Task { await store.toggleTaskFavorite(task) }
            } label: {
                Image(systemName: task.isFavorite ? "star.fill" : "star")
                    .foregroundStyle(task.isFavorite ? .yellow : .secondary)
                    .font(.title3)
            }
            .buttonStyle(.plain)

            Button(role: .destructive) {
                showDeleteConfirmation = true
            } label: {
                Image(systemName: "trash")
                    .foregroundStyle(.secondary)
                    .font(.title3)
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Core Metadata

    private var coreMetadataSection: some View {
        Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 12) {
            GridRow {
                Text(L10n.string("inspector.project"))
                    .foregroundStyle(.secondary)
                ProjectHierarchyPicker(
                    projects: store.flattenedProjects,
                    selection: Binding(
                        get: { Optional(task.projectId) },
                        set: { newId in
                            guard let newId, newId != task.projectId else { return }
                            Task { await store.updateTaskDetails(taskId: task.id, projectId: .value(newId)) }
                        }
                    )
                )
                .frame(maxWidth: 260, alignment: .leading)
            }

            GridRow {
                Text(L10n.string("inspector.due_date"))
                    .foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    if let dueDate = task.dueDate {
                        DatePicker(
                            "",
                            selection: $dueDateDraft,
                            displayedComponents: [.date, .hourAndMinute]
                        )
                        .labelsHidden()
                        .onChange(of: dueDateDraft) { _, updated in
                            guard Int(updated.timeIntervalSince1970) != Int(dueDate.timeIntervalSince1970) else {
                                return
                            }
                            scheduleDueDateCommit(updated)
                        }

                        Button(L10n.string("due.clear")) {
                            dueDateCommitTask?.cancel()
                            hasPendingDueDateCommit = false
                            Task { await store.updateTaskDetails(taskId: task.id, dueDate: .clear) }
                        }
                        .buttonStyle(.borderless)
                        .foregroundStyle(.red)
                    } else {
                        Button(L10n.string("due.today")) {
                            if let date = QuickDuePreset.today.resolvedDate() {
                                Task { await store.updateTaskDetails(taskId: task.id, dueDate: .value(date)) }
                            }
                        }
                        Button(L10n.string("due.tomorrow")) {
                            if let date = QuickDuePreset.tomorrow.resolvedDate() {
                                Task { await store.updateTaskDetails(taskId: task.id, dueDate: .value(date)) }
                            }
                        }
                        Button(L10n.string("due.set")) {
                            Task { await store.updateTaskDetails(taskId: task.id, dueDate: .value(Date())) }
                        }
                    }
                }
            }

            GridRow {
                Text(L10n.string("inspector.priority"))
                    .foregroundStyle(.secondary)
                Picker(
                    "",
                    selection: Binding(
                        get: { task.priority },
                        set: { newPriority in
                            guard newPriority != task.priority else { return }
                            Task { await store.updateTaskDetails(taskId: task.id, priority: .value(newPriority)) }
                        }
                    )
                ) {
                    ForEach(0...5, id: \.self) { level in
                        Text(VikunjaStyle.priorityLabel(level)).tag(level)
                    }
                }
                .labelsHidden()
                .frame(maxWidth: 180, alignment: .leading)
            }
        }
    }

    // MARK: - Labels

    private var labelsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(L10n.string("inspector.labels"))
                    .font(.headline)
                Spacer()
                Menu(L10n.string("inspector.add_label")) {
                    let attachedIDs = Set(task.labels.map(\.id))
                    let available = store.labels.filter { !attachedIDs.contains($0.id) }
                    ForEach(available) { label in
                        Button(label.title) {
                            Task { await store.attachLabel(taskId: task.id, label: label) }
                        }
                    }
                    if !available.isEmpty {
                        Divider()
                    }
                    Button(L10n.string("inspector.new_label")) {
                        showNewLabelSheet = true
                    }
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }

            if !task.labels.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(task.labels) { label in
                            HStack(spacing: 5) {
                                Circle()
                                    .fill(Color(vikunjaHex: label.hexColor, fallback: .accentColor))
                                    .frame(width: 8, height: 8)
                                Text(label.title)
                                    .font(.caption.weight(.medium))
                                Button {
                                    Task { await store.detachLabel(taskId: task.id, labelId: label.id) }
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 9, weight: .bold))
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(
                                Color(vikunjaHex: label.hexColor, fallback: .accentColor).opacity(0.18),
                                in: Capsule()
                            )
                        }
                    }
                }
            }
        }
        .popover(isPresented: $showNewLabelSheet) {
            VStack(alignment: .leading, spacing: 12) {
                Text(L10n.string("inspector.new_label"))
                    .font(.headline)
                TextField(L10n.string("inspector.label_name"), text: $newLabelTitle)
                    .textFieldStyle(.roundedBorder)
                HStack(spacing: 8) {
                    ForEach(VikunjaStyle.presetHexColors, id: \.self) { colorHex in
                        Circle()
                            .fill(Color(vikunjaHex: colorHex))
                            .frame(width: 20, height: 20)
                            .overlay {
                                if newLabelHex == colorHex {
                                    Image(systemName: "checkmark")
                                        .font(.caption2.bold())
                                        .foregroundStyle(.white)
                                }
                            }
                            .onTapGesture { newLabelHex = colorHex }
                    }
                }
                HStack {
                    Spacer()
                    Button(L10n.string("common.cancel")) {
                        showNewLabelSheet = false
                    }
                    Button(L10n.string("common.create")) {
                        let name = newLabelTitle
                        let color = newLabelHex
                        newLabelTitle = ""
                        showNewLabelSheet = false
                        Task { await store.createLabelAndAttach(taskId: task.id, title: name, hexColor: color) }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(newLabelTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .padding(16)
            .frame(width: 280)
        }
    }

    // MARK: - Reminders

    private var remindersSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L10n.string("inspector.reminders"))
                .font(.headline)

            ForEach(Array(task.reminders.enumerated()), id: \.element.stableID) { index, reminder in
                HStack {
                    Image(systemName: "bell.fill")
                        .foregroundStyle(.orange)
                    if let resolved = reminder.effectiveDate(
                        dueDate: task.dueDate,
                        startDate: task.startDate,
                        endDate: task.endDate
                    ) {
                        Text(resolved.formatted(date: .abbreviated, time: .shortened))
                    } else if let period = reminder.relativePeriod {
                        Text("\(period)s")
                    }
                    Spacer()
                    Button {
                        var updated = task.reminders
                        updated.remove(at: index)
                        Task {
                            await store.updateTaskDetails(
                                taskId: task.id,
                                reminders: updated.isEmpty ? .clear : .value(updated)
                            )
                        }
                    } label: {
                        Image(systemName: "xmark.circle")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.vertical, 2)
            }

            HStack(spacing: 8) {
                DatePicker("", selection: $newReminderDate, displayedComponents: [.date, .hourAndMinute])
                    .labelsHidden()
                Button(L10n.string("inspector.add_reminder")) {
                    var updated = task.reminders
                    updated.append(VikunjaReminder(reminder: newReminderDate))
                    Task {
                        await store.updateTaskDetails(taskId: task.id, reminders: .value(updated))
                    }
                }
            }
        }
    }

    // MARK: - Subtasks & Relations

    private var subtasksAndRelationsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L10n.string("inspector.subtasks"))
                .font(.headline)

            ForEach(task.subtasks) { sub in
                relationRow(summary: sub, kind: .subtask)
            }

            HStack(spacing: 8) {
                Image(systemName: "plus.circle")
                    .foregroundStyle(.secondary)
                TextField(L10n.string("inspector.add_subtask_placeholder"), text: $newSubtaskTitle)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit {
                        let title = newSubtaskTitle
                        newSubtaskTitle = ""
                        Task { await store.createSubtask(parentTask: task, title: title) }
                    }
            }

            HStack {
                Text(L10n.string("inspector.relations"))
                    .font(.headline)
                Spacer()
                Button(L10n.string("inspector.link_task")) {
                    showLinkSheet = true
                }
            }
            .padding(.top, 4)

            ForEach(nonSubtaskRelationKeys, id: \.self) { kindKey in
                let kind = RelationKind(rawValue: kindKey)
                let items = task.relatedTasks[kindKey] ?? []
                if !items.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(VikunjaStyle.relationTitle(kind))
                            .font(.caption.bold())
                            .foregroundStyle(.secondary)
                        ForEach(items) { related in
                            relationRow(summary: related, kind: kind)
                        }
                    }
                }
            }
        }
        .popover(isPresented: $showLinkSheet) {
            linkTaskPopover
        }
    }

    private var nonSubtaskRelationKeys: [String] {
        task.relatedTasks.keys
            .filter { $0 != RelationKind.subtask.rawValue }
            .sorted()
    }

    private func relationRow(summary: VikunjaTaskSummary, kind: RelationKind) -> some View {
        HStack(spacing: 8) {
            Image(systemName: summary.done ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(summary.done ? Color.accentColor : .secondary)

            Button {
                store.openTaskById(summary.id)
            } label: {
                Text(summary.title)
                    .strikethrough(summary.done)
                    .foregroundStyle(summary.done ? .secondary : .primary)
                    .lineLimit(1)
            }
            .buttonStyle(.plain)

            Spacer()

            Button {
                Task { await store.removeRelation(taskId: task.id, otherTaskId: summary.id, kind: kind) }
            } label: {
                Image(systemName: "xmark")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 2)
    }

    private var linkTaskPopover: some View {
        let candidates = store.tasks.filter { candidate in
            candidate.id != task.id
                && (linkSearchQuery.isEmpty
                    || candidate.title.localizedCaseInsensitiveContains(linkSearchQuery))
        }.prefix(12)

        return VStack(alignment: .leading, spacing: 10) {
            Picker(L10n.string("inspector.relation_kind"), selection: $selectedRelationKind) {
                ForEach(
                    [RelationKind.related, .subtask, .parenttask, .blocking, .blocked, .duplicates],
                    id: \.self
                ) { kind in
                    Text(VikunjaStyle.relationTitle(kind)).tag(kind)
                }
            }

            TextField(L10n.string("inspector.link_search"), text: $linkSearchQuery)
                .textFieldStyle(.roundedBorder)

            List(Array(candidates)) { candidate in
                Button {
                    showLinkSheet = false
                    linkSearchQuery = ""
                    Task {
                        await store.addRelation(
                            taskId: task.id,
                            otherTaskId: candidate.id,
                            kind: selectedRelationKind
                        )
                    }
                } label: {
                    HStack {
                        Text(candidate.title)
                            .lineLimit(1)
                        Spacer()
                        if let proj = store.projectsById[candidate.projectId] {
                            Text(proj.title)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
            .frame(height: 220)
        }
        .padding(14)
        .frame(width: 340)
    }

    // MARK: - Description

    private var descriptionSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(L10n.string("inspector.description"))
                    .font(.headline)
                Spacer()
                Picker("", selection: $isEditingDescription) {
                    Text(L10n.string("inspector.preview")).tag(false)
                    Text(L10n.string("inspector.edit")).tag(true)
                }
                .pickerStyle(.segmented)
                .frame(width: 190)
            }

            if isEditingDescription {
                TextEditor(text: $descriptionDraft)
                    .font(.body.monospaced())
                    .frame(minHeight: 140)
                    .padding(6)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(Color.secondary.opacity(0.25))
                    )

                HStack {
                    Spacer()
                    Button(L10n.string("inspector.save_description")) {
                        isEditingDescription = false
                        Task {
                            await store.updateTaskDetails(
                                taskId: task.id,
                                description: .value(descriptionDraft)
                            )
                        }
                    }
                    .buttonStyle(.borderedProminent)
                }
            } else {
                if task.description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(L10n.string("inspector.no_description"))
                        .foregroundStyle(.secondary)
                        .italic()
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            descriptionDraft = task.description
                            isEditingDescription = true
                        }
                } else {
                    markdownView(task.description)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            descriptionDraft = task.description
                            isEditingDescription = true
                        }
                }
            }
        }
    }

    @ViewBuilder
    private func markdownView(_ markdown: String) -> some View {
        if let attributed = try? AttributedString(
            markdown: markdown,
            options: AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        ) {
            Text(attributed)
                .textSelection(.enabled)
        } else {
            Text(markdown)
                .textSelection(.enabled)
        }
    }

    private func scheduleDueDateCommit(_ updated: Date) {
        dueDateCommitTask?.cancel()
        hasPendingDueDateCommit = true
        let targetTaskId = task.id
        let appStore = store
        dueDateCommitTask = Task {
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
            hasPendingDueDateCommit = false
            await appStore.updateTaskDetails(taskId: targetTaskId, dueDate: .value(updated))
        }
    }

    private func flushPendingDueDateIfNeeded() {
        guard hasPendingDueDateCommit else { return }
        hasPendingDueDateCommit = false
        dueDateCommitTask?.cancel()
        let updated = dueDateDraft
        let targetTaskId = task.id
        let appStore = store
        Task {
            await appStore.updateTaskDetails(taskId: targetTaskId, dueDate: .value(updated))
        }
    }
}
