import Foundation
import Testing
@testable import VikunjaCore

@Suite("LocalCacheStore")
struct LocalCacheStoreTests {
    @Test("Roundtrips cache snapshot atomically and clears cleanly")
    func cacheRoundtrip() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("VikunjaCoreTests-\(UUID().uuidString)", isDirectory: true)
        let cacheURL = tempDir.appendingPathComponent("cache.json")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = LocalCacheStore(fileURL: cacheURL)
        #expect(await store.load() == nil)

        let snapshot = CacheSnapshot(
            serverURL: "https://vikunja.example.com/",
            user: VikunjaUser(id: 1, username: "demo"),
            projects: [VikunjaProject(id: 1, title: "Inbox")],
            tasks: [VikunjaTask(id: 10, title: "Cached task", projectId: 1)],
            labels: [VikunjaLabel(id: 3, title: "Home", hexColor: "2563EB")],
            savedFilters: [SavedFilter(id: 5, title: "Priority")],
            savedFilterTaskIDs: [5: [10]],
            lastSyncedAt: Date(timeIntervalSince1970: 1_796_300_000)
        )

        try await store.save(snapshot)
        let loaded = await store.load()
        #expect(loaded?.serverURL == "https://vikunja.example.com/")
        #expect(loaded?.projects.first?.title == "Inbox")
        #expect(loaded?.tasks.first?.title == "Cached task")
        #expect(loaded?.savedFilterTaskIDs[5] == [10])

        try await store.clear()
        #expect(await store.load() == nil)
    }
}
