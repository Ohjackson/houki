import Foundation

/// The simulators Houki keeps, for display in the app and CLI.
public struct SimulatorReport: Codable, Sendable, Equatable {
    public var keepers: [KeeperStatus]

    public init(keepers: [KeeperStatus]) {
        self.keepers = keepers
    }
}

public struct KeeperStatus: Codable, Sendable, Equatable, Identifiable {
    public enum State: String, Codable, Sendable {
        /// The keeper exists on the newest runtime.
        case ready
        /// The plan creates it.
        case planned
        /// No runtime for the platform is installed.
        case missingRuntime
    }

    public var role: String
    public var name: String
    public var udid: String?
    public var deviceType: String?
    public var runtime: String?
    public var state: State

    public var id: String { role }

    public init(role: String, name: String, udid: String?, deviceType: String?, runtime: String?, state: State) {
        self.role = role
        self.name = name
        self.udid = udid
        self.deviceType = deviceType
        self.runtime = runtime
        self.state = state
    }
}
