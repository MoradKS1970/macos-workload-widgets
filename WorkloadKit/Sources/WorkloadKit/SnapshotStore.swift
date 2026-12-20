import Foundation

/// Reads and writes `WidgetSnapshot` as JSON in the App Group container.
public struct SnapshotStore: Sendable {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    /// The store in the shared App Group container, or nil when the container is not available
    /// (usually a signing problem: see docs/building.md).
    public static func appGroup(_ identifier: String = WorkloadConstants.appGroupIdentifier) -> SnapshotStore? {
        #if os(macOS)
        guard let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: identifier) else {
            return nil
        }
        return SnapshotStore(fileURL: dir.appendingPathComponent(WorkloadConstants.snapshotFileName))
        #else
        return nil
        #endif
    }

    public static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .secondsSince1970
        return e
    }()

    public static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .secondsSince1970
        return d
    }()

    public func write(_ snapshot: WidgetSnapshot) throws {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        let data = try Self.encoder.encode(snapshot)
        try data.write(to: fileURL, options: .atomic)
    }

    public func read() -> WidgetSnapshot? {
        guard let data = try? Data(contentsOf: fileURL),
              let snapshot = try? Self.decoder.decode(WidgetSnapshot.self, from: data),
              snapshot.schemaVersion == WidgetSnapshot.currentSchemaVersion else { return nil }
        return snapshot
    }

    /// True when a snapshot file exists but this build can't read it: the app and the widget
    /// extension come from different versions (an old copy of the extension is still registered).
    public var hasUnreadableFile: Bool {
        FileManager.default.fileExists(atPath: fileURL.path) && read() == nil
    }
}
