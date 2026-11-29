import Foundation
import Testing
import TallyModels
import TallyServices
@testable import TallyState

/// Scripted release feed: one answer for `latest`, one for `install`.
actor FakeUpdates: UpdateProviding {
    var latestAnswer: Result<Release?, UpdateError> = .success(nil)
    var installAnswer: Result<Void, UpdateError> = .success(())
    private(set) var installed: [Release] = []

    func set(latest: Result<Release?, UpdateError>) { latestAnswer = latest }
    func set(install: Result<Void, UpdateError>) { installAnswer = install }

    func latest() async throws(UpdateError) -> Release? { try latestAnswer.get() }

    func install(_ release: Release, replacing bundle: URL) async throws(UpdateError) {
        installed.append(release)
        try installAnswer.get()
    }
}

@MainActor @Suite final class `Updates` {
    let feed = FakeUpdates()
    let suite = "tally-update-tests-\(UUID().uuidString)"
    let release = Release(version: "0.5", dmgURL: URL(string: "https://example.com/Tally.dmg")!)

    deinit {
        UserDefaults.standard.removePersistentDomain(forName: suite)
    }

    private func updater(enabled: Bool = true, relaunched: @escaping @MainActor () -> Bool = { true }) -> Updater {
        Updater(provider: feed, prefs: PreferencesStore(defaults: UserDefaults(suiteName: suite)!),
                currentVersion: "0.4", isEnabled: enabled, bundle: URL(fileURLWithPath: "/Applications/Tally.app"),
                relaunch: relaunched)
    }

    @Test func `offers a newer release and nothing for the same one`() async {
        await feed.set(latest: .success(release))
        let updater = updater()
        await updater.check()
        #expect(updater.available == release)

        await feed.set(latest: .success(Release(version: "0.4", dmgURL: release.dmgURL)))
        await updater.check()
        #expect(updater.status == .upToDate)
    }

    @Test func `a failed re-check keeps the update already offered`() async {
        await feed.set(latest: .success(release))
        let updater = updater()
        await updater.check()
        await feed.set(latest: .failure(.server(403)))
        await updater.check()
        #expect(updater.available == release)
    }

    @Test func `a dev build never checks`() async {
        await feed.set(latest: .success(release))
        let updater = updater(enabled: false)
        await updater.check()
        #expect(updater.status == .idle)
    }

    @Test func `installs then relaunches, and keeps the app when install fails`() async {
        await feed.set(latest: .success(release))
        var relaunches = 0
        let updater = updater { relaunches += 1; return true }

        await feed.set(install: .failure(.untrusted))
        await updater.check()
        await updater.install()
        #expect(updater.status == .failed(UpdateError.untrusted.message))
        #expect(relaunches == 0)

        await feed.set(install: .success(()))
        await updater.check()
        await updater.install()
        #expect(relaunches == 1)
        #expect(await feed.installed == [release, release])
    }

    @Test func `says how to finish when Tally can't restart itself`() async {
        await feed.set(latest: .success(release))
        let updater = updater { false }
        await updater.check()
        await updater.install()
        #expect(updater.status == .failed("Tally 0.5 is installed. Quit Tally and open it again to finish."))
        #expect(!updater.isBusy)
    }

    @Test func `remembers the automatic check setting`() {
        let first = updater()
        #expect(first.checksAutomatically)
        first.checksAutomatically = false
        #expect(!updater().checksAutomatically)
    }
}
