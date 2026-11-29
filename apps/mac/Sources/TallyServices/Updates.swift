import Foundation
import Security
import TallyModels

/// Finds and installs Tally releases.
public protocol UpdateProviding: Sendable {
    /// The newest published release, or nil when nothing is published yet.
    func latest() async throws(UpdateError) -> Release?
    /// Downloads `release`, checks its signature and replaces the app at `bundle` with it.
    func install(_ release: Release, replacing bundle: URL) async throws(UpdateError)
}

public enum UpdateError: Error, Equatable, Sendable {
    case offline
    /// The request was cancelled, usually because automatic checks were turned off.
    case cancelled
    case server(Int)
    case unreadable
    /// Running from the DMG or a quarantined Downloads copy, which macOS won't let us replace.
    case notInstalled
    case badImage
    /// The downloaded app is not signed by Syntax Labs. Never installed.
    case untrusted
    case failed(String)

    public var message: String {
        switch self {
        case .offline: "Couldn't reach GitHub. Check your connection and try again."
        case .cancelled: "Cancelled."
        case .server(let code): "GitHub answered with an error (HTTP \(code)). Try again later."
        case .unreadable: "GitHub's answer didn't look like a release. Try again later."
        case .notInstalled: "Move Tally to your Applications folder, open it from there, then update."
        case .badImage: "The downloaded update is damaged. Try again."
        case .untrusted: "The update isn't signed by Syntax Labs, so Tally didn't install it."
        case .failed(let reason): "The update didn't install: \(reason)"
        }
    }

    /// No connection is `.offline`; anything else keeps the system's own reason.
    init(_ error: any Error) {
        switch (error as? URLError)?.code {
        case .cancelled:
            self = .cancelled
        case .notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .cannotConnectToHost, .timedOut, .dnsLookupFailed:
            self = .offline
        default:
            self = .failed(error.localizedDescription)
        }
    }
}

/// Releases of the public GitHub repo, read without a token. Installs only a `Tally.app` that is
/// Tally (its bundle id) and signed with a Developer ID Application certificate from the Syntax
/// Labs team, the same certificate the release job signs with. Another Syntax Labs app or a
/// development-signed build is refused.
public struct GitHubUpdates: UpdateProviding {
    public static let repository = "rafay99-epic/Tally"
    static let assetName = "Tally.dmg"
    static let appInImage = "Tally.app"
    static let requirement = #"anchor apple generic and identifier "com.syntaxlabtechnology.tally""#
        + #" and certificate 1[field.1.2.840.113635.100.6.2.6] exists"#
        + #" and certificate leaf[field.1.2.840.113635.100.6.1.13] exists"#
        + #" and certificate leaf[subject.OU] = "MGH5K382YN""#

    public init() {}

    public func latest() async throws(UpdateError) -> Release? {
        // /releases/latest skips drafts and prereleases, so an unsigned "(unsigned)" build never shows.
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/\(Self.repository)/releases/latest")!)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, response): (Data, URLResponse)
        do { (data, response) = try await URLSession.shared.data(for: request) } catch { throw .init(error) }
        switch (response as? HTTPURLResponse)?.statusCode {
        case 200: return try Self.decodeLatest(data)
        case 404: return nil
        case let code: throw .server(code ?? 0)
        }
    }

    /// The release and its `Tally.dmg`. A release without that exact asset is not offered.
    static func decodeLatest(_ data: Data) throws(UpdateError) -> Release? {
        struct Payload: Decodable {
            struct Asset: Decodable {
                let name: String
                let browser_download_url: URL
            }
            let tag_name: String
            let draft: Bool?
            let prerelease: Bool?
            let assets: [Asset]
        }
        guard let payload = try? JSONDecoder().decode(Payload.self, from: data) else { throw .unreadable }
        guard payload.draft != true, payload.prerelease != true,
              let dmg = payload.assets.first(where: { $0.name == assetName }) else { return nil }
        let version = payload.tag_name.hasPrefix("v") ? String(payload.tag_name.dropFirst()) : payload.tag_name
        return Release(version: version, dmgURL: dmg.browser_download_url)
    }

    @concurrent
    public func install(_ release: Release, replacing bundle: URL) async throws(UpdateError) {
        guard !bundle.path.contains("/AppTranslocation/"), !bundle.path.hasPrefix("/Volumes/") else { throw .notInstalled }
        let fm = FileManager.default

        let downloaded: URL, response: URLResponse
        do { (downloaded, response) = try await URLSession.shared.download(from: release.dmgURL) } catch { throw .init(error) }
        defer { try? fm.removeItem(at: downloaded) }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw .server((response as? HTTPURLResponse)?.statusCode ?? 0)
        }

        let mount = fm.temporaryDirectory.appending(path: "tally-update-\(UUID().uuidString)")
        // Before the attach: one that times out may still have mounted the image.
        defer {
            _ = try? Self.run("/usr/bin/hdiutil", ["detach", mount.path, "-force"])
            try? fm.removeItem(at: mount)
        }
        do {
            try fm.createDirectory(at: mount, withIntermediateDirectories: true)
            try Self.run("/usr/bin/hdiutil", ["attach", downloaded.path, "-nobrowse", "-noautoopen", "-readonly", "-mountpoint", mount.path])
        } catch {
            // A full disk or a stuck mount, with the tool's own reason. `.badImage` is for an
            // image that mounts but holds no Tally.app.
            throw .failed(error.localizedDescription)
        }
        let source = mount.appending(path: Self.appInImage)
        guard fm.fileExists(atPath: source.path) else { throw .badImage }

        // Copied next to the installed app (same volume), checked, then swapped in one step, so
        // a failure at any point leaves the current app untouched.
        let staging: URL
        do {
            staging = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: bundle, create: true)
            try Self.run("/usr/bin/ditto", [source.path, staging.appending(path: Self.appInImage).path])
        } catch {
            throw .failed(error.localizedDescription)
        }
        defer { try? fm.removeItem(at: staging) }
        let staged = staging.appending(path: Self.appInImage)
        guard Self.isTrusted(staged) else { throw .untrusted }
        do {
            _ = try fm.replaceItemAt(bundle, withItemAt: staged)
        } catch {
            throw .failed(error.localizedDescription)
        }
    }

    /// Valid code signature, every nested binary included, from the Syntax Labs team.
    static func isTrusted(_ app: URL) -> Bool {
        var code: SecStaticCode?
        var team: SecRequirement?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString(requirement as CFString, [], &team) == errSecSuccess,
              let team else { return false }
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate | kSecCSCheckNestedCode)
        return SecStaticCodeCheckValidity(code, flags, team) == errSecSuccess
    }

    /// Runs a system tool and waits up to a minute, so a stuck `hdiutil` can't hang the update.
    @discardableResult
    static func run(_ tool: String, _ arguments: [String]) throws -> String {
        struct ToolError: LocalizedError {
            let errorDescription: String?
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        let output = Pipe(), errors = Pipe()
        process.standardOutput = output
        process.standardError = errors
        let done = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in done.signal() }
        try process.run()
        if done.wait(timeout: .now() + 60) == .timedOut {
            process.terminate()
            // Let it exit before the caller cleans up, or a late `attach` could mount after the
            // `detach` already ran.
            _ = done.wait(timeout: .now() + 5)
            throw ToolError(errorDescription: "\(tool) took too long")
        }
        guard process.terminationStatus == 0 else {
            let message = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            throw ToolError(errorDescription: message.isEmpty ? "\(tool) failed" : message)
        }
        return String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    }
}
