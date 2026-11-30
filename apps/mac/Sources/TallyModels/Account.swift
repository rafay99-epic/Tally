import Foundation

/// A Command Code account as the views show it, built from the engine's snapshot (v0.5 also
/// stored it in defaults, read once for the import). The key itself stays with the engine.
public struct Account: Codable, Identifiable, Hashable, Sendable {
    public let id: UUID
    public var label: String
    public var isEnabled: Bool
    /// `user_…a1b2`: enough to tell keys apart in the UI without revealing them.
    public var keyHint: String
    /// Empty now: the engine rejects duplicate keys. Kept for decoding v0.5's saved accounts.
    public var keyFingerprint: String

    public init(id: UUID = UUID(), label: String, isEnabled: Bool = true, keyHint: String, keyFingerprint: String) {
        self.id = id
        self.label = label
        self.isEnabled = isEnabled
        self.keyHint = keyHint
        self.keyFingerprint = keyFingerprint
    }
}
