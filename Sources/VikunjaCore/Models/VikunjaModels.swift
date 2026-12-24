import Foundation

/// Relation kinds supported by Vikunja task relation endpoints.
public enum RelationKind: Hashable, Codable, Sendable, CaseIterable {
    case subtask
    case parenttask
    case blocking
    case blocked
    case related
    case duplicates
    case duplicateof
    case precedes
    case follows
    case copiedfrom
    case copiedto
    case unknown(String)

    public static var allCases: [RelationKind] {
        [
            .subtask, .parenttask, .blocking, .blocked,
            .related, .duplicates, .duplicateof,
            .precedes, .follows, .copiedfrom, .copiedto
        ]
    }

    public init(rawValue: String) {
        switch rawValue.lowercased() {
        case "subtask": self = .subtask
        case "parenttask": self = .parenttask
        case "blocking": self = .blocking
        case "blocked": self = .blocked
        case "related": self = .related
        case "duplicates": self = .duplicates
        case "duplicateof": self = .duplicateof
        case "precedes": self = .precedes
        case "follows": self = .follows
        case "copiedfrom": self = .copiedfrom
        case "copiedto": self = .copiedto
        default: self = .unknown(rawValue)
        }
    }

    public var rawValue: String {
        switch self {
        case .subtask: return "subtask"
        case .parenttask: return "parenttask"
        case .blocking: return "blocking"
        case .blocked: return "blocked"
        case .related: return "related"
        case .duplicates: return "duplicates"
        case .duplicateof: return "duplicateof"
        case .precedes: return "precedes"
        case .follows: return "follows"
        case .copiedfrom: return "copiedfrom"
        case .copiedto: return "copiedto"
        case .unknown(let value): return value
        }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        self.init(rawValue: raw)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

/// Lightweight task summary used inside `related_tasks` to preserve value semantics without recursion.
public struct VikunjaTaskSummary: Identifiable, Hashable, Codable, Sendable {
    public var id: Int
    public var title: String
    public var done: Bool
    public var dueDate: Date?
    public var priority: Int
    public var projectId: Int
    public var hexColor: String
    public var identifier: String

    enum CodingKeys: String, CodingKey {
        case id, title, done
        case dueDate = "due_date"
        case priority
        case projectId = "project_id"
        case hexColor = "hex_color"
        case identifier
    }

    public init(
        id: Int,
        title: String,
        done: Bool = false,
        dueDate: Date? = nil,
        priority: Int = 0,
        projectId: Int = 0,
        hexColor: String = "",
        identifier: String = ""
    ) {
        self.id = id
        self.title = title
        self.done = done
        self.dueDate = dueDate
        self.priority = priority
        self.projectId = projectId
        self.hexColor = hexColor
        self.identifier = identifier
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
        done = try container.decodeIfPresent(Bool.self, forKey: .done) ?? false
        dueDate = try container.decodeVikunjaDateIfPresent(forKey: .dueDate)
        priority = try container.decodeIfPresent(Int.self, forKey: .priority) ?? 0
        projectId = try container.decodeIfPresent(Int.self, forKey: .projectId) ?? 0
        hexColor = try container.decodeIfPresent(String.self, forKey: .hexColor) ?? ""
        identifier = try container.decodeIfPresent(String.self, forKey: .identifier) ?? ""
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(title, forKey: .title)
        try container.encode(done, forKey: .done)
        if let dueDate {
            try container.encode(VikunjaDateCoding.formatISO8601(dueDate), forKey: .dueDate)
        }
        try container.encode(priority, forKey: .priority)
        try container.encode(projectId, forKey: .projectId)
        try container.encode(hexColor, forKey: .hexColor)
        try container.encode(identifier, forKey: .identifier)
    }
}

/// Reminder attached to a Vikunja task.
public struct VikunjaReminder: Identifiable, Hashable, Codable, Sendable {
    public var id: Int?
    public var reminder: Date?
    public var relativePeriod: Int?
    public var relativeTo: String?
    public var localID: UUID

    enum CodingKeys: String, CodingKey {
        case id, reminder
        case relativePeriod = "relative_period"
        case relativeTo = "relative_to"
    }

    public var stableID: String {
        if let id { return "id-\(id)" }
        if let reminder { return "abs-\(Int(reminder.timeIntervalSince1970))" }
        return "local-\(localID.uuidString)"
    }

    public init(
        id: Int? = nil,
        reminder: Date? = nil,
        relativePeriod: Int? = nil,
        relativeTo: String? = nil,
        localID: UUID = UUID()
    ) {
        self.id = id
        self.reminder = reminder
        self.relativePeriod = relativePeriod
        self.relativeTo = relativeTo
        self.localID = localID
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(Int.self, forKey: .id)
        reminder = try container.decodeVikunjaDateIfPresent(forKey: .reminder)
        relativePeriod = try container.decodeIfPresent(Int.self, forKey: .relativePeriod)
        relativeTo = try container.decodeIfPresent(String.self, forKey: .relativeTo)
        localID = UUID()
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(id, forKey: .id)
        if let reminder {
            try container.encode(VikunjaDateCoding.formatISO8601(reminder), forKey: .reminder)
        }
        try container.encodeIfPresent(relativePeriod, forKey: .relativePeriod)
        try container.encodeIfPresent(relativeTo, forKey: .relativeTo)
    }

    /// Resolves the effective fire date of this reminder relative to a task's dates.
    public func effectiveDate(dueDate: Date?, startDate: Date?, endDate: Date?) -> Date? {
        if let reminder {
            return reminder
        }
        guard let relativePeriod, let relativeTo else { return nil }
        let anchor: Date?
        switch relativeTo.lowercased() {
        case "due_date": anchor = dueDate
        case "start_date": anchor = startDate
        case "end_date": anchor = endDate
        default: anchor = dueDate
        }
        guard let anchor else { return nil }
        return anchor.addingTimeInterval(TimeInterval(relativePeriod))
    }
}

/// Label entity in Vikunja.
public struct VikunjaLabel: Identifiable, Hashable, Codable, Sendable {
    public var id: Int
    public var title: String
    public var description: String
    public var hexColor: String

    enum CodingKeys: String, CodingKey {
        case id, title, description
        case hexColor = "hex_color"
    }

    public init(id: Int, title: String, description: String = "", hexColor: String = "") {
        self.id = id
        self.title = title
        self.description = description
        self.hexColor = hexColor
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
        description = try container.decodeIfPresent(String.self, forKey: .description) ?? ""
        hexColor = try container.decodeIfPresent(String.self, forKey: .hexColor) ?? ""
    }
}

/// Full Vikunja task representation.
public struct VikunjaTask: Identifiable, Hashable, Codable, Sendable {
    public var id: Int
    public var title: String
    public var description: String
    public var done: Bool
    public var doneAt: Date?
    public var dueDate: Date?
    public var startDate: Date?
    public var endDate: Date?
    public var reminders: [VikunjaReminder]
    public var priority: Int
    public var labels: [VikunjaLabel]
    public var hexColor: String
    public var percentDone: Double
    public var projectId: Int
    public var isFavorite: Bool
    public var relatedTasks: [String: [VikunjaTaskSummary]]
    public var position: Double
    public var index: Int
    public var identifier: String
    public var created: Date?
    public var updated: Date?

    enum CodingKeys: String, CodingKey {
        case id, title, description, done
        case doneAt = "done_at"
        case dueDate = "due_date"
        case startDate = "start_date"
        case endDate = "end_date"
        case reminders, priority, labels
        case hexColor = "hex_color"
        case percentDone = "percent_done"
        case projectId = "project_id"
        case isFavorite = "is_favorite"
        case relatedTasks = "related_tasks"
        case position, index, identifier, created, updated
    }

    public init(
        id: Int,
        title: String,
        description: String = "",
        done: Bool = false,
        doneAt: Date? = nil,
        dueDate: Date? = nil,
        startDate: Date? = nil,
        endDate: Date? = nil,
        reminders: [VikunjaReminder] = [],
        priority: Int = 0,
        labels: [VikunjaLabel] = [],
        hexColor: String = "",
        percentDone: Double = 0,
        projectId: Int,
        isFavorite: Bool = false,
        relatedTasks: [String: [VikunjaTaskSummary]] = [:],
        position: Double = 0,
        index: Int = 0,
        identifier: String = "",
        created: Date? = nil,
        updated: Date? = nil
    ) {
        self.id = id
        self.title = title
        self.description = description
        self.done = done
        self.doneAt = doneAt
        self.dueDate = dueDate
        self.startDate = startDate
        self.endDate = endDate
        self.reminders = reminders
        self.priority = priority
        self.labels = labels
        self.hexColor = hexColor
        self.percentDone = percentDone
        self.projectId = projectId
        self.isFavorite = isFavorite
        self.relatedTasks = relatedTasks
        self.position = position
        self.index = index
        self.identifier = identifier
        self.created = created
        self.updated = updated
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
        description = try container.decodeIfPresent(String.self, forKey: .description) ?? ""
        done = try container.decodeIfPresent(Bool.self, forKey: .done) ?? false
        doneAt = try container.decodeVikunjaDateIfPresent(forKey: .doneAt)
        dueDate = try container.decodeVikunjaDateIfPresent(forKey: .dueDate)
        startDate = try container.decodeVikunjaDateIfPresent(forKey: .startDate)
        endDate = try container.decodeVikunjaDateIfPresent(forKey: .endDate)
        reminders = try container.decodeIfPresent([VikunjaReminder].self, forKey: .reminders) ?? []
        priority = try container.decodeIfPresent(Int.self, forKey: .priority) ?? 0
        labels = try container.decodeIfPresent([VikunjaLabel].self, forKey: .labels) ?? []
        hexColor = try container.decodeIfPresent(String.self, forKey: .hexColor) ?? ""
        percentDone = try container.decodeIfPresent(Double.self, forKey: .percentDone) ?? 0
        projectId = try container.decodeIfPresent(Int.self, forKey: .projectId) ?? 0
        isFavorite = try container.decodeIfPresent(Bool.self, forKey: .isFavorite) ?? false
        relatedTasks = try container.decodeIfPresent([String: [VikunjaTaskSummary]].self, forKey: .relatedTasks) ?? [:]
        position = try container.decodeIfPresent(Double.self, forKey: .position) ?? 0
        index = try container.decodeIfPresent(Int.self, forKey: .index) ?? 0
        identifier = try container.decodeIfPresent(String.self, forKey: .identifier) ?? ""
        created = try container.decodeVikunjaDateIfPresent(forKey: .created)
        updated = try container.decodeVikunjaDateIfPresent(forKey: .updated)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(title, forKey: .title)
        try container.encode(description, forKey: .description)
        try container.encode(done, forKey: .done)
        if let doneAt { try container.encode(VikunjaDateCoding.formatISO8601(doneAt), forKey: .doneAt) }
        if let dueDate { try container.encode(VikunjaDateCoding.formatISO8601(dueDate), forKey: .dueDate) }
        if let startDate { try container.encode(VikunjaDateCoding.formatISO8601(startDate), forKey: .startDate) }
        if let endDate { try container.encode(VikunjaDateCoding.formatISO8601(endDate), forKey: .endDate) }
        try container.encode(reminders, forKey: .reminders)
        try container.encode(priority, forKey: .priority)
        try container.encode(labels, forKey: .labels)
        try container.encode(hexColor, forKey: .hexColor)
        try container.encode(percentDone, forKey: .percentDone)
        try container.encode(projectId, forKey: .projectId)
        try container.encode(isFavorite, forKey: .isFavorite)
        try container.encode(relatedTasks, forKey: .relatedTasks)
        try container.encode(position, forKey: .position)
        try container.encode(index, forKey: .index)
        try container.encode(identifier, forKey: .identifier)
        if let created { try container.encode(VikunjaDateCoding.formatISO8601(created), forKey: .created) }
        if let updated { try container.encode(VikunjaDateCoding.formatISO8601(updated), forKey: .updated) }
    }

    /// Total count of linked tasks across all relation kinds.
    public var totalRelationCount: Int {
        relatedTasks.values.reduce(0) { $0 + $1.count }
    }

    /// Subtasks linked under the `subtask` relation key.
    public var subtasks: [VikunjaTaskSummary] {
        relatedTasks[RelationKind.subtask.rawValue] ?? []
    }
}

/// View descriptor attached to a Vikunja project.
public struct VikunjaProjectView: Identifiable, Hashable, Codable, Sendable {
    public var id: Int
    public var title: String
    public var viewKind: String?
    public var position: Double?

    enum CodingKeys: String, CodingKey {
        case id, title
        case viewKind = "view_kind"
        case position
    }

    public init(id: Int, title: String = "", viewKind: String? = nil, position: Double? = nil) {
        self.id = id
        self.title = title
        self.viewKind = viewKind
        self.position = position
    }
}

/// Vikunja project model. Pseudo-projects with `id < 0` represent saved filters in `/api/v1/projects`.
public struct VikunjaProject: Identifiable, Hashable, Codable, Sendable {
    public var id: Int
    public var title: String
    public var description: String
    public var parentProjectId: Int
    public var hexColor: String
    public var isArchived: Bool
    public var isFavorite: Bool
    public var position: Double
    public var identifier: String
    public var views: [VikunjaProjectView]

    enum CodingKeys: String, CodingKey {
        case id, title, description
        case parentProjectId = "parent_project_id"
        case hexColor = "hex_color"
        case isArchived = "is_archived"
        case isFavorite = "is_favorite"
        case position, identifier, views
    }

    public var isSavedFilterPseudoProject: Bool { id < 0 }

    /// Parent project ID normalized (`0` or negative treated as root `nil`).
    public var effectiveParentId: Int? {
        parentProjectId > 0 && parentProjectId != id ? parentProjectId : nil
    }

    public init(
        id: Int,
        title: String,
        description: String = "",
        parentProjectId: Int = 0,
        hexColor: String = "",
        isArchived: Bool = false,
        isFavorite: Bool = false,
        position: Double = 0,
        identifier: String = "",
        views: [VikunjaProjectView] = []
    ) {
        self.id = id
        self.title = title
        self.description = description
        self.parentProjectId = parentProjectId
        self.hexColor = hexColor
        self.isArchived = isArchived
        self.isFavorite = isFavorite
        self.position = position
        self.identifier = identifier
        self.views = views
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
        description = try container.decodeIfPresent(String.self, forKey: .description) ?? ""
        parentProjectId = try container.decodeIfPresent(Int.self, forKey: .parentProjectId) ?? 0
        hexColor = try container.decodeIfPresent(String.self, forKey: .hexColor) ?? ""
        isArchived = try container.decodeIfPresent(Bool.self, forKey: .isArchived) ?? false
        isFavorite = try container.decodeIfPresent(Bool.self, forKey: .isFavorite) ?? false
        position = try container.decodeIfPresent(Double.self, forKey: .position) ?? 0
        identifier = try container.decodeIfPresent(String.self, forKey: .identifier) ?? ""
        views = try container.decodeIfPresent([VikunjaProjectView].self, forKey: .views) ?? []
    }
}

/// Filter expression parameters stored on a Vikunja Saved Filter.
public struct SavedFilterQuery: Hashable, Codable, Sendable {
    public var filter: String?
    public var filterIncludeNulls: Bool?
    public var sortBy: [String]?
    public var orderBy: [String]?
    public var search: String?

    enum CodingKeys: String, CodingKey {
        case filter
        case filterIncludeNulls = "filter_include_nulls"
        case sortBy = "sort_by"
        case orderBy = "order_by"
        case search = "s"
    }

    public init(
        filter: String? = nil,
        filterIncludeNulls: Bool? = nil,
        sortBy: [String]? = nil,
        orderBy: [String]? = nil,
        search: String? = nil
    ) {
        self.filter = filter
        self.filterIncludeNulls = filterIncludeNulls
        self.sortBy = sortBy
        self.orderBy = orderBy
        self.search = search
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        filter = try container.decodeIfPresent(String.self, forKey: .filter)
        filterIncludeNulls = try container.decodeIfPresent(Bool.self, forKey: .filterIncludeNulls)
        search = try container.decodeIfPresent(String.self, forKey: .search)
        sortBy = Self.decodeFlexibleStringArray(container: container, key: .sortBy)
        orderBy = Self.decodeFlexibleStringArray(container: container, key: .orderBy)
    }

    private static func decodeFlexibleStringArray(
        container: KeyedDecodingContainer<CodingKeys>,
        key: CodingKeys
    ) -> [String]? {
        if let array = try? container.decodeIfPresent([String].self, forKey: key) {
            return array
        }
        if let single = try? container.decodeIfPresent(String.self, forKey: key), !single.isEmpty {
            return [single]
        }
        return nil
    }
}

/// Vikunja saved filter representation.
public struct SavedFilter: Identifiable, Hashable, Codable, Sendable {
    public var id: Int
    public var title: String
    public var description: String
    public var filters: SavedFilterQuery?
    public var isFavorite: Bool
    public var defaultViewId: Int?

    enum CodingKeys: String, CodingKey {
        case id, title, description, filters
        case isFavorite = "is_favorite"
        case defaultViewId = "default_view_id"
    }

    /// Corresponding negative pseudo-project ID used by Vikunja project/view endpoints.
    public var pseudoProjectId: Int {
        id > 0 ? -id : id
    }

    public init(
        id: Int,
        title: String,
        description: String = "",
        filters: SavedFilterQuery? = nil,
        isFavorite: Bool = false,
        defaultViewId: Int? = nil
    ) {
        self.id = id
        self.title = title
        self.description = description
        self.filters = filters
        self.isFavorite = isFavorite
        self.defaultViewId = defaultViewId
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
        description = try container.decodeIfPresent(String.self, forKey: .description) ?? ""
        filters = try container.decodeIfPresent(SavedFilterQuery.self, forKey: .filters)
        isFavorite = try container.decodeIfPresent(Bool.self, forKey: .isFavorite) ?? false
        defaultViewId = try container.decodeIfPresent(Int.self, forKey: .defaultViewId)
    }
}

/// Authenticated user settings returned by `/api/v1/user`.
public struct VikunjaUserSettings: Hashable, Codable, Sendable {
    public var defaultProjectId: Int?

    enum CodingKeys: String, CodingKey {
        case defaultProjectId = "default_project_id"
    }

    public init(defaultProjectId: Int? = nil) {
        self.defaultProjectId = defaultProjectId
    }
}

/// Authenticated user profile returned by `/api/v1/user`.
public struct VikunjaUser: Identifiable, Hashable, Codable, Sendable {
    public var id: Int
    public var username: String
    public var name: String
    public var email: String?
    public var settings: VikunjaUserSettings?

    public var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? username : trimmed
    }

    public init(
        id: Int,
        username: String,
        name: String = "",
        email: String? = nil,
        settings: VikunjaUserSettings? = nil
    ) {
        self.id = id
        self.username = username
        self.name = name
        self.email = email
        self.settings = settings
    }
}

/// Public server information returned by `/api/v1/info`.
public struct ServerInfo: Hashable, Codable, Sendable {
    public var version: String?
    public var frontendUrl: String?

    enum CodingKeys: String, CodingKey {
        case version
        case frontendUrl = "frontend_url"
    }

    public init(version: String? = nil, frontendUrl: String? = nil) {
        self.version = version
        self.frontendUrl = frontendUrl
    }
}
