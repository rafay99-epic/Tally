# Tally: agent notes

Read README.md first. The current plan is `docs/plans/tally-v2-crossplatform-plan.html`.
Diagnosing a problem: `docs/diagnose.md`.

## Shape

- `apps/server`: the engine (Bun + Effect). It owns polling, policy, SQLite, the `cmd` log scan
  and the keys (in the OS secret store via `Bun.secrets`).
- `apps/cli`: `tally`, one binary. `tally serve` runs the engine; every other command is a client.
- `apps/mac`: the SwiftUI menu bar app. It's a client of the engine and spawns it as a child.
- `packages/contracts`: the single source of truth for the wire (Effect Schema, `TallyRpc`).
  `packages/core` holds pure math, `packages/client-runtime` the TS client, `packages/shared` the
  per-OS paths.

## Rules

- **The engine computes, shells format.** Pace, forecasts, roomiest account, rollups and alert
  rules live in TypeScript (`packages/core` or `apps/server`). Swift and future UIs never redo
  the math.
- **Nothing Mac-only in `apps/server` or `packages/*`.** No `security`, `launchctl` or `open`,
  and no hardcoded `~/Library` (use `@tally/shared` paths). Sleep and wake arrive over RPC
  (`power.set`). Windows and Linux shells are planned.
- **One contract.** Anything crossing the wire is typed in `packages/contracts`. When it changes,
  update `apps/mac/Sources/TallyWire/Wire.swift` too. `bun test` in `apps/server` rewrites
  `packages/contracts/fixtures/snapshot.json`, and `swift test` decodes it.
- **Client → engine payloads** accept a missing key where they accept null
  (`Schema.optionalKey(Schema.NullOr(...))`), because Swift leaves nil optionals out.
- **Keys only in the OS secret store, touched only by the engine's `Secrets`.** Never in SQLite,
  logs, snapshots, crash files or CLI output; use `keyHint`. `accounts.revealKey` is the only way
  out. Swift reads v0.5 Keychain items only for the one-time import.
- **Every failure path logs** to the local JSON-lines logs (`Log` in the engine, `AppLog` in the
  app) with enough context to diagnose it. No telemetry. Keep `docs/diagnose.md` in sync with
  log sources and messages.
- **Layers don't leak (Mac).** `TallyModels` are pure values, `TallyWire` is the engine client,
  `TallyState` stores read the snapshot and forward actions, `TallyUI` only reads state. Live
  objects are built only in `AppDelegate` (app) and `serve()` (engine).
- **Static status item.** The menu bar label is a template `NSImage` plus text, updated only when
  `UsageStore.menuBarLabel` changes. No SwiftUI and no animation in the bar.
- **No spinners or repeating animations** anywhere. Show "Checking…" or "Updating…" text.
- **Native look, Vitals' design language** (`TallyUI/Kit.swift`): system appearance (light or
  dark), system materials, SF Symbols, `IconTile`, `insetCard`, `Card`, rounded monospaced
  readouts, small bordered buttons. Never force a color scheme. No em dashes in UI copy.
- **Never write `~/.commandcode/auth.json`.** Tally must not change the `cmd` CLI's account.
- **Notifications only for the engine's opt-in alerts** (will cap / threshold, revoked key). The
  engine decides when one fires; the app only posts it.
- **Tests**: the engine uses fakes (`apps/server/test/fakes.ts`: `FakeApi`, `memorySecrets`, temp
  dirs), never the real Keychain or Command Code. Swift tests use the fixtures.

## Commands

```sh
pnpm install
pnpm test                         # engine and core (bun test, via turbo)
pnpm typecheck
(cd apps/mac && swift test)
pnpm dev                          # engine in the foreground, dev channel, logs on stderr
pnpm tally status --channel dev   # the CLI from source
./apps/mac/dev.sh                 # build and run "Tally Dev" with its bundled engine
```
