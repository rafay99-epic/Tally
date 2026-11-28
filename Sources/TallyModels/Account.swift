import Foundation

/// A Command Code account the user added. The API key itself lives in the Keychain under `id`;
/// this value only carries what is safe to persist in defaults.
public struct Account: Codable, Identifiable, Hashable, Sendable {
    public let id: UUID
    public var label: String
    public var isEnabled: Bool
    /// `user_…a1b2`: enough to tell keys apart in the UI without revealing them.
    public var keyHint: String
    /// SHA-256 prefix of the key, used to reject the same key being added twice.
    public var keyFingerprint: String

    public init(id: UUID = UUID(), label: String, isEnabled: Bool = true, keyHint: String, keyFingerprint: String) {
        self.id = id
        self.label = label
        self.isEnabled = isEnabled
        self.keyHint = keyHint
        self.keyFingerprint = keyFingerprint
    }
}
