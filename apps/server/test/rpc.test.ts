import { afterAll, beforeAll, describe, expect, test } from "bun:test";
import { mkdirSync, writeFileSync } from "node:fs";
import { join } from "node:path";

import { Snapshot, type EngineFile } from "@tally/contracts";
import { connect, findEngine } from "@tally/client-runtime";
import * as Effect from "effect/Effect";
import * as Redacted from "effect/Redacted";
import * as Schema from "effect/Schema";
import * as Stream from "effect/Stream";

import { rejection } from "../src/rpc/route.ts";
import { serve } from "../src/serve.ts";
import { memorySecrets } from "../src/secrets/Secrets.ts";
import { FakeApi, makeEngine, settle, tempDir, usage } from "./fakes.ts";

const KEY = "user_cccccccccccccccccccccccccccc3333";

describe("auth", () => {
  test("loopback host, bearer token, and no browser origin", () => {
    const ok = { host: "127.0.0.1:4000", authorization: "Bearer abc" };
    expect(rejection(ok, 4000, "abc")).toBeNull();
    expect(rejection({ ...ok, host: "localhost:4000" }, 4000, "abc")).toBeNull();
    expect(rejection({ ...ok, host: "evil.com:4000" }, 4000, "abc")?.code).toBe("host");
    expect(rejection({ ...ok, origin: "https://evil.com" }, 4000, "abc")?.code).toBe("origin");
    expect(rejection({ ...ok, authorization: "Bearer abd" }, 4000, "abc")?.code).toBe("token");
    expect(rejection({ host: ok.host }, 4000, "abc")?.code).toBe("token");
  });
});

describe("engine over WebSocket", () => {
  const dir = tempDir();
  const api = new FakeApi();
  api.answers.set(KEY, usage(2));
  let running: Promise<number>;
  let file: EngineFile;

  beforeAll(async () => {
    mkdirSync(join(dir, "cmd", "projects"), { recursive: true });
    running = serve({ channel: "dev", mode: "foreground", version: "test", dataDir: dir, port: 0, cmdHome: join(dir, "cmd"), secrets: memorySecrets(), api });
    for (let i = 0; i < 100 && findEngine("dev", dir) === null; i++) await Bun.sleep(20);
    file = findEngine("dev", dir)!;
  });

  afterAll(async () => {
    await Effect.runPromise(Effect.scoped(Effect.flatMap(connect(file), (c) => c["engine.shutdown"]({}))));
    expect(await running).toBe(0);
    expect(findEngine("dev", dir)).toBeNull();
  });

  const run = <A>(use: (c: Effect.Success<ReturnType<typeof connect>>) => Effect.Effect<A, unknown>) =>
    Effect.runPromise(Effect.scoped(Effect.flatMap(connect(file), use)));

  test("engine.json is private and describes this engine", async () => {
    const { statSync } = await import("node:fs");
    // POSIX permissions only; Windows protects the user profile folder instead.
    if (process.platform !== "win32") expect(statSync(join(dir, "engine.json")).mode & 0o777).toBe(0o600);
    const info = await run((c) => c["engine.info"]({}));
    expect(info).toMatchObject({ protocol: 1, version: "test", mode: "foreground", port: file.port });
  });

  test("adding an account pushes a new snapshot", async () => {
    const added = await run((c) => c["accounts.add"]({ key: Redacted.make(KEY), label: "Work" }));
    expect(added).toMatchObject({ label: "Work", keyHint: "user_…3333" });
    await settle();
    const snapshot = await run((c) => c["snapshot.watch"]({}).pipe(Stream.take(1), Stream.runCollect));
    expect(snapshot[0]?.accounts.map((a) => a.label)).toEqual(["Work"]);
    expect(snapshot[0]?.accounts[0]?.fiveHour?.percent).toBe(50);
  });

  test("typed errors cross the wire", async () => {
    const exit = await Effect.runPromiseExit(Effect.scoped(Effect.flatMap(connect(file), (c) => c["accounts.add"]({ key: Redacted.make(KEY) }))));
    expect(JSON.stringify(exit)).toContain("DuplicateKey");
  });

  test("doctor reports the account and its readable key", async () => {
    const report = await run((c) => c["engine.doctor"]({}));
    expect(report.accounts[0]).toMatchObject({ label: "Work", secretReadable: true, state: "Ready" });
    expect(report.secretStore.ok).toBe(true);
    expect(report.logs.bytes).toBeGreaterThan(0);
    // Tests run under `bun`, not the compiled `tally`, so there is nothing to link.
    expect(report.cli.binary).toBeNull();
  });
});

/**
 * Writes the wire fixtures the Swift app's tests decode (`packages/contracts/fixtures`), so a
 * contract change Swift doesn't follow fails `swift test`. Deterministic: fixed clock and ids.
 */
test("wire fixtures", async () => {
  const now = 1_800_000_000_000;
  const t = makeEngine({ now: () => now });
  const id = "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE";
  t.api.answers.set(KEY, usage(2, 30));
  await t.engine.importLegacy({
    accounts: [
      { id, label: "Work", enabled: true, key: KEY },
      { id: "FFFFFFFF-BBBB-CCCC-DDDD-EEEEEEEEEEEE", label: "Spare", enabled: false, key: "user_dddddddddddddddddddddddddddd4444" },
    ],
    focused: id,
    refreshMinutes: 5,
    history: { [id]: [{ at: now - 20 * 60_000, used: 1, cap: 4, resetsAt: now + 3_600_000 }] },
  });
  await settle();
  const live = t.engine.snapshot();
  // The temp cmd home differs per run; a fixed path keeps the fixture byte-stable.
  const snapshot = Schema.encodeSync(Snapshot)({ ...live, cmdLogs: { ...live.cmdLogs, path: "/home/me/.commandcode/projects" } });
  const out = join(import.meta.dir, "..", "..", "..", "packages", "contracts", "fixtures");
  mkdirSync(out, { recursive: true });
  writeFileSync(join(out, "snapshot.json"), `${JSON.stringify(snapshot, null, 2)}\n`);
  expect(snapshot.accounts).toHaveLength(2);
});
