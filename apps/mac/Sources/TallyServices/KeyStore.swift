import Foundation
import Security

/// v0.5's key storage, read only for the one-time import (the engine owns keys now).
/// `Keychain` is the real one; tests use an in-memory store.
public protocol KeyStoring: Sendable {
    /// Nil when no key is saved. Throws when macOS refuses access, which is not the same as no key.
    func key(for id: UUID) throws -> String?
    func save(_ key: String, for id: UUID) throws
    func delete(for id: UUID)
}

public struct KeychainError: Error, Hashable {
    public let status: OSStatus

    public init(status: OSStatus) {
        self.status = status
    }
}

/// v0.5's items: one generic password per account, service = the app's bundle id, account = its UUID.
/// Dev and stable builds have different bundle ids, so their keys never mix.
public struct Keychain: KeyStoring {
    private let service: String

    public init(service: String = Bundle.main.bundleIdentifier ?? "com.syntaxlabtechnology.tally") {
        self.service = service
    }

    private func query(_ id: UUID) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: id.uuidString]
    }

    public func key(for id: UUID) throws -> String? {
        var query = query(id)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw KeychainError(status: status) }
        return String(decoding: data, as: UTF8.self)
    }

    public func save(_ key: String, for id: UUID) throws {
        let data = Data(key.utf8)
        let status = SecItemUpdate(query(id) as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        guard status == errSecItemNotFound else {
            if status != errSecSuccess { throw KeychainError(status: status) }
            return
        }
        var add = query(id)
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        add[kSecAttrLabel as String] = "Tally: Command Code API key"
        let added = SecItemAdd(add as CFDictionary, nil)
        if added != errSecSuccess { throw KeychainError(status: added) }
    }

    public func delete(for id: UUID) {
        SecItemDelete(query(id) as CFDictionary)
    }
}
