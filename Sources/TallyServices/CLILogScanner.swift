import Foundation
import TallyModels

/// Reads model, tokens and cost per turn from the `cmd` CLI's session logs
/// (`~/.commandcode/projects/<project>/<session>.jsonl`). Read-only.
///
/// The first scan reads every file; later scans read only bytes appended since, so a refresh
/// costs a directory listing plus whatever is new. Turns older than `keepDays` are dropped.
public actor CLILogScanner {
    private struct FileState {
        var offset: UInt64 = 0
        /// Tells a re-created file from the one already read, even when the new one is larger.
        var created: Date?
        var turns: [Turn] = []
    }

    private let root: URL
    private let keepDays: Double
    private var files: [String: FileState] = [:]

    public init(
        root: URL = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".commandcode/projects"),
        keepDays: Double = 35
    ) {
        self.root = root
        self.keepDays = keepDays
    }

    /// Every turn from the last `keepDays`, oldest first.
    public func scan(now: Date = Date()) -> [Turn] {
        let cutoff = now.addingTimeInterval(-keepDays * 86_400)
        let fm = FileManager.default
        let projects = (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        var seen: Set<String> = []
        for project in projects {
            let sessions = (try? fm.contentsOfDirectory(at: project, includingPropertiesForKeys: [.contentModificationDateKey, .creationDateKey, .fileSizeKey])) ?? []
            for file in sessions where file.pathExtension == "jsonl" {
                let path = file.path
                seen.insert(path)
                let values = try? file.resourceValues(forKeys: [.contentModificationDateKey, .creationDateKey, .fileSizeKey])
                let size = UInt64(values?.fileSize ?? 0)
                // Untouched for longer than we keep turns: nothing in it can count.
                if files[path] == nil, let modified = values?.contentModificationDate, modified < cutoff { continue }
                var state = files[path] ?? FileState()
                // Shorter, or a different file at the same path: start over.
                if size < state.offset || (state.created != nil && state.created != values?.creationDate) { state = FileState() }
                state.created = values?.creationDate
                if size > state.offset { read(file, into: &state) }
                state.turns.removeAll { $0.at < cutoff }
                files[path] = state
            }
        }
        files = files.filter { seen.contains($0.key) }
        return files.values.flatMap(\.turns).sorted { $0.at < $1.at }
    }

    /// Reads complete lines after `state.offset`; a half-written last line waits for the next scan.
    private func read(_ file: URL, into state: inout FileState) {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return }
        defer { try? handle.close() }
        guard (try? handle.seek(toOffset: state.offset)) != nil,
              let data = try? handle.readToEnd(),
              let lastNewline = data.lastIndex(of: UInt8(ascii: "\n")) else { return }
        let complete = data[data.startIndex...lastNewline]
        state.offset += UInt64(complete.count)
        let decoder = JSONDecoder()
        let marker = Data("costUsd".utf8)
        for line in complete.split(separator: UInt8(ascii: "\n")) where line.range(of: marker) != nil {
            if let turn = (try? decoder.decode(LogLine.self, from: line))?.turn { state.turns.append(turn) }
        }
    }
}

/// The fields Tally reads from one log line. Lines without a model and usage are not turns.
private struct LogLine: Decodable {
    struct Usage: Decodable {
        let inputTokens: Int?
        let outputTokens: Int?
        let cacheReadTokens: Int?
        let costUsd: Double?
    }

    let timestamp: LenientDate?
    let model: String?
    let usage: Usage?

    var turn: Turn? {
        guard let at = timestamp?.date, let model, !model.isEmpty, let usage else { return nil }
        return Turn(at: at, model: model, cost: usage.costUsd ?? 0, tokensIn: usage.inputTokens ?? 0,
                    tokensOut: usage.outputTokens ?? 0, cacheRead: usage.cacheReadTokens ?? 0)
    }
}

extension CLILogin {
    /// The CLI's default model from `~/.commandcode/config.json`, such as `z-ai/glm-5.3-flash`.
    public static func defaultModel(
        at file: URL = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".commandcode/config.json")
    ) -> String? {
        struct Config: Decodable { let model: String? }
        guard let data = try? Data(contentsOf: file) else { return nil }
        return (try? JSONDecoder().decode(Config.self, from: data))?.model
    }
}
