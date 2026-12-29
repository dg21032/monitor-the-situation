import Foundation

/// JSON files in Application Support. Writes are ordered on one queue.
final class DiskStore: @unchecked Sendable {
    static let shared: DiskStore = {
        #if DEBUG
        if SampleData.isOn {
            // Starts empty every time, apart from the saved boards.
            return DiskStore(folder: URL.temporaryDirectory.appending(path: "sample-" + UUID().uuidString))
        }
        #endif
        return DiskStore(folder: URL.applicationSupportDirectory.appending(path: "MonitorTheSituation"))
    }()

    private let folder: URL
    private let queue = DispatchQueue(label: "mts.disk")

    init(folder: URL) {
        self.folder = folder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    func load<T: Decodable>(_ name: String) -> T? {
        queue.sync {
            guard let data = try? Data(contentsOf: url(name)) else { return nil }
            return try? JSONDecoder().decode(T.self, from: data)
        }
    }

    func save<T: Encodable>(_ value: T, as name: String) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        let target = url(name)
        queue.async { try? data.write(to: target, options: .atomic) }
    }

    func remove(_ name: String) {
        let target = url(name)
        queue.async { try? FileManager.default.removeItem(at: target) }
    }

    private func url(_ name: String) -> URL { folder.appending(path: name + ".json") }
}
