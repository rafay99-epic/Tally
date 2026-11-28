import CryptoKit
import Foundation

/// Safe, displayable stand-ins for an API key.
public enum KeyHint {
    /// `user_…1234`. Keys too short to hide anything show only the ellipsis.
    public static func hint(for key: String) -> String {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard key.count > 12 else { return "…" }
        let prefix = key.prefix { $0 != "_" }
        let head = prefix.count < key.count && prefix.count <= 8 ? "\(prefix)_" : ""
        return "\(head)…\(key.suffix(4))"
    }

    /// First 16 hex characters of the SHA-256 of the trimmed key.
    public static func fingerprint(of key: String) -> String {
        let digest = SHA256.hash(data: Data(key.trimmingCharacters(in: .whitespacesAndNewlines).utf8))
        return digest.prefix(8).map { String(format: "%02x", $0) }.joined()
    }
}
