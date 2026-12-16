import Foundation

public struct ClipboardEntry: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let items: [[String: Data]]

    public init(id: UUID = UUID(), items: [[String: Data]]) {
        self.id = id
        self.items = items
    }

    public var text: String? {
        items.compactMap { item in
            item["public.utf8-plain-text"].flatMap { String(data: $0, encoding: .utf8) }
        }.joined(separator: "\n").nonEmpty
    }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}

public struct ClipboardHistory: Codable {
    public static let limit = 1000
    public private(set) var entries: [ClipboardEntry]

    public init(entries: [ClipboardEntry] = []) {
        self.entries = Array(entries.prefix(Self.limit))
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        self.init(entries: try container.decode([ClipboardEntry].self))
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(entries)
    }

    public mutating func add(items: [[String: Data]]) {
        let items = items.filter { !$0.isEmpty }
        guard !items.isEmpty else { return }
        let entry = entries.first { $0.items == items } ?? ClipboardEntry(items: items)
        entries.removeAll { $0.items == items }
        entries.insert(entry, at: 0)
        if entries.count > Self.limit {
            entries.removeLast(entries.count - Self.limit)
        }
    }

    public func matching(_ query: String) -> [ClipboardEntry] {
        guard !query.isEmpty else { return entries }
        return entries.filter { ($0.text ?? "").localizedCaseInsensitiveContains(query) }
    }
}
