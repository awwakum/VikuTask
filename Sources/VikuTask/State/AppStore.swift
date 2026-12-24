import Foundation
import Observation
import ServiceManagement
import VikunjaCore

/// Central observable state shared across the main window, Menu Bar popover, and Settings.
@MainActor
@Observable
public final class AppStore {
    public static let defaultServerURL = ""

    private enum PrefKeys {
        static let language = "vikunja.pref.language"
        static let pollingSeconds = "vikunja.pref.pollingSeconds"
        static let defaultProjectId = "vikunja.pref.defaultProjectId"
        static let notificationsEnabled = "vikunja.pref.notificationsEnabled"
        static let showMenuBarCount = "vikunja.pref.showMenuBarCount"
        static let showCompleted = "vikunja.pref.showCompleted"
        static let sortOption = "vikunja.pref.sortOption"
        static let hotKey = "vikunja.pref.hotKey"
        static let showDockWhenClosed = "vikunja.pref.showDockWhenClosed"
        static let taskListFontSize = "vikunja.pref.taskListFontSize"
        static let projectListFontSize = "vikunja.pref.projectListFontSize"
        static let smartListFontSize = "vikunja.pref.smartListFontSize"
    }

    public static let defaultFontSize: Double = 13
    public static let availableFontSizes: [Double] = [11, 12, 13, 14, 15, 16, 18]

    // MARK: - Connection & User State

    public var serverURLString: String
    public var isConfigured: Bool = false
    public var currentUser: VikunjaUser?
    public var serverInfo: ServerInfo?

    // MARK: - Workspace Data

    public var projects: [VikunjaProject] = []
    public var tasks: [VikunjaTask] = []
    public var labels: [VikunjaLabel] = []
    public var savedFilters: [SavedFilter] = []
    public var savedFilterTaskIDs: [Int: Set<Int>] = [:]
    public var lastSyncedAt: Date?

    // MARK: - Navigation & UI State

    public var selection: SidebarSelection = .smart(.today) {
        didSet {
            if case .savedFilter(let filterId) = selection {
                Task { await self.refreshSavedFilter(id: filterId) }
            }
        }
    }
    public var selectedTaskId: Int?
    public var searchText: String = ""
    public var showCompleted: Bool {
        didSet { defaults.set(showCompleted, forKey: PrefKeys.showCompleted) }
    }
    public var sortOption: TaskSortOption {
        didSet { defaults.set(sortOption.rawValue, forKey: PrefKeys.sortOption) }
    }
    public var isSyncing: Bool = false
    public var isTestingConnection: Bool = false
    public var errorBannerMessage: String?
    public var shouldFocusQuickAddInPopover: Bool = false
    public var projectSheetMode: ProjectSheetMode?

    // MARK: - Preferences

    public var language: AppLanguage {
        didSet {
            defaults.set(language.rawValue, forKey: PrefKeys.language)
            L10n.currentLanguage = language
        }
    }
    public var pollingIntervalSeconds: Int {
        didSet {
            defaults.set(pollingIntervalSeconds, forKey: PrefKeys.pollingSeconds)
            restartPollingLoop()
        }
    }
    public var preferredDefaultProjectId: Int? {
        didSet {
            if let preferredDefaultProjectId {
                defaults.set(preferredDefaultProjectId, forKey: PrefKeys.defaultProjectId)
            } else {
                defaults.removeObject(forKey: PrefKeys.defaultProjectId)
            }
        }
    }
    public var notificationsEnabled: Bool {
        didSet {
            defaults.set(notificationsEnabled, forKey: PrefKeys.notificationsEnabled)
            Task { await self.syncLocalNotifications() }
        }
    }
    public var showMenuBarCount: Bool {
        didSet {
            defaults.set(showMenuBarCount, forKey: PrefKeys.showMenuBarCount)
            onMenuBarNeedsUpdate?()
        }
    }
    public var hotKeyShortcut: HotKeyShortcut {
        didSet {
            if let data = try? JSONEncoder().encode(hotKeyShortcut) {
                defaults.set(data, forKey: PrefKeys.hotKey)
            }
            onHotKeyChanged?(hotKeyShortcut)
        }
    }
    public var showDockIconWhenClosed: Bool {
        didSet {
            defaults.set(showDockWhenClosedFlag, forKey: PrefKeys.showDockWhenClosed)
        }
    }
    private var showDockWhenClosedFlag: Bool { showDockIconWhenClosed }
    public var taskListFontSize: Double {
        didSet { defaults.set(taskListFontSize, forKey: PrefKeys.taskListFontSize) }
    }
    public var projectListFontSize: Double {
        didSet { defaults.set(projectListFontSize, forKey: PrefKeys.projectListFontSize) }
    }
    public var smartListFontSize: Double {
        didSet { defaults.set(smartListFontSize, forKey: PrefKeys.smartListFontSize) }
    }

    // MARK: - Callbacks Wired by AppDelegate / StatusBarController

    public var onOpenMainWindow: (@MainActor () -> Void)?
    public var onMenuBarNeedsUpdate: (@MainActor () -> Void)?
    public var onHotKeyChanged: (@MainActor (HotKeyShortcut) -> Void)?

    // MARK: - Dependencies

    private let credentials: CredentialStoring
    private let cacheStore: LocalCacheStore
    private let notificationScheduler: NotificationScheduler
    private let defaults: UserDefaults
    private var apiClient: VikunjaAPIClient?
    private var pollingTask: Task<Void, Never>?
    private var lastActivationRefresh: Date = .distantPast

    public enum ProjectSheetMode: Identifiable, Sendable {
        case create(parentId: Int?)
        case edit(VikunjaProject)

        public var id: String {
            switch self {
            case .create(let parentId): return "create-\(parentId ?? 0)"
            case .edit(let project): return "edit-\(project.id)"
            }
        }
    }

    public init(
        credentials: CredentialStoring = KeychainStore(),
        cacheStore: LocalCacheStore = LocalCacheStore(),
        notificationScheduler: NotificationScheduler = NotificationScheduler(),
        defaults: UserDefaults = .standard
    ) {
        self.credentials = credentials
        self.cacheStore = cacheStore
        self.notificationScheduler = notificationScheduler
        self.defaults = defaults

        self.serverURLString = credentials.loadServerURL() ?? Self.defaultServerURL

        let langRaw = defaults.string(forKey: PrefKeys.language) ?? AppLanguage.system.rawValue
        let initialLang = AppLanguage(rawValue: langRaw) ?? .system
        self.language = initialLang
        L10n.currentLanguage = initialLang

        let savedPolling = defaults.integer(forKey: PrefKeys.pollingSeconds)
        self.pollingIntervalSeconds = savedPolling > 0 ? savedPolling : 60

        let savedDefaultProj = defaults.integer(forKey: PrefKeys.defaultProjectId)
        self.preferredDefaultProjectId = savedDefaultProj > 0 ? savedDefaultProj : nil

        if defaults.object(forKey: PrefKeys.notificationsEnabled) != nil {
            self.notificationsEnabled = defaults.bool(forKey: PrefKeys.notificationsEnabled)
        } else {
            self.notificationsEnabled = true
        }

        if defaults.object(forKey: PrefKeys.showMenuBarCount) != nil {
            self.showMenuBarCount = defaults.bool(forKey: PrefKeys.showMenuBarCount)
        } else {
            self.showMenuBarCount = true
        }

        self.showCompleted = defaults.bool(forKey: PrefKeys.showCompleted)

        let sortRaw = defaults.string(forKey: PrefKeys.sortOption) ?? TaskSortOption.smart.rawValue
        self.sortOption = TaskSortOption(rawValue: sortRaw) ?? .smart

        if let hotKeyData = defaults.data(forKey: PrefKeys.hotKey),
           let decodedHotKey = try? JSONDecoder().decode(HotKeyShortcut.self, from: hotKeyData) {
            self.hotKeyShortcut = decodedHotKey
        } else {
            self.hotKeyShortcut = .defaultShortcut
        }

        self.showDockIconWhenClosed = defaults.bool(forKey: PrefKeys.showDockWhenClosed)
        self.taskListFontSize = Self.resolvedFontSize(defaults.double(forKey: PrefKeys.taskListFontSize))
        self.projectListFontSize = Self.resolvedFontSize(defaults.double(forKey: PrefKeys.projectListFontSize))
        self.smartListFontSize = Self.resolvedFontSize(defaults.double(forKey: PrefKeys.smartListFontSize))
    }

    private static func resolvedFontSize(_ stored: Double) -> Double {
        stored > 0 ? stored : defaultFontSize
    }

    public func resetFontSizes() {
        taskListFontSize = Self.defaultFontSize
        projectListFontSize = Self.defaultFontSize
        smartListFontSize = Self.defaultFontSize
    }

    // MARK: - Derived Projections

    public var activeProjects: [VikunjaProject] {
        projects.filter { !$0.isSavedFilterPseudoProject && !$0.isArchived }
    }

    public var projectTree: [ProjectNode] {
        TaskQueryEngine.buildProjectTree(from: projects, includeArchived: false)
    }

    public var flattenedProjects: [FlattenedProjectOption] {
        TaskQueryEngine.flatten(projectTree)
    }

    public var favoriteProjects: [VikunjaProject] {
        activeProjects
            .filter(\.isFavorite)
            .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    public var projectsById: [Int: VikunjaProject] {
        Dictionary(uniqueKeysWithValues: projects.map { ($0.id, $0) })
    }

    public var tasksById: [Int: VikunjaTask] {
        Dictionary(uniqueKeysWithValues: tasks.map { ($0.id, $0) })
    }

    public var counts: SidebarCounts {
        TaskQueryEngine.computeCounts(tasks: tasks)
    }

    public var displayedTasks: [VikunjaTask] {
        let filterTaskIDs: Set<Int>?
        if case .savedFilter(let filterId) = selection {
            filterTaskIDs = savedFilterTaskIDs[filterId]
        } else {
            filterTaskIDs = nil
        }
        return TaskQueryEngine.filterTasks(
            tasks: tasks,
            selection: selection,
            savedFilterTaskIDs: filterTaskIDs,
            searchText: searchText,
            showCompleted: showCompleted,
            sortOption: sortOption
        )
    }

    public var selectedTask: VikunjaTask? {
        guard let selectedTaskId else { return nil }
        return tasksById[selectedTaskId]
    }

    public var menuBarSections: (overdue: [VikunjaTask], today: [VikunjaTask]) {
        TaskQueryEngine.menuBarSections(tasks: tasks)
    }

    public var menuBarBadgeCount: Int {
        let sections = menuBarSections
        return sections.overdue.count + sections.today.count
    }

    /// Resolves the target project ID for task creation given the current UI context.
    public var defaultCreationProjectId: Int? {
        if case .project(let projectId) = selection, projectsById[projectId] != nil {
            return projectId
        }
        if let preferredDefaultProjectId, projectsById[preferredDefaultProjectId] != nil {
            return preferredDefaultProjectId
        }
        if let userDefault = currentUser?.settings?.defaultProjectId,
           userDefault > 0,
           projectsById[userDefault] != nil {
            return userDefault
        }
        return activeProjects.first?.id
    }

    // MARK: - Lifecycle & Sync

    public func bootstrap() async {
        if let snapshot = await cacheStore.load() {
            applyCacheSnapshot(snapshot)
        }

        do {
            if let token = try credentials.loadToken(),
               !token.isEmpty,
               let url = Self.validatedURL(from: serverURLString) {
                apiClient = VikunjaAPIClient(baseURL: url, apiToken: token)
                isConfigured = true
                if notificationsEnabled {
                    _ = await notificationScheduler.requestPermission()
                }
                restartPollingLoop()
                await refreshAll()
            } else {
                isConfigured = false
            }
        } catch {
            errorBannerMessage = error.localizedDescription
            isConfigured = false
        }
    }

    public func storedToken() -> String {
        (try? credentials.loadToken()) ?? ""
    }

    public func testAndConnect(serverURL: String, token: String) async -> Bool {
        let trimmedURL = serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = Self.validatedURL(from: trimmedURL) else {
            errorBannerMessage = L10n.string("error.invalid_url")
            return false
        }
        guard !trimmedToken.isEmpty else {
            errorBannerMessage = L10n.string("error.empty_token")
            return false
        }

        isTestingConnection = true
        errorBannerMessage = nil
        defer { isTestingConnection = false }

        let candidateClient = VikunjaAPIClient(baseURL: url, apiToken: trimmedToken)
        do {
            let (info, user) = try await candidateClient.testConnection()
            credentials.saveServerURL(trimmedURL)
            try credentials.saveToken(trimmedToken)
            self.serverURLString = trimmedURL
            self.serverInfo = info
            self.currentUser = user
            self.apiClient = candidateClient
            self.isConfigured = true

            if notificationsEnabled {
                _ = await notificationScheduler.requestPermission()
            }
            restartPollingLoop()
            await refreshAll()
            return true
        } catch {
            errorBannerMessage = error.localizedDescription
            return false
        }
    }

    public func disconnect() async {
        pollingTask?.cancel()
        pollingTask = nil
        apiClient = nil
        try? credentials.deleteToken()
        try? await cacheStore.clear()
        isConfigured = false
        currentUser = nil
        serverInfo = nil
        projects = []
        tasks = []
        labels = []
        savedFilters = []
        savedFilterTaskIDs = [:]
        selectedTaskId = nil
        lastSyncedAt = nil
        errorBannerMessage = nil
        onMenuBarNeedsUpdate?()
    }

    public func clearCacheOnly() async {
        try? await cacheStore.clear()
        await refreshAll()
    }

    public func refreshOnActivation() async {
        guard isConfigured else { return }
        if Date().timeIntervalSince(lastActivationRefresh) < 10 {
            return
        }
        lastActivationRefresh = Date()
        await refreshAll()
    }

    public func refreshAll() async {
        guard let apiClient, !isSyncing else { return }
        isSyncing = true
        defer { isSyncing = false }

        do {
            let result = try await apiClient.syncWorkspace()
            if let user = result.user {
                self.currentUser = user
            }
            self.projects = result.projects
            self.tasks = result.tasks
            self.labels = result.labels.sorted {
                $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
            }
            self.savedFilters = result.savedFilters
            self.lastSyncedAt = Date()
            self.errorBannerMessage = nil

            if case .savedFilter(let filterId) = selection {
                await refreshSavedFilter(id: filterId)
            }
            await persistSnapshot()
            await syncLocalNotifications()
            onMenuBarNeedsUpdate?()
        } catch {
            self.errorBannerMessage = error.localizedDescription
        }
    }

    public func refreshSavedFilter(id: Int) async {
        guard let apiClient,
              let filter = savedFilters.first(where: { $0.id == id }) else { return }
        do {
            let matchedTasks = try await apiClient.fetchTasks(forSavedFilter: filter)
            savedFilterTaskIDs[id] = Set(matchedTasks.map(\.id))
            await persistSnapshot()
        } catch {
            errorBannerMessage = error.localizedDescription
        }
    }

    // MARK: - Task Mutations (Optimistic + Rollback)

    @discardableResult
    public func createTask(
        title: String,
        projectId: Int? = nil,
        dueDate: Date? = nil,
        priority: Int = 0,
        description: String = ""
    ) async -> VikunjaTask? {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let apiClient else { return nil }
        guard let targetProjectId = projectId ?? defaultCreationProjectId else {
            errorBannerMessage = L10n.string("error.no_project")
            return nil
        }

        do {
            let payload = TaskCreatePayload(
                title: trimmed,
                description: description.isEmpty ? nil : description,
                dueDate: dueDate,
                priority: priority > 0 ? priority : nil
            )
            let created = try await apiClient.createTask(projectId: targetProjectId, payload: payload)
            upsertTask(created)
            selectedTaskId = created.id
            await persistSnapshot()
            await syncLocalNotifications()
            onMenuBarNeedsUpdate?()
            return created
        } catch {
            errorBannerMessage = error.localizedDescription
            return nil
        }
    }

    public func toggleTaskDone(_ task: VikunjaTask) async {
        let newDone = !task.done
        await applyOptimisticTaskMutation(taskId: task.id) { current in
            current.done = newDone
            current.doneAt = newDone ? Date() : nil
        } remote: { client in
            try await client.updateTask(id: task.id, payload: TaskUpdatePayload(done: .value(newDone)))
        }
    }

    public func toggleTaskFavorite(_ task: VikunjaTask) async {
        let newValue = !task.isFavorite
        await applyOptimisticTaskMutation(taskId: task.id) { current in
            current.isFavorite = newValue
        } remote: { client in
            try await client.updateTask(id: task.id, payload: TaskUpdatePayload(isFavorite: .value(newValue)))
        }
    }

    public func updateTaskDetails(
        taskId: Int,
        title: PatchField<String> = .unchanged,
        description: PatchField<String> = .unchanged,
        dueDate: PatchField<Date> = .unchanged,
        priority: PatchField<Int> = .unchanged,
        projectId: PatchField<Int> = .unchanged,
        reminders: PatchField<[VikunjaReminder]> = .unchanged
    ) async {
        let payload = TaskUpdatePayload(
            title: title,
            description: description,
            dueDate: dueDate,
            priority: priority,
            projectId: projectId,
            reminders: reminders
        )
        await applyOptimisticTaskMutation(taskId: taskId) { current in
            if case .value(let v) = title { current.title = v }
            if case .value(let v) = description { current.description = v }
            switch dueDate {
            case .unchanged: break
            case .clear: current.dueDate = nil
            case .value(let v): current.dueDate = v
            }
            if case .value(let v) = priority { current.priority = v }
            if case .value(let v) = projectId { current.projectId = v }
            switch reminders {
            case .unchanged: break
            case .clear: current.reminders = []
            case .value(let v): current.reminders = v
            }
        } remote: { client in
            try await client.updateTask(id: taskId, payload: payload)
        }
    }

    public func deleteTask(id: Int) async {
        guard let apiClient else { return }
        let backupTasks = tasks
        let backupSelected = selectedTaskId
        tasks.removeAll { $0.id == id }
        if selectedTaskId == id {
            selectedTaskId = nil
        }
        onMenuBarNeedsUpdate?()

        do {
            try await apiClient.deleteTask(id: id)
            await persistSnapshot()
            await syncLocalNotifications()
        } catch {
            tasks = backupTasks
            selectedTaskId = backupSelected
            onMenuBarNeedsUpdate?()
            errorBannerMessage = error.localizedDescription
        }
    }

    // MARK: - Labels

    public func attachLabel(taskId: Int, label: VikunjaLabel) async {
        await applyOptimisticTaskMutation(taskId: taskId) { current in
            if !current.labels.contains(where: { $0.id == label.id }) {
                current.labels.append(label)
            }
        } remote: { client in
            try await client.attachLabel(taskId: taskId, labelId: label.id)
            return try await client.fetchTask(id: taskId)
        }
    }

    public func detachLabel(taskId: Int, labelId: Int) async {
        await applyOptimisticTaskMutation(taskId: taskId) { current in
            current.labels.removeAll { $0.id == labelId }
        } remote: { client in
            try await client.detachLabel(taskId: taskId, labelId: labelId)
            return try await client.fetchTask(id: taskId)
        }
    }

    @discardableResult
    public func createLabelAndAttach(taskId: Int, title: String, hexColor: String) async -> VikunjaLabel? {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let apiClient else { return nil }
        do {
            let cleanHex = hexColor.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
            let label = try await apiClient.createLabel(LabelCreatePayload(title: trimmed, hexColor: cleanHex))
            if !labels.contains(where: { $0.id == label.id }) {
                labels.append(label)
                labels.sort { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
            }
            await attachLabel(taskId: taskId, label: label)
            return label
        } catch {
            errorBannerMessage = error.localizedDescription
            return nil
        }
    }

    // MARK: - Subtasks & Relations

    public func createSubtask(parentTask: VikunjaTask, title: String) async {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let apiClient else { return }
        do {
            let created = try await apiClient.createTask(
                projectId: parentTask.projectId,
                payload: TaskCreatePayload(title: trimmed)
            )
            try await apiClient.addRelation(taskId: parentTask.id, otherTaskId: created.id, kind: .subtask)
            async let refreshedParent = apiClient.fetchTask(id: parentTask.id)
            async let refreshedChild = apiClient.fetchTask(id: created.id)
            let (p, c) = try await (refreshedParent, refreshedChild)
            upsertTask(p)
            upsertTask(c)
            await persistSnapshot()
            onMenuBarNeedsUpdate?()
        } catch {
            errorBannerMessage = error.localizedDescription
        }
    }

    public func addRelation(taskId: Int, otherTaskId: Int, kind: RelationKind) async {
        guard taskId != otherTaskId, let apiClient else { return }
        do {
            try await apiClient.addRelation(taskId: taskId, otherTaskId: otherTaskId, kind: kind)
            async let refreshedMain = apiClient.fetchTask(id: taskId)
            async let refreshedOther = apiClient.fetchTask(id: otherTaskId)
            let (main, other) = try await (refreshedMain, refreshedOther)
            upsertTask(main)
            upsertTask(other)
            await persistSnapshot()
        } catch {
            errorBannerMessage = error.localizedDescription
        }
    }

    public func removeRelation(taskId: Int, otherTaskId: Int, kind: RelationKind) async {
        guard let apiClient else { return }
        do {
            try await apiClient.deleteRelation(taskId: taskId, otherTaskId: otherTaskId, kind: kind)
            async let refreshedMain = apiClient.fetchTask(id: taskId)
            async let refreshedOther = apiClient.fetchTask(id: otherTaskId)
            let (main, other) = try await (refreshedMain, refreshedOther)
            upsertTask(main)
            upsertTask(other)
            await persistSnapshot()
        } catch {
            errorBannerMessage = error.localizedDescription
        }
    }

    // MARK: - Projects

    public func createProject(
        title: String,
        description: String,
        parentProjectId: Int?,
        hexColor: String,
        isFavorite: Bool
    ) async {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let apiClient else { return }
        do {
            let cleanHex = hexColor.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
            let created = try await apiClient.createProject(
                ProjectCreatePayload(
                    title: trimmed,
                    description: description.isEmpty ? nil : description,
                    parentProjectId: parentProjectId,
                    hexColor: cleanHex.isEmpty ? nil : cleanHex,
                    isFavorite: isFavorite
                )
            )
            projects.append(created)
            selection = .project(created.id)
            await persistSnapshot()
        } catch {
            errorBannerMessage = error.localizedDescription
        }
    }

    public func updateProject(
        id: Int,
        title: String,
        description: String,
        parentProjectId: Int?,
        hexColor: String,
        isFavorite: Bool
    ) async {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let apiClient else { return }
        let cleanHex = hexColor.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        do {
            let updated = try await apiClient.updateProject(
                id: id,
                payload: ProjectUpdatePayload(
                    title: .value(trimmed),
                    description: .value(description),
                    parentProjectId: .value(parentProjectId ?? 0),
                    hexColor: .value(cleanHex),
                    isFavorite: .value(isFavorite)
                )
            )
            if let idx = projects.firstIndex(where: { $0.id == id }) {
                projects[idx] = updated
            }
            await persistSnapshot()
        } catch {
            errorBannerMessage = error.localizedDescription
        }
    }

    public func archiveProject(id: Int) async {
        guard let apiClient else { return }
        do {
            _ = try await apiClient.updateProject(
                id: id,
                payload: ProjectUpdatePayload(isArchived: .value(true))
            )
            projects.removeAll { $0.id == id }
            if case .project(id) = selection {
                selection = .smart(.today)
            }
            await persistSnapshot()
        } catch {
            errorBannerMessage = error.localizedDescription
        }
    }

    public func deleteProject(id: Int) async {
        guard let apiClient else { return }
        do {
            try await apiClient.deleteProject(id: id)
            projects.removeAll { $0.id == id }
            tasks.removeAll { $0.projectId == id }
            if case .project(id) = selection {
                selection = .smart(.today)
            }
            await persistSnapshot()
            await syncLocalNotifications()
            onMenuBarNeedsUpdate?()
        } catch {
            errorBannerMessage = error.localizedDescription
        }
    }

    // MARK: - Navigation & System Helpers

    public func openTaskInMainWindow(_ task: VikunjaTask) {
        if case .project(let currentProject) = selection, currentProject != task.projectId {
            selection = .project(task.projectId)
        } else if case .smart(let smart) = selection {
            let visible = displayedTasks.contains(where: { $0.id == task.id })
            if !visible {
                selection = .project(task.projectId)
            } else if smart == .overdue && task.done {
                selection = .smart(.all)
            }
        }
        selectedTaskId = task.id
        onOpenMainWindow?()
    }

    public func openTaskById(_ taskId: Int) {
        if let task = tasksById[taskId] {
            openTaskInMainWindow(task)
        } else {
            onOpenMainWindow?()
        }
    }

    public func sendTestNotification() async -> (success: Bool, message: String) {
        do {
            let granted = try await notificationScheduler.sendTestNotification(
                title: L10n.string("app.name"),
                body: L10n.string("settings.test_notification_body")
            )
            if granted {
                return (true, L10n.string("settings.test_notification_sent"))
            }
            return (false, L10n.string("settings.test_notification_denied"))
        } catch {
            return (false, error.localizedDescription)
        }
    }

    public var isLaunchAtLoginEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    public func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            errorBannerMessage = error.localizedDescription
        }
    }

    public static func validatedURL(from string: String) -> URL? {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              (scheme == "https" || scheme == "http"),
              url.host != nil else {
            return nil
        }
        return url
    }

    // MARK: - Private Internals

    private func applyOptimisticTaskMutation(
        taskId: Int,
        mutateLocal: (inout VikunjaTask) -> Void,
        remote: (VikunjaAPIClient) async throws -> VikunjaTask
    ) async {
        guard let apiClient, let index = tasks.firstIndex(where: { $0.id == taskId }) else { return }
        let backup = tasks[index]
        mutateLocal(&tasks[index])
        onMenuBarNeedsUpdate?()

        do {
            let serverTask = try await remote(apiClient)
            upsertTask(serverTask)
            errorBannerMessage = nil
            await persistSnapshot()
            await syncLocalNotifications()
            onMenuBarNeedsUpdate?()
        } catch {
            if let currentIdx = tasks.firstIndex(where: { $0.id == taskId }) {
                tasks[currentIdx] = backup
            }
            onMenuBarNeedsUpdate?()
            errorBannerMessage = error.localizedDescription
        }
    }

    private func upsertTask(_ task: VikunjaTask) {
        if let idx = tasks.firstIndex(where: { $0.id == task.id }) {
            tasks[idx] = task
        } else {
            tasks.insert(task, at: 0)
        }
    }

    private func applyCacheSnapshot(_ snapshot: CacheSnapshot) {
        self.currentUser = snapshot.user
        self.projects = snapshot.projects
        self.tasks = snapshot.tasks
        self.labels = snapshot.labels
        self.savedFilters = snapshot.savedFilters
        self.savedFilterTaskIDs = snapshot.savedFilterTaskIDs.mapValues { Set($0) }
        self.lastSyncedAt = snapshot.lastSyncedAt
        onMenuBarNeedsUpdate?()
    }

    private func persistSnapshot() async {
        let snapshot = CacheSnapshot(
            serverURL: serverURLString,
            user: currentUser,
            projects: projects,
            tasks: tasks,
            labels: labels,
            savedFilters: savedFilters,
            savedFilterTaskIDs: savedFilterTaskIDs.mapValues { Array($0) },
            lastSyncedAt: lastSyncedAt
        )
        try? await cacheStore.save(snapshot)
    }

    private func syncLocalNotifications() async {
        await notificationScheduler.syncNotifications(
            tasks: tasks,
            projectsById: projectsById,
            enabled: notificationsEnabled
        )
    }

    private func restartPollingLoop() {
        pollingTask?.cancel()
        let interval = max(15, pollingIntervalSeconds)
        pollingTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(interval))
                guard !Task.isCancelled, let self else { break }
                await self.refreshAll()
            }
        }
    }
}
