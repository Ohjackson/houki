import Foundation

public enum HoukiError: Error, CustomStringConvertible, Equatable {
    case commandFailed([String], Int32, String)
    case commandTimedOut([String])
    case invalidOutput(String)
    case unknownModule(String)
    case moduleDisabled(String)
    case previewMode(String)
    case notAutomatic(String)
    case invalidConfig(String)

    public var description: String {
        switch self {
        case let .commandFailed(args, status, stderr):
            let message = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            return "`\(args.joined(separator: " "))` exited with \(status)" + (message.isEmpty ? "" : ": \(message)")
        case let .commandTimedOut(args):
            return "`\(args.joined(separator: " "))` timed out"
        case let .invalidOutput(message):
            return "Unexpected command output: \(message)"
        case let .unknownModule(id):
            return "Unknown module '\(id)'"
        case let .moduleDisabled(id):
            return "Module '\(id)' is disabled"
        case let .previewMode(id):
            return "Module '\(id)' is in preview mode. Change its mode to 'confirm' or 'auto' to clean."
        case let .notAutomatic(id):
            return "Module '\(id)' is not in auto mode"
        case let .invalidConfig(message):
            return "Invalid config: \(message)"
        }
    }
}
