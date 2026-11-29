import { mkdtempSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

import type { Problem } from "@tally/contracts";

import { FetchFailed, type CommandCode } from "../src/commandcode/CommandCode.ts";
import type { Usage } from "../src/commandcode/decode.ts";
import { CmdHome } from "../src/cmd/CmdHome.ts";
import { Engine } from "../src/engine/Engine.ts";
import { Log } from "../src/logs/Log.ts";
import { openDatabase } from "../src/persistence/sqlite.ts";
import { Store } from "../src/persistence/Store.ts";
import { memorySecrets } from "../src/secrets/Secrets.ts";

export const usage = (fiveUsed = 1, weeklyUsed = 10): Usage => ({
  fiveHour: { used: fiveUsed, cap: 4, resetsAt: null },
  weekly: { used: weeklyUsed, cap: 60, resetsAt: null },
  monthlyRemaining: 8,
  monthlyGranted: 20,
});

/** Command Code double: per-key answers, a call log, and an optional gate to hold reads in flight. */
export class FakeApi implements CommandCode {
  readonly answers = new Map<string, Usage | Problem>();
  readonly calls: Array<string> = [];
  gate: Promise<void> | null = null;

  async usage(key: string): Promise<Usage> {
    this.calls.push(`usage:${key}`);
    if (this.gate !== null) await this.gate;
    const answer = this.answers.get(key) ?? { kind: "revoked", status: 401 };
    if ("kind" in answer) throw new FetchFailed(answer);
    return answer;
  }
  async subscription(key: string) {
    this.calls.push(`subscription:${key}`);
    return { planId: "individual-goat", periodEnd: 1_900_000_000_000 };
  }
  async spend(key: string, since: number | null) {
    this.calls.push(`spend:${key}:${since === null ? "period" : "today"}`);
    return { cost: since === null ? 12 : 1.5, tokensIn: 100, tokensOut: 50, requests: 3 };
  }
  async handle(key: string) {
    this.calls.push(`handle:${key}`);
    return "syntax";
  }
}

export const tempDir = (): string => mkdtempSync(join(tmpdir(), "tally-test-"));

export const makeEngine = (options: { now?: () => number; dir?: string } = {}) => {
  const dir = options.dir ?? tempDir();
  const cmdRoot = join(dir, "cmd");
  mkdirSync(join(cmdRoot, "projects"), { recursive: true });
  const log = new Log({ dir: join(dir, "logs"), run: "r_test", version: "test", level: "debug" });
  const store = new Store(openDatabase(join(dir, "tally.sqlite")));
  const secrets = memorySecrets();
  const api = new FakeApi();
  const cmd = new CmdHome(cmdRoot);
  const engine = new Engine({ store, secrets, api, cmd, log, version: "test", ...(options.now ? { now: options.now } : {}) });
  const logText = () => readFileSync(log.file, "utf8");
  const writeCmd = (file: string, content: string) => writeFileSync(join(cmdRoot, file), content);
  return { dir, log, store, secrets, api, cmd, engine, logText, writeCmd, cmdRoot };
};

/** Lets fire-and-forget reads (`void this.read(...)`) finish. */
export const settle = () => new Promise((r) => setTimeout(r, 20));
