import Foundation

// Load before handing this instance off to a serial writer.
package final class ClipboardHistoryPersistence {
    private let directory: URL
    private let payloadDirectory: URL
    private let index: URL
    private let legacy: URL
    private var savedOrder: [UUID]?
    private var needsCleanup = true

    package init(directory: URL) {
        self.directory = directory
        payloadDirectory = directory.appendingPathComponent("entries", isDirectory: true)
        index = directory.appendingPathComponent("order.json")
        legacy = directory.appendingPathComponent("history.json")
    }

    package func load() throws -> ClipboardHistory {
        let decoder = JSONDecoder()
        if let data = try readIfPresent(index) {
            let order = try decoder.decode([UUID].self, from: data)
            guard order.count <= ClipboardHistory.limit, Set(order).count == order.count else {
                throw CocoaError(.fileReadCorruptFile, userInfo: [NSURLErrorKey: index])
            }
            let entries = try order.map { id in
                let data = try Data(contentsOf: payloadURL(id))
                let items = try decoder.decode([[String: Data]].self, from: data)
                return ClipboardEntry(id: id, items: items)
            }
            savedOrder = order
            return ClipboardHistory(entries: entries)
        }
        if let data = try readIfPresent(legacy) {
            let history = try decoder.decode(ClipboardHistory.self, from: data)
            guard Set(history.entries.map(\.id)).count == history.entries.count else {
                throw CocoaError(.fileReadCorruptFile, userInfo: [NSURLErrorKey: legacy])
            }
            return history
        }
        return ClipboardHistory()
    }

    package func save(_ history: ClipboardHistory) throws {
        let order = history.entries.map(\.id)
        let retained = Set(order)
        if order != savedOrder {
            let previous = Set(savedOrder ?? [])
            let cleanupAfterCommit = needsCleanup || !previous.isSubset(of: retained)
            if savedOrder == nil {
                let permissions: [FileAttributeKey: Any] = [.posixPermissions: 0o700]
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: permissions)
                try FileManager.default.createDirectory(
                    at: payloadDirectory, withIntermediateDirectories: true, attributes: permissions
                )
            }
            let encoder = JSONEncoder()
            for entry in history.entries where !previous.contains(entry.id) {
                needsCleanup = true
                try encoder.encode(entry.items).write(to: payloadURL(entry.id), options: .atomic)
            }
            try encoder.encode(order).write(to: index, options: .atomic)
            savedOrder = order
            needsCleanup = cleanupAfterCommit
        }
        guard needsCleanup else { return }
        // The old JSON and any unreferenced payloads are safe to remove only after the index commits.
        try removeIfPresent(legacy)
        for file in try FileManager.default.contentsOfDirectory(at: payloadDirectory, includingPropertiesForKeys: nil) {
            guard let id = UUID(uuidString: file.deletingPathExtension().lastPathComponent),
                  file.lastPathComponent == payloadURL(id).lastPathComponent, !retained.contains(id) else { continue }
            try removeIfPresent(file)
        }
        needsCleanup = false
    }

    private func payloadURL(_ id: UUID) -> URL {
        payloadDirectory.appendingPathComponent("\(id.uuidString).json")
    }

    private func readIfPresent(_ url: URL) throws -> Data? {
        do {
            return try Data(contentsOf: url)
        } catch CocoaError.fileReadNoSuchFile {
            return nil
        }
    }

    private func removeIfPresent(_ url: URL) throws {
        do {
            try FileManager.default.removeItem(at: url)
        } catch CocoaError.fileNoSuchFile {
            return
        }
    }
}
