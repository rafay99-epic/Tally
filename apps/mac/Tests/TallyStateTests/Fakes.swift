import Foundation
import TallyModels
import TallyServices
import TallyWire
@testable import TallyState

/// The engine's wire fixture (`packages/contracts/fixtures/snapshot.json`), written by the server
/// tests from a real engine. Swift decoding it is the contract check between the two sides.
func fixtureSnapshot() throws -> Snapshot {
    let url = URL(filePath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "../../packages/contracts/fixtures/snapshot.json").standardized
    return try JSONDecoder().decode(Snapshot.self, from: Data(contentsOf: url))
}

@MainActor
func store(_ snapshot: Snapshot?) -> EngineStore {
    EngineStore(snapshot: snapshot, log: AppLog(dataDir: URL(filePath: NSTemporaryDirectory()).appending(path: "tally-tests"), version: "test"))
}

/// In-memory stand-in for the Keychain, for the v0.5 import.
final class MemoryKeys: KeyStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var keys: [UUID: String] = [:]
    func key(for id: UUID) throws -> String? { lock.withLock { keys[id] } }
    func save(_ key: String, for id: UUID) throws { lock.withLock { keys[id] = key } }
    func delete(for id: UUID) { lock.withLock { keys[id] = nil } }
}
