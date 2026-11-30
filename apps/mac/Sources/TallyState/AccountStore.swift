import Foundation
import Observation
import TallyModels
import TallyWire

/// The user's accounts: order, labels, on/off, which one the menu bar shows. Read from the
/// engine's snapshot; changes are engine calls, and the next snapshot shows them.
@MainActor @Observable
public final class AccountStore {
    private let engine: EngineStore

    public init(engine: EngineStore) {
        self.engine = engine
    }

    private var wire: [WireAccount] { engine.snapshot?.accounts ?? [] }

    private func wireID(_ id: UUID) -> String {
        wire.first { $0.uuid == id }?.id ?? id.uuidString
    }

    public var accounts: [Account] { wire.compactMap(\.account) }
    public var enabled: [Account] { accounts.filter(\.isEnabled) }

    /// The account the menu bar shows: the chosen one if enabled, else the first enabled one.
    public var focused: Account? {
        let id = engine.snapshot?.focused.flatMap(UUID.init(uuidString:))
        return enabled.first { $0.id == id } ?? enabled.first
    }

    public var focusedID: UUID? {
        get { focused?.id }
        set {
            guard let newValue else { return }
            struct Ref: Encodable, Sendable { let id: String }
            engine.send("accounts.focus", Ref(id: wireID(newValue)))
        }
    }

    public func rename(_ id: UUID, to label: String) {
        let label = label.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !label.isEmpty else { return }
        struct Patch: Encodable, Sendable { let id: String; let label: String }
        engine.send("accounts.update", Patch(id: wireID(id), label: label))
    }

    public func setEnabled(_ id: UUID, _ isEnabled: Bool) {
        struct Patch: Encodable, Sendable { let id: String; let enabled: Bool }
        engine.send("accounts.update", Patch(id: wireID(id), enabled: isEnabled))
    }

    /// Same contract as SwiftUI's `onMove`: `destination` is an index in the list before the move.
    public func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        let ids = wire.map(\.id)
        let moving = source.map { ids[$0] }
        var rest = ids.enumerated().filter { !source.contains($0.offset) }.map(\.element)
        rest.insert(contentsOf: moving, at: destination - source.count { $0 < destination })
        struct Order: Encodable, Sendable { let ids: [String] }
        engine.send("accounts.reorder", Order(ids: rest))
    }

    /// Drag and drop: `id` takes `target`'s place. Dragging down lands after the target and
    /// dragging up lands before it, so every position, including the last, can be reached.
    public func move(_ id: UUID, onto target: UUID) {
        let ids = accounts.map(\.id)
        guard id != target, let from = ids.firstIndex(of: id), let to = ids.firstIndex(of: target) else { return }
        move(fromOffsets: [from], toOffset: from < to ? to + 1 : to)
    }

    /// Removes the account; the engine deletes its key from the Keychain.
    public func remove(_ id: UUID) {
        struct Ref: Encodable, Sendable { let id: String }
        engine.send("accounts.remove", Ref(id: wireID(id)))
    }

    /// "Copy key for cmd": puts the account's key on the pasteboard. The only way a key leaves the
    /// engine; it is never logged. Returns false (and logs why) when the engine refuses.
    public func copyKey(_ id: UUID) async -> Bool {
        struct Ref: Encodable, Sendable { let id: String }
        do {
            let key = try await engine.call("accounts.revealKey", Ref(id: wireID(id)), as: String.self)
            Pasteboard.copy(key)
            engine.log.info("accounts", "key copied", ["account": wireID(id)])
            return true
        } catch {
            engine.log.warn("accounts", "key copy failed", ["account": wireID(id), "error": "\(error)"])
            return false
        }
    }

    /// Whether an account's key was revoked, for the menu bar Account picker's disabled items.
    public func isRevoked(_ id: UUID) -> Bool {
        wire.first { $0.uuid == id }?.isRevoked ?? false
    }
}
