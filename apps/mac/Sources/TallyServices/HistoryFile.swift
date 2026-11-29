import Foundation
import TallyModels

/// Where 5 hour readings are kept between launches. `HistoryFile` is the real one.
public protocol HistoryStoring: Sendable {
    func load() -> [UUID: [UsageSample]]
    func save(_ history: [UUID: [UsageSample]])
}

/// v0.5's last day of 5 hour readings, one small JSON file in Application Support per bundle id.
/// Read once, for the import into the engine, which keeps history in SQLite now.
public struct HistoryFile: HistoryStoring {
    private let url: URL

    public init(bundleID: String = Bundle.main.bundleIdentifier ?? "com.syntaxlabtechnology.tally") {
        url = URL.applicationSupportDirectory.appending(path: bundleID).appending(path: "history.json")
    }

    public init(url: URL) {
        self.url = url
    }

    public func load() -> [UUID: [UsageSample]] {
        guard let data = try? Data(contentsOf: url) else { return [:] }
        return (try? JSONDecoder().decode([UUID: [UsageSample]].self, from: data)) ?? [:]
    }

    public func save(_ history: [UUID: [UsageSample]]) {
        guard let data = try? JSONEncoder().encode(history) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }
}
