import Foundation
import Observation
import TallyWire

/// The app's connection to the engine and the latest snapshot it pushed. Every other store reads
/// from here, so the whole UI updates from one stream. Policy (refresh rules, pace, rollups) is
/// the engine's; this only keeps the connection up and forwards calls.
///
/// Connection loop: find or start the engine (`EngineHost`), connect, run the one-time v0.5
/// import, subscribe to snapshots and events, and on any drop start over with a short backoff.
/// The last snapshot stays on screen while reconnecting.
@MainActor @Observable
public final class EngineStore {
    public enum Connection: Equatable, Sendable {
        case starting
        case connected
        case reconnecting
        case failed(String)
    }

    public private(set) var snapshot: Snapshot?
    public private(set) var connection: Connection = .starting
    public private(set) var info: EngineInfo?
    /// When the engine stopped answering; nil while connected. The label and Settings say so.
    public private(set) var stoppedAt: Date?
    /// A restart the user asked for is under way.
    public private(set) var isRestarting = false
    /// The last `engine.doctor` report, for Settings' Diagnostics card.
    public private(set) var doctor: DoctorReport?

    @ObservationIgnored private var client: RpcClient?
    @ObservationIgnored private let host: EngineHost
    @ObservationIgnored public let log: AppLog
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private let onConnect: (@MainActor (RpcClient) async -> Void)?
    /// Alerts and failures the engine reports, for notifications.
    @ObservationIgnored public var onEvent: ((EngineEvent) -> Void)?

    public init(host: EngineHost, log: AppLog, onConnect: (@MainActor (RpcClient) async -> Void)? = nil) {
        self.host = host
        self.log = log
        self.onConnect = onConnect
    }

    /// A store fed by hand, for previews and tests. Calls fail with `.disconnected`.
    public init(snapshot: Snapshot?, log: AppLog) {
        self.host = EngineHost(config: .init(binary: nil, channel: "dev", dataDir: URL(filePath: NSTemporaryDirectory()), version: "", attachOnly: true), log: log)
        self.log = log
        self.onConnect = nil
        self.snapshot = snapshot
        self.connection = snapshot == nil ? .starting : .connected
    }

    public func start() {
        guard loop == nil else { return }
        loop = Task { [weak self] in await self?.run() }
    }

    /// Disconnects and stops the engine if this app started it.
    public func stop() async {
        loop?.cancel()
        loop = nil
        await client?.close()
        client = nil
        await host.stop()
    }

    private func run() async {
        var attempts = 0
        while !Task.isCancelled {
            do {
                let endpoint = try await host.ensure()
                let client = RpcClient(port: endpoint.port, token: endpoint.token)
                await client.open()
                // Held before the first call, so a failure below closes this socket too.
                self.client = client
                let info: EngineInfo = try await client.call("engine.info")
                self.info = info
                log.info("engine", "connected", ["port": endpoint.port, "owned": endpoint.owned, "version": info.version, "mode": info.mode])
                await onConnect?(client)
                connection = .connected
                stoppedAt = nil
                isRestarting = false
                attempts = 0
                let events = Task { [weak self] in
                    do {
                        for try await event in await client.stream("events.watch", as: EngineEvent.self) {
                            self?.onEvent?(event)
                        }
                    } catch {}
                }
                for try await next in await client.stream("snapshot.watch", as: Snapshot.self) {
                    snapshot = next
                }
                events.cancel()
                log.warn("engine", "snapshot stream ended")
            } catch is CancellationError {
                return
            } catch {
                log.warn("engine", "connection failed", ["error": "\(error)", "attempt": attempts])
                if case EngineHostError.missingBinary = error {
                    connection = .failed("Tally's engine is missing from the app. Reinstall Tally.")
                }
            }
            await client?.close()
            client = nil
            if case .failed = connection {} else { connection = .reconnecting }
            if stoppedAt == nil { stoppedAt = .now }
            attempts += 1
            // A restart that hasn't come back after a few tries reads as stopped, not as Checking… forever.
            if attempts >= 3 { isRestarting = false }
            try? await Task.sleep(for: .seconds(min(5, 0.5 * Double(attempts))))
        }
    }

    // MARK: Restart and diagnostics

    /// Why linking the `tally` command failed, with the shell line that does it by hand.
    public struct InstallFailure: Hashable, Sendable {
        public let message: String
        public let dir: String
        public let command: String?
    }

    /// Settings' Restart: asks the engine to exit; the connection loop then starts a fresh one.
    /// With no engine answering, restarts the loop so it tries again at once.
    public func restart() {
        log.info("engine", "restart requested", ["connected": client != nil])
        isRestarting = true
        if let client {
            Task {
                do {
                    try await client.call("engine.shutdown")
                } catch {
                    // The engine is still connected (or the loop will notice it isn't), so the
                    // label goes back to the snapshot instead of Checking… for good.
                    log.warn("engine", "shutdown call failed", ["error": "\(error)"])
                    self.isRestarting = false
                }
            }
        } else {
            loop?.cancel()
            loop = nil
            start()
        }
    }

    /// Reads `engine.doctor` into `doctor`. Failures are logged and keep the last report.
    public func loadDoctor() async {
        do {
            doctor = try await call("engine.doctor", as: DoctorReport.self)
        } catch {
            log.warn("engine", "doctor failed", ["error": "\(error)"])
        }
    }

    /// Links the `tally` command into `dir` (nil means `/usr/local/bin`). Returns why it failed, or
    /// nil once installed; either way the doctor report is re-read.
    public func installCli(into dir: String? = nil) async -> InstallFailure? {
        struct Payload: Encodable, Sendable { let dir: String? }
        defer { Task { await loadDoctor() } }
        do {
            let installed = try await call("cli.install", Payload(dir: dir), as: CliInstalled.self)
            log.info("cli", "command installed", ["path": installed.path])
            return nil
        } catch let error as RpcError {
            if case .failure(_, let detail) = error, let failure = try? JSONDecoder().decode(CliInstallFailure.self, from: detail) {
                log.warn("cli", "command install failed", ["dir": failure.dir, "message": failure.message])
                return InstallFailure(message: failure.message, dir: failure.dir, command: failure.command)
            }
            log.warn("cli", "command install failed", ["error": "\(error)"])
            return InstallFailure(message: "\(error)", dir: dir ?? "/usr/local/bin", command: nil)
        } catch {
            log.warn("cli", "command install failed", ["error": "\(error)"])
            return InstallFailure(message: "\(error)", dir: dir ?? "/usr/local/bin", command: nil)
        }
    }

    /// "Copy diagnostics": the app version and the engine's doctor report as JSON. Key hints only,
    /// never keys. Nil when the engine doesn't answer.
    public func diagnostics(appVersion: String) async -> String? {
        await loadDoctor()
        guard let doctor else { return nil }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(doctor), let json = String(data: data, encoding: .utf8) else { return nil }
        return "Tally app \(appVersion)\n\(json)\n"
    }

    // MARK: Calls

    public func call<R: Decodable & Sendable>(_ tag: String, _ payload: some Encodable & Sendable = Empty(), as type: R.Type = R.self) async throws -> R {
        guard let client else { throw RpcError.disconnected }
        return try await client.call(tag, payload, as: type)
    }

    public func call(_ tag: String, _ payload: some Encodable & Sendable = Empty()) async throws {
        guard let client else { throw RpcError.disconnected }
        try await client.call(tag, payload)
    }

    /// Fire-and-forget for UI actions; failures are logged, and the next snapshot shows the truth.
    public func send(_ tag: String, _ payload: some Encodable & Sendable = Empty()) {
        Task {
            do { try await call(tag, payload) } catch { log.warn("engine", "call failed", ["method": tag, "error": "\(error)"]) }
        }
    }
}
