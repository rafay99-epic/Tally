// swift-tools-version: 6.0
import PackageDescription

// Layers, each depending only on the ones above it:
//   TallyModels   pure value types (accounts, usage, plans). Foundation only.
//   TallyServices talks to the outside world: Command Code API, Keychain, defaults, cmd's auth file.
//   TallyState    @Observable state and the refresh policy. No views.
//   TallyUI       SwiftUI views. Reads state, never touches services or AppKit.
//   Tally         the app: entry point, status item, popover, windows. Builds the live services.
let package = Package(
    name: "Tally",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "TallyModels"),
        .target(name: "TallyServices", dependencies: ["TallyModels"]),
        .target(name: "TallyState", dependencies: ["TallyModels", "TallyServices"]),
        .target(name: "TallyUI", dependencies: ["TallyModels", "TallyState"]),
        .executableTarget(name: "Tally", dependencies: ["TallyModels", "TallyServices", "TallyState", "TallyUI"]),
        .testTarget(name: "TallyServicesTests", dependencies: ["TallyServices"]),
        .testTarget(name: "TallyStateTests", dependencies: ["TallyState"]),
    ]
)
