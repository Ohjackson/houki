import Foundation

/// The result of running an external command.
public struct CommandResult: Sendable, Equatable {
    public var status: Int32
    public var stdout: String
    public var stderr: String

    public init(status: Int32 = 0, stdout: String = "", stderr: String = "") {
        self.status = status
        self.stdout = stdout
        self.stderr = stderr
    }

    public var succeeded: Bool { status == 0 }
}

/// Runs external commands (`xcrun`, `git`, `lsof`, `ps`, `du`).
///
/// Every command Houki runs goes through this protocol so tests can replace it
/// with a fake that returns recorded output and never touches the real system.
public protocol CommandRunner: Sendable {
    func run(_ arguments: [String], timeout: TimeInterval?) throws -> CommandResult
}

extension CommandRunner {
    public func run(_ arguments: [String]) throws -> CommandResult {
        try run(arguments, timeout: 120)
    }

    /// Runs a command and returns stdout, throwing when it exits with a non-zero status.
    public func output(_ arguments: [String], timeout: TimeInterval? = 120) throws -> String {
        let result = try run(arguments, timeout: timeout)
        guard result.succeeded else {
            throw HoukiError.commandFailed(arguments, result.status, result.stderr)
        }
        return result.stdout
    }
}

/// Runs commands with `Foundation.Process`, resolving the executable through `PATH`.
public struct ProcessCommandRunner: CommandRunner {
    public init() {}

    public func run(_ arguments: [String], timeout: TimeInterval?) throws -> CommandResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = arguments
        process.environment = Self.environment()
        process.standardInput = FileHandle.nullDevice

        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe

        try process.run()

        let outHandle = outPipe.fileHandleForReading
        let errHandle = errPipe.fileHandleForReading
        let outBox = DataBox()
        let errBox = DataBox()
        let group = DispatchGroup()
        group.enter()
        DispatchQueue.global().async {
            outBox.data = outHandle.readDataToEndOfFile()
            group.leave()
        }
        group.enter()
        DispatchQueue.global().async {
            errBox.data = errHandle.readDataToEndOfFile()
            group.leave()
        }

        if let timeout, group.wait(timeout: .now() + timeout) == .timedOut {
            process.terminate()
            group.wait()
            process.waitUntilExit()
            throw HoukiError.commandTimedOut(arguments)
        }
        group.wait()
        process.waitUntilExit()

        return CommandResult(
            status: process.terminationStatus,
            stdout: String(decoding: outBox.data, as: UTF8.self),
            stderr: String(decoding: errBox.data, as: UTF8.self)
        )
    }

    /// Apps launched from Finder get a minimal `PATH`; add the usual tool locations.
    static func environment() -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        let current = env["PATH"].map { $0.split(separator: ":").map(String.init) } ?? []
        let extra = ["/usr/bin", "/bin", "/usr/sbin", "/sbin", "/opt/homebrew/bin", "/usr/local/bin"]
        env["PATH"] = (current + extra.filter { !current.contains($0) }).joined(separator: ":")
        env["LC_ALL"] = "C"
        return env
    }
}

private final class DataBox: @unchecked Sendable {
    var data = Data()
}
