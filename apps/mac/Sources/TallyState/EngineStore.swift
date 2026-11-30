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
            attempts += 1
            try? await Task.sleep(for: .seconds(min(5, 0.5 * Double(attempts))))
        }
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
