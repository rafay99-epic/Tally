import Foundation

/// Why an engine call failed.
public enum RpcError: Error, Sendable, Equatable {
    /// A typed failure the contract declares, such as `KeyRejected` or `DuplicateKey`. `detail` is
    /// the error object as JSON.
    case failure(tag: String, detail: Data)
    /// The engine hit a bug. Its log has the stack.
    case defect(String)
    /// The connection closed before the answer arrived.
    case disconnected
    case decoding(String)

    /// The `problem.kind` of a `KeyRejected` failure: revoked, offline, server, unreadable.
    public var problem: WireProblem? {
        guard case .failure(_, let detail) = self else { return nil }
        struct WithProblem: Decodable { let problem: WireProblem }
        return try? JSONDecoder().decode(WithProblem.self, from: detail).problem
    }

    public var tag: String? {
        if case .failure(let tag, _) = self { tag } else { nil }
    }
}

public struct Empty: Codable, Sendable {
    public init() {}
}

/// Effect RPC's JSON protocol over one WebSocket (`effect/rpc/RpcMessage`), the same frames the
/// TypeScript client sends:
///
///     → {"_tag":"Request","id":"1","tag":"snapshot.watch","payload":{},"headers":[]}
///     ← {"_tag":"Chunk","requestId":"1","values":[…]}       stream items; answered with Ack
///     ← {"_tag":"Exit","requestId":"2","exit":{"_tag":"Success","value":…}}
///     ← {"_tag":"Exit","requestId":"3","exit":{"_tag":"Failure","cause":[{"_tag":"Fail","error":{…}}]}}
///
/// One client per connection. When the socket closes, every pending call fails with
/// `.disconnected` and every stream ends; the owner reconnects with a new client.
public actor RpcClient {
    private let task: URLSessionWebSocketTask
    private var nextID = 0
    private var calls: [String: CheckedContinuation<Data, any Error>] = [:]
    private var streams: [String: AsyncThrowingStream<Data, any Error>.Continuation] = [:]
    private var closed = false
    private var lastFrame = Date()
    private var loops: [Task<Void, Never>] = []

    public init(port: Int, token: String, session: URLSession = .shared) {
        var request = URLRequest(url: URL(string: "ws://127.0.0.1:\(port)/rpc")!)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        task = session.webSocketTask(with: request)
        task.maximumMessageSize = 8 * 1024 * 1024
    }

    public func open() {
        task.resume()
        loops = [
            Task { [weak self] in await self?.receiveLoop() },
            Task { [weak self] in await self?.pingLoop() },
        ]
    }

    public var isClosed: Bool { closed }

    public func close() {
        finish(with: RpcError.disconnected)
    }

    // MARK: Calls

    /// A request that answers once.
    public func call<R: Decodable & Sendable>(_ tag: String, _ payload: some Encodable & Sendable = Empty(), as: R.Type = R.self) async throws -> R {
        let data = try await send(tag, payload)
        do {
            return try JSONDecoder().decode(R.self, from: data)
        } catch {
            throw RpcError.decoding("\(tag): \(error)")
        }
    }

    /// A request whose answer carries nothing.
    public func call(_ tag: String, _ payload: some Encodable & Sendable = Empty()) async throws {
        _ = try await send(tag, payload)
    }

    /// A streaming request. Ends when the engine ends it or the socket closes; cancelling the
    /// consumer interrupts the stream on the engine.
    public func stream<R: Decodable & Sendable>(_ tag: String, _ payload: some Encodable & Sendable = Empty(), as: R.Type = R.self) -> AsyncThrowingStream<R, any Error> {
        let id = makeID()
        let (raw, continuation) = AsyncThrowingStream<Data, any Error>.makeStream(bufferingPolicy: .bufferingNewest(16))
        if closed {
            continuation.finish(throwing: RpcError.disconnected)
        } else {
            streams[id] = continuation
            continuation.onTermination = { [weak self] reason in
                guard case .cancelled = reason else { return }
                Task { await self?.interrupt(id) }
            }
            Task { [weak self] in
                do { try await self?.write(RequestFrame(id: id, tag: tag, payload: payload)) } catch { await self?.finish(with: error) }
            }
        }
        return AsyncThrowingStream { output in
            let pump = Task {
                do {
                    for try await data in raw {
                        output.yield(try JSONDecoder().decode(R.self, from: data))
                    }
                    output.finish()
                } catch {
                    output.finish(throwing: error)
                }
            }
            output.onTermination = { _ in pump.cancel() }
        }
    }

    private func send(_ tag: String, _ payload: some Encodable & Sendable) async throws -> Data {
        guard !closed else { throw RpcError.disconnected }
        let id = makeID()
        let frame = RequestFrame(id: id, tag: tag, payload: payload)
        return try await withCheckedThrowingContinuation { continuation in
            calls[id] = continuation
            Task {
                do { try await self.write(frame) } catch { self.fail(id, error) }
            }
        }
    }

    private func makeID() -> String {
        nextID += 1
        return String(nextID)
    }

    private func fail(_ id: String, _ error: any Error) {
        calls.removeValue(forKey: id)?.resume(throwing: error)
    }

    private func interrupt(_ id: String) async {
        guard streams.removeValue(forKey: id) != nil, !closed else { return }
        try? await write(["_tag": "Interrupt", "requestId": id])
    }

    // MARK: Socket

    private func write(_ frame: some Encodable & Sendable) async throws {
        let data = try JSONEncoder().encode(frame)
        try await task.send(.string(String(decoding: data, as: UTF8.self)))
    }

    private func receiveLoop() async {
        while !closed {
            do {
                let message = try await task.receive()
                lastFrame = Date()
                switch message {
                case .string(let text): handle(Data(text.utf8))
                case .data(let data): handle(data)
                @unknown default: break
                }
            } catch {
                finish(with: RpcError.disconnected)
            }
        }
    }

    /// Any frame counts as liveness; three silent ping intervals means the engine is gone.
    private func pingLoop() async {
        while !closed {
            try? await Task.sleep(for: .seconds(10))
            guard !closed else { return }
            if Date().timeIntervalSince(lastFrame) > 30 { return finish(with: RpcError.disconnected) }
            try? await write(["_tag": "Ping"])
        }
    }

    private func handle(_ data: Data) {
        guard let frame = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let tag = frame["_tag"] as? String else { return }
        let id = (frame["requestId"] as? String) ?? (frame["requestId"] as? Int).map(String.init)
        switch tag {
        case "Chunk":
            guard let id, let values = frame["values"] as? [Any] else { return }
            for value in values {
                if let item = try? JSONSerialization.data(withJSONObject: value, options: .fragmentsAllowed) {
                    streams[id]?.yield(item)
                }
            }
            Task { try? await write(["_tag": "Ack", "requestId": id]) }
        case "Exit":
            guard let id, let exit = frame["exit"] as? [String: Any] else { return }
            let result = Self.result(of: exit)
            if let call = calls.removeValue(forKey: id) {
                call.resume(with: result)
            } else if let stream = streams.removeValue(forKey: id) {
                if case .failure(let error) = result { stream.finish(throwing: error) } else { stream.finish() }
            }
        case "Defect":
            finish(with: RpcError.defect(String(describing: frame["defect"] ?? "unknown")))
        default:
            break  // Pong, ClientProtocolError
        }
    }

    private static func result(of exit: [String: Any]) -> Result<Data, any Error> {
        if exit["_tag"] as? String == "Success" {
            let value = exit["value"] ?? NSNull()
            return .success((try? JSONSerialization.data(withJSONObject: value, options: .fragmentsAllowed)) ?? Data("null".utf8))
        }
        let reasons = exit["cause"] as? [[String: Any]] ?? []
        if let fail = reasons.first(where: { $0["_tag"] as? String == "Fail" }), let error = fail["error"] as? [String: Any] {
            let detail = (try? JSONSerialization.data(withJSONObject: error)) ?? Data()
            return .failure(RpcError.failure(tag: error["_tag"] as? String ?? "Unknown", detail: detail))
        }
        if let die = reasons.first(where: { $0["_tag"] as? String == "Die" }) {
            return .failure(RpcError.defect(String(describing: die["defect"] ?? "unknown")))
        }
        return .failure(RpcError.disconnected)
    }

    private func finish(with error: any Error) {
        guard !closed else { return }
        closed = true
        task.cancel(with: .normalClosure, reason: nil)
        for call in calls.values { call.resume(throwing: error) }
        for stream in streams.values { stream.finish(throwing: error) }
        calls.removeAll()
        streams.removeAll()
        for loop in loops { loop.cancel() }
    }
}

private struct RequestFrame<Payload: Encodable & Sendable>: Encodable, Sendable {
    let _tag = "Request"
    let id: String
    let tag: String
    let payload: Payload
    let headers: [[String]] = []
}
