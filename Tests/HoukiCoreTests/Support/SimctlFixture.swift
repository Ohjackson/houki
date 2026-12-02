import Foundation
@testable import HoukiCore

/// Builds fake `simctl … -j` output with invented devices.
struct SimctlFixture {
    struct Runtime {
        var platform: String
        var version: String
        var available = true
        var deletableImage = true
        var imageSize: Int64 = 8_000_000_000
        var identifier: String { "com.apple.CoreSimulator.SimRuntime.\(platform)-\(version.replacingOccurrences(of: ".", with: "-"))" }
    }

    struct Device {
        var name: String
        var udid: String
        var type: String
        var runtime: Runtime
        var state = "Shutdown"
        var available = true
        var size: Int64 = 2_000_000_000
        var lastUsed: Date? = nil
    }

    static let deviceTypes: [(name: String, family: String, min: UInt64)] = [
        ("iPhone 18 Pro", "iPhone", 27 << 16),
        ("iPhone 18 Pro Max", "iPhone", 27 << 16),
        ("iPhone 17 Pro", "iPhone", 26 << 16),
        ("iPhone 17", "iPhone", 26 << 16),
        ("iPad mini (A20 Pro)", "iPad", (27 << 16) | (2 << 8)),
        ("iPad Pro 13-inch (M5) (16GB)", "iPad", 26 << 16),
        ("iPad Pro 13-inch (M5)", "iPad", 26 << 16),
        ("iPad Pro 13-inch (M4)", "iPad", (17 << 16) | (4 << 8)),
        ("Apple Watch Ultra 4 (49mm)", "Apple Watch", 26 << 16),
        ("Apple Watch Series 12 (46mm)", "Apple Watch", 27 << 16),
        ("Apple Watch Ultra 3 (49mm)", "Apple Watch", 25 << 16),
    ]

    static func typeID(_ name: String) -> String {
        "com.apple.CoreSimulator.SimDeviceType." + name
            .replacingOccurrences(of: " ", with: "-")
            .replacingOccurrences(of: "(", with: "")
            .replacingOccurrences(of: ")", with: "")
    }

    var runtimes: [Runtime]
    var devices: [Device]
    var pairs: [(watch: String, phone: String)] = []

    func register(in runner: FakeRunner) {
        let supported: (String) -> [[String: Any]] = { platform in
            let families = platform == "watchOS" ? ["Apple Watch"] : ["iPhone", "iPad"]
            return Self.deviceTypes.filter { families.contains($0.family) }.map {
                ["identifier": Self.typeID($0.name), "name": $0.name, "productFamily": $0.family]
            }
        }
        runner.on("xcrun simctl list runtimes -j", stdout: json(["runtimes": runtimes.map { r -> [String: Any] in
            ["identifier": r.identifier, "version": r.version, "name": "\(r.platform) \(r.version)", "platform": r.platform,
             "isAvailable": r.available, "supportedDeviceTypes": supported(r.platform)]
        }]))
        runner.on("xcrun simctl list devicetypes -j", stdout: json(["devicetypes": Self.deviceTypes.map {
            ["identifier": Self.typeID($0.name), "name": $0.name, "productFamily": $0.family, "minRuntimeVersion": $0.min]
        }]))
        runner.on("xcrun simctl list devices -j", stdout: devicesJSON())
        var images: [String: Any] = [:]
        for (index, runtime) in runtimes.enumerated() {
            let id = "IMAGE-\(index)"
            images[id] = ["identifier": id, "runtimeIdentifier": runtime.identifier, "version": runtime.version,
                          "sizeBytes": runtime.imageSize, "deletable": runtime.deletableImage, "state": "Ready"]
        }
        runner.on("xcrun simctl runtime list -j", stdout: json(images))
        var pairMap: [String: Any] = [:]
        for (index, pair) in pairs.enumerated() {
            pairMap["PAIR-\(index)"] = ["watch": ["udid": pair.watch, "name": "w", "state": "Shutdown"],
                                        "phone": ["udid": pair.phone, "name": "p", "state": "Shutdown"],
                                        "state": "(active, disconnected)"]
        }
        runner.on("xcrun simctl list pairs -j", stdout: json(["pairs": pairMap]))
    }

    func devicesJSON() -> String {
        var map: [String: [[String: Any]]] = [:]
        for runtime in runtimes { map[runtime.identifier] = [] }
        let iso = ISO8601DateFormatter()
        for device in devices {
            var entry: [String: Any] = [
                "udid": device.udid, "name": device.name, "state": device.state, "isAvailable": device.available,
                "deviceTypeIdentifier": Self.typeID(device.type),
                "dataPath": "/Users/demo/Library/Developer/CoreSimulator/Devices/\(device.udid)/data",
                "dataPathSize": device.size,
            ]
            if let lastUsed = device.lastUsed { entry["lastUsedAt"] = iso.string(from: lastUsed) }
            map[device.runtime.identifier, default: []].append(entry)
        }
        return json(["devices": map])
    }
}
