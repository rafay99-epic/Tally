#!/usr/bin/env bun
/**
 * `tally`: the engine and its CLI in one binary. `tally serve` runs the engine; every other
 * command is a client of a running engine, and starts one in the background if none is running.
 */
import { spawn } from "node:child_process";
import { existsSync, readdirSync, readFileSync, statSync, watch, writeSync } from "node:fs";
import { join } from "node:path";

import { SettingsPatch, type AccountView, type DoctorReport, type EngineFile, type Snapshot } from "@tally/contracts";
import { connect, findEngine, type TallyClient } from "@tally/client-runtime";
import { dataDir, logsDir, type Channel } from "@tally/shared";
import * as Effect from "effect/Effect";
import * as Redacted from "effect/Redacted";
import * as Schema from "effect/Schema";
import * as Stream from "effect/Stream";

declare const TALLY_VERSION: string | undefined;
const VERSION = typeof TALLY_VERSION === "string" ? TALLY_VERSION : (process.env["TALLY_VERSION"] ?? "0.0.0-dev");

const decodePatch = Schema.decodeUnknownSync(SettingsPatch);
const CONFIG_HELP =
  "Keys: refreshMinutes 2|5|15, logLevel info|debug, labelStyle focused|ring|nextCap|weekly, " +
  "alertMode off|willCap|threshold, alertAt 50|75|80|90|95, alertRevoked true|false";

// MARK: Arguments

interface Args {
  readonly command: string;
  readonly positional: ReadonlyArray<string>;
  readonly flags: ReadonlyMap<string, string | true>;
}

const parse = (argv: ReadonlyArray<string>): Args => {
  const flags = new Map<string, string | true>();
  const positional: Array<string> = [];
  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i]!;
    if (arg.startsWith("--")) {
      const [name, inline] = arg.slice(2).split("=", 2) as [string, string | undefined];
      const next = argv[i + 1];
      if (inline !== undefined) flags.set(name, inline);
      else if (next !== undefined && !next.startsWith("--") && VALUE_FLAGS.has(name)) flags.set(name, argv[++i]!);
      else flags.set(name, true);
    } else positional.push(arg);
  }
  return { command: positional[0] ?? "status", positional: positional.slice(1), flags };
};

const VALUE_FLAGS = new Set(["channel", "port", "data-dir", "parent-pid", "level", "since", "src", "days", "label", "lines"]);

const args = parse(process.argv.slice(2));
const flag = (name: string): string | undefined => {
  const v = args.flags.get(name);
  return typeof v === "string" ? v : undefined;
};
const has = (name: string): boolean => args.flags.has(name);
const channel: Channel = flag("channel") === "dev" || process.env["TALLY_CHANNEL"] === "dev" ? "dev" : "stable";
const data = flag("data-dir") ?? dataDir(channel);

const out = (line = ""): void => {
  process.stdout.write(`${line}\n`);
};
// Synchronous write: `process.exit` right after an async pipe write could cut the message off.
const fail = (message: string, code = 1): never => {
  writeSync(2, `tally: ${message}\n`);
  return process.exit(code);
};

// MARK: Engine discovery

/** How to start this same program again: the compiled binary, or `bun <script>` in development. */
const self = (): Array<string> => (Bun.main.startsWith("/$bunfs") ? [process.execPath] : [process.execPath, Bun.main]);

const startBackground = async (): Promise<EngineFile> => {
  const [cmd, ...rest] = self();
  const child = spawn(cmd!, [...rest, "serve", "--detached", "--channel", channel, ...(flag("data-dir") ? ["--data-dir", data] : [])], {
    detached: true,
    stdio: "ignore",
    env: process.env,
  });
  let spawnError: Error | null = null;
  child.on("error", (error) => (spawnError = error));
  child.unref();
  for (let waited = 0; waited < 10_000; waited += 100) {
    if (spawnError !== null) return fail(`couldn't start the engine (${cmd}): ${(spawnError as Error).message}`);
    const file = findEngine(channel, data);
    if (file !== null) return file;
    await Bun.sleep(100);
  }
  return fail(`the engine didn't start; see ${join(logsDir(data), "engine.log")}`);
};

/** The running engine, starting one in the background unless `--no-start`. */
const engine = async (): Promise<EngineFile> => {
  const running = findEngine(channel, data);
  if (running !== null) return running;
  if (has("no-start")) return fail("Tally isn't running. Open Tally or run `tally serve`.", 2);
  return startBackground();
};

const withClient = async <A>(use: (client: TallyClient) => Effect.Effect<A, unknown>): Promise<A> => {
  const file = await engine();
  return Effect.runPromise(Effect.scoped(Effect.flatMap(connect(file), use)));
};

// MARK: Formatting

const pct = (n: number | undefined) => (n === undefined ? "  -" : `${String(n).padStart(3)}%`);
const money = (n: number) => `$${n.toFixed(2)}`;
const clock = (ms: number) => new Date(ms).toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" });
const when = (ms: number) => {
  const d = new Date(ms);
  const today = new Date();
  return d.toDateString() === today.toDateString() ? clock(ms) : d.toLocaleString([], { weekday: "short", hour: "2-digit", minute: "2-digit" });
};

const stateText = (a: AccountView): string => {
  switch (a.state._tag) {
    case "Ready":
      return "";
    case "Unread":
      return "checking";
    case "Disabled":
      return "off";
    case "Stale":
    case "Failed": {
      const p = a.state.problem;
      const text = p.kind === "revoked" ? "key revoked" : p.kind === "secretStore" ? "keychain denied" : p.kind === "server" ? `server ${p.status}` : p.kind;
      return a.state._tag === "Stale" ? `${text} (stale)` : text;
    }
  }
};

const paceText = (a: AccountView): string => {
  if (a.pace === null) return a.fiveHour?.resetsAt ? `resets ${when(a.fiveHour.resetsAt)}` : "";
  switch (a.pace._tag) {
    case "CapAt":
      return `runs out ${when(a.pace.at)}`;
    case "ResetsFirst":
      return a.fiveHour?.resetsAt ? `resets ${when(a.fiveHour.resetsAt)} first` : "resets first";
    case "Idle":
      return "idle";
  }
};

const printStatus = (s: Snapshot) => {
  if (s.accounts.length === 0) {
    out("No accounts. Add one with `tally accounts add` (key on stdin) or `tally accounts add --cmd`.");
    return;
  }
  const width = Math.max(...s.accounts.map((a) => a.label.length), 7);
  out(`${"ACCOUNT".padEnd(width)}  5H    WEEK  MONTH  TODAY    NOTE`);
  for (const a of s.accounts) {
    const mark = a.id === s.focused ? "*" : a.id === s.roomiest ? "+" : " ";
    const today = a.spend.today === null ? "     -" : money(a.spend.today.cost).padStart(6);
    const note = [stateText(a), a.enabled ? paceText(a) : ""].filter((x) => x !== "").join(", ");
    out(`${(a.label + mark).padEnd(width + 1)} ${pct(a.fiveHour?.percent)}  ${pct(a.weekly?.percent)}  ${pct(a.monthly?.percent)}  ${today}   ${note}`);
  }
  const updated = s.lastRefresh === null ? "never" : when(s.lastRefresh);
  out();
  out(`* menu bar  + most room  · updated ${updated}${s.refreshing ? " · updating…" : ""}${s.today ? ` · today ${money(s.today.cost)}` : ""}`);
};

const findAccount = (s: Snapshot, ref: string | undefined): AccountView => {
  if (ref === undefined) return fail("name the account (label or id)");
  const lower = ref.toLowerCase();
  return s.accounts.find((a) => a.id === ref || a.label.toLowerCase() === lower) ?? fail(`no account "${ref}"`);
};

const firstSnapshot = (client: TallyClient) => client["snapshot.watch"]({}).pipe(Stream.take(1), Stream.runHead, Effect.map((o) => (o._tag === "Some" ? o.value : fail("no snapshot"))));

const readStdin = async (): Promise<string> => (await new Response(Bun.stdin.stream()).text()).trim();

// MARK: Logs

interface Line {
  readonly t: string;
  readonly level: string;
  readonly src: string;
  readonly msg: string;
  readonly [k: string]: unknown;
}

const RANK: Record<string, number> = { debug: 10, info: 20, warn: 30, error: 40 };

const logFiles = (): Array<string> => {
  const dir = logsDir(data);
  if (!existsSync(dir)) return [];
  return readdirSync(dir)
    .filter((f) => /^(engine|app)\.log(\.\d+)?$/.test(f))
    .map((f) => join(dir, f))
    .sort((a, b) => statSync(a).mtimeMs - statSync(b).mtimeMs);
};

const sinceMs = (spec: string | undefined): number | null => {
  if (spec === undefined) return null;
  const m = /^(\d+)([smhd])$/.exec(spec);
  if (m === null) return fail(`--since takes 30m, 2h or 1d (got ${spec})`);
  return Date.now() - Number(m[1]) * { s: 1_000, m: 60_000, h: 3_600_000, d: 86_400_000 }[m[2] as "s" | "m" | "h" | "d"];
};

const keep = (line: Line, since: number | null): boolean =>
  (RANK[line.level] ?? 0) >= (RANK[flag("level") ?? "debug"] ?? 0) &&
  (flag("src") === undefined || line.src === flag("src")) &&
  (since === null || Date.parse(line.t) >= since);

const show = (raw: string) => {
  if (has("json")) return out(raw);
  try {
    const { t, level, src, msg, run: _run, version: _version, ...rest } = JSON.parse(raw) as Line;
    const ctx = Object.entries(rest)
      .map(([k, v]) => `${k}=${typeof v === "string" ? v : JSON.stringify(v)}`)
      .join(" ");
    out(`${t.slice(11, 19)} ${level.toUpperCase().padEnd(5)} ${src.padEnd(9)} ${msg}${ctx ? `  ${ctx}` : ""}`);
  } catch {
    out(raw);
  }
};

const parseLine = (raw: string): Line | null => {
  try {
    return JSON.parse(raw) as Line;
  } catch {
    return null;
  }
};

const logs = async () => {
  const since = sinceMs(flag("since"));
  const files = logFiles();
  if (files.length === 0) return out(`No logs yet in ${logsDir(data)}`);
  const lines = files
    .flatMap((f) => readFileSync(f, "utf8").split("\n"))
    .filter((raw) => raw !== "")
    .map((raw) => [raw, parseLine(raw)] as const)
    .filter(([, l]) => l !== null && keep(l, since))
    .sort(([, a], [, b]) => a!.t.localeCompare(b!.t));
  const limit = Number(flag("lines") ?? (has("follow") ? 20 : 200));
  if (!Number.isInteger(limit) || limit < 1) return fail(`--lines takes a whole number above 0 (got ${flag("lines")})`);
  for (const [raw] of lines.slice(-limit)) show(raw);
  if (!has("follow")) return;
  const offsets = new Map(files.map((f) => [f, statSync(f).size]));
  const tail = (file: string) => {
    if (!existsSync(file)) return;
    const size = statSync(file).size;
    const from = (offsets.get(file) ?? 0) > size ? 0 : (offsets.get(file) ?? 0);
    if (size === from) return;
    const chunk = readFileSync(file).subarray(from, size).toString("utf8");
    offsets.set(file, size);
    for (const raw of chunk.split("\n")) {
      const l = raw === "" ? null : parseLine(raw);
      if (l !== null && keep(l, null)) show(raw);
    }
  };
  const dir = logsDir(data);
  watch(dir, (_event, name) => {
    if (name !== null && /^(engine|app)\.log$/.test(name)) tail(join(dir, name));
  });
  await new Promise(() => {});
};

// MARK: Doctor

const printDoctor = (r: DoctorReport) => {
  out(`Engine     ${r.info.version} · protocol ${r.info.protocol} · ${r.info.mode} · pid ${r.info.pid} · port ${r.info.port} · up ${Math.round(r.uptimeMs / 60_000)} min${r.awake ? "" : " · asleep"}`);
  out(`Data       ${r.paths.data}`);
  out(`Database   ${(r.database.bytes / 1024).toFixed(0)} KB · ${r.database.accounts} accounts · ${r.database.readings} readings · ${r.database.turns} turns`);
  out(`Logs       ${r.paths.logs}`);
  out(`Secrets    ${r.secretStore.ok ? "ok" : `FAILED: ${r.secretStore.message}`}`);
  out(`cmd        ${r.commandCode.home} · ${r.commandCode.logFiles} session logs · login ${r.commandCode.cmdLogin ? "found" : "none"}`);
  out();
  for (const a of r.accounts) {
    const err = a.lastError === null ? "" : ` · last error ${a.lastError.kind}${a.lastError.status ? ` ${a.lastError.status}` : ""} at ${new Date(a.lastError.at).toLocaleString()}`;
    out(`${a.label} (${a.keyHint}) ${a.enabled ? "" : "[off] "}${a.state} · key ${a.secretReadable ? "readable" : "MISSING"} · last ok ${a.lastSuccessAt === null ? "never" : new Date(a.lastSuccessAt).toLocaleString()}${err}`);
  }
  if (r.recentErrors.length > 0) {
    out();
    out("Recent warnings and errors:");
    for (const e of r.recentErrors) out(`  ${e.t} ${e.src} ${e.msg}`);
  }
};

const offlineDoctor = () => {
  out(`Engine     not running (${channel})`);
  out(`Data       ${data}`);
  const dir = logsDir(data);
  out(`Logs       ${dir}`);
  const crashes = existsSync(dir) ? readdirSync(dir).filter((f) => f.startsWith("crash-")).sort() : [];
  if (crashes.length > 0) out(`Crashes    ${crashes.length}, latest ${join(dir, crashes.at(-1)!)}`);
  const problems = logFiles()
    .flatMap((f) => readFileSync(f, "utf8").split("\n"))
    .map(parseLine)
    .filter((l): l is Line => l !== null && (RANK[l.level] ?? 0) >= RANK["warn"]!)
    .slice(-10);
  if (problems.length > 0) {
    out();
    out("Last warnings and errors:");
    for (const l of problems) out(`  ${l.t} ${l.src} ${l.msg}`);
  }
};

// MARK: Commands

const HELP = `tally ${VERSION}: Command Code usage, from the Tally engine

  tally status [--json]              usage for every account (default)
  tally watch [--events]             reprint on every change
  tally accounts                     list accounts (key hints only)
  tally accounts add [--label X]     add a key read from stdin
  tally accounts add --cmd           add the key \`cmd login\` saved
  tally accounts rm|rename|enable|disable|focus <name> [new name]
  tally accounts copy-key <name>     print the key (for cmd)
  tally refresh [<name>]             read now (one account: re-check)
  tally history [<name>] [--days 30] [--json]   daily spend, peaks and cap hits, with a plan fit hint
  tally export [--days 30] [--turns|--summary]  daily CSV, cmd turns CSV, or a plain summary
  tally config [get|set] [key] [value]   labelStyle, alertMode, alertAt, alertRevoked, refreshMinutes, logLevel
  tally logs [--follow] [--level warn] [--since 2h] [--src poller] [--json] [--lines N]
  tally doctor [--json]              engine, paths, secrets and per-account health
  tally serve [--background]         run the engine without the app
  tally stop                         stop the running engine
  tally open                         open Tally's panel
  tally version

  --channel dev    talk to Tally Dev     --no-start   don't start an engine`;

const main = async (): Promise<void> => {
  // `tally --help` would otherwise fall through to `status` and start an engine.
  if (has("help")) return out(HELP);
  if (has("version")) return out(VERSION);
  switch (args.command) {
    case "help":
    case "-h":
      return out(HELP);
    case "version":
      return out(VERSION);

    case "serve": {
      if (has("background")) {
        const running = findEngine(channel, data);
        if (running !== null) return out(`Already running: pid ${running.pid}, port ${running.port}`);
        const file = await startBackground();
        return out(`Started: pid ${file.pid}, port ${file.port}. Stop with \`tally stop\`.`);
      }
      const { serve } = await import("@tally/server");
      const parentPid = flag("parent-pid");
      const code = await serve({
        channel,
        version: VERSION,
        mode: has("child") ? "child" : has("detached") ? "background" : "foreground",
        dataDir: data,
        echoLogs: !has("child") && !has("detached"),
        ...(flag("port") ? { port: Number(flag("port")) } : {}),
        // Points the engine at a stand-in Command Code server, for local end-to-end checks.
        ...(process.env["TALLY_API_BASE"] ? { apiBase: process.env["TALLY_API_BASE"] } : {}),
        ...(parentPid ? { parentPid: Number(parentPid) } : {}),
      });
      process.exit(code);
    }

    case "stop": {
      const running = findEngine(channel, data);
      if (running === null) return out("Not running.");
      await withClient((c) => c["engine.shutdown"]({}));
      for (let i = 0; i < 50 && findEngine(channel, data) !== null; i++) await Bun.sleep(100);
      return out(running.mode === "child" ? "Stopped (Tally will restart its engine)." : "Stopped.");
    }

    case "status":
      return withClient((c) =>
        firstSnapshot(c).pipe(Effect.tap((s) => Effect.sync(() => (has("json") ? out(JSON.stringify(s, null, 2)) : printStatus(s))))),
      ).then(() => undefined);

    case "watch":
      return withClient((c) => {
        const snapshots = c["snapshot.watch"]({}).pipe(
          Stream.runForEach((s) =>
            Effect.sync(() => {
              if (has("json")) return out(JSON.stringify(s));
              process.stdout.write("\x1b[2J\x1b[H");
              printStatus(s);
            }),
          ),
        );
        if (!has("events")) return snapshots;
        const events = c["events.watch"]({}).pipe(Stream.runForEach((e) => Effect.sync(() => process.stderr.write(`event ${JSON.stringify(e)}\n`))));
        return Effect.all([snapshots, events], { concurrency: 2 });
      }).then(() => undefined);

    case "accounts": {
      const sub = args.positional[0] ?? "list";
      return withClient((c) =>
        Effect.gen(function* () {
          if (sub === "list") {
            const s = yield* firstSnapshot(c);
            if (has("json")) return out(JSON.stringify(s.accounts, null, 2));
            for (const a of s.accounts) out(`${a.id}  ${a.label}  ${a.keyHint}  ${a.enabled ? "on" : "off"}  ${a.plan?.name ?? ""}`);
            return;
          }
          if (sub === "add") {
            const label = flag("label");
            const account = has("cmd")
              ? yield* c["accounts.addCmdLogin"](label === undefined ? {} : { label })
              : yield* c["accounts.add"]({
                  key: Redacted.make(yield* Effect.promise(readStdin)),
                  ...(label === undefined ? {} : { label }),
                });
            return out(`Added ${account.label} (${account.keyHint}).`);
          }
          const s = yield* firstSnapshot(c);
          const a = findAccount(s, args.positional[1]);
          switch (sub) {
            case "rm":
            case "remove":
              yield* c["accounts.remove"]({ id: a.id });
              return out(`Removed ${a.label}.`);
            case "rename": {
              const name = args.positional[2] ?? fail("give the new name");
              yield* c["accounts.update"]({ id: a.id, label: name });
              return out(`Renamed to ${name}.`);
            }
            case "enable":
            case "disable":
              yield* c["accounts.update"]({ id: a.id, enabled: sub === "enable" });
              return out(`${a.label} ${sub}d.`);
            case "focus":
              yield* c["accounts.focus"]({ id: a.id });
              return out(`Menu bar shows ${a.label}.`);
            case "copy-key":
              return out(Redacted.value(yield* c["accounts.revealKey"]({ id: a.id })));
            default:
              return fail(`unknown accounts command "${sub}"`);
          }
        }),
      );
    }

    case "refresh":
      return withClient((c) =>
        Effect.gen(function* () {
          if (args.positional[0] === undefined) {
            yield* c["refresh"]({});
          } else {
            const a = findAccount(yield* firstSnapshot(c), args.positional[0]);
            yield* c["refresh"]({ id: a.id });
          }
          printStatus(yield* firstSnapshot(c));
        }),
      );

    case "config":
      return withClient((c) =>
        Effect.gen(function* () {
          const [sub, key, value] = args.positional;
          if (sub !== undefined && sub !== "get" && sub !== "set") return fail(`unknown config command ${sub}. ${CONFIG_HELP}`);
          if (sub === "set") {
            if (key === undefined || value === undefined || !Object.hasOwn(SettingsPatch.fields, key)) return fail(CONFIG_HELP);
            const raw = value === "true" ? true : value === "false" ? false : /^\d+$/.test(value) ? Number(value) : value;
            let patch: typeof SettingsPatch.Type;
            try {
              patch = decodePatch({ [key]: raw });
            } catch {
              return fail(`${key} can't be ${value}. ${CONFIG_HELP}`);
            }
            yield* c["settings.update"](patch);
          }
          const settings = (yield* firstSnapshot(c)).settings;
          if (sub === "get" && key !== undefined) return out(String(settings[key as keyof typeof settings] ?? fail(`unknown key ${key}`)));
          for (const [k, v] of Object.entries(settings)) out(`${k} ${v}`);
        }),
      );

    case "history":
      return withClient((c) =>
        Effect.gen(function* () {
          const days = Number(flag("days") ?? 30);
          if (!Number.isInteger(days) || days < 1 || days > 90) return fail("--days takes 1 to 90");
          const s = yield* firstSnapshot(c);
          const account = args.positional[0] === undefined ? null : findAccount(s, args.positional[0]);
          const rows = yield* c["history.days"]({ id: account?.id ?? null, days });
          if (has("json")) return out(JSON.stringify(rows, null, 2));
          if (rows.length === 0) return out("No history yet. Tally keeps a daily total from the first refresh on.");
          const labels = new Map(s.accounts.map((a) => [a.id, a.label]));
          out(`${"DAY".padEnd(11)}${"ACCOUNT".padEnd(16)}${"COST".padStart(8)}  REQS  PEAK 5H  PEAK WK  CAPS`);
          for (const r of rows) {
            out(`${r.day.padEnd(11)}${(labels.get(r.account) ?? r.account).slice(0, 15).padEnd(16)}${money(r.cost).padStart(8)}  ${String(r.requests).padStart(4)}  ${pct(Math.round(r.peakFive * 100)).padStart(7)}  ${pct(Math.round(r.peakWeek * 100)).padStart(7)}  ${String(r.capHits).padStart(4)}`);
          }
          for (const a of account === null ? s.accounts.filter((x) => x.enabled) : [account]) {
            const fit = a.planFit;
            if (fit === null) continue;
            out(
              fit._tag === "Tight"
                ? `${a.label}: hit the 5 hour cap ${fit.capHits} times in the last 7 days; a bigger plan would help.`
                : fit._tag === "Roomy"
                  ? `${a.label}: weekly use never passed ${Math.round(fit.peakWeekly * 100)}%${fit.cheaper ? `; ${fit.cheaper} would likely cover it` : ""}.`
                  : `${a.label}: the plan fits (weekly peak ${Math.round(fit.peakWeekly * 100)}%).`,
            );
          }
        }),
      );

    case "export": {
      const format = has("turns") ? "turns" : has("summary") ? "summary" : "daily";
      const days = flag("days") === undefined ? null : Number(flag("days"));
      if (days !== null && (!Number.isInteger(days) || days < 1 || days > 90)) return fail("--days takes 1 to 90");
      return withClient((c) => c["export"]({ format, days }).pipe(Effect.tap((text) => Effect.sync(() => process.stdout.write(text))))).then(() => undefined);
    }

    case "logs":
      return logs();

    case "doctor": {
      if (findEngine(channel, data) === null) return offlineDoctor();
      return withClient((c) =>
        c["engine.doctor"]({}).pipe(Effect.tap((r) => Effect.sync(() => (has("json") ? out(JSON.stringify(r, null, 2)) : printDoctor(r))))),
      ).then(() => undefined);
    }

    case "open":
      if (process.platform !== "darwin") return fail("tally open needs the Mac app");
      spawn("open", ["-g", channel === "dev" ? "tally-dev://open" : "tally://open"], { stdio: "ignore" });
      return;

    default:
      return fail(`unknown command "${args.command}". Try \`tally help\`.`);
  }
};

/** Exits once stdout has drained; a pipe write is async and `process.exit` would cut it off. */
const exit = (code: number): void => {
  process.stdout.write("", () => process.stderr.write("", () => process.exit(code)));
};

main().then(
  () => exit(0),
  (error: unknown) => {
    const tag = (error as { _tag?: string })._tag;
    const message =
      tag === "KeyRejected"
        ? `Command Code refused the key (${(error as { problem: { kind: string } }).problem.kind})`
        : tag === "DuplicateKey"
          ? "that key is already added"
          : tag === "NoCmdLogin"
            ? "no `cmd login` found in ~/.commandcode/auth.json"
            : tag === "NotFound"
              ? "no such account"
              : tag === "SecretStoreError"
                ? `the keychain refused: ${(error as { message: string }).message}`
                : error instanceof Error
                  ? error.message
                  : String(error);
    fail(message);
  },
);
