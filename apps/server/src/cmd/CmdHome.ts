import { closeSync, openSync, readdirSync, readFileSync, readSync, statSync } from "node:fs";
import { join } from "node:path";

import type { CmdLogsState } from "@tally/contracts";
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

  /** The session logs folder. */
  get projects(): string {
    return join(this.root, "projects");
  }

  /**
   * Whether the session logs folder can be listed. `EACCES` is the folder's own permissions;
   * `EPERM` is the OS refusing (macOS privacy settings), which a chmod can't fix.
   */
  logsState(): CmdLogsState {
    try {
      readdirSync(this.projects);
      return "ok";
    } catch (error) {
      const code = (error as { code?: unknown }).code;
      return code === "ENOENT" || code === "ENOTDIR" ? "missing" : code === "EPERM" ? "blocked" : code === "EACCES" ? "denied" : "missing";
    }
  }

  /** Every session log, as `[project folder, file path]`. */
  logFiles(): Array<readonly [string, string]> {
    const projects = this.projects;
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
const CHUNK = 4 * 1024 * 1024;
const MAX_LINE = 16 * 1024 * 1024;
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
    // Read in chunks so a huge session log can't spike memory; a half-written last line waits.
    const fd = openSync(path, "r");
    const turns: Array<Turn> = [];
    let pending = Buffer.alloc(0);
    let consumed = offset;
    try {
      for (let at = offset; at < stat.size; ) {
        const chunk = Buffer.alloc(Math.min(CHUNK, stat.size - at));
        const read = readSync(fd, chunk, 0, chunk.length, at);
        if (read <= 0) break;
        at += read;
        const data = pending.length > 0 ? Buffer.concat([pending, chunk.subarray(0, read)]) : chunk.subarray(0, read);
        const lastNewline = data.lastIndexOf(0x0a);
        if (lastNewline < 0) {
          // One line longer than the cap is not a turn worth keeping: skip past it.
          pending = data.length > MAX_LINE ? Buffer.alloc(0) : data;
          if (data.length > MAX_LINE) consumed = at;
          continue;
        }
        for (const line of data.subarray(0, lastNewline).toString("utf8").split("\n")) {
          const turn = parseTurn(line, project);
          if (turn !== null && turn.at >= cutoff) turns.push(turn);
        }
        consumed = at - (data.length - lastNewline - 1);
        pending = data.subarray(lastNewline + 1);
      }
    } finally {
      closeSync(fd);
    }
    if (consumed === offset) continue;
    store.appendTurns(path, created, consumed, turns);
    filesRead++;
    turnsAdded += turns.length;
  }
  return { files: files.length, filesRead, turnsAdded, resets };
};
