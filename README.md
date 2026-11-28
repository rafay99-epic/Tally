# Tally

Command Code usage in the macOS menu bar, for as many accounts as you have keys for.
5 hour window, weekly window and monthly credits at a glance, no portal.

- **Menu bar:** a ring and the 5 hour % of the focused account. Right-click to pick another account.
- **Panel:** click for every account's 5 hour, weekly and monthly meters with reset countdowns.
- **Accounts:** paste keys, rename, enable, disable, reorder, replace, remove. Keys live in the Keychain.

macOS 15+, Apple Silicon. No dependencies.

## Build

```sh
swift build        # compile
swift test         # parser and state tests
./dev.sh           # build and run "Tally Dev" (own bundle id, settings and Keychain items)
./build.sh         # build/Tally.app
```

Builds are signed ad-hoc by default, so macOS asks once per rebuild for Keychain access to saved
keys. Sign with a stable identity to stop that:

```sh
CODESIGN_IDENTITY="Developer ID Application: …" ./dev.sh
```

## Layout

| Target | Holds | Depends on |
| --- | --- | --- |
| `TallyModels` | Value types: `Account`, `Usage`, `UsageWindow`, `Subscription`, `Plan`, `FetchError` | Foundation |
| `TallyServices` | `CommandCodeAPI`, `Keychain`, `PreferencesStore`, `CLILogin` (read-only), `KeyHint` | Models |
| `TallyState` | `AccountStore`, `UsageStore` (refresh policy), `KeyFlow` (paste, validate, save), `LoginItem` | Models, Services |
| `TallyUI` | SwiftUI views: `UsagePanel`, `OnboardingView`, `AccountsView` | Models, State |
| `Tally` | App: entry point, status item, popover, windows; builds the live services | all of the above |

Views never call services. Services never import SwiftUI or AppKit. Live services are created in
one place, `AppDelegate`.

## Data source

`GET https://api.commandcode.ai/alpha/billing/credits` and `/alpha/billing/subscriptions` with
`Authorization: Bearer <key>`, the same routes the `cmd` CLI uses. They are undocumented, so the
decoders in `CommandCodeAPI.swift` are lenient and covered by fixture tests. The response shapes
come from [CodexBar](https://github.com/steipete/CodexBar)'s Command Code provider.

Refresh: every 2, 5 or 15 minutes (default 5), on wake, and when the panel opens with data older
than a minute. A revoked key (401/403) stops being polled until it is replaced or re-checked.
Subscriptions are re-read every 6 hours.

Tally reads `~/.commandcode/auth.json` only to offer "Use my cmd login" during setup. It never
writes it: switching accounts in Tally does not change the `cmd` CLI.
