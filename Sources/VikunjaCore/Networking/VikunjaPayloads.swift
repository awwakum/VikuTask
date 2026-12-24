import Foundation

/// Payload for creating a task via `PUT /api/v1/projects/{projectId}/tasks`.
public struct TaskCreatePayload: Encodable, Sendable {
    public var title: String
    public var description: String?
    public var dueDate: Date?
    public var priority: Int?
    public var isFavorite: Bool?
    public var reminders: [VikunjaReminder]?

    enum CodingKeys: String, CodingKey {
        case title, description
        case dueDate = "due_date"
        case priority
        case isFavorite = "is_favorite"
        case reminders
    }

    public init(
        title: String,
        description: String? = nil,
        dueDate: Date? = nil,
        priority: Int? = nil,
        isFavorite: Bool? = nil,
        reminders: [VikunjaReminder]? = nil
    ) {
        self.title = title
        self.description = description
        self.dueDate = dueDate
        self.priority = priority
        self.isFavorite = isFavorite
        self.reminders = reminders
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(title, forKey: .title)
        try container.encodeIfPresent(description, forKey: .description)
        if let dueDate {
            try container.encode(VikunjaDateCoding.formatISO8601(dueDate), forKey: .dueDate)
        }
        try container.encodeIfPresent(priority, forKey: .priority)
        try container.encodeIfPresent(isFavorite, forKey: .isFavorite)
        try container.encodeIfPresent(reminders, forKey: .reminders)
    }
}

/// Tri-state patch payload for `POST /api/v1/tasks/{id}`.
public struct TaskUpdatePayload: Encodable, Sendable {
    public var title: PatchField<String>
    public var description: PatchField<String>
    public var done: PatchField<Bool>
    public var dueDate: PatchField<Date>
    public var priority: PatchField<Int>
    public var projectId: PatchField<Int>
    public var isFavorite: PatchField<Bool>
    public var reminders: PatchField<[VikunjaReminder]>

    enum CodingKeys: String, CodingKey {
        case title, description, done
        case dueDate = "due_date"
        case priority
        case projectId = "project_id"
        case isFavorite = "is_favorite"
        case reminders
    }

    public init(
        title: PatchField<String> = .unchanged,
        description: PatchField<String> = .unchanged,
        done: PatchField<Bool> = .unchanged,
        dueDate: PatchField<Date> = .unchanged,
        priority: PatchField<Int> = .unchanged,
        projectId: PatchField<Int> = .unchanged,
        isFavorite: PatchField<Bool> = .unchanged,
        reminders: PatchField<[VikunjaReminder]> = .unchanged
    ) {
        self.title = title
        self.description = description
        self.done = done
        self.dueDate = dueDate
        self.priority = priority
        self.projectId = projectId
        self.isFavorite = isFavorite
        self.reminders = reminders
    }

    public func encode(to encoder: Encoder) throws {
        try encode(to: encoder, clearDatesWithZeroString: false)
    }

    /// Encodes a partial task update, optionally serializing `.clear` dates as Go zero-timestamps.
    public func encodedData(clearDatesWithZeroString: Bool = false) throws -> Data {
        let wrapper = TaskUpdateEncoderWrapper(payload: self, clearDatesWithZeroString: clearDatesWithZeroString)
        return try JSONEncoder().encode(wrapper)
    }

    func encode(to encoder: Encoder, clearDatesWithZeroString: Bool) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodePatch(title, forKey: .title)
        try container.encodePatch(description, forKey: .description)
        try container.encodePatch(done, forKey: .done)
        if clearDatesWithZeroString, case .clear = dueDate {
            try container.encode("0001-01-01T00:00:00Z", forKey: .dueDate)
        } else {
            try container.encodeDatePatch(dueDate, forKey: .dueDate)
        }
        try container.encodePatch(priority, forKey: .priority)
        try container.encodePatch(projectId, forKey: .projectId)
        try container.encodePatch(isFavorite, forKey: .isFavorite)
        switch reminders {
        case .unchanged:
            break
        case .clear:
            try container.encode([VikunjaReminder](), forKey: .reminders)
        case .value(let items):
            try container.encode(items, forKey: .reminders)
        }
    }
}

private struct TaskUpdateEncoderWrapper: Encodable {
    let payload: TaskUpdatePayload
    let clearDatesWithZeroString: Bool

    func encode(to encoder: Encoder) throws {
        try payload.encode(to: encoder, clearDatesWithZeroString: clearDatesWithZeroString)
    }
}

/// Payload for creating a project via `PUT /api/v1/projects`.
public struct ProjectCreatePayload: Encodable, Sendable {
    public var title: String
    public var description: String?
    public var parentProjectId: Int?
    public var hexColor: String?
    public var isFavorite: Bool?

    enum CodingKeys: String, CodingKey {
        case title, description
        case parentProjectId = "parent_project_id"
        case hexColor = "hex_color"
        case isFavorite = "is_favorite"
    }

    public init(
        title: String,
        description: String? = nil,
        parentProjectId: Int? = nil,
        hexColor: String? = nil,
        isFavorite: Bool? = nil
    ) {
        self.title = title
        self.description = description
        self.parentProjectId = parentProjectId
        self.hexColor = hexColor
        self.isFavorite = isFavorite
    }
}

/// Payload for updating a project via `POST /api/v1/projects/{id}`.
public struct ProjectUpdatePayload: Encodable, Sendable {
    public var title: PatchField<String>
    public var description: PatchField<String>
    public var parentProjectId: PatchField<Int>
    public var hexColor: PatchField<String>
    public var isArchived: PatchField<Bool>
    public var isFavorite: PatchField<Bool>

    enum CodingKeys: String, CodingKey {
        case title, description
        case parentProjectId = "parent_project_id"
        case hexColor = "hex_color"
        case isArchived = "is_archived"
        case isFavorite = "is_favorite"
    }

    public init(
        title: PatchField<String> = .unchanged,
        description: PatchField<String> = .unchanged,
        parentProjectId: PatchField<Int> = .unchanged,
        hexColor: PatchField<String> = .unchanged,
        isArchived: PatchField<Bool> = .unchanged,
        isFavorite: PatchField<Bool> = .unchanged
    ) {
        self.title = title
        self.description = description
        self.parentProjectId = parentProjectId
        self.hexColor = hexColor
        self.isArchived = isArchived
        self.isFavorite = isFavorite
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodePatch(title, forKey: .title)
        try container.encodePatch(description, forKey: .description)
        try container.encodePatch(parentProjectId, forKey: .parentProjectId)
        try container.encodePatch(hexColor, forKey: .hexColor)
        try container.encodePatch(isArchived, forKey: .isArchived)
        try container.encodePatch(isFavorite, forKey: .isFavorite)
    }
}

/// Payload for creating a label via `PUT /api/v1/labels`.
public struct LabelCreatePayload: Encodable, Sendable {
    public var title: String
    public var hexColor: String
    public var description: String?

    enum CodingKeys: String, CodingKey {
        case title
        case hexColor = "hex_color"
        case description
    }

    public init(title: String, hexColor: String, description: String? = nil) {
        self.title = title
        self.hexColor = hexColor
        self.description = description
    }
}

struct TaskLabelAttachPayload: Encodable {
    let labelId: Int

    enum CodingKeys: String, CodingKey {
        case labelId = "label_id"
    }
}

struct TaskRelationPayload: Encodable {
    let otherTaskId: Int
    let relationKind: String

    enum CodingKeys: String, CodingKey {
        case otherTaskId = "other_task_id"
        case relationKind = "relation_kind"
    }
}

struct VikunjaServerErrorBody: Decodable {
    let code: Int?
    let message: String?
}
