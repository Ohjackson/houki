import Foundation
import Observation

/// Checks whether the local browser API (`local-api`) is answering on 127.0.0.1.
///
/// The API has no health route, so Houki sends an unauthenticated `POST /api/start`.
/// The server rejects it with `401` and `{"error":{"code":"UNAUTHORIZED"}}` before doing
/// anything, which tells us it is running without needing the API token.
@MainActor
@Observable
final class LocalAPIMonitor {
    enum Status: Equatable {
        case unknown
        case running
        case stopped
        /// Something answered on the port, but it is not the local API.
        case otherService
    }

    private(set) var status: Status = .unknown
    private(set) var isChecking = false
    private(set) var port: Int

    static let defaultPort = 3000
    private static let portKey = "localAPIPort"

    @ObservationIgnored private let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 2
        configuration.timeoutIntervalForResource = 3
        configuration.waitsForConnectivity = false
        configuration.connectionProxyDictionary = [:]
        return URLSession(configuration: configuration)
    }()

    init() {
        let saved = UserDefaults.standard.integer(forKey: Self.portKey)
        port = (1...65535).contains(saved) ? saved : Self.defaultPort
    }

    var address: String { "127.0.0.1:\(port)" }

    /// Ignores values outside 1–65535 and rechecks right away on a change.
    func setPort(_ value: Int) {
        guard (1...65535).contains(value), value != port else { return }
        port = value
        UserDefaults.standard.set(value, forKey: Self.portKey)
        status = .unknown
        Task { await check() }
    }

    func check() async {
        guard !isChecking else { return }
        isChecking = true
        defer { isChecking = false }
        guard let url = URL(string: "http://\(address)/api/start") else {
            status = .stopped
            return
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data("{}".utf8)
        do {
            let (data, response) = try await session.data(for: request)
            status = Self.isLocalAPI(response: response, data: data) ? .running : .otherService
        } catch {
            status = .stopped
        }
    }

    private struct Failure: Decodable {
        struct Detail: Decodable { let code: String }
        let ok: Bool
        let error: Detail
    }

    nonisolated static func isLocalAPI(response: URLResponse, data: Data) -> Bool {
        guard (response as? HTTPURLResponse)?.statusCode == 401,
              let body = try? JSONDecoder().decode(Failure.self, from: data) else { return false }
        return !body.ok && body.error.code == "UNAUTHORIZED"
    }
}
