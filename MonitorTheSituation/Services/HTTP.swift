import Foundation

struct HTTP: Sendable {
    static let shared = HTTP()

    private let session: URLSession

    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        configuration.urlCache = URLCache(memoryCapacity: 4 * 1024 * 1024, diskCapacity: 0)
        configuration.httpAdditionalHeaders = [
            "User-Agent": "Mozilla/5.0 (iPhone; CPU iPhone OS 27_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148 MonitorTheSituation/1.0"
        ]
        session = URLSession(configuration: configuration)
    }

    func data(_ url: URL, headers: [String: String] = [:], timeout: TimeInterval? = nil) async throws -> Data {
        var request = URLRequest(url: url)
        if let timeout { request.timeoutInterval = timeout }
        for (field, value) in headers {
            request.setValue(value, forHTTPHeaderField: field)
        }
        do {
            let (data, response) = try await session.data(for: request)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                throw ServiceError.badStatus(http.statusCode)
            }
            return data
        } catch let error as URLError {
            switch error.code {
            case .notConnectedToInternet: throw ServiceError.offline
            case .cancelled: throw CancellationError()
            default: throw error
            }
        }
    }
}
