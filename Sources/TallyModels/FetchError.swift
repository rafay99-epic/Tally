/// Why a usage request failed. Each case maps to one thing the UI can say.
public enum FetchError: Error, Hashable, Sendable {
    /// 401 or 403: the key was revoked or mistyped. Polling stops until the key changes.
    case revoked
    /// No connection or a timeout.
    case offline
    /// Any other non-2xx status.
    case server(Int)
    /// The response no longer matches what Tally expects; Command Code changed its API.
    case unreadable

    public var message: String {
        switch self {
        case .revoked: "Key revoked"
        case .offline: "Offline"
        case .server(let code): "Server error \(code)"
        case .unreadable: "Unexpected response"
        }
    }
}
