import { closeSync, openSync, readdirSync, readFileSync, readSync, statSync } from "node:fs";
import { join } from "node:path";

import type { Turn } from "@tally/core";

import type { Store } from "../persistence/Store.ts";

/**
 * Read-only access to the `cmd` CLI's home (`~/.commandcode`): the login key, the default model
 * and the session logs. Tally never writes here, so switching accounts in Tally doesn't change `cmd`.
 */
export class CmdHome {
  readonly root: string;
  constructor(root: string) {
    this.root = root;
  }

  /** The key `cmd login` saved, or null. Says nothing about whether it still works. */
  loginKey(): string | null {
    try {
      const parsed = JSON.parse(readFileSync(join(this.root, "auth.json"), "utf8")) as { apiKey?: unknown };
      return typeof parsed.apiKey === "string" && parsed.apiKey.length > 0 ? parsed.apiKey : null;
    } catch {
      return null;
    }
  }

  /** The CLI's default model from `config.json`, such as `z-ai/glm-5.3-flash`. */
  defaultModel(): string | null {
    try {
      const parsed = JSON.parse(readFileSync(join(this.root, "config.json"), "utf8")) as { model?: unknown };
      return typeof parsed.model === "string" ? parsed.model : null;
    } catch {
      return null;
    }
  }

  /** Every session log, as `[project folder, file path]`. */
  logFiles(): Array<readonly [string, string]> {
    const projects = join(this.root, "projects");
    const out: Array<readonly [string, string]> = [];
    let folders: Array<string>;
    try {
      folders = readdirSync(projects);
    } catch {
      return out;
    }
    for (const folder of folders) {
      let files: Array<string>;
      try {
        files = readdirSync(join(projects, folder));
      } catch {
        continue;
      }
      for (const file of files) if (file.endsWith(".jsonl")) out.push([folder, join(projects, folder, file)] as const);
    }
    return out;
  }
}

export interface ScanResult {
  readonly files: number;
  readonly filesRead: number;
  readonly turnsAdded: number;
  readonly resets: number;
}

const KEEP_MS = 90 * 86_400_000;
const MARKER = "costUsd";

/** One log line as a turn, or null for lines that aren't assistant turns with usage. */
export const parseTurn = (line: string, project: string): Turn | null => {
  if (!line.includes(MARKER)) return null;
  let raw: unknown;
  try {
    raw = JSON.parse(line);
  } catch {
    return null;
  }
  if (typeof raw !== "object" || raw === null) return null;
  const r = raw as { timestamp?: unknown; model?: unknown; usage?: Record<string, unknown> };
  const at = typeof r.timestamp === "string" ? Date.parse(r.timestamp) : typeof r.timestamp === "number" ? r.timestamp : Number.NaN;
  if (Number.isNaN(at) || typeof r.model !== "string" || r.model === "" || typeof r.usage !== "object" || r.usage === null) return null;
  const n = (v: unknown) => (typeof v === "number" && Number.isFinite(v) ? v : 0);
  return {
    at,
    model: r.model,
    project,
    cost: n(r.usage["costUsd"]),
    tokensIn: n(r.usage["inputTokens"]),
    tokensOut: n(r.usage["outputTokens"]),
    cacheRead: n(r.usage["cacheReadTokens"]),
  };
};

/**
 * Incremental reader of the session logs. The first scan reads every file from the last 90 days;
 * later scans read only bytes appended since, so a refresh costs a directory listing plus what's new.
 * A half-written last line waits for the next scan. Offsets and turns live in SQLite.
 */
export const scanLogs = (home: CmdHome, store: Store, now: number): ScanResult => {
  const cutoff = now - KEEP_MS;
  let filesRead = 0;
  let turnsAdded = 0;
  let resets = 0;
  const files = home.logFiles();
  for (const [project, path] of files) {
    let stat;
    try {
      stat = statSync(path);
    } catch {
      continue;
    }
    const known = store.logFile(path);
    if (known === null && stat.mtimeMs < cutoff) continue;
    const created = Math.round(stat.birthtimeMs) || null;
    let offset = known?.offset ?? 0;
    // Shorter, or a different file at the same path: start over.
    if (known !== null && (stat.size < known.offset || (known.created !== null && created !== null && known.created !== created))) {
      store.resetLogFile(path);
      offset = 0;
      resets++;
    }
    if (stat.size <= offset) continue;
    const length = stat.size - offset;
    const buffer = Buffer.alloc(length);
    const fd = openSync(path, "r");
    try {
      readSync(fd, buffer, 0, length, offset);
    } finally {
      closeSync(fd);
    }
    const lastNewline = buffer.lastIndexOf(0x0a);
    if (lastNewline < 0) continue;
    const complete = buffer.subarray(0, lastNewline + 1).toString("utf8");
    const turns = complete
      .split("\n")
      .map((line) => parseTurn(line, project))
      .filter((t): t is Turn => t !== null && t.at >= cutoff);
    store.appendTurns(path, created, offset + lastNewline + 1, turns);
    filesRead++;
    turnsAdded += turns.length;
  }
  return { files: files.length, filesRead, turnsAdded, resets };
};
