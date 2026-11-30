import Foundation

/// The Mac app's side of the local logs: `<data dir>/logs/app.log`, JSON lines in the same shape
/// as the engine's `engine.log` (`t`, `level`, `src`, `msg`, `run`, `version`, then context), so
/// `tally logs` and an agent read both the same way. Rotates at 5 MB, keeps 5 files. Never logs keys.
public final class AppLog: @unchecked Sendable {
    public enum Level: String, Sendable { case debug, info, warn, error }

    private let url: URL
    private let run = "a_\(UUID().uuidString.prefix(8).lowercased())"
    private let version: String
    private let queue = DispatchQueue(label: "tally.applog")
    private let maxBytes = 5 * 1024 * 1024
    private let keep = 5

    public init(dataDir: URL, version: String) {
        let dir = dataDir.appending(path: "logs")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        url = dir.appending(path: "app.log")
        self.version = version
    }

    public var directory: URL { url.deletingLastPathComponent() }

    public func info(_ src: String, _ msg: String, _ context: [String: any Sendable] = [:]) { write(.info, src, msg, context) }
    public func warn(_ src: String, _ msg: String, _ context: [String: any Sendable] = [:]) { write(.warn, src, msg, context) }
    public func error(_ src: String, _ msg: String, _ context: [String: any Sendable] = [:]) { write(.error, src, msg, context) }
    public func debug(_ src: String, _ msg: String, _ context: [String: any Sendable] = [:]) { write(.debug, src, msg, context) }

    private func write(_ level: Level, _ src: String, _ msg: String, _ context: [String: any Sendable]) {
        let stamp = Date().formatted(.iso8601.year().month().day().time(includingFractionalSeconds: true).timeZone(separator: .omitted))
        var line: [String: Any] = ["t": stamp, "level": level.rawValue, "src": src, "msg": msg, "run": run, "version": version]
        for (key, value) in context where line[key] == nil { line[key] = Self.plain(value) }
        queue.async { [self] in
            guard JSONSerialization.isValidJSONObject(line),
                  var data = try? JSONSerialization.data(withJSONObject: line, options: [.sortedKeys, .withoutEscapingSlashes]) else { return }
            data.append(0x0A)
            rotateIfNeeded(adding: data.count)
            if let handle = try? FileHandle(forWritingTo: url) {
                defer { try? handle.close() }
                _ = try? handle.seekToEnd()
                try? handle.write(contentsOf: data)
            } else {
                FileManager.default.createFile(atPath: url.path, contents: data, attributes: [.posixPermissions: 0o600])
            }
        }
    }

    private static func plain(_ value: any Sendable) -> Any {
        switch value {
        case let v as String: v
        case let v as Int: v
        case let v as Int32: Int(v)
        case let v as Double: v
        case let v as Bool: v
        default: String(describing: value)
        }
    }

    private func rotateIfNeeded(adding bytes: Int) {
        let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
        guard size + bytes > maxBytes else { return }
        let fm = FileManager.default
        for i in stride(from: keep - 1, through: 1, by: -1) {
            let from = i == 1 ? url : URL(fileURLWithPath: "\(url.path).\(i - 1)")
            let to = URL(fileURLWithPath: "\(url.path).\(i)")
            try? fm.removeItem(at: to)
            try? fm.moveItem(at: from, to: to)
        }
    }
}
