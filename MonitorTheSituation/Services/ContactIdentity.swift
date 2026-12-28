import Foundation

/// The SEC and the Bureau of Labor Statistics refuse automated requests that carry no contact address.
/// The address stays on this phone and goes only to those two.
enum ContactIdentity {
    static let key = "contactEmail"

    static var email: String { clean(UserDefaults.standard.string(forKey: key) ?? "") }
    static var isSet: Bool { isValid(email) }
    static var headers: [String: String] { ["User-Agent": userAgent(email: email)] }

    static func userAgent(email: String) -> String {
        isValid(email) ? "MonitorTheSituation/1.0 (\(email))"
            : "MonitorTheSituation/1.0 (+https://github.com/dg21032/monitor-the-situation)"
    }

    static func clean(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    static func isValid(_ text: String) -> Bool {
        text.count <= 254 && text.range(of: "^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}$", options: .regularExpression) != nil
    }
}
