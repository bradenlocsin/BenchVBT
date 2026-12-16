import Foundation
import VBTCore

/// A user-kept diagnostic file. Never included in an ordinary history sync or share card.
enum TraceStore {
    static let limit = 5
    private static var root: URL {
        #if DEBUG
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            return URL.temporaryDirectory.appending(path: "RepvelTestTraces", directoryHint: .isDirectory)
        }
        #endif
        return URL.applicationSupportDirectory.appending(path: "RepvelTraces", directoryHint: .isDirectory)
    }

    static func url(_ id: UUID) -> URL {
        root.appending(path: "Repvel-\(id.uuidString).json")
    }

    static func remove(_ id: UUID) { try? FileManager.default.removeItem(at: url(id)) }

    static func load(_ id: UUID, now: Date = .now) -> MotionTrace? {
        guard let data = try? Data(contentsOf: url(id)),
              let trace = SyncProtocol.decode(MotionTrace.self, from: data), trace.id == id else { return nil }
        guard trace.expiresAt > now else { remove(id); return nil }
        return trace
    }

    /// Pruning checks filenames and creation dates first so opening Settings never
    /// decodes all five motion files. Files are excluded from iCloud backup.
    @discardableResult
    static func prune(now: Date = .now) -> [UUID] {
        let fm = FileManager.default
        let items = (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.creationDateKey])) ?? []
        let pairs: [(UUID, Date)] = items.compactMap { file in
            guard file.lastPathComponent.hasPrefix("Repvel-"),
                  let id = UUID(uuidString: String(file.deletingPathExtension().lastPathComponent.dropFirst(7))),
                  let date = try? file.resourceValues(forKeys: [.creationDateKey]).creationDate else { return nil }
            return (id, date)
        }.sorted { $0.1 > $1.1 }
        var ids: [UUID] = []
        for (id, date) in pairs {
            if now.timeIntervalSince(date) >= MotionTrace.lifetime || ids.count >= limit { remove(id) }
            else { ids.append(id) }
        }
        return ids
    }

    enum StoreError: LocalizedError {
        case invalid
        var errorDescription: String? { "This trace has expired or is incomplete." }
    }

    static func save(_ trace: MotionTrace, now: Date = .now) throws {
        guard trace.expiresAt > now, trace.keptAt <= now.addingTimeInterval(300), !trace.segments.isEmpty,
              let data = SyncProtocol.encode(trace) else { throw StoreError.invalid }
        var folder = root
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var resource = URLResourceValues()
        resource.isExcludedFromBackup = true
        try folder.setResourceValues(resource)
        let file = url(trace.id)
        try data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        try FileManager.default.setAttributes([.creationDate: trace.keptAt], ofItemAtPath: file.path)
        prune(now: now)
    }
}
