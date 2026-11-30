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
//
// Widgets: TallyWidgetModel is widget.json (written by TallyState's WidgetWriter, read by the
// extension). TallyWidgets is the WidgetKit extension; build.sh packages its executable as
// Tally.app/Contents/PlugIns/TallyWidgets.appex.
let package = Package(
    name: "Tally",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "TallyModels"),
        .target(name: "TallyWire"),
        .target(name: "TallyServices", dependencies: ["TallyModels"]),
        .target(name: "TallyWidgetModel"),
        .target(name: "TallyState", dependencies: ["TallyModels", "TallyServices", "TallyWire", "TallyWidgetModel"]),
        .target(name: "TallyUI", dependencies: ["TallyModels", "TallyState"]),
        .executableTarget(name: "Tally", dependencies: ["TallyModels", "TallyServices", "TallyState", "TallyUI", "TallyWire"]),
        .executableTarget(
            name: "TallyWidgets",
            dependencies: ["TallyWidgetModel"],
            // An app extension links only extension-safe API, and starts in NSExtensionMain as
            // Xcode links it. With Swift's own main as the entry point, ExtensionFoundation traps
            // while bootstrapping (brk in _EXRunningExtension._shared) and the gallery lists nothing.
            linkerSettings: [.unsafeFlags(["-Xlinker", "-application_extension", "-Xlinker", "-e", "-Xlinker", "_NSExtensionMain"])]
        ),
        .testTarget(name: "TallyServicesTests", dependencies: ["TallyServices"]),
        .testTarget(name: "TallyStateTests", dependencies: ["TallyState", "TallyWire", "TallyWidgetModel"]),
        .testTarget(name: "TallyWireTests", dependencies: ["TallyWire"]),
    ]
)
