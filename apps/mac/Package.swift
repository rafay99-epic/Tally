// swift-tools-version: 6.0
import PackageDescription

// The Mac app. Usage data, keys and policy live in the engine (`apps/server`, TypeScript); this
// package is the native shell on top of it. Layers, each depending only on the ones above it:
//   TallyModels   pure value types the views use (usage windows, plans, pace).
//   TallyWire     the engine's wire types, the WebSocket RPC client, the engine host and app.log.
//   TallyServices Keychain (v0.5 import only), defaults, GitHub updates.
//   TallyState    @Observable stores fed by the engine snapshot; forward actions as engine calls.
//   TallyUI       SwiftUI views. Reads state, never touches services or AppKit.
//   Tally         the app: entry point, status item, popover, windows. Builds the live objects.
let package = Package(
    name: "Tally",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "TallyModels"),
        .target(name: "TallyWire"),
        .target(name: "TallyServices", dependencies: ["TallyModels"]),
        .target(name: "TallyState", dependencies: ["TallyModels", "TallyServices", "TallyWire"]),
        .target(name: "TallyUI", dependencies: ["TallyModels", "TallyState"]),
        .executableTarget(name: "Tally", dependencies: ["TallyModels", "TallyServices", "TallyState", "TallyUI", "TallyWire"]),
        .testTarget(name: "TallyServicesTests", dependencies: ["TallyServices"]),
        .testTarget(name: "TallyStateTests", dependencies: ["TallyState", "TallyWire"]),
        .testTarget(name: "TallyWireTests", dependencies: ["TallyWire"]),
    ]
)
