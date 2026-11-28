import Foundation

/// Read-only access to the key `cmd login` saves in `~/.commandcode/auth.json`.
/// Tally never writes this file: switching accounts in Tally does not change the CLI.
public enum CLILogin {
    public static var file: URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: ".commandcode/auth.json")
    }

    /// The saved key, or nil when there is no login. Says nothing about whether the key still works.
    public static func savedKey(at file: URL = file) -> String? {
        struct Auth: Decodable { let apiKey: String }
        guard let data = try? Data(contentsOf: file),
              let key = try? JSONDecoder().decode(Auth.self, from: data).apiKey,
              !key.isEmpty else { return nil }
        return key
    }
}
