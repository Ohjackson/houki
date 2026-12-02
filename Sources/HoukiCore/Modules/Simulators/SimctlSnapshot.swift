import Foundation

/// A simulator runtime from `simctl list runtimes -j`.
public struct SimRuntime: Codable, Sendable, Hashable {
    public var identifier: String
    public var version: String
    public var name: String
    public var platform: String?
    public var isAvailable: Bool
    public var supportedDeviceTypes: [SupportedDeviceType]?

    public struct SupportedDeviceType: Codable, Sendable, Hashable {
        public var identifier: String
        public var name: String
        public var productFamily: String?
    }

    /// "iOS", "watchOS", ... Falls back to parsing the identifier on older Xcode versions.
    public var platformName: String {
        if let platform, !platform.isEmpty { return platform }
        // com.apple.CoreSimulator.SimRuntime.iOS-27-2 → iOS
        let last = identifier.split(separator: ".").last.map(String.init) ?? identifier
        return last.split(separator: "-").first.map(String.init) ?? last
    }

    public var displayName: String { "\(platformName) \(version)" }
    public var versionNumber: SimVersion { SimVersion(version) }
}

/// A device type from `simctl list devicetypes -j`.
public struct SimDeviceType: Codable, Sendable, Hashable {
    public var identifier: String
    public var name: String
    public var productFamily: String?
    public var minRuntimeVersion: UInt64?
}

/// A simulator from `simctl list devices -j`.
public struct SimDevice: Codable, Sendable, Hashable {
    public var udid: String
    public var name: String
    public var state: String
    public var isAvailable: Bool
    public var deviceTypeIdentifier: String?
    public var dataPath: String?
    public var dataPathSize: Int64?
    public var lastUsedAt: String?
    /// Filled in from the dictionary key of `simctl list devices -j`.
    public var runtimeIdentifier: String = ""

    enum CodingKeys: String, CodingKey {
        case udid, name, state, isAvailable, deviceTypeIdentifier, dataPath, dataPathSize, lastUsedAt
    }

    public var isBooted: Bool { state != "Shutdown" }

    /// `~/Library/Developer/CoreSimulator/Devices/<UDID>`
    public var deviceDirectory: String? {
        dataPath.map { PathUtil.parent($0) }
    }
}

/// A downloadable runtime image from `simctl runtime list -j`.
public struct SimRuntimeImage: Codable, Sendable, Hashable {
    public var identifier: String
    public var runtimeIdentifier: String?
    public var version: String?
    public var sizeBytes: Int64?
    public var deletable: Bool?
    public var state: String?
}

/// A watch–phone pair from `simctl list pairs -j`.
public struct SimPair: Sendable, Hashable {
    public var id: String
    public var watchUDID: String
    public var phoneUDID: String
}

/// Numeric version for comparisons ("27.2" < "27.10").
public struct SimVersion: Comparable, Sendable, Hashable, CustomStringConvertible {
    public var parts: [Int]

    public init(_ string: String) {
        parts = string.split(separator: ".").map { Int($0) ?? 0 }
    }

    public static func < (lhs: SimVersion, rhs: SimVersion) -> Bool {
        let count = max(lhs.parts.count, rhs.parts.count)
        for i in 0..<count {
            let l = i < lhs.parts.count ? lhs.parts[i] : 0
            let r = i < rhs.parts.count ? rhs.parts[i] : 0
            if l != r { return l < r }
        }
        return false
    }

    public static func == (lhs: SimVersion, rhs: SimVersion) -> Bool {
        !(lhs < rhs) && !(rhs < lhs)
    }

    public func hash(into hasher: inout Hasher) {
        var trimmed = parts
        while trimmed.last == 0 { trimmed.removeLast() }
        hasher.combine(trimmed)
    }

    public var description: String { parts.map(String.init).joined(separator: ".") }
}

/// Everything `simctl` reports, read once per run.
public struct SimctlSnapshot: Sendable {
    public var runtimes: [SimRuntime]
    public var deviceTypes: [SimDeviceType]
    public var devices: [SimDevice]
    public var images: [SimRuntimeImage]
    public var pairs: [SimPair]

    public init(runtimes: [SimRuntime], deviceTypes: [SimDeviceType], devices: [SimDevice], images: [SimRuntimeImage], pairs: [SimPair]) {
        self.runtimes = runtimes
        self.deviceTypes = deviceTypes
        self.devices = devices
        self.images = images
        self.pairs = pairs
    }

    public static func load(runner: CommandRunner) throws -> SimctlSnapshot {
        let runtimes = try runner.output(["xcrun", "simctl", "list", "runtimes", "-j"])
        let types = try runner.output(["xcrun", "simctl", "list", "devicetypes", "-j"])
        let devices = try runner.output(["xcrun", "simctl", "list", "devices", "-j"])
        // Older Xcode versions have no `simctl runtime`; treat it as "no deletable images".
        let images = (try? runner.output(["xcrun", "simctl", "runtime", "list", "-j"])) ?? "{}"
        let pairs = (try? runner.output(["xcrun", "simctl", "list", "pairs", "-j"])) ?? "{}"
        return try parse(runtimes: runtimes, deviceTypes: types, devices: devices, images: images, pairs: pairs)
    }

    public static func parse(runtimes: String, deviceTypes: String, devices: String, images: String, pairs: String) throws -> SimctlSnapshot {
        let decoder = JSONDecoder()
        struct RuntimeList: Decodable { var runtimes: [SimRuntime] }
        struct TypeList: Decodable { var devicetypes: [SimDeviceType] }
        struct DeviceList: Decodable { var devices: [String: [SimDevice]] }
        struct PairList: Decodable {
            struct Pair: Decodable {
                struct Member: Decodable { var udid: String }
                var watch: Member
                var phone: Member
            }
            var pairs: [String: Pair]?
        }

        do {
            let runtimeList = try decoder.decode(RuntimeList.self, from: Data(runtimes.utf8))
            let typeList = try decoder.decode(TypeList.self, from: Data(deviceTypes.utf8))
            let deviceList = try decoder.decode(DeviceList.self, from: Data(devices.utf8))
            let imageMap = (try? decoder.decode([String: SimRuntimeImage].self, from: Data(images.utf8))) ?? [:]
            let pairList = try? decoder.decode(PairList.self, from: Data(pairs.utf8))

            var allDevices: [SimDevice] = []
            for (runtime, list) in deviceList.devices.sorted(by: { $0.key < $1.key }) {
                for var device in list {
                    device.runtimeIdentifier = runtime
                    allDevices.append(device)
                }
            }
            let pairsOut = (pairList?.pairs ?? [:]).map { SimPair(id: $0.key, watchUDID: $0.value.watch.udid, phoneUDID: $0.value.phone.udid) }
            return SimctlSnapshot(
                runtimes: runtimeList.runtimes,
                deviceTypes: typeList.devicetypes,
                devices: allDevices,
                images: imageMap.values.sorted { $0.identifier < $1.identifier },
                pairs: pairsOut.sorted { $0.id < $1.id }
            )
        } catch {
            throw HoukiError.invalidOutput("simctl JSON: \(error)")
        }
    }

    public func runtime(_ identifier: String) -> SimRuntime? {
        runtimes.first { $0.identifier == identifier }
    }

    public func deviceType(_ identifier: String?) -> SimDeviceType? {
        guard let identifier else { return nil }
        return deviceTypes.first { $0.identifier == identifier }
    }

    public func family(of device: SimDevice) -> String? {
        deviceType(device.deviceTypeIdentifier)?.productFamily
    }

    /// The newest available runtime of each platform.
    public var latestRuntimes: [String: SimRuntime] {
        var latest: [String: SimRuntime] = [:]
        for runtime in runtimes where runtime.isAvailable {
            if let current = latest[runtime.platformName], current.versionNumber >= runtime.versionNumber { continue }
            latest[runtime.platformName] = runtime
        }
        return latest
    }
}
