import Foundation
import Observation
import TallyModels
import TallyServices

/// Software updates from GitHub Releases: checks at launch and every 6 hours while
/// `checksAutomatically` is on, and on demand. Installing downloads the DMG, swaps the app and
/// calls `relaunch`. Dev builds never update (`isEnabled` is false).
@MainActor @Observable
public final class Updater {
    public enum Status: Equatable {
        case idle
        case checking
        case upToDate
        case available(Release)
        case installing(Release)
        /// The install failed; the release is still offered so Install can be tried again.
        case installFailed(Release, String)
        /// On disk, but Tally couldn't restart itself. No more checks until it does: this
        /// process still reports the old version and would offer the same release again.
        case restartNeeded(Release)
        case failed(String)
    }

    public static let checkInterval: Duration = .seconds(6 * 3600)
    /// After a failed check (no Wi-Fi yet at login, rate limited), try again sooner.
    public static let retryInterval: Duration = .seconds(15 * 60)

    public let isEnabled: Bool
    public let currentVersion: String
    public private(set) var status: Status = .idle
    public private(set) var lastChecked: Date?
    public var checksAutomatically: Bool {
        didSet {
            prefs.checkForUpdates = checksAutomatically
            start()
        }
    }

    private let provider: any UpdateProviding
    private let prefs: PreferencesStore
    private let bundle: URL
    private let relaunch: @MainActor () -> Bool
    private let now: () -> Date
    @ObservationIgnored private var loop: Task<Void, Never>?

    public init(
        provider: any UpdateProviding,
        prefs: PreferencesStore,
        currentVersion: String,
        isEnabled: Bool,
        bundle: URL,
        relaunch: @escaping @MainActor () -> Bool,
        now: @escaping () -> Date = Date.init
    ) {
        self.provider = provider
        self.prefs = prefs
        self.currentVersion = currentVersion
        self.isEnabled = isEnabled
        self.bundle = bundle
        self.relaunch = relaunch
        self.now = now
        checksAutomatically = prefs.checkForUpdates
    }

    /// The release waiting to be installed, if any, including after a failed attempt.
    public var available: Release? {
        switch status {
        case .available(let release), .installFailed(let release, _): release
        default: nil
        }
    }

    public var isBusy: Bool {
        switch status {
        case .checking, .installing, .restartNeeded: true
        default: false
        }
    }

    /// Starts (or stops) the automatic checks to match `checksAutomatically`.
    public func start() {
        loop?.cancel()
        loop = nil
        guard isEnabled, checksAutomatically else { return }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                await self?.check()
                let delay: Duration = switch self?.status {
                case .failed: Self.retryInterval
                // Skipped because an earlier check is still finishing (checks just turned back on).
                case .checking: .seconds(5)
                default: Self.checkInterval
                }
                try? await Task.sleep(for: delay)
            }
        }
    }

    public func check() async {
        guard isEnabled, !isBusy else { return }
        // A failed re-check (offline, rate limited) must not take back an update already offered.
        let pending = available
        status = .checking
        do {
            let release = try await provider.latest()
            lastChecked = now()
            if let release, release.isNewer(than: currentVersion) {
                status = .available(release)
            } else {
                status = .upToDate
            }
        } catch {
            if let pending {
                status = .available(pending)
            } else if error == .cancelled || Task.isCancelled {
                status = .idle // automatic checks turned off mid-check: nothing to show
            } else if case .failed(let reason) = error {
                status = .failed("Couldn't check for updates: \(reason)")
            } else {
                status = .failed(error.message)
            }
        }
    }

    /// Installs the available release, then relaunches into it. On failure the current app
    /// stays as it was and the release is offered again after the next check. `relaunch`
    /// returns false when Tally can't restart itself; the new version is then on disk and loads
    /// the next time Tally opens.
    public func install() async {
        guard let release = available else { return }
        status = .installing(release)
        do {
            try await provider.install(release, replacing: bundle)
        } catch {
            status = .installFailed(release, error.message)
            return
        }
        if !relaunch() {
            status = .restartNeeded(release)
            loop?.cancel()
        }
    }
}
