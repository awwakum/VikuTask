import Foundation

/// Errors emitted by `VikunjaAPIClient`.
public enum VikunjaAPIError: LocalizedError, Equatable, Sendable {
    case invalidURL
    case missingCredentials
    case unauthorized
    case forbidden(String)
    case notFound
    case notModified
    case httpError(statusCode: Int, message: String)
    case decodingFailed(String)
    case networkError(String)

    public var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Invalid server URL"
        case .missingCredentials:
            return "Missing server URL or API token"
        case .unauthorized:
            return "Unauthorized: check your Vikunja API token"
        case .forbidden(let message):
            return message.isEmpty ? "Forbidden: API token lacks required permissions" : message
        case .notFound:
            return "Resource not found on Vikunja server"
        case .notModified:
            return "Resource not modified"
        case .httpError(let code, let message):
            return message.isEmpty ? "HTTP error \(code)" : "HTTP \(code): \(message)"
        case .decodingFailed(let detail):
            return "Failed to parse server response: \(detail)"
        case .networkError(let detail):
            return detail
        }
    }
}

/// Complete snapshot fetched from Vikunja in a sync pass.
public struct SyncWorkspaceResult: Sendable {
    public let user: VikunjaUser?
    public let projects: [VikunjaProject]
    public let tasks: [VikunjaTask]
    public let labels: [VikunjaLabel]
    public let savedFilters: [SavedFilter]
}

/// Async actor client supporting Vikunja v1.x/v2.x REST endpoints (with legacy `< 1.0` fallbacks).
public actor VikunjaAPIClient {
    private let transport: APITransport
    private var baseURL: URL
    private var apiToken: String
    private let decoder = JSONDecoder()
    private let encoder = JSONEncoder()

    public init(baseURL: URL, apiToken: String, transport: APITransport = URLSessionTransport()) {
        self.baseURL = Self.normalizeBaseURL(baseURL)
        self.apiToken = apiToken.trimmingCharacters(in: .whitespacesAndNewlines)
        self.transport = transport
    }

    /// Updates server endpoint and bearer token in place.
    public func updateCredentials(baseURL: URL, apiToken: String) {
        self.baseURL = Self.normalizeBaseURL(baseURL)
        self.apiToken = apiToken.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Normalizes a user-provided server URL by stripping trailing slashes and `/api/v1` or `/api/v2` suffixes.
    public static func normalizeBaseURL(_ url: URL) -> URL {
        var raw = url.absoluteString.trimmingCharacters(in: .whitespacesAndNewlines)
        while raw.hasSuffix("/") {
            raw.removeLast()
        }
        if raw.hasSuffix("/api/v1") || raw.hasSuffix("/api/v2") {
            raw.removeLast("/api/v1".count)
        }
        return URL(string: raw) ?? url
    }

    // MARK: - Discovery & User

    public func fetchServerInfo() async throws -> ServerInfo {
        try await sendDecoded(path: "/api/v1/info", method: "GET", authenticated: false)
    }

    public func fetchCurrentUser() async throws -> VikunjaUser {
        try await sendDecoded(path: "/api/v1/user", method: "GET")
    }

    /// Verifies connectivity and token validity, returning server info and user profile.
    public func testConnection() async throws -> (ServerInfo, VikunjaUser) {
        async let info = fetchServerInfo()
        async let user = fetchCurrentUser()
        return try await (info, user)
    }

    // MARK: - Full Workspace Sync

    /// Fetches user info (best-effort if token lacks user scope), projects, tasks, labels, and saved filters.
    public func syncWorkspace() async throws -> SyncWorkspaceResult {
        async let projectsResult = fetchAllProjectsRaw()
        async let tasksResult = fetchAllTasks()
        async let labelsResult = fetchAllLabels()
        async let userResult = fetchCurrentUserSafe()

        let rawProjects = try await projectsResult
        let tasks = try await tasksResult
        let labels = try await labelsResult
        let user = await userResult

        let realProjects = rawProjects.filter { !$0.isSavedFilterPseudoProject }
        let pseudoFilters = rawProjects.filter { $0.isSavedFilterPseudoProject }.map { project in
            let listViewId = project.views.first(where: { $0.viewKind == "list" })?.id ?? project.views.first?.id
            return SavedFilter(
                id: abs(project.id),
                title: project.title,
                description: project.description,
                filters: nil,
                isFavorite: project.isFavorite,
                defaultViewId: listViewId
            )
        }

        let sortedFilters = pseudoFilters.sorted {
            $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
        }

        return SyncWorkspaceResult(
            user: user,
            projects: realProjects,
            tasks: tasks,
            labels: labels,
            savedFilters: sortedFilters
        )
    }

    // MARK: - Projects

    public func fetchAllProjectsRaw() async throws -> [VikunjaProject] {
        try await fetchAllPages(path: "/api/v1/projects")
    }

    public func fetchProject(id: Int) async throws -> VikunjaProject {
        try await sendDecoded(path: "/api/v1/projects/\(id)", method: "GET")
    }

    public func createProject(_ payload: ProjectCreatePayload) async throws -> VikunjaProject {
        try await sendDecoded(path: "/api/v1/projects", method: "PUT", body: payload)
    }

    public func updateProject(id: Int, payload: ProjectUpdatePayload) async throws -> VikunjaProject {
        do {
            let bodyData = try encoder.encode(payload)
            return try await sendDecoded(
                path: "/api/v2/projects/\(id)",
                method: "PATCH",
                bodyData: bodyData,
                contentType: "application/merge-patch+json"
            )
        } catch VikunjaAPIError.notModified {
            return try await fetchProject(id: id)
        } catch VikunjaAPIError.notFound {
            return try await sendDecoded(path: "/api/v1/projects/\(id)", method: "POST", body: payload)
        }
    }

    public func deleteProject(id: Int) async throws {
        try await sendNoContent(path: "/api/v1/projects/\(id)", method: "DELETE")
    }

    // MARK: - Tasks

    /// Fetches all accessible tasks using Vikunja 1.0+ `/api/v1/tasks`, falling back to legacy `/api/v1/tasks/all` if needed.
    public func fetchAllTasks() async throws -> [VikunjaTask] {
        do {
            return try await fetchAllPages(path: "/api/v1/tasks")
        } catch VikunjaAPIError.notFound {
            return try await fetchAllPages(path: "/api/v1/tasks/all")
        }
    }

    public func fetchTask(id: Int) async throws -> VikunjaTask {
        try await sendDecoded(path: "/api/v1/tasks/\(id)", method: "GET")
    }

    public func createTask(projectId: Int, payload: TaskCreatePayload) async throws -> VikunjaTask {
        try await sendDecoded(path: "/api/v1/projects/\(projectId)/tasks", method: "PUT", body: payload)
    }

    /// Updates task fields using v2 JSON Merge Patch (`/api/v2/tasks/{id}`), handling Go zero-date clearing and v1 fallback.
    public func updateTask(id: Int, payload: TaskUpdatePayload) async throws -> VikunjaTask {
        do {
            let data = try payload.encodedData(clearDatesWithZeroString: false)
            return try await sendDecoded(
                path: "/api/v2/tasks/\(id)",
                method: "PATCH",
                bodyData: data,
                contentType: "application/merge-patch+json"
            )
        } catch VikunjaAPIError.notModified {
            return try await fetchTask(id: id)
        } catch let error as VikunjaAPIError {
            if case .clear = payload.dueDate, Self.isValidationOrBadRequest(error) {
                let zeroDateData = try payload.encodedData(clearDatesWithZeroString: true)
                do {
                    return try await sendDecoded(
                        path: "/api/v2/tasks/\(id)",
                        method: "PATCH",
                        bodyData: zeroDateData,
                        contentType: "application/merge-patch+json"
                    )
                } catch VikunjaAPIError.notModified {
                    return try await fetchTask(id: id)
                }
            }
            if error == .notFound {
                return try await updateTaskViaV1Fallback(id: id, payload: payload)
            }
            throw error
        }
    }

    private func updateTaskViaV1Fallback(id: Int, payload: TaskUpdatePayload) async throws -> VikunjaTask {
        var resolvedPayload = payload
        if case .unchanged = resolvedPayload.title {
            let existing = try await fetchTask(id: id)
            resolvedPayload.title = .value(existing.title)
        }
        let bodyData = try resolvedPayload.encodedData(clearDatesWithZeroString: false)
        return try await sendDecoded(
            path: "/api/v1/tasks/\(id)",
            method: "POST",
            bodyData: bodyData,
            contentType: "application/json"
        )
    }

    public func deleteTask(id: Int) async throws {
        try await sendNoContent(path: "/api/v1/tasks/\(id)", method: "DELETE")
    }

    // MARK: - Labels

    public func fetchAllLabels() async throws -> [VikunjaLabel] {
        try await fetchAllPages(path: "/api/v1/labels")
    }

    public func createLabel(_ payload: LabelCreatePayload) async throws -> VikunjaLabel {
        try await sendDecoded(path: "/api/v1/labels", method: "PUT", body: payload)
    }

    public func attachLabel(taskId: Int, labelId: Int) async throws {
        try await sendNoContent(
            path: "/api/v1/tasks/\(taskId)/labels",
            method: "PUT",
            body: TaskLabelAttachPayload(labelId: labelId)
        )
    }

    public func detachLabel(taskId: Int, labelId: Int) async throws {
        try await sendNoContent(path: "/api/v1/tasks/\(taskId)/labels/\(labelId)", method: "DELETE")
    }

    // MARK: - Relations & Subtasks

    public func addRelation(taskId: Int, otherTaskId: Int, kind: RelationKind) async throws {
        try await sendNoContent(
            path: "/api/v1/tasks/\(taskId)/relations",
            method: "PUT",
            body: TaskRelationPayload(otherTaskId: otherTaskId, relationKind: kind.rawValue)
        )
    }

    public func deleteRelation(taskId: Int, otherTaskId: Int, kind: RelationKind) async throws {
        do {
            try await sendNoContent(
                path: "/api/v2/tasks/\(taskId)/relations/\(kind.rawValue)/\(otherTaskId)",
                method: "DELETE"
            )
        } catch VikunjaAPIError.notFound {
            try await sendNoContent(
                path: "/api/v1/tasks/\(taskId)/relations/\(kind.rawValue)/\(otherTaskId)",
                method: "DELETE",
                body: TaskRelationPayload(otherTaskId: otherTaskId, relationKind: kind.rawValue)
            )
        }
    }

    // MARK: - Saved Filters

    public func fetchSavedFilter(id: Int) async throws -> SavedFilter {
        try await sendDecoded(path: "/api/v1/filters/\(id)", method: "GET")
    }

    /// Evaluates a saved filter using its view task endpoint first, falling back to `/api/v1/tasks` query parameters.
    public func fetchTasks(forSavedFilter savedFilter: SavedFilter) async throws -> [VikunjaTask] {
        if let viewId = savedFilter.defaultViewId {
            return try await fetchAllPages(
                path: "/api/v1/projects/\(savedFilter.pseudoProjectId)/views/\(viewId)/tasks"
            )
        }

        if let pseudoProject = try? await fetchProject(id: savedFilter.pseudoProjectId),
           let viewId = pseudoProject.views.first(where: { $0.viewKind == "list" })?.id ?? pseudoProject.views.first?.id {
            return try await fetchAllPages(
                path: "/api/v1/projects/\(savedFilter.pseudoProjectId)/views/\(viewId)/tasks"
            )
        }

        var resolvedFilter = savedFilter
        if resolvedFilter.filters == nil, let detailed = try? await fetchSavedFilter(id: abs(savedFilter.id)) {
            resolvedFilter = detailed
        }

        if let query = resolvedFilter.filters {
            var items: [URLQueryItem] = []
            if let filterExpr = query.filter, !filterExpr.isEmpty {
                items.append(URLQueryItem(name: "filter", value: filterExpr))
            }
            if let includeNulls = query.filterIncludeNulls {
                items.append(URLQueryItem(name: "filter_include_nulls", value: includeNulls ? "true" : "false"))
            }
            if let sortBy = query.sortBy {
                for field in sortBy where !field.isEmpty {
                    items.append(URLQueryItem(name: "sort_by[]", value: field))
                }
            }
            if let orderBy = query.orderBy {
                for order in orderBy where !order.isEmpty {
                    items.append(URLQueryItem(name: "order_by[]", value: order))
                }
            }
            if let search = query.search, !search.isEmpty {
                items.append(URLQueryItem(name: "s", value: search))
            }
            return try await fetchAllPages(path: "/api/v1/tasks", queryItems: items)
        }

        return []
    }

    // MARK: - Private Helpers

    private func fetchCurrentUserSafe() async -> VikunjaUser? {
        try? await fetchCurrentUser()
    }

    private static func isValidationOrBadRequest(_ error: VikunjaAPIError) -> Bool {
        if case .httpError(let code, _) = error {
            return code == 400 || code == 422
        }
        return false
    }

    private func fetchAllPages<T: Decodable>(
        path: String,
        queryItems: [URLQueryItem] = [],
        perPage: Int = 50
    ) async throws -> [T] {
        var page = 1
        var collected: [T] = []

        while true {
            var pagedItems = queryItems
            pagedItems.append(URLQueryItem(name: "page", value: String(page)))
            pagedItems.append(URLQueryItem(name: "per_page", value: String(perPage)))

            let request = try buildRequest(path: path, method: "GET", queryItems: pagedItems, authenticated: true)
            let (data, response) = try await perform(request)

            let items = try decode([T].self, from: data)
            collected.append(contentsOf: items)

            let totalPagesHeader = response.value(forHTTPHeaderField: "x-pagination-total-pages")
                ?? response.value(forHTTPHeaderField: "X-Pagination-Total-Pages")
            guard let totalPagesStr = totalPagesHeader,
                  let totalPages = Int(totalPagesStr),
                  page < totalPages,
                  !items.isEmpty else {
                break
            }
            page += 1
        }

        return collected
    }

    private func sendDecoded<Response: Decodable>(
        path: String,
        method: String,
        queryItems: [URLQueryItem] = [],
        authenticated: Bool = true
    ) async throws -> Response {
        let request = try buildRequest(path: path, method: method, queryItems: queryItems, authenticated: authenticated)
        let (data, _) = try await perform(request)
        return try decode(Response.self, from: data)
    }

    private func sendDecoded<Body: Encodable, Response: Decodable>(
        path: String,
        method: String,
        body: Body
    ) async throws -> Response {
        let bodyData = try encoder.encode(body)
        return try await sendDecoded(
            path: path,
            method: method,
            bodyData: bodyData,
            contentType: "application/json"
        )
    }

    private func sendDecoded<Response: Decodable>(
        path: String,
        method: String,
        bodyData: Data,
        contentType: String
    ) async throws -> Response {
        var request = try buildRequest(path: path, method: method, queryItems: [], authenticated: true)
        request.httpBody = bodyData
        request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        let (data, _) = try await perform(request)
        return try decode(Response.self, from: data)
    }

    private func sendNoContent(path: String, method: String) async throws {
        let request = try buildRequest(path: path, method: method, queryItems: [], authenticated: true)
        _ = try await perform(request)
    }

    private func sendNoContent<Body: Encodable>(path: String, method: String, body: Body) async throws {
        var request = try buildRequest(path: path, method: method, queryItems: [], authenticated: true)
        request.httpBody = try encoder.encode(body)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        _ = try await perform(request)
    }

    private func buildRequest(
        path: String,
        method: String,
        queryItems: [URLQueryItem],
        authenticated: Bool
    ) throws -> URLRequest {
        guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            throw VikunjaAPIError.invalidURL
        }
        let normalizedPath = path.hasPrefix("/") ? path : "/\(path)"
        let basePath = components.path == "/" ? "" : components.path
        components.path = basePath + normalizedPath
        if !queryItems.isEmpty {
            components.queryItems = queryItems
        }
        guard let url = components.url else {
            throw VikunjaAPIError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if authenticated {
            guard !apiToken.isEmpty else {
                throw VikunjaAPIError.missingCredentials
            }
            request.setValue("Bearer \(apiToken)", forHTTPHeaderField: "Authorization")
        }
        return request
    }

    private func perform(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let data: Data
        let response: HTTPURLResponse
        do {
            (data, response) = try await transport.send(request)
        } catch let error as VikunjaAPIError {
            throw error
        } catch {
            throw VikunjaAPIError.networkError(error.localizedDescription)
        }

        switch response.statusCode {
        case 200..<300:
            return (data, response)
        case 304:
            throw VikunjaAPIError.notModified
        case 401:
            throw VikunjaAPIError.unauthorized
        case 403:
            throw VikunjaAPIError.forbidden(extractErrorMessage(from: data))
        case 404:
            throw VikunjaAPIError.notFound
        default:
            throw VikunjaAPIError.httpError(
                statusCode: response.statusCode,
                message: extractErrorMessage(from: data)
            )
        }
    }

    private func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do {
            return try decoder.decode(type, from: data)
        } catch {
            throw VikunjaAPIError.decodingFailed(error.localizedDescription)
        }
    }

    private func extractErrorMessage(from data: Data) -> String {
        if let parsed = try? decoder.decode(VikunjaServerErrorBody.self, from: data),
           let message = parsed.message, !message.isEmpty {
            return message
        }
        return String(data: data, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }
}
