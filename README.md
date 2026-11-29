# Tally

Command Code usage in the macOS menu bar, for as many accounts as you have keys for.
5 hour window, weekly window and monthly credits at a glance, no portal.

- **Menu bar:** a ring and the 5 hour % of the account you pick. Right-click to switch accounts.
- **Panel:** every account's 5 hour, weekly and monthly meters, a 24 hour sparkline with the pace
  to the cap, spend for the period and today, the account with the most room, and spend per model.
- **Settings:** paste keys, rename, turn on or off, drag to reorder, replace, remove. Keys live in
  the Keychain. Tally shows in the Dock while a window is open.
- **Updates:** checks this repo's releases at launch and every 6 hours, offers the new version in
  the panel and Settings, and restarts into it. It installs only builds signed with the Syntax Labs
  Developer ID.

macOS 15+, Apple Silicon. No dependencies.

## Install

Download `Tally.dmg` from the [latest release](https://github.com/rafay99-epic/Tally/releases/latest),
open it and drag Tally to Applications. Later versions install from inside the app.

## Build

```sh
swift build        # compile
swift test         # parser and state tests
./dev.sh           # build and run "Tally Dev" (own bundle id, settings and Keychain items)
./build.sh         # build/Tally.app
./make-dmg.sh      # build/Tally.dmg
swift Scripts/make-icon.swift   # re-render Resources/AppIcon.icns (`dev` renders AppIcon-dev.icns)
```

`./dev.sh --args --show-panel` or `--show-settings` opens that surface on launch.

Builds are signed with the Syntax Labs Developer ID when it is in the keychain, so every build has
the same identity and one "Always Allow" on the Keychain prompt lasts across rebuilds. Without the
certificate (or with `CODESIGN_IDENTITY=-`) the build is ad-hoc and macOS asks again after each one.

## CI and releases

`.github/workflows/ci.yml` runs `swift test` on every push and pull request. Pull requests also
build an ad-hoc DMG as an artifact. Each push to `main` builds, signs, notarizes and publishes a
GitHub Release named `v0.<commit count>` with `Tally.dmg`, which the in-app updater picks up.
`main` takes changes only through squash-merged pull requests with `Test` and `ReviewPilot`
passing, so the commit count goes up by one per merge.

Signing material comes from Envpilot (Syntax Labs org, project `vitals`, production), where every
Syntax Labs Mac app shares it: `signing/developer-id.p12` and `MACOS_SIGN_CERT_PASSWORD` for the
Developer ID, and `signing/AuthKey_*.p8` with `APPLE_API_KEY_ID` and `APPLE_API_ISSUER_ID` for
notarization. GitHub needs one secret, `ENVPILOT_TOKEN`: an Envpilot API key with the GitHub Action
surface and the `files` resource, scoped to that project and environment. Without it the release
is built ad-hoc and not notarized.

## Layout

| Target | Holds | Depends on |
| --- | --- | --- |
| `TallyModels` | Value types: `Account`, `Usage`, `UsageWindow`, `Subscription`, `Plan`, `FetchError`, `Release` | Foundation |
| `TallyServices` | `CommandCodeAPI`, `Keychain`, `PreferencesStore`, `CLILogin` (read-only), `KeyHint`, `GitHubUpdates` | Models |
| `TallyState` | `AccountStore`, `UsageStore` (refresh policy, pace, spend), `ModelUsageStore`, `KeyFlow` (paste, validate, save), `LoginItem`, `Updater` | Models, Services |
| `TallyUI` | SwiftUI views: `UsagePanel`, `AccountUsageCard`, `ModelsSection`, `OnboardingView`, `SettingsView` | Models, State |
| `Tally` | App: entry point, status item, popover, windows; builds the live services | all of the above |

Views never call services. Services never import SwiftUI or AppKit. Live services are created in
one place, `AppDelegate`.

## Data sources

All with `Authorization: Bearer <key>` against `https://api.commandcode.ai`, the same undocumented
routes the `cmd` CLI uses, so the decoders in `CommandCodeAPI.swift` are lenient and covered by
fixture tests. Shapes come from [CodexBar](https://github.com/steipete/CodexBar)'s Command Code
provider and [OpenUsage](https://openusage.sh/docs/providers/command-code/), checked against a live account.

| Route | Gives | When |
| --- | --- | --- |
| `/alpha/billing/credits` | 5 hour and weekly windows, monthly credits left | every refresh |
| `/alpha/usage/summary` (`?since=` local midnight for today) | spend, tokens, requests for the period and today | every refresh |
| `/alpha/billing/subscriptions` | plan and renewal date | every 6 hours |
| `/alpha/whoami` | Studio handle for the usage page link | every 6 hours |

The API has no per-model split. The **Models** section reads the `cmd` CLI's session logs in
`~/.commandcode/projects/` instead (model, tokens and cost per turn), only when the panel opens and
only the lines added since the last read. Those logs don't record the account, so Models is
machine-wide. 5 hour readings from the last day are kept in
`~/Library/Application Support/<bundle id>/history.json` for the sparklines and pace.

Refresh: every 2, 5 or 15 minutes (default 5), on wake, and when the panel opens with data older
than a minute. A revoked key (401/403) stops being polled until it is replaced or re-checked.
Subscriptions are re-read every 6 hours.

Tally reads `~/.commandcode/auth.json` only to offer "Use my cmd login" during setup. It never
writes it: switching accounts in Tally does not change the `cmd` CLI.

## License

Tally is free software, licensed under the [GNU General Public License v3.0](LICENSE).
You may use, study, modify, and redistribute it under the same terms.
