import Foundation
import SwiftUI

/// What this build is, from the Info.plist keys `build.sh` stamps. `swift run` reads as the
/// stable channel with no version.
public enum AppInfo {
    /// "Tally", or "Tally Dev" for `./dev.sh` builds.
    public static var name: String { string("CFBundleName") ?? "Tally" }
    public static var version: String { string("CFBundleShortVersionString") ?? "" }
    public static var isDev: Bool { string("TallyChannel") == "dev" }
    /// Release builds only: dev builds and `swift run` (no version) have nothing to update to.
    public static var receivesUpdates: Bool { !isDev && !version.isEmpty }
    /// branch@sha, stamped on dev builds only.
    public static var buildInfo: String? { string("TallyBuildInfo") }

    private static func string(_ key: String) -> String? {
        Bundle.main.object(forInfoDictionaryKey: key) as? String
    }
}

/// The orange DEV capsule Vitals puts next to the app name. Shows nothing on release builds.
struct ChannelBadge: View {
    var body: some View {
        if AppInfo.isDev {
            Text("DEV")
                .font(.system(size: 10, weight: .heavy, design: .rounded))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Capsule().fill(.orange))
                .foregroundStyle(.white)
                .accessibilityLabel("Development build")
        }
    }
}
