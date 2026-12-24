import Foundation

/// Serializable local cache snapshot for instant startup before the network sync finishes.
public struct CacheSnapshot: Codable, Sendable {
    public var serverURL: String
    public var user: VikunjaUser?
    public var projects: [VikunjaProject]
    public var tasks: [VikunjaTask]
    public var labels: [VikunjaLabel]
    public var savedFilters: [SavedFilter]
    public var savedFilterTaskIDs: [Int: [Int]]
    public var lastSyncedAt: Date?

    public init(
        serverURL: String,
        user: VikunjaUser? = nil,
        projects: [VikunjaProject] = [],
        tasks: [VikunjaTask] = [],
        labels: [VikunjaLabel] = [],
        savedFilters: [SavedFilter] = [],
        savedFilterTaskIDs: [Int: [Int]] = [:],
        lastSyncedAt: Date? = nil
    ) {
        self.serverURL = serverURL
        self.user = user
        self.projects = projects
        self.tasks = tasks
        self.labels = labels
        self.savedFilters = savedFilters
        self.savedFilterTaskIDs = savedFilterTaskIDs
        self.lastSyncedAt = lastSyncedAt
    }
}

/// Atomic JSON cache persisted under Application Support.
public actor LocalCacheStore {
    private let fileURL: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    public init(fileURL: URL? = nil) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            self.fileURL = appSupport
                .appendingPathComponent("VikuTask", isDirectory: true)
                .appendingPathComponent("cache.json", isDirectory: false)
        }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        self.encoder = encoder

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        self.decoder = decoder
    }

    public func load() -> CacheSnapshot? {
        guard FileManager.default.fileExists(atPath: fileURL.path),
              let data = try? Data(contentsOf: fileURL) else {
            return nil
        }
        return try? decoder.decode(CacheSnapshot.self, from: data)
    }

    public func save(_ snapshot: CacheSnapshot) throws {
        let dir = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let data = try encoder.encode(snapshot)
        try data.write(to: fileURL, options: [.atomic])
    }

    public func clear() throws {
        if FileManager.default.fileExists(atPath: fileURL.path) {
            try FileManager.default.removeItem(at: fileURL)
        }
    }
}
