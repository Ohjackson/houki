import Foundation

public enum ActionResult: String, Codable, Sendable {
    case ok
    case failed
    case skipped
}

/// One line of `history.jsonl`.
public struct HistoryEntry: Codable, Sendable, Equatable, Identifiable {
    public var time: Date
    public var module: String
    public var item: String
    public var action: String
    public var bytes: Int64
    public var result: ActionResult
    public var message: String?

    public var id: String { "\(time.timeIntervalSince1970)-\(module)-\(item)-\(action)" }

    public init(time: Date, module: String, item: String, action: String, bytes: Int64, result: ActionResult, message: String? = nil) {
        self.time = time
        self.module = module
        self.item = item
        self.action = action
        self.bytes = bytes
        self.result = result
        self.message = message
    }
}

/// Append-only JSON Lines log of everything Houki did.
public struct HistoryStore: Sendable {
    public let url: URL

    public init(url: URL) {
        self.url = url
    }

    public func append(_ entries: [HistoryEntry]) throws {
        guard !entries.isEmpty else { return }
        let encoder = JSON.encoder()
        var data = Data()
        for entry in entries {
            data.append(try encoder.encode(entry))
            data.append(0x0A)
        }
        try JSONLines.append(data, to: url)
    }

    /// Newest first.
    public func read(limit: Int? = nil) -> [HistoryEntry] {
        let entries: [HistoryEntry] = JSONLines.read(url)
        let newestFirst = entries.reversed()
        if let limit { return Array(newestFirst.prefix(limit)) }
        return Array(newestFirst)
    }
}

enum JSONLines {
    static func append(_ data: Data, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if !FileManager.default.fileExists(atPath: url.path) {
            FileManager.default.createFile(atPath: url.path, contents: nil)
        }
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: data)
    }

    /// Reads every decodable line, skipping lines that fail to decode.
    static func read<T: Decodable>(_ url: URL) -> [T] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        let decoder = JSON.decoder()
        return data.split(separator: 0x0A).compactMap { try? decoder.decode(T.self, from: Data($0)) }
    }
}
