import { describe, expect, test } from "bun:test";
import { chmodSync, lstatSync, mkdirSync, readlinkSync, rmSync, symlinkSync, writeFileSync } from "node:fs";
import { join } from "node:path";

import { CliInstallFailed, DuplicateKey, KeyRejected, NoCmdLogin } from "@tally/contracts";

import { findInstalled, installCli } from "../src/cli/install.ts";
import { makeEngine, settle, tempDir, usage } from "./fakes.ts";

const KEY_A = "user_aaaaaaaaaaaaaaaaaaaaaaaaaaaa1111";
const KEY_B = "user_bbbbbbbbbbbbbbbbbbbbbbbbbbbb2222";

describe("adding accounts", () => {
  test("a good key is saved to the secret store and shows straight away", async () => {
    const t = makeEngine();
    t.api.answers.set(KEY_A, usage(1));
    const view = await t.engine.add(KEY_A);
    expect(view).toMatchObject({ label: "GOAT", keyHint: "user_…1111", state: { _tag: "Ready" } });
    expect(view.fiveHour?.percent).toBe(25);
    expect(t.secrets.items.get(view.id)).toBe(KEY_A);
    await settle();
    const s = t.engine.snapshot();
    expect(s.focused).toBe(view.id);
    expect(s.accounts[0]?.spend.today?.cost).toBe(1.5);
    expect(s.accounts[0]?.studioUrl).toBe("https://commandcode.ai/syntax/settings/usage");
    expect(s.menuBar._tag).toBe("Window");
  });

  test("a refused key, a duplicate, and a missing cmd login fail with typed errors", async () => {
    const t = makeEngine();
    expect(t.engine.add(KEY_A)).rejects.toBeInstanceOf(KeyRejected);
    t.api.answers.set(KEY_A, usage());
    await t.engine.add(` ${KEY_A}\n`);
    expect(t.engine.add(KEY_A)).rejects.toBeInstanceOf(DuplicateKey);
    expect(t.engine.addCmdLogin()).rejects.toBeInstanceOf(NoCmdLogin);
  });

  test("the second account of a plan gets a numbered label", async () => {
    const t = makeEngine();
    t.api.answers.set(KEY_A, usage());
    t.api.answers.set(KEY_B, usage());
    await t.engine.add(KEY_A);
    expect((await t.engine.add(KEY_B)).label).toBe("GOAT 2");
  });

  test("the cmd login is read, never written", async () => {
    const t = makeEngine();
    t.writeCmd("auth.json", JSON.stringify({ apiKey: KEY_A }));
    t.api.answers.set(KEY_A, usage());
    expect((await t.engine.addCmdLogin("Mine")).label).toBe("Mine");
    expect(t.engine.snapshot().cmdLogin).toEqual({ available: true, keyHint: "user_…1111" });
  });
});

describe("refresh policy", () => {
  test("a revoked key drops its numbers and stops being polled until re-checked", async () => {
    const t = makeEngine();
    t.api.answers.set(KEY_A, usage());
    const { id } = await t.engine.add(KEY_A);
    await settle();
    t.api.answers.set(KEY_A, { kind: "revoked", status: 401 });
    await t.engine.refreshAll();
    let a = t.engine.snapshot().accounts[0]!;
    expect(a.state).toEqual({ _tag: "Failed", problem: { kind: "revoked", status: 401 } });
    expect(a.fiveHour).toBeNull();
    expect(t.engine.snapshot().menuBar).toEqual({ _tag: "Revoked", account: id });

    t.api.calls.length = 0;
    await t.engine.refreshAll();
    expect(t.api.calls).toEqual([]);

    // A re-check that fails offline says nothing about the key: still revoked.
    t.api.answers.set(KEY_A, { kind: "offline", status: null });
    await t.engine.refresh({ id });
    expect(t.engine.snapshot().accounts[0]!.state).toEqual({ _tag: "Failed", problem: { kind: "revoked", status: 401 } });

    t.api.answers.set(KEY_A, usage(2));
    await t.engine.refresh({ id });
    a = t.engine.snapshot().accounts[0]!;
    expect(a.state._tag).toBe("Ready");
    expect(a.fiveHour?.used).toBe(2);
  });

  test("offline keeps the last good numbers as stale", async () => {
    const t = makeEngine();
    t.api.answers.set(KEY_A, usage(3));
    await t.engine.add(KEY_A);
    await settle();
    t.api.answers.set(KEY_A, { kind: "offline", status: null });
    await t.engine.refreshAll();
    const a = t.engine.snapshot().accounts[0]!;
    expect(a.state).toEqual({ _tag: "Stale", problem: { kind: "offline", status: null } });
    expect(a.fiveHour?.used).toBe(3);
    expect(t.engine.snapshot().menuBar).toMatchObject({ _tag: "Window", freshness: "offline" });
  });

  test("the subscription is re-read only every 6 hours", async () => {
    let now = 1_000_000_000_000;
    const t = makeEngine({ now: () => now });
    t.api.answers.set(KEY_A, usage());
    await t.engine.add(KEY_A);
    await settle();
    const subs = () => t.api.calls.filter((c) => c.startsWith("subscription")).length;
    const afterAdd = subs();
    now += 60_000;
    await t.engine.refreshAll();
    expect(subs()).toBe(afterAdd);
    now += 6 * 3_600_000 + 1;
    await t.engine.refreshAll();
    expect(subs()).toBe(afterAdd + 1);
  });

  test("a read started before a key replace is dropped", async () => {
    const t = makeEngine();
    t.api.answers.set(KEY_A, usage(1));
    t.api.answers.set(KEY_B, usage(3));
    const { id } = await t.engine.add(KEY_A);
    await settle();
    let release!: () => void;
    t.api.gate = new Promise((r) => (release = r));
    const inFlight = t.engine.refreshAll();
    await settle();
    t.api.gate = null;
    await t.engine.update({ id, key: KEY_B });
    release();
    await inFlight;
    await settle();
    expect(t.engine.snapshot().accounts[0]?.fiveHour?.used).toBe(3);
    expect(t.engine.snapshot().accounts[0]?.keyHint).toBe("user_…2222");
  });

  test("refresh on panel open skips fresh data unless an account was never read", async () => {
    let now = 1_000_000_000_000;
    const t = makeEngine({ now: () => now });
    t.api.answers.set(KEY_A, usage());
    await t.engine.add(KEY_A);
    await settle();
    await t.engine.refreshAll();
    t.api.calls.length = 0;
    now += 30_000;
    await t.engine.refresh({ ifOlderThanMs: 60_000 });
    expect(t.api.calls).toEqual([]);
    now += 60_000;
    await t.engine.refresh({ ifOlderThanMs: 60_000 });
    expect(t.api.calls.some((c) => c.startsWith("usage"))).toBe(true);
  });

  test("disabled accounts are never fetched", async () => {
    const t = makeEngine();
    t.api.answers.set(KEY_A, usage());
    const { id } = await t.engine.add(KEY_A);
    await settle();
    await t.engine.update({ id, enabled: false });
    t.api.calls.length = 0;
    await t.engine.refreshAll();
    expect(t.api.calls).toEqual([]);
    expect(t.engine.snapshot().accounts[0]?.state._tag).toBe("Disabled");
  });
});

describe("keys never leak", () => {
  test("not in the database, the logs, or the snapshot", async () => {
    const t = makeEngine();
    t.api.answers.set(KEY_A, usage());
    await t.engine.add(KEY_A);
    t.api.answers.set(KEY_A, { kind: "server", status: 503 });
    await t.engine.refreshAll();
    t.log.info("test", "raw", { note: `Bearer ${KEY_A}`, key: KEY_A });
    await settle();
    expect(t.logText()).not.toContain(KEY_A);
    expect(JSON.stringify(t.engine.snapshot())).not.toContain(KEY_A);
    const dump = t.store.db.query<Record<string, unknown>, []>("SELECT * FROM accounts").all();
    expect(JSON.stringify(dump)).not.toContain(KEY_A);
    expect(await t.engine.revealKey(t.engine.snapshot().accounts[0]!.id)).toBe(KEY_A);
    expect(t.logText()).toContain("key revealed");
  });
});

describe("cmd logs", () => {
  test("turns are read incrementally into models and projects", async () => {
    const t = makeEngine();
    const folder = join(t.cmdRoot, "projects", "users-me-code-tally");
    mkdirSync(folder, { recursive: true });
    const line = (model: string, cost: number) =>
      JSON.stringify({ timestamp: new Date().toISOString(), model, usage: { inputTokens: 100, outputTokens: 10, cacheReadTokens: 50, costUsd: cost } });
    writeFileSync(join(folder, "s.jsonl"), `${line("z-ai/glm-5.3-flash", 1)}\n${line("z-ai/glm-5.3-flash", 2)}\n{"half":`);
    await t.engine.refreshAll();
    let s = t.engine.snapshot();
    expect(s.models.today).toHaveLength(1);
    expect(s.models.today[0]).toMatchObject({ name: "glm-5.3-flash", cost: 3, turns: 2, cacheHitRate: 0.5 });
    expect(s.projects.today[0]?.name).toBe("tally");
    writeFileSync(join(folder, "s.jsonl"), `${line("z-ai/glm-5.3-flash", 1)}\n${line("z-ai/glm-5.3-flash", 2)}\n${line("ox", 4)}\n`);
    await t.engine.refreshAll();
    s = t.engine.snapshot();
    expect(s.models.today.map((m) => m.name)).toEqual(["ox", "glm-5.3-flash"]);
    expect(s.models.today[1]?.turns).toBe(2);
  });

  // Windows ignores chmod, so a folder can't be made to refuse Tally there.
  test.skipIf(process.platform === "win32")("the snapshot says when the logs folder is missing or refuses Tally", () => {
    const t = makeEngine();
    const projects = join(t.cmdRoot, "projects");
    expect(t.engine.snapshot().cmdLogs).toEqual({ state: "ok", path: projects });
    chmodSync(projects, 0o000);
    try {
      // Root ignores permissions; the check only means something for a normal user.
      if (process.getuid?.() !== 0) expect(t.engine.snapshot().cmdLogs.state).toBe("denied");
    } finally {
      chmodSync(projects, 0o700);
    }
    rmSync(projects, { recursive: true });
    expect(t.engine.snapshot().cmdLogs.state).toBe("missing");
  });
});

// Installing the command links into a bin folder, which is POSIX only for now.
describe.skipIf(process.platform === "win32")("command line tool", () => {
  test("links the binary, replaces an old link, refuses a real file, and finds it after", () => {
    const home = tempDir();
    const bin = join(home, "app", "tally");
    mkdirSync(join(home, "app"));
    writeFileSync(bin, "#!/bin/sh\n", { mode: 0o755 });
    const path = installCli(bin, "~/.local/bin", home);
    expect(path).toBe(join(home, ".local", "bin", "tally"));
    expect(readlinkSync(path)).toBe(bin);
    expect(findInstalled({ PATH: "" }, home)).toBe(path);
    rmSync(path);
    writeFileSync(path, "not a link");
    expect(() => installCli(bin, "~/.local/bin", home)).toThrow(CliInstallFailed);
    expect(lstatSync(path).isSymbolicLink()).toBe(false);
  });

  test("replaces a link to an older Tally, refuses a link to another tool", () => {
    const home = tempDir();
    const bin = join(home, "app", "tally");
    mkdirSync(join(home, "app"));
    writeFileSync(bin, "#!/bin/sh\n", { mode: 0o755 });
    const path = join(home, ".local", "bin", "tally");
    mkdirSync(join(home, ".local", "bin"), { recursive: true });
    symlinkSync("/Applications/Tally Dev.app/Contents/Helpers/tally", path);
    installCli(bin, "~/.local/bin", home);
    expect(readlinkSync(path)).toBe(bin);
    rmSync(path);
    symlinkSync("/opt/homebrew/Cellar/tally/1.0/bin/tally", path);
    expect(() => installCli(bin, "~/.local/bin", home)).toThrow("already links to");
    expect(readlinkSync(path)).toBe("/opt/homebrew/Cellar/tally/1.0/bin/tally");
  });

  test("a folder it can't write fails with the reason and a command to run by hand", () => {
    const dir = join(tempDir(), "locked");
    mkdirSync(dir, { mode: 0o500 });
    try {
      installCli("/Applications/Tally.app/Contents/Helpers/tally", dir);
      if (process.getuid?.() !== 0) throw new Error("expected a failure");
    } catch (error) {
      expect(error).toBeInstanceOf(CliInstallFailed);
      const failed = error as CliInstallFailed;
      expect(failed.message).toBe(`${dir} is not writable`);
      expect(failed.command).toBe(`sudo mkdir -p '${dir}' && sudo ln -sf '/Applications/Tally.app/Contents/Helpers/tally' '${dir}/tally'`);
    }
  });

  test("an engine running from source has nothing to link", () => {
    expect(() => installCli(null, "~/.local/bin", tempDir())).toThrow("runs from source");
  });
});

describe("v0.5 import", () => {
  test("accounts keep their ids, keys move to the secret store, history becomes readings", async () => {
    const t = makeEngine();
    t.api.answers.set(KEY_A, usage());
    const id = "11111111-2222-3333-4444-555555555555";
    const now = Date.now();
    const result = await t.engine.importLegacy({
      accounts: [{ id, label: "Work", enabled: true, key: KEY_A }],
      focused: id,
      refreshMinutes: 15,
      history: { [id]: [{ at: now - 60_000, used: 1, cap: 4, resetsAt: null }] },
    });
    expect(result).toEqual({ imported: 1, skipped: 0 });
    expect(t.secrets.items.get(id)).toBe(KEY_A);
    expect(t.engine.settings.refreshMinutes).toBe(15);
    await settle();
    const s = t.engine.snapshot();
    expect(s.accounts[0]).toMatchObject({ id, label: "Work", state: { _tag: "Ready" } });
    expect(s.accounts[0]!.spark.length).toBeGreaterThanOrEqual(2);
    expect((await t.engine.importLegacy({ accounts: [{ id, label: "Work", enabled: true, key: KEY_A }], focused: null, refreshMinutes: null, history: {} })).skipped).toBe(1);
  });
});

describe("large cmd logs", () => {
  test("files bigger than one read chunk are read whole, a half-written line waits", async () => {
    const t = makeEngine();
    const folder = join(t.cmdRoot, "projects", "users-me-code-big");
    mkdirSync(folder, { recursive: true });
    const line = JSON.stringify({ timestamp: new Date().toISOString(), model: "m", usage: { inputTokens: 1, outputTokens: 1, cacheReadTokens: 0, costUsd: 0.01 }, pad: "x".repeat(900) });
    const count = 6_000; // ~5.6 MB, more than the 4 MB chunk
    writeFileSync(join(folder, "s.jsonl"), `${`${line}\n`.repeat(count)}{"half":`);
    await t.engine.refreshAll();
    expect(t.store.countTurns()).toBe(count);
    writeFileSync(join(folder, "s.jsonl"), `${`${line}\n`.repeat(count)}${line}\n`);
    await t.engine.refreshAll();
    expect(t.store.countTurns()).toBe(count + 1);
  });
});

describe("concurrent adds", () => {
  test("the same key added twice at once makes one account", async () => {
    const t = makeEngine();
    t.api.answers.set(KEY_A, usage());
    const results = await Promise.allSettled([t.engine.add(KEY_A), t.engine.add(KEY_A)]);
    expect(results.filter((r) => r.status === "fulfilled")).toHaveLength(1);
    expect(results.find((r) => r.status === "rejected")?.reason).toBeInstanceOf(DuplicateKey);
    expect(t.store.accounts()).toHaveLength(1);
  });
});

describe("history, alerts and export", () => {
  test("each reading rolls into its day, and history returns it", async () => {
    const t = makeEngine();
    t.api.answers.set(KEY_A, usage(2, 30));
    const { id } = await t.engine.add(KEY_A);
    await settle();
    await t.engine.refreshAll();
    const days = t.engine.history(id, 7);
    expect(days).toHaveLength(1);
    expect(days[0]).toMatchObject({ account: id, cost: 1.5, requests: 3, peakFive: 0.5, peakWeek: 0.5, capHits: 0 });
  });

  test("the threshold alert fires once per window, only when turned on", async () => {
    const t = makeEngine();
    const events: Array<string> = [];
    t.engine.onEvent((e) => events.push(e._tag === "AlertFired" ? `${e.kind}:${e.percent}` : e._tag));
    t.api.answers.set(KEY_A, usage(3.6));
    await t.engine.add(KEY_A);
    await settle();
    await t.engine.refreshAll();
    expect(events).toEqual([]);
    t.engine.updateSettings({ alertMode: "threshold", alertAt: 80 });
    await t.engine.refreshAll();
    await t.engine.refreshAll();
    expect(events).toEqual(["threshold:90"]);
  });

  test("the will-cap alert fires once per window when the forecast says it caps", async () => {
    let now = 1_000_000_000_000;
    const t = makeEngine({ now: () => now });
    const events: Array<string> = [];
    t.engine.onEvent((e) => events.push(e._tag === "AlertFired" ? e.kind : e._tag));
    t.engine.updateSettings({ alertMode: "willCap" });
    t.api.answers.set(KEY_A, usage(1));
    await t.engine.add(KEY_A);
    await settle();
    expect(events).toEqual([]);
    now += 5 * 60_000;
    t.api.answers.set(KEY_A, usage(2));
    await t.engine.refreshAll();
    now += 60_000;
    t.api.answers.set(KEY_A, usage(2.2));
    await t.engine.refreshAll();
    expect(events).toEqual(["willCap"]);
  });

  test("a drifting reset time is the same window; a raised threshold alerts again", async () => {
    const t = makeEngine();
    const events: Array<string> = [];
    t.engine.onEvent((e) => events.push(e._tag === "AlertFired" ? `${e.kind}:${e.percent}` : e._tag));
    const resetsAt = 1_800_000_030_000; // 30 s past a minute, so a few seconds of drift cross it
    const at = (used: number, drift: number) => ({ ...usage(used), fiveHour: { used, cap: 4, resetsAt: resetsAt + drift } });
    t.engine.updateSettings({ alertMode: "threshold", alertAt: 80 });
    t.api.answers.set(KEY_A, at(3.4, 0));
    await t.engine.add(KEY_A);
    await settle();
    t.api.answers.set(KEY_A, at(3.5, -20_000));
    await t.engine.refreshAll();
    expect(events).toEqual(["threshold:85"]);
    t.engine.updateSettings({ alertAt: 90 });
    t.api.answers.set(KEY_A, at(3.7, 10_000));
    await t.engine.refreshAll();
    expect(events).toEqual(["threshold:85", "threshold:93"]);
  });

  test("the revoked alert fires on the transition when turned on", async () => {
    const t = makeEngine();
    const events: Array<string> = [];
    t.engine.onEvent((e) => events.push(e._tag === "AlertFired" ? e.kind : e._tag));
    t.api.answers.set(KEY_A, usage());
    await t.engine.add(KEY_A);
    await settle();
    t.engine.updateSettings({ alertRevoked: true });
    t.api.answers.set(KEY_A, { kind: "revoked", status: 401 });
    await t.engine.refreshAll();
    expect(events).toEqual(["RefreshFailed", "KeyRevoked", "revoked"]);
  });

  test("label style changes what the menu bar shows", async () => {
    const t = makeEngine();
    t.api.answers.set(KEY_A, usage(1, 45));
    await t.engine.add(KEY_A);
    await settle();
    t.engine.updateSettings({ labelStyle: "weekly" });
    expect(t.engine.snapshot().menuBar).toMatchObject({ _tag: "Window", metric: "weekly", window: { percent: 75 } });
  });

  test("export gives daily CSV, turns CSV and a summary", async () => {
    const t = makeEngine();
    t.api.answers.set(KEY_A, usage());
    await t.engine.add(KEY_A, "Work");
    await settle();
    await t.engine.refreshAll();
    expect(t.engine.export("daily", 7).split("\n")[1]).toContain(",Work,1.5000,3,");
    expect(t.engine.export("turns", 7).startsWith("time,project,model")).toBe(true);
    expect(t.engine.export("summary", null)).toContain("Work (GOAT): 5h 25%");
  });
});
