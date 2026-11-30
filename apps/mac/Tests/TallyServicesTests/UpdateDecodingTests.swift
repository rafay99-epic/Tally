import Foundation
import Security
import Testing
@testable import TallyServices
import TallyModels

@Suite struct `Release decoding` {
    private func payload(tag: String = "v0.4", prerelease: Bool = false, assets: [String] = ["Tally.dmg"]) -> Data {
        let list = assets.map { #"{"name":"\#($0)","browser_download_url":"https://example.com/\#($0)"}"# }
        return Data(#"{"tag_name":"\#(tag)","draft":false,"prerelease":\#(prerelease),"assets":[\#(list.joined(separator: ","))]}"#.utf8)
    }

    @Test func `reads the version and the Tally DMG`() throws {
        let release = try GitHubUpdates.decodeLatest(payload(assets: ["notes.txt", "Tally.dmg"]))
        #expect(release == Release(version: "0.4", dmgURL: URL(string: "https://example.com/Tally.dmg")!))
    }

    @Test func `offers nothing without the exact asset or for a prerelease`() throws {
        #expect(try GitHubUpdates.decodeLatest(payload(assets: ["Tally-Dev.dmg"])) == nil)
        #expect(try GitHubUpdates.decodeLatest(payload(prerelease: true)) == nil)
    }

    @Test func `rejects a body that isn't a release`() {
        #expect(throws: UpdateError.unreadable) { try GitHubUpdates.decodeLatest(Data(#"{"message":"rate limited"}"#.utf8)) }
    }

    @Test func `maps transport errors`() {
        #expect(UpdateError(URLError(.notConnectedToInternet)) == .offline)
        #expect(UpdateError(URLError(.cancelled)) == .cancelled)
        if case .failed = UpdateError(URLError(.secureConnectionFailed)) {} else { Issue.record("expected .failed") }
    }

    @Test func `compares versions numerically`() {
        let release = { Release(version: $0, dmgURL: URL(string: "https://example.com")!) }
        #expect(release("0.10").isNewer(than: "0.9"))
        #expect(!release("0.4").isNewer(than: "0.4"))
        #expect(!release("0.3").isNewer(than: "0.4"))
    }

    @Test func `trusts only Tally signed by the Syntax Labs team`() {
        var requirement: SecRequirement?
        #expect(SecRequirementCreateWithString(GitHubUpdates.requirement as CFString, [], &requirement) == errSecSuccess)
        // Validly signed, by Apple: a requirement that accepted any signature would let it through.
        #expect(!GitHubUpdates.isTrusted(URL(fileURLWithPath: "/System/Applications/Calculator.app")))
    }

    @Test(arguments: ["/Volumes/Tally/Tally.app", "/private/var/folders/x/AppTranslocation/ABC/d/Tally.app"])
    func `won't replace a copy macOS runs read-only`(path: String) async {
        let release = Release(version: "0.9", dmgURL: URL(string: "https://example.invalid/Tally.dmg")!)
        await #expect(throws: UpdateError.notInstalled) {
            try await GitHubUpdates().install(release, replacing: URL(fileURLWithPath: path))
        }
    }
}
