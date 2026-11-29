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
        case failed(String)
    }

    public static let checkInterval: Duration = .seconds(6 * 3600)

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
    private let relaunch: @MainActor () -> Void
    private let now: () -> Date
    @ObservationIgnored private var loop: Task<Void, Never>?

    public init(
        provider: any UpdateProviding,
        prefs: PreferencesStore,
        currentVersion: String,
        isEnabled: Bool,
        bundle: URL,
        relaunch: @escaping @MainActor () -> Void,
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

    /// The release waiting to be installed, if any.
    public var available: Release? {
        if case .available(let release) = status { release } else { nil }
    }

    public var isBusy: Bool {
        switch status {
        case .checking, .installing: true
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
                try? await Task.sleep(for: Self.checkInterval)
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
            status = pending.map(Status.available) ?? .failed(error.message)
        }
    }

    /// Installs the available release, then relaunches into it. On failure the current app
    /// stays as it was and the release is offered again after the next check.
    public func install() async {
        guard let release = available else { return }
        status = .installing(release)
        do {
            try await provider.install(release, replacing: bundle)
        } catch {
            status = .failed(error.message)
            return
        }
        relaunch()
    }
}
