import Foundation

/// A published Tally release on GitHub: tag `v0.4`, version `0.4`, and the DMG to install.
public struct Release: Equatable, Sendable {
    public let version: String
    public let dmgURL: URL

    public init(version: String, dmgURL: URL) {
        self.version = version
        self.dmgURL = dmgURL
    }

    /// Versions are `0.<commit count>`, so compare numerically: 0.10 is newer than 0.9.
    public func isNewer(than current: String) -> Bool {
        version.compare(current, options: .numeric) == .orderedDescending
    }
}
