# Tally

Command Code usage in the macOS menu bar and the terminal, for as many accounts as you have keys
for. 5 hour window, weekly window and monthly credits at a glance, no portal.

- **Menu bar:** a ring and the 5 hour % of the account you pick. Right-click to switch accounts.
- **Panel:** every account's 5 hour, weekly and monthly meters, a 24 hour sparkline with the pace
  to the cap, spend for the period and today, the account with the most room, and spend per model.
- **Settings:** paste keys or use your `cmd` login, rename, turn on or off, drag to reorder,
  replace, remove. Keys live in the Keychain. Tally shows in the Dock while a window is open.
- **CLI:** `tally status`, `watch`, `accounts`, `refresh`, `logs`, `doctor`, and more. It works
  with the app closed: the engine starts on its own.
- **Updates:** checks this repo's releases at launch and every 6 hours, offers the new version in
  the panel and Settings, and restarts into it. It installs only builds signed with the Syntax Labs
  Developer ID.

macOS 15+, Apple Silicon.

## Install

Download `Tally.dmg` from the [latest release](https://github.com/rafay99-epic/Tally/releases/latest),
open it and drag Tally to Applications. Later versions install from inside the app.

For the CLI, link the binary the app ships:

```sh
ln -s /Applications/Tally.app/Contents/Helpers/tally ~/.local/bin/tally
tally status
```

## How it works

One small local engine, `tally serve`, does the work: it polls Command Code, reads the `cmd` logs,
keeps history in SQLite and the API keys in the Keychain, and computes every number Tally shows.
It speaks one typed contract (Effect RPC over a loopback WebSocket, token in `engine.json`). The
menu bar app and the CLI are both clients of it.

The app starts the engine as a child and stops it on quit. `tally serve` (or any CLI command)
runs it without the app; the app then attaches instead of starting a second one.

| Path | Holds | Stack |
| --- | --- | --- |
| `apps/server` | The engine: refresh policy, accounts, secrets, SQLite, cmd log scan, logs, RPC server | Bun, Effect 4 |
| `apps/cli` | `tally`: `serve` runs the engine; every other command is a client | Bun, compiled to one binary |
| `apps/mac` | The menu bar app, a native client of the engine | Swift, SwiftUI |
| `apps/marketing` | The website and launch announcement (not started) | |
| `packages/contracts` | The wire contract: domain schemas, errors, `TallyRpc`, fixtures | Effect Schema |
| `packages/core` | Pure math: pace, roomiest account, plans, usage rows | TypeScript |
| `packages/client-runtime` | The TypeScript client: find the engine, connect, call | Effect RPC |
| `packages/shared` | Per-OS paths, channels, ports | TypeScript |

Nothing in `apps/server` or `packages/*` is Mac-only, so Windows and Linux shells (an Electron
wrapper, like T3 Code's) can come later without changing the engine. Architecture and roadmap:
[`docs/plans/tally-v2-crossplatform-plan.html`](docs/plans/tally-v2-crossplatform-plan.html).
Diagnosing problems: [`docs/diagnose.md`](docs/diagnose.md).

## Build

Needs [pnpm](https://pnpm.io), [Bun](https://bun.sh) and full Xcode.

```sh
pnpm install
pnpm test                         # engine and core tests
pnpm typecheck
(cd apps/mac && swift test)       # app tests, including the wire fixtures
pnpm dev                          # engine in the foreground (dev channel), logs on stderr
pnpm tally status --channel dev   # the CLI from source
./apps/mac/dev.sh                 # build and run "Tally Dev" (own bundle id, data and Keychain items)
pnpm build:mac                    # apps/mac/build/Tally.app, engine included
pnpm dmg                          # apps/mac/build/Tally.dmg
```

`./apps/mac/dev.sh --args --show-panel` or `--show-settings` opens that surface on launch.
`TALLY_ENGINE=attach` makes the app attach to an engine you run yourself (`pnpm dev`) instead of
spawning its own, so engine changes don't need an app rebuild.

Builds are signed with the Syntax Labs Developer ID when it is in the keychain. The engine binary
is signed with the stable identifier `<bundle id>.engine`, so each new build reads the keys the
previous one saved. Without the certificate (or with `CODESIGN_IDENTITY=-`) the build is ad-hoc.

## CI and releases

`.github/workflows/ci.yml` runs the engine and core tests on macOS, Linux and Windows, and
`swift test` on macOS, on every push and pull request. Pull requests also build an ad-hoc DMG as
an artifact. Each push to `main` builds, signs, notarizes and publishes a GitHub Release named
`v0.<commit count>` with `Tally.dmg`, which the in-app updater picks up. `main` takes changes only
through squash-merged pull requests with `Test` and `ReviewPilot` passing, so the commit count
goes up by one per merge.

Signing material comes from Envpilot (Syntax Labs org, project `vitals`, production), where every
Syntax Labs Mac app shares it: `signing/developer-id.p12` and `MACOS_SIGN_CERT_PASSWORD` for the
Developer ID, and `signing/AuthKey_*.p8` with `APPLE_API_KEY_ID` and `APPLE_API_ISSUER_ID` for
notarization. GitHub needs one secret, `ENVPILOT_TOKEN`: an Envpilot API key with the GitHub Action
surface and the `files` resource, scoped to that project and environment. Without it the release
is built ad-hoc and not notarized.

## Data sources

All with `Authorization: Bearer <key>` against `https://api.commandcode.ai`, the same undocumented
routes the `cmd` CLI uses, so the decoders in `apps/server/src/commandcode/decode.ts` are lenient
and covered by fixture tests. Shapes come from [CodexBar](https://github.com/steipete/CodexBar)'s
Command Code provider and [OpenUsage](https://openusage.sh/docs/providers/command-code/), checked
against a live account.

| Route | Gives | When |
| --- | --- | --- |
| `/alpha/billing/credits` | 5 hour and weekly windows, monthly credits left | every refresh |
| `/alpha/usage/summary` (`?since=` local midnight for today) | spend, tokens, requests for the period and today | every refresh |
| `/alpha/billing/subscriptions` | plan and renewal date | every 6 hours |
| `/alpha/whoami` | Studio handle for the usage page link | every 6 hours |

The API has no per-model split. The **Models** section comes from the `cmd` CLI's session logs in
`~/.commandcode/projects/` (model, tokens and cost per turn), read incrementally on each refresh.
Those logs don't record the account, so Models is machine-wide.

Refresh: every 2, 5 or 15 minutes (default 5), on wake, and when the panel opens with data older
than a minute. A revoked key (401/403) stops being polled until it is replaced or re-checked.

Tally reads `~/.commandcode/auth.json` only for "Use my cmd login". It never writes it: switching
accounts in Tally does not change the `cmd` CLI.

## License

Tally is free software, licensed under the [GNU General Public License v3.0](LICENSE).
You may use, study, modify, and redistribute it under the same terms.
