import Foundation
import Testing
@testable import TallyWire

@Suite struct `Wire types` {
    @Test func `ready line and engine file decode`() throws {
        let file = try JSONDecoder().decode(EngineFile.self, from: Data(#"{"pid":12041,"port":47991,"token":"ab","protocol":1,"version":"0.6","mode":"child","startedAt":1795950675262}"#.utf8))
        #expect(file.port == 47991)
        #expect(file.mode == "child")
    }

    @Test func `typed failures expose their problem`() throws {
        let detail = Data(#"{"_tag":"KeyRejected","problem":{"kind":"revoked","status":401}}"#.utf8)
        let error = RpcError.failure(tag: "KeyRejected", detail: detail)
        #expect(error.tag == "KeyRejected")
        #expect(error.problem == WireProblem(kind: "revoked", status: 401))
    }

    @Test func `tagged unions decode`() throws {
        let decoder = JSONDecoder()
        #expect(try decoder.decode(WirePace.self, from: Data(#"{"_tag":"CapAt","at":5}"#.utf8)) == .capAt(5))
        #expect(try decoder.decode(WireAccountState.self, from: Data(#"{"_tag":"Stale","problem":{"kind":"offline","status":null}}"#.utf8)) == .stale(WireProblem(kind: "offline", status: nil)))
        #expect(try decoder.decode(WireMenuBar.self, from: Data(#"{"_tag":"Revoked","account":"A"}"#.utf8)) == .revoked(account: "A"))
        #expect(try decoder.decode(EngineEvent.self, from: Data(#"{"_tag":"KeyRevoked","account":"A"}"#.utf8)) == .keyRevoked(account: "A"))
    }
}
