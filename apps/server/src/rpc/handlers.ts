import {
  CliInstallFailed,
  DuplicateKey,
  KeyRejected,
  NoCmdLogin,
  NotFound,
  SecretStoreError,
  TallyRpc,
  type EngineEvent,
  type Snapshot,
} from "@tally/contracts";
import * as Effect from "effect/Effect";
import * as Queue from "effect/Queue";
import * as Redacted from "effect/Redacted";
import * as Stream from "effect/Stream";

import { EngineContext } from "../context.ts";

type ErrorClass = abstract new (...args: never) => unknown;

/**
 * Runs an engine call. Errors in `expected` become typed RPC failures; anything else is a defect,
 * logged with the method so `engine.log` shows what broke.
 */
const call = <A, const E extends ReadonlyArray<ErrorClass>>(
  log: EngineContext["Service"]["log"],
  method: string,
  run: () => Promise<A> | A,
  ...expected: E
): Effect.Effect<A, InstanceType<E[number]>> =>
  Effect.tryPromise({ try: async () => await run(), catch: (error) => error }).pipe(
    Effect.catch((error) => {
      if (expected.some((c) => error instanceof c)) {
        log.warn("rpc", "call failed", { method, error: (error as { _tag?: string })._tag ?? String(error) });
        return Effect.fail(error as InstanceType<E[number]>);
      }
      log.error("rpc", "call crashed", { method, error: error instanceof Error ? (error.stack ?? error.message) : String(error) });
      return Effect.die(error);
    }),
  );

/** A stream fed by a listener-style subscription; unsubscribes when the client stops listening. */
const listen = <A>(subscribe: (push: (a: A) => void) => () => void, first?: () => A): Stream.Stream<A> =>
  Stream.callback<A>(
    (queue) =>
      Effect.acquireRelease(
        Effect.sync(() => {
          if (first !== undefined) Queue.offerUnsafe(queue, first());
          return subscribe((a) => void Queue.offerUnsafe(queue, a));
        }),
        (off) => Effect.sync(off),
      ),
    { bufferSize: 16, strategy: "sliding" },
  );

export const handlersLayer = TallyRpc.toLayer(
  Effect.gen(function* () {
    const { engine, hub, log, info, paths, shutdown } = yield* EngineContext;
    const c = <A, const E extends ReadonlyArray<ErrorClass>>(method: string, run: () => Promise<A> | A, ...expected: E) =>
      call(log, method, run, ...expected);

    return TallyRpc.of({
      "engine.info": () => Effect.sync(info),
      "engine.doctor": () => c("engine.doctor", () => engine.doctor(info(), paths)),
      "engine.shutdown": () =>
        Effect.sync(() => {
          log.info("engine", "shutdown requested over rpc");
          // Answer first, then stop, so the caller gets its reply.
          setTimeout(() => shutdown("rpc"), 50);
        }),

      // The first snapshot is built fresh: the hub may still be coalescing the latest change.
      "snapshot.watch": () => listen<Snapshot>((push) => hub.subscribe(push), () => engine.snapshot()),
      "events.watch": () => listen<EngineEvent>((push) => engine.onEvent(push)),

      "accounts.probe": ({ key }) =>
        c("accounts.probe", async () => {
          const { usage: _usage, ...probe } = await engine.probe(Redacted.value(key));
          return probe;
        }, KeyRejected),
      "accounts.add": ({ key, label }) =>
        c("accounts.add", () => engine.add(Redacted.value(key), label), KeyRejected, DuplicateKey, SecretStoreError),
      "accounts.addCmdLogin": ({ label }) =>
        c("accounts.addCmdLogin", () => engine.addCmdLogin(label), NoCmdLogin, KeyRejected, DuplicateKey, SecretStoreError),
      "accounts.update": ({ id, label, enabled, key }) =>
        c(
          "accounts.update",
          () =>
            engine.update({
              id,
              ...(label === undefined ? {} : { label }),
              ...(enabled === undefined ? {} : { enabled }),
              ...(key === undefined ? {} : { key: Redacted.value(key) }),
            }),
          NotFound,
          KeyRejected,
          DuplicateKey,
          SecretStoreError,
        ),
      "accounts.focus": ({ id }) => c("accounts.focus", () => engine.focus(id), NotFound),
      "accounts.reorder": ({ ids }) => c("accounts.reorder", () => engine.reorder(ids)),
      "accounts.remove": ({ id }) => c("accounts.remove", () => engine.remove(id), NotFound),
      "accounts.revealKey": ({ id }) =>
        c("accounts.revealKey", async () => Redacted.make(await engine.revealKey(id)), NotFound, SecretStoreError),
      "accounts.importLegacy": (input) =>
        c(
          "accounts.importLegacy",
          () =>
            engine.importLegacy({
              accounts: input.accounts.map((a) => ({ ...a, key: Redacted.value(a.key) })),
              focused: input.focused ?? null,
              refreshMinutes: input.refreshMinutes ?? null,
              history: Object.fromEntries(
                Object.entries(input.history).map(([id, samples]) => [id, samples.map((s) => ({ ...s, resetsAt: s.resetsAt ?? null }))]),
              ),
            }),
          SecretStoreError,
        ),

      refresh: ({ id, ifOlderThanMs }) =>
        c("refresh", () => engine.refresh({ ...(id === undefined ? {} : { id }), ...(ifOlderThanMs === undefined ? {} : { ifOlderThanMs }) })),
      "settings.update": (patch) => c("settings.update", () => engine.updateSettings(patch)),
      "history.days": ({ id, days }) => c("history.days", () => engine.history(id ?? null, days)),
      export: ({ format, days }) => c("export", () => engine.export(format, days ?? null)),
      "cli.install": ({ dir }) => c("cli.install", () => engine.installCli(dir ?? null), CliInstallFailed),
      "power.set": ({ awake }) => Effect.sync(() => engine.setAwake(awake)),
    });
  }),
);
