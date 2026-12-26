import Foundation
import Testing
@testable import VikunjaCore

private actor MockTransport: APITransport {
    struct StubbedResponse: Sendable {
        let statusCode: Int
        let headers: [String: String]
        let body: Data
    }

    private(set) var requests: [URLRequest] = []
    private let handler: @Sendable (URLRequest) throws -> StubbedResponse

    init(handler: @escaping @Sendable (URLRequest) throws -> StubbedResponse) {
        self.handler = handler
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        requests.append(request)
        let stub = try handler(request)
        let response = HTTPURLResponse(
            url: request.url!,
            statusCode: stub.statusCode,
            httpVersion: "HTTP/1.1",
            headerFields: stub.headers
        )!
        return (stub.body, response)
    }

    func recordedRequests() -> [URLRequest] {
        requests
    }
}

@Suite("VikunjaAPIClient")
struct VikunjaAPIClientTests {
    @Test("Paginates /api/v1/tasks across pages and separates negative pseudo-project saved filters")
    func workspaceSyncPaginationAndPseudoProjects() async throws {
        let transport = MockTransport { request in
            let url = request.url!
            let path = url.path
            let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            let page = query.first(where: { $0.name == "page" })?.value ?? "1"

            if path == "/api/v1/user" {
                let body = #"{"id":1,"username":"demo","name":"Demo User","settings":{"default_project_id":2}}"#
                return .init(statusCode: 200, headers: [:], body: Data(body.utf8))
            }
            if path == "/api/v1/projects" {
                let body = """
                [
                  {"id": 2, "title": "Inbox", "parent_project_id": 0},
                  {"id": -7, "title": "Urgent", "is_favorite": true, "views": [{"id": 70, "title": "List", "view_kind": "list"}]}
                ]
                """
                return .init(statusCode: 200, headers: ["x-pagination-total-pages": "1"], body: Data(body.utf8))
            }
            if path == "/api/v1/tasks" {
                if page == "1" {
                    let body = #"[{"id":101,"title":"Page 1 Task","project_id":2}]"#
                    return .init(statusCode: 200, headers: ["x-pagination-total-pages": "2"], body: Data(body.utf8))
                } else {
                    let body = #"[{"id":102,"title":"Page 2 Task","project_id":2}]"#
                    return .init(statusCode: 200, headers: ["x-pagination-total-pages": "2"], body: Data(body.utf8))
                }
            }
            if path == "/api/v1/labels" {
                return .init(statusCode: 200, headers: [:], body: Data("[]".utf8))
            }
            return .init(statusCode: 404, headers: [:], body: Data())
        }

        let client = VikunjaAPIClient(
            baseURL: URL(string: "https://vikunja.example.com/")!,
            apiToken: "tk_secret_token",
            transport: transport
        )

        let result = try await client.syncWorkspace()
        #expect(result.user?.username == "demo")
        #expect(result.projects.map(\.id) == [2])
        #expect(result.tasks.map(\.id) == [101, 102])
        #expect(result.savedFilters.count == 1)
        #expect(result.savedFilters.first?.id == 7)
        #expect(result.savedFilters.first?.defaultViewId == 70)

        let recorded = await transport.recordedRequests()
        #expect(recorded.allSatisfy { $0.value(forHTTPHeaderField: "Authorization") == "Bearer tk_secret_token" })
    }

    @Test("Uses v1 create + v2 merge-patch update + zero-date fallback + v2 relation delete")
    func v1AndV2Endpoints() async throws {
        let transport = MockTransport { request in
            let path = request.url!.path
            if path == "/api/v1/projects/5/tasks" && request.httpMethod == "PUT" {
                return .init(statusCode: 201, headers: [:], body: Data(#"{"id":55,"title":"Created","project_id":5}"#.utf8))
            }
            if path == "/api/v2/tasks/55" && request.httpMethod == "PATCH" {
                #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/merge-patch+json")
                let bodyObj = try JSONSerialization.jsonObject(with: request.httpBody ?? Data()) as? [String: Any]
                if bodyObj?["due_date"] is NSNull {
                    return .init(statusCode: 400, headers: [:], body: Data(#"{"message":"invalid due_date"}"#.utf8))
                }
                return .init(statusCode: 200, headers: [:], body: Data(#"{"id":55,"title":"Created","done":true,"project_id":5}"#.utf8))
            }
            if path == "/api/v1/tasks/55/relations" && request.httpMethod == "PUT" {
                return .init(statusCode: 201, headers: [:], body: Data("{}".utf8))
            }
            if path == "/api/v2/tasks/55/relations/subtask/77" && request.httpMethod == "DELETE" {
                return .init(statusCode: 204, headers: [:], body: Data())
            }
            return .init(statusCode: 400, headers: [:], body: Data())
        }

        let client = VikunjaAPIClient(
            baseURL: URL(string: "https://vikunja.example.com")!,
            apiToken: "tk_123",
            transport: transport
        )

        let created = try await client.createTask(projectId: 5, payload: TaskCreatePayload(title: "Created"))
        #expect(created.id == 55)

        let updated = try await client.updateTask(
            id: 55,
            payload: TaskUpdatePayload(done: .value(true), dueDate: .clear)
        )
        #expect(updated.done == true)

        try await client.addRelation(taskId: 55, otherTaskId: 77, kind: .subtask)
        try await client.deleteRelation(taskId: 55, otherTaskId: 77, kind: .subtask)
    }

    @Test("Treats HTTP 304 Not Modified on PATCH as non-error and returns current task")
    func handlesNotModifiedOnPatch() async throws {
        let transport = MockTransport { request in
            let path = request.url!.path
            if path == "/api/v2/tasks/55" && request.httpMethod == "PATCH" {
                return .init(statusCode: 304, headers: [:], body: Data())
            }
            if path == "/api/v1/tasks/55" && request.httpMethod == "GET" {
                return .init(statusCode: 200, headers: [:], body: Data(#"{"id":55,"title":"IMX Stake","project_id":3}"#.utf8))
            }
            return .init(statusCode: 404, headers: [:], body: Data())
        }

        let client = VikunjaAPIClient(
            baseURL: URL(string: "https://vikunja.example.com/")!,
            apiToken: "tk_123",
            transport: transport
        )

        let task = try await client.updateTask(
            id: 55,
            payload: TaskUpdatePayload(dueDate: .value(Date(timeIntervalSince1970: 1_796_300_000)))
        )
        #expect(task.id == 55)
        #expect(task.title == "IMX Stake")
    }

    @Test("Encodes only title when renaming a task via v2 merge-patch")
    func renameTaskSendsTitleOnlyPatch() async throws {
        let transport = MockTransport { request in
            let path = request.url!.path
            if path == "/api/v2/tasks/55" && request.httpMethod == "PATCH" {
                #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/merge-patch+json")
                let bodyObj = try JSONSerialization.jsonObject(with: request.httpBody ?? Data()) as? [String: Any]
                #expect(bodyObj?.count == 1)
                #expect(bodyObj?["title"] as? String == "Renamed Task")
                return .init(statusCode: 200, headers: [:], body: Data(#"{"id":55,"title":"Renamed Task","project_id":3}"#.utf8))
            }
            return .init(statusCode: 404, headers: [:], body: Data())
        }

        let client = VikunjaAPIClient(
            baseURL: URL(string: "https://vikunja.example.com/")!,
            apiToken: "tk_123",
            transport: transport
        )

        let renamed = try await client.updateTask(
            id: 55,
            payload: TaskUpdatePayload(title: .value("Renamed Task"))
        )
        #expect(renamed.title == "Renamed Task")
    }

    @Test("Evaluates saved filter via pseudo-project view tasks and maps HTTP 401 errors")
    func savedFilterAndErrorMapping() async throws {
        let singleSortJson = #"{"id":9,"title":"Legacy Filter","filters":{"filter":"done = false","sort_by":"due_date","order_by":"asc"}}"#
        let decodedFilter = try JSONDecoder().decode(SavedFilter.self, from: Data(singleSortJson.utf8))
        #expect(decodedFilter.filters?.sortBy == ["due_date"])
        #expect(decodedFilter.filters?.orderBy == ["asc"])
        #expect(decodedFilter.pseudoProjectId == -9)

        let viewFilter = SavedFilter(id: 7, title: "Urgent", defaultViewId: 70)

        let transport = MockTransport { request in
            let path = request.url!.path
            if path == "/api/v1/projects/-7/views/70/tasks" {
                return .init(statusCode: 200, headers: [:], body: Data(#"[{"id":77,"title":"View Filtered","project_id":1}]"#.utf8))
            }
            if path == "/api/v1/tasks" {
                let query = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
                if query.contains(where: { $0.name == "filter" && $0.value == "done = false" }) {
                    return .init(statusCode: 200, headers: [:], body: Data(#"[{"id":88,"title":"Filtered","project_id":1}]"#.utf8))
                }
            }
            if path == "/api/v1/user" {
                return .init(statusCode: 401, headers: [:], body: Data(#"{"message":"invalid token"}"#.utf8))
            }
            return .init(statusCode: 404, headers: [:], body: Data())
        }

        let client = VikunjaAPIClient(
            baseURL: URL(string: "https://vikunja.example.com/")!,
            apiToken: "tk_bad",
            transport: transport
        )

        let viewMatched = try await client.fetchTasks(forSavedFilter: viewFilter)
        #expect(viewMatched.map(\.id) == [77])

        let queryMatched = try await client.fetchTasks(forSavedFilter: decodedFilter)
        #expect(queryMatched.map(\.id) == [88])

        do {
            _ = try await client.fetchCurrentUser()
            Issue.record("Expected unauthorized error")
        } catch let error as VikunjaAPIError {
            #expect(error == .unauthorized)
        }
    }
}
