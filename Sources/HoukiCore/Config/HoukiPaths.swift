import Foundation

/// Where Houki keeps its files. The CLI and the app share the same folder.
public struct HoukiPaths: Sendable, Equatable {
    public var directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    /// `~/Library/Application Support/Houki`, or `$HOUKI_HOME` when set.
    public static func standard() -> HoukiPaths {
        if let custom = ProcessInfo.processInfo.environment["HOUKI_HOME"], !custom.isEmpty {
            return HoukiPaths(directory: URL(fileURLWithPath: (custom as NSString).expandingTildeInPath, isDirectory: true))
        }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return HoukiPaths(directory: base.appendingPathComponent("Houki", isDirectory: true))
    }

    public var config: URL { directory.appendingPathComponent("config.json") }
    public var history: URL { directory.appendingPathComponent("history.jsonl") }
    public var sizes: URL { directory.appendingPathComponent("sizes.jsonl") }

    func ensureDirectory() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }
}

public struct ConfigStore: Sendable {
    public let paths: HoukiPaths

    public init(paths: HoukiPaths) {
        self.paths = paths
    }

    /// Loads the config, writing the defaults on first use.
    public func load() throws -> HoukiConfig {
        let url = paths.config
        guard FileManager.default.fileExists(atPath: url.path) else {
            let config = HoukiConfig()
            try save(config)
            return config
        }
        let data = try Data(contentsOf: url)
        do {
            return try JSON.decoder().decode(HoukiConfig.self, from: data)
        } catch {
            throw HoukiError.invalidConfig("\(url.path): \(error)")
        }
    }

    public func save(_ config: HoukiConfig) throws {
        try paths.ensureDirectory()
        let data = try JSON.encoder(pretty: true).encode(config)
        try data.write(to: paths.config, options: .atomic)
    }

    public func update(_ change: (inout HoukiConfig) throws -> Void) throws -> HoukiConfig {
        var config = try load()
        try change(&config)
        try save(config)
        return config
    }
}
