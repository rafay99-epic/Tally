import { mkdirSync } from "node:fs";

import * as BunHttpServer from "@effect/platform-bun/BunHttpServer";
import { PROTOCOL_VERSION, type EngineInfo, type EngineMode, type ReadyLine } from "@tally/contracts";
import { BUNDLE_ID, DEFAULT_PORT, commandCodeHome, dataDir as defaultDataDir, databaseFile, engineFile, lockFile, logsDir, type Channel } from "@tally/shared";
import * as Duration from "effect/Duration";
import * as Effect from "effect/Effect";
import * as Layer from "effect/Layer";
import * as HttpRouter from "effect/http/HttpRouter";
import * as HttpServer from "effect/http/HttpServer";

import { liveCommandCode, type CommandCode } from "./commandcode/CommandCode.ts";
import { CmdHome } from "./cmd/CmdHome.ts";
import { EngineContext, type EngineContextShape } from "./context.ts";
import { Engine } from "./engine/Engine.ts";
import { SnapshotHub } from "./engine/SnapshotHub.ts";
import { acquireLock, isAlive, pickPort, readEngineFile, removeEngineFile, writeEngineFile } from "./lifecycle/instance.ts";
import { Log, shortId } from "./logs/Log.ts";
import { DatabaseTooNew, openDatabase } from "./persistence/sqlite.ts";
import { Store } from "./persistence/Store.ts";
import { healthRoute, rpcRoute } from "./rpc/route.ts";
import { memorySecrets, osSecrets, type SecretStore } from "./secrets/Secrets.ts";

export interface ServeOptions {
  readonly channel: Channel;
  readonly mode: EngineMode;
  readonly version: string;
  readonly port?: number;
  readonly dataDir?: string;
  /** `child` engines also exit when this process goes away. */
  readonly parentPid?: number;
  readonly cmdHome?: string;
  /** In-memory keys, for tests and throwaway dev runs. */
  readonly secrets?: SecretStore;
  readonly api?: CommandCode;
  /** Command Code's base URL; tests and local checks point it at a stand-in server. */
  readonly apiBase?: string;
  /** Print log lines to stderr too (foreground runs). */
  readonly echoLogs?: boolean;
}

/** Exit codes, so a supervisor can tell why the engine stopped. */
export const EXIT = { ok: 0, alreadyRunning: 3, databaseTooNew: 4, crashed: 70 } as const;

const writeLine = (line: ReadyLine) => process.stdout.write(`${JSON.stringify(line)}\n`);

/** Restarts the refresh schedule on interval change or wake; reads immediately each time. */
const pollerLayer = Layer.effectDiscard(
  Effect.gen(function* () {
    const { engine, log } = yield* EngineContext;
    const nudge = Effect.callback<void>((resume) => {
      const off = engine.onNudge(() => resume(Effect.void));
      return Effect.sync(off);
    });
    const loop = Effect.gen(function* () {
      while (true) {
        if (engine.awake) {
          yield* Effect.forkDetach(
            Effect.tryPromise(() => engine.refreshAll()).pipe(
              Effect.catch((error) => Effect.sync(() => log.error("poller", "refresh crashed", { error: String(error) }))),
            ),
          );
        }
        yield* Effect.race(Effect.sleep(Duration.minutes(engine.settings.refreshMinutes)), nudge);
      }
    });
    yield* Effect.forkScoped(loop);
  }),
);

/**
 * Runs the engine until it's told to stop: SIGINT/SIGTERM, `engine.shutdown`, or (child mode)
 * stdin closing. Resolves with an exit code. Everything it does is logged to `logs/engine.log`.
 */
export const serve = async (options: ServeOptions): Promise<number> => {
  const data = options.dataDir ?? defaultDataDir(options.channel);
  mkdirSync(data, { recursive: true, mode: 0o700 });
  const run = shortId("r");
  const log = new Log({ dir: logsDir(data), run, version: options.version, echo: options.echoLogs === true });
  const paths = { data, database: databaseFile(data), logs: log.file, engineFile: engineFile(data) };

  const lock = acquireLock(lockFile(data));
  if (!lock.held) {
    // The winner writes engine.json only once it's listening; give it time rather than leave a
    // child's parent waiting for a line that never comes.
    let running = readEngineFile(paths.engineFile);
    // If the winner died before writing it, stop waiting: the parent will retry and take the stale lock.
    for (let waited = 0; running === null && options.mode === "child" && waited < 15_000 && isAlive(lock.owner); waited += 200) {
      await Bun.sleep(200);
      running = readEngineFile(paths.engineFile);
    }
    log.info("engine", "already running", { owner: lock.owner, port: running?.port ?? null, mode: options.mode });
    if (options.mode === "child") writeLine({ t: "busy", pid: running?.pid ?? lock.owner, port: running?.port ?? 0 });
    else process.stderr.write(`Tally engine already running (pid ${lock.owner}${running ? `, port ${running.port}` : ""}).\n`);
    return EXIT.alreadyRunning;
  }

  let db;
  try {
    db = openDatabase(paths.database);
  } catch (error) {
    lock.release();
    if (error instanceof DatabaseTooNew) {
      log.error("engine", "database too new", { error: error.message });
      process.stderr.write(`${error.message}\n`);
      return EXIT.databaseTooNew;
    }
    log.crash("database open failed", error instanceof Error ? (error.stack ?? error.message) : String(error));
    throw error;
  }

  const store = new Store(db);
  const secrets = options.secrets ?? osSecrets(`${BUNDLE_ID[options.channel]}.engine`);
  const api =
    options.api ??
    liveCommandCode({
      ...(options.apiBase === undefined ? {} : { base: options.apiBase }),
      onRequest: (r) => (r.problem === null ? log.debug("api", "request", { ...r }) : log.info("api", "request failed", { ...r })),
      keepBodies: () => log.level === "debug",
    });
  const engine = new Engine({ store, secrets, api, cmd: new CmdHome(options.cmdHome ?? commandCodeHome()), log, version: options.version });
  const hub = new SnapshotHub(engine);
  const port = pickPort(options.port ?? DEFAULT_PORT[options.channel]);
  const token = Buffer.from(crypto.getRandomValues(new Uint8Array(32))).toString("hex");
  const info = (): EngineInfo => ({
    protocol: PROTOCOL_VERSION,
    version: options.version,
    channel: options.channel,
    mode: options.mode,
    pid: process.pid,
    port,
    startedAt: engine.startedAt,
    dataDir: data,
  });

  const stopped = Promise.withResolvers<string>();
  let exitCode: number = EXIT.ok;
  const shutdown = (reason: string) => stopped.resolve(reason);
  const context: EngineContextShape = { engine, hub, log, info, paths, token, port, shutdown };

  const onSignal = (signal: string) => () => shutdown(signal);
  const onCrash = (kind: string) => (error: unknown) => {
    log.crash(kind, error instanceof Error ? (error.stack ?? error.message) : String(error));
    exitCode = EXIT.crashed;
    shutdown(kind);
  };
  process.on("SIGINT", onSignal("SIGINT"));
  process.on("SIGTERM", onSignal("SIGTERM"));
  process.on("uncaughtException", onCrash("uncaughtException"));
  process.on("unhandledRejection", onCrash("unhandledRejection"));

  let parentWatch: ReturnType<typeof setInterval> | undefined;
  if (options.mode === "child") {
    // The app holds our stdin; when it quits or crashes, stdin closes and we stop with it.
    process.stdin.on("end", () => shutdown("stdin closed"));
    process.stdin.on("close", () => shutdown("stdin closed"));
    process.stdin.resume();
    const parent = options.parentPid;
    if (parent !== undefined) {
      parentWatch = setInterval(() => {
        try {
          process.kill(parent, 0);
        } catch {
          shutdown("parent exited");
        }
      }, 5_000);
    }
  }

  const announce = Layer.effectDiscard(
    Effect.gen(function* () {
      yield* HttpServer.HttpServer;
      writeEngineFile(paths.engineFile, { pid: process.pid, port, token, protocol: PROTOCOL_VERSION, version: options.version, mode: options.mode, startedAt: engine.startedAt });
      if (options.mode === "child") writeLine({ t: "ready", port, token, protocol: PROTOCOL_VERSION, version: options.version });
      log.info("engine", "started", { mode: options.mode, port, pid: process.pid, channel: options.channel, accounts: store.accounts().length, refreshMinutes: engine.settings.refreshMinutes });
    }),
  );

  // Hourly retention: readings after 2 days, turns after 90.
  const prune = setInterval(() => store.prune(Date.now()), 3_600_000);
  prune.unref?.();

  const app = Layer.mergeAll(
    HttpRouter.serve(Layer.mergeAll(rpcRoute, healthRoute), { disableLogger: true, disableListenLog: true }),
    pollerLayer,
    announce,
  ).pipe(
    Layer.provide(
      BunHttpServer.layer({
        port,
        hostname: "127.0.0.1",
        idleTimeout: 120,
        websocket: { idleTimeout: 120, perMessageDeflate: false, maxPayloadLength: 4 * 1024 * 1024 },
      }),
    ),
    Layer.provide(Layer.succeed(EngineContext, context)),
  );

  store.prune(Date.now());
  const program = Effect.raceFirst(
    Layer.launch(app),
    Effect.promise(() => stopped.promise).pipe(Effect.tap((reason) => Effect.sync(() => log.info("engine", "stopping", { reason })))),
  );

  try {
    await Effect.runPromise(program);
  } catch (error) {
    log.crash("engine failed", error instanceof Error ? (error.stack ?? error.message) : String(error));
    exitCode = EXIT.crashed;
  } finally {
    clearInterval(prune);
    if (parentWatch !== undefined) clearInterval(parentWatch);
    hub.close();
    removeEngineFile(paths.engineFile, process.pid);
    lock.release();
    db.close();
    log.info("engine", "stopped", { exitCode });
  }
  return exitCode;
};
