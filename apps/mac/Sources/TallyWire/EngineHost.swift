import Foundation

/// Where a running engine listens, and whether this app started it.
public struct Endpoint: Sendable, Equatable {
    public let port: Int
    public let token: String
    public let version: String
    /// True when this app spawned the engine; it then stops with the app. Attached engines
    /// (started by `tally serve`, or another copy) are left running.
    public let owned: Bool
}

public enum EngineHostError: Error, Sendable, Equatable {
    case missingBinary
    case startFailed(String)
}

/// Finds or starts the engine (`tally serve --child`) and keeps one running while the app runs.
/// Vitals' `GatewayProcess` pattern: the child holds our stdin and exits when it closes, so the
/// engine never outlives the app that spawned it. Restarts back off from 0.5 s to 10 s and reset
/// after 30 s of uptime.
public actor EngineHost {
    public struct Config: Sendable {
        /// `Contents/Helpers/tally`, or `TALLY_ENGINE_PATH` for `swift run`.
        public let binary: URL?
        public let channel: String
        public let dataDir: URL
        public let version: String
        /// `TALLY_ENGINE=attach` (dev): never spawn, wait for `tally serve` instead.
        public let attachOnly: Bool

        public init(binary: URL?, channel: String, dataDir: URL, version: String, attachOnly: Bool) {
            self.binary = binary
            self.channel = channel
            self.dataDir = dataDir
            self.version = version
            self.attachOnly = attachOnly
        }
    }

    private let config: Config
    private let log: AppLog
    private var process: Process?
    private var stdin: Pipe?
    private var endpoint: Endpoint?
    private var restarts = 0
    private var lastSpawn = Date.distantPast
    private var stopped = false

    public init(config: Config, log: AppLog) {
        self.config = config
        self.log = log
    }

    private var engineFile: URL { config.dataDir.appending(path: "engine.json") }

    /// A reachable engine: the one already running for this channel when its version matches,
    /// else a fresh child. Safe to call again after a disconnect.
    public func ensure() async throws -> Endpoint {
        if let endpoint, endpoint.owned, process?.isRunning == true { return endpoint }
        endpoint = nil
        if let running = Self.readEngineFile(engineFile), Self.alive(running.pid) {
            if config.attachOnly || running.version == config.version {
                let found = Endpoint(port: running.port, token: running.token, version: running.version, owned: false)
                log.info("host", "attached", ["port": running.port, "pid": running.pid, "mode": running.mode, "version": running.version])
                endpoint = found
                return found
            }
            log.info("host", "replacing older engine", ["pid": running.pid, "running": running.version, "bundled": config.version])
            await Self.shutdown(running)
            for _ in 0..<30 where Self.alive(running.pid) { try? await Task.sleep(for: .milliseconds(100)) }
        }
        if config.attachOnly {
            log.info("host", "waiting for tally serve (attach mode)")
            for _ in 0..<600 {
                try? await Task.sleep(for: .seconds(1))
                if let running = Self.readEngineFile(engineFile), Self.alive(running.pid) {
                    let found = Endpoint(port: running.port, token: running.token, version: running.version, owned: false)
                    endpoint = found
                    return found
                }
            }
            throw EngineHostError.startFailed("no engine to attach to")
        }
        let found = try await spawn()
        endpoint = found
        return found
    }

    /// Stops a child engine by closing its stdin; attached engines keep running.
    public func stop() {
        stopped = true
        guard let process, process.isRunning else { return }
        log.info("host", "stopping engine", ["pid": process.processIdentifier])
        try? stdin?.fileHandleForWriting.close()
        let pid = process.processIdentifier
        DispatchQueue.global().asyncAfter(deadline: .now() + 2) {
            if kill(pid, 0) == 0 { kill(pid, SIGTERM) }
        }
    }

    // MARK: Spawn

    private func spawn() async throws -> Endpoint {
        guard let binary = config.binary, FileManager.default.isExecutableFile(atPath: binary.path) else {
            log.error("host", "engine binary missing", ["path": config.binary?.path ?? "nil"])
            throw EngineHostError.missingBinary
        }
        // Back off when the engine keeps dying; reset once it has stayed up for 30 s.
        if Date().timeIntervalSince(lastSpawn) > 30 { restarts = 0 }
        if restarts > 0 {
            let delay = min(10, 0.5 * pow(2, Double(restarts - 1)))
            log.warn("host", "restarting engine", ["attempt": restarts, "delaySeconds": delay])
            try? await Task.sleep(for: .seconds(delay))
        }
        restarts += 1
        lastSpawn = Date()

        let process = Process()
        process.executableURL = binary
        process.arguments = ["serve", "--child", "--channel", config.channel, "--data-dir", config.dataDir.path,
                             "--parent-pid", String(ProcessInfo.processInfo.processIdentifier)]
        var environment = ProcessInfo.processInfo.environment
        environment["TALLY_VERSION"] = config.version
        process.environment = environment
        let input = Pipe(), output = Pipe(), errors = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = errors
        let log = self.log
        errors.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            guard !data.isEmpty else { handle.readabilityHandler = nil; return }
            for line in String(decoding: data, as: UTF8.self).split(separator: "\n") {
                log.warn("host", "engine stderr", ["line": String(line.prefix(2_000))])
            }
        }
        process.terminationHandler = { [weak self] ended in
            let status = ended.terminationStatus
            let reason = ended.terminationReason == .uncaughtSignal ? "signal" : "exit"
            Task { await self?.exited(ended, status: status, reason: reason) }
        }
        do {
            try process.run()
        } catch {
            log.error("host", "engine failed to launch", ["error": "\(error)"])
            throw EngineHostError.startFailed("\(error)")
        }
        self.process = process
        self.stdin = input
        log.info("host", "engine spawned", ["pid": process.processIdentifier, "binary": binary.path])

        guard let line = await Self.firstLine(of: output.fileHandleForReading, timeout: 20) else {
            log.error("host", "engine never said ready")
            process.terminate()
            throw EngineHostError.startFailed("engine never said ready; see engine.log")
        }
        struct Ready: Decodable { let t: String; let port: Int; let token: String?; let version: String? }
        guard let ready = try? JSONDecoder().decode(Ready.self, from: Data(line.utf8)) else {
            throw EngineHostError.startFailed("unexpected engine output: \(line.prefix(200))")
        }
        if ready.t == "busy" {
            // Another engine won the lock between our check and the spawn: use it. Our child is
            // about to exit; forget it so its exit doesn't clear the endpoint we attach to.
            self.process = nil
            self.stdin = nil
            guard let running = Self.readEngineFile(engineFile) else { throw EngineHostError.startFailed("engine busy without engine.json") }
            log.info("host", "engine busy, attaching", ["port": running.port])
            return Endpoint(port: running.port, token: running.token, version: running.version, owned: false)
        }
        guard let token = ready.token else { throw EngineHostError.startFailed("ready line without token") }
        log.info("host", "engine ready", ["port": ready.port, "version": ready.version ?? "?"])
        return Endpoint(port: ready.port, token: token, version: ready.version ?? config.version, owned: true)
    }

    private func exited(_ ended: Process, status: Int32, reason: String) {
        guard ended === process else { return }
        log.warn("host", "engine exited", ["status": status, "reason": reason, "stopping": stopped])
        process = nil
        stdin = nil
        endpoint = nil
    }

    // MARK: Helpers

    /// The first line the engine prints on stdout, or nil after `timeout` seconds.
    private static func firstLine(of handle: FileHandle, timeout: Double) async -> String? {
        final class Once: @unchecked Sendable {
            private let lock = NSLock()
            private var continuation: CheckedContinuation<String?, Never>?
            private var buffer = Data()
            init(_ continuation: CheckedContinuation<String?, Never>) { self.continuation = continuation }
            func feed(_ data: Data) {
                lock.lock()
                buffer.append(data)
                let newline = buffer.firstIndex(of: 0x0A)
                let line = newline.map { String(decoding: buffer[..<$0], as: UTF8.self) }
                lock.unlock()
                if let line { resume(line) } else if data.isEmpty { resume(nil) }
            }
            func resume(_ value: String?) {
                lock.lock()
                let c = continuation
                continuation = nil
                lock.unlock()
                c?.resume(returning: value)
            }
        }
        return await withCheckedContinuation { continuation in
            let once = Once(continuation)
            handle.readabilityHandler = { h in
                let data = h.availableData
                once.feed(data)
                if data.isEmpty || data.contains(0x0A) { h.readabilityHandler = nil }
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                handle.readabilityHandler = nil
                once.resume(nil)
            }
        }
    }

    public static func readEngineFile(_ url: URL) -> EngineFile? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(EngineFile.self, from: data)
    }

    static func alive(_ pid: Int32) -> Bool {
        kill(pid, 0) == 0 || errno == EPERM
    }

    private static func shutdown(_ file: EngineFile) async {
        let client = RpcClient(port: file.port, token: file.token)
        await client.open()
        try? await client.call("engine.shutdown")
        await client.close()
    }
}
