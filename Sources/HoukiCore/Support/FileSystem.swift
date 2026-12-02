import Foundation

/// Free and total space of a volume, in bytes.
public struct VolumeCapacity: Sendable, Codable, Equatable {
    public var available: Int64
    public var total: Int64

    public init(available: Int64, total: Int64) {
        self.available = available
        self.total = total
    }
}

/// The small set of file-system queries Houki needs. Tests use an in-memory fake.
public protocol FileSystem: Sendable {
    var homeDirectory: String { get }
    func fileExists(_ path: String) -> Bool
    func isDirectory(_ path: String) -> Bool
    func modificationDate(_ path: String) -> Date?
    func contentsOfDirectory(_ path: String) -> [String]
    func readString(_ path: String) -> String?
    func volumeCapacity(at path: String) -> VolumeCapacity?
}

public struct LocalFileSystem: FileSystem {
    public init() {}

    public var homeDirectory: String { NSHomeDirectory() }

    public func fileExists(_ path: String) -> Bool {
        FileManager.default.fileExists(atPath: path)
    }

    public func isDirectory(_ path: String) -> Bool {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDir) && isDir.boolValue
    }

    public func modificationDate(_ path: String) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date
    }

    public func contentsOfDirectory(_ path: String) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: path)) ?? []).sorted()
    }

    public func readString(_ path: String) -> String? {
        try? String(contentsOfFile: path, encoding: .utf8)
    }

    public func volumeCapacity(at path: String) -> VolumeCapacity? {
        let url = URL(fileURLWithPath: path)
        let keys: Set<URLResourceKey> = [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]
        guard let values = try? url.resourceValues(forKeys: keys),
              let available = values.volumeAvailableCapacityForImportantUsage,
              let total = values.volumeTotalCapacity
        else { return nil }
        return VolumeCapacity(available: available, total: Int64(total))
    }
}

extension FileSystem {
    /// Expands a leading `~` to the home directory and removes a trailing slash.
    public func expand(_ path: String) -> String {
        var result = path
        if result == "~" {
            result = homeDirectory
        } else if result.hasPrefix("~/") {
            result = homeDirectory + String(result.dropFirst(1))
        }
        return PathUtil.standardize(result)
    }

    /// Replaces the home directory prefix with `~` for display.
    public func abbreviate(_ path: String) -> String {
        let home = PathUtil.standardize(homeDirectory)
        if path == home { return "~" }
        if path.hasPrefix(home + "/") { return "~" + path.dropFirst(home.count) }
        return path
    }
}

public enum PathUtil {
    public static func standardize(_ path: String) -> String {
        var p = path
        while p.count > 1 && p.hasSuffix("/") { p.removeLast() }
        return p
    }

    /// True when `path` is `root` itself or somewhere inside it.
    public static func isInside(_ path: String, root: String) -> Bool {
        let p = standardize(path)
        let r = standardize(root)
        return p == r || p.hasPrefix(r == "/" ? "/" : r + "/")
    }

    public static func join(_ base: String, _ component: String) -> String {
        base.hasSuffix("/") ? base + component : base + "/" + component
    }

    public static func lastComponent(_ path: String) -> String {
        standardize(path).split(separator: "/").last.map(String.init) ?? path
    }

    public static func parent(_ path: String) -> String {
        let p = standardize(path)
        guard let idx = p.lastIndex(of: "/") else { return p }
        return idx == p.startIndex ? "/" : String(p[..<idx])
    }
}
