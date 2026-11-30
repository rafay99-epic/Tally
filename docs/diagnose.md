# Diagnosing Tally

For you, or an agent you point at a problem. Start here:

```sh
tally doctor            # engine, paths, secret store, per-account health, recent errors
tally logs --level warn --since 2h
```

`tally` lives in the app at `/Applications/Tally.app/Contents/Helpers/tally`. Link it with
`ln -s /Applications/Tally.app/Contents/Helpers/tally ~/.local/bin/tally`. Add `--channel dev` to
look at Tally Dev instead.

## Where things are

Everything lives in `~/Library/Application Support/<bundle id>/`. The bundle id is
`com.syntaxlabtechnology.tally`, or `com.syntaxlabtechnology.tally.dev` for Tally Dev.

| Path | What |
| --- | --- |
| `engine.json` | The running engine's pid, port, token and version. Mode 0600. Missing means no engine is running. |
| `engine.lock` | The pid holding the one-engine-per-channel lock. |
| `tally.sqlite` | Accounts (no keys), readings, spend, cmd log offsets and turns, settings. |
| `logs/engine.log` | The engine's log, rotated at 5 MB (`engine.log.1` … `.4`). |
| `logs/app.log` | The Mac app's log, in the same format. |
| `logs/crash-<time>.log` | One file per engine crash: the cause, the stack, and the last 200 log lines. The newest 20 are kept. |

Keys are kept only in the macOS Keychain, under the service
`com.syntaxlabtechnology.tally.engine` (or `….tally.dev.engine`), one item per account id. They
never appear in the database, logs, snapshots or crash files.

## Log format

Each line is one JSON object:

```json
{"t":"2026-12-03T14:02:11.482Z","level":"warn","src":"poller","msg":"refresh failed","run":"r_19c2ab01","version":"0.42",
 "account":"7F3A…","keyHint":"user_…9QzL","problem":{"kind":"server","status":503},"detail":"FetchFailed: server 503"}
```

- `run` is unique to each engine start (`r_…`) or app launch (`a_…`), so you can pull out one
  session's lines.
- `level` is `debug`, `info`, `warn` or `error`. Debug is off by default. Turn it on with
  `tally config set logLevel debug` to also log every request and response body (keys masked).

### Sources and messages

| `src` | Messages | Meaning |
| --- | --- | --- |
| `engine` | `started`, `stopping`, `stopped`, `already running`, `database too new`, `crash`, `shutdown requested over rpc` | Lifecycle. `stopping` says why: `SIGTERM`, `stdin closed` (the app quit), `parent exited`, `rpc` (`tally stop`). |
| `poller` | `reading`, `refresh failed`, `re-check of a revoked key failed`, `<what> failed`, `stale read dropped` | One line per account per refresh. `reading` has the 5 hour, weekly and monthly numbers. `refresh failed` has the `problem` (see below). A revoked key whose re-check fails for another reason (offline) stays revoked. |
| `api` | `request`, `request failed` | Each Command Code call: route, HTTP status, milliseconds. Debug only, except for failures. |
| `accounts` | `account added`, `account removed`, `key replaced`, `renamed`, `enabled`, `disabled`, `key revealed`, `key check failed`, `v0.5 import` | Account changes. `key revealed` means "Copy key for cmd" was used. |
| `secrets` | `key save failed` | The Keychain refused a write. |
| `logs` | `cmd logs scanned`, `cmd log scan failed` | Reading `~/.commandcode/projects/*/*.jsonl`. The snapshot's `cmdLogs.state` says `missing`, `denied` (folder permissions) or `blocked` (macOS privacy settings) when the folder can't be listed; the panel offers a fix. |
| `settings` | `settings changed`, `saved setting ignored` | `settings changed` has `before` and `after`. `saved setting ignored` names a saved value this build no longer accepts (an old label style); that key falls back to its default. |
| `power` | `sleep`, `wake` | From the app. No polling while asleep. |
| `alerts` | `willCap alert`, `threshold alert`, `revoked alert` | An alert the settings turned on fired (once per 5 hour window). In app.log: `notification permission`, `notification posted`, `notification failed`. |
| `export` | `export` | A CSV or summary was produced, with `format` and `days`. |
| `cli` | `command installed`, `command install failed` | Settings' Install linked `tally` into a folder (`path`), or couldn't (`dir`, `error`, such as "/usr/local/bin is not writable"). The same messages appear in app.log. |
| `rpc` | `connection rejected`, `call failed`, `call crashed` | `rejected` gives a `reason`: `host`, `origin` or `token`. `crashed` is an engine bug, with a stack. |
| `host` (app.log) | `engine spawned`, `engine ready`, `attached`, `engine exited`, `restarting engine`, `engine stderr`, `engine binary missing`, `replacing older engine` | How the app started or found its engine. |
| `engine` (app.log) | `connected`, `connection failed`, `snapshot stream ended`, `call failed`, `restart requested`, `shutdown call failed`, `doctor failed` | The app's socket to the engine. `restart requested` is Settings' Restart. |
| `accounts` (app.log) | `key copied`, `key copy failed` | "Copy key for cmd" in the panel. Never the key itself. |
| `import` (app.log) | `v0.5 accounts moved to the engine`, `v0.5 import failed, will retry` | The one-time move of v0.5 accounts and keys. |
| `history` (app.log) | `history load failed`, `export failed`, `export save failed` | The History window. `history load failed` has `days`, `scoped` and the RPC `error`; the window keeps the last rows and its toolbar says "Couldn't load history". `export failed` has the `format`; `export save failed` means the save panel couldn't write the file. |
| `widgets` (app.log) | `no app group, widget data off`, `widget data write failed`, `widget data written again` | `widget.json` for the widgets. `no app group` means the app runs without the `TallyAppGroup` Info.plist key (`swift run`). `write failed` has the `path` and `error`, logged once until a write works again. |

### Problem kinds

| `problem.kind` | Cause | What Tally does |
| --- | --- | --- |
| `revoked` | Command Code answered 401/403, or the account has no key in the Keychain | Drops the numbers and stops polling that account until its key is replaced or re-checked |
| `offline` | Network error or a 15 s timeout | Keeps the last numbers as stale |
| `server` | Any other non-2xx (`status` has the code) | Keeps the last numbers as stale |
| `unreadable` | Command Code changed its response shape | Keeps the last numbers as stale. Needs a decoder update in `apps/server/src/commandcode/decode.ts` |
| `secretStore` | The Keychain refused a read | Keeps the last numbers as stale |

## Widgets

The widget extension (`Tally.app/Contents/PlugIns/TallyWidgets.appex`) is sandboxed and never
talks to the engine. The app writes `widget.json` to the app group container,
`~/Library/Group Containers/MGH5K382YN.com.syntaxlabtechnology.tally/` (or `….tally.dev`), on
every change the widgets would show and at least every 30 minutes, and asks WidgetKit to reload.
The file holds labels and numbers only, never keys or key hints.

- **"Tally isn't running"**: the file says so (Tally quit), or it is over an hour old.
- **A widget never appears in the gallery**: `pluginkit -m -p com.apple.widgetkit-extension -v`
  should list `com.syntaxlabtechnology.tally.widgets` (or `.dev.widgets`). If not, check the
  signature with `codesign -dv --entitlements - "<app>/Contents/PlugIns/TallyWidgets.appex"`.
  Listed but still missing means the extension crashes when the gallery asks for its widgets:
  look for `~/Library/Logs/DiagnosticReports/TallyWidgets-*.ips`. A trap in
  `_EXRunningExtension._shared` means the binary wasn't linked with `-e _NSExtensionMain`
  (`nm -u <appex>/Contents/MacOS/TallyWidgets | grep NSExtensionMain` prints nothing).
- **The edit sheet has no Account or Metric**: the appex is missing
  `Contents/Resources/Metadata.appintents`, which `build.sh` extracts.

## Common situations

- **The app says "Reconnecting…"**: check `app.log` for `host` lines. `engine binary missing`
  means a broken install. Repeated `engine exited` lines plus a `crash-*.log` point to an engine
  crash; the crash file has the stack.
- **An account shows "Key revoked"**: look for `refresh failed` with `problem.kind = revoked` and
  `status = 401`. The key really was revoked, or replaced in Command Code Studio. Replace it in
  Settings.
- **Numbers look stale**: `tally doctor` shows `last ok` per account. `tally logs --src poller`
  shows each refresh. Check `power`: no polling happens while the Mac sleeps.
- **The CLI says "Tally isn't running"**: with `--no-start` it won't start one. Without it, the
  CLI starts `tally serve --background`. If that fails, the reason is in `engine.log`.
- **"database is from a newer Tally"**: a newer build migrated `tally.sqlite`. Run the newer
  Tally, or move the file aside to start fresh. Keys stay in the Keychain either way.

## Running the engine by hand

```sh
tally serve --channel dev            # foreground, logs on stderr too
tally serve --background             # detached; `tally stop` ends it
TALLY_API_BASE=http://127.0.0.1:47999 tally serve --channel dev --data-dir /tmp/t   # against a stand-in Command Code
curl -s http://127.0.0.1:47900/health    # {"ok":true,"protocol":1,"version":"…"}; no auth, no data
```

The WebSocket at `/rpc` needs `Authorization: Bearer <token from engine.json>` and refuses any
request that carries a browser `Origin` header.
